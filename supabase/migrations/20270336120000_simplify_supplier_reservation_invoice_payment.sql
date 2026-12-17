-- Simplificación del flujo intermediado de Compra al mayorista por grupo de proveedor:
-- 1) Reserva: propuesta con fecha única (America/Caracas 23:59:59) + tarjeta en chat privado
--    admin_importador + aceptación (bloqueo vigente) / rechazo + reconfirmación al vencer.
-- 2) Factura del proveedor: autoría real (importador vs carga asistida por B2B), confirmación
--    explícita de recepción/revisión por Admin (sin registrar pago) y bloqueo tras pago confirmado.
-- 3) Pago al proveedor: historial de envíos (order_supplier_payment_submissions), respuesta solo
--    sobre el envío vigente (Confirmar recepción / Rechazar comprobante), bloqueo total tras
--    confirmación y reenvío conservando evidencia previa.
-- 4) Deduplicación de notificaciones (notifications.dedup_key) y preservación de aislamiento H-01/H-02.
-- Nota: NO altera mc_assert_pedido_retiro_autorizado ni impone un momento fijo de pago.

-- ---------------------------------------------------------------------------
-- 1) Deduplicación de notificaciones
-- ---------------------------------------------------------------------------
alter table public.notifications
  add column if not exists dedup_key text;

create unique index if not exists notifications_user_dedup_key_uidx
  on public.notifications (user_id, dedup_key)
  where dedup_key is not null;

create or replace function public.mc_insert_notification_dedup (
  p_user_id uuid,
  p_title text,
  p_body text,
  p_type text,
  p_related_id text,
  p_channel_audience text default null,
  p_dedup_key text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_channel text;
  v_key text;
begin
  if p_user_id is null then
    return;
  end if;
  if p_title is null or length(trim(p_title)) = 0 then
    return;
  end if;

  v_channel := nullif(btrim(coalesce(p_channel_audience, '')), '');
  if v_channel is not null
     and v_channel not in ('shared', 'admin_aliado', 'admin_importador') then
    v_channel := null;
  end if;
  v_key := nullif(btrim(coalesce(p_dedup_key, '')), '');

  perform set_config('row_security', 'off', true);

  if v_key is not null then
    insert into public.notifications (
      user_id, title, body, type, related_id, channel_audience, dedup_key
    )
    values (
      p_user_id,
      trim(p_title),
      coalesce(nullif(trim(p_body), ''), trim(p_title)),
      coalesce(nullif(trim(p_type), ''), 'pago'),
      nullif(trim(p_related_id), ''),
      v_channel,
      v_key
    )
    on conflict (user_id, dedup_key) where dedup_key is not null do nothing;
  else
    insert into public.notifications (
      user_id, title, body, type, related_id, channel_audience
    )
    values (
      p_user_id,
      trim(p_title),
      coalesce(nullif(trim(p_body), ''), trim(p_title)),
      coalesce(nullif(trim(p_type), ''), 'pago'),
      nullif(trim(p_related_id), ''),
      v_channel
    );
  end if;
end;
$$;

create or replace function public.mc_notify_all_admins_dedup (
  p_title text,
  p_body text,
  p_type text,
  p_related_id text,
  p_channel_audience text default null,
  p_dedup_key text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid;
begin
  perform set_config('row_security', 'off', true);
  for v_admin in
    select adm.id
    from public.profiles adm
    where adm.role = 'administrador'
      and adm.deactivated_at is null
      and coalesce(adm.account_access_status, 'active') = 'active'
  loop
    perform public.mc_insert_notification_dedup(
      v_admin,
      p_title,
      p_body,
      p_type,
      p_related_id,
      p_channel_audience,
      p_dedup_key
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2) Propuestas de reserva por grupo de proveedor
-- ---------------------------------------------------------------------------
create table if not exists public.order_reservation_proposals (
  id uuid primary key default gen_random_uuid(),
  anchor_request_id uuid not null references public.transaction_requests (id) on delete cascade,
  checkout_group_id uuid,
  importador_id uuid not null references public.profiles (id),
  proposed_date date not null,
  expires_at timestamptz not null,
  status text not null default 'pendiente'
    check (status in ('pendiente', 'superseded', 'aceptada', 'rechazada')),
  proposed_by uuid not null references public.profiles (id),
  proposed_at timestamptz not null default now(),
  responded_by uuid references public.profiles (id),
  responded_at timestamptz,
  rejection_reason text,
  message_id uuid references public.transaction_request_messages (id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists orp_anchor_idx
  on public.order_reservation_proposals (anchor_request_id, created_at desc);

create index if not exists orp_group_imp_idx
  on public.order_reservation_proposals (checkout_group_id, importador_id, created_at desc);

create index if not exists orp_message_idx
  on public.order_reservation_proposals (message_id)
  where message_id is not null;

alter table public.order_reservation_proposals enable row level security;

drop policy if exists orp_select_admin_or_importer on public.order_reservation_proposals;
create policy orp_select_admin_or_importer
  on public.order_reservation_proposals for select
  to authenticated
  using (
    public._profiles_caller_is_admin ()
    or importador_id = auth.uid ()
  );

comment on table public.order_reservation_proposals is
  'Historial de propuestas de fecha de vencimiento de reserva por grupo de proveedor (Admin ↔ Importador).';

alter table public.transaction_requests
  add column if not exists reserva_propuesta_id uuid
    references public.order_reservation_proposals (id) on delete set null,
  add column if not exists reserva_propuesta_estado text,
  add column if not exists reserva_propuesta_vence_at timestamptz,
  add column if not exists reserva_propuesta_respondida_at timestamptz,
  add column if not exists reserva_propuesta_rechazo_nota text;

alter table public.transaction_requests
  drop constraint if exists tr_reserva_propuesta_estado_chk;

alter table public.transaction_requests
  add constraint tr_reserva_propuesta_estado_chk
  check (
    reserva_propuesta_estado is null
    or reserva_propuesta_estado in ('pendiente', 'aceptada', 'rechazada')
  );

-- ---------------------------------------------------------------------------
-- 3) Factura del proveedor: autoría real + confirmación de recepción/revisión
-- ---------------------------------------------------------------------------
alter table public.transaction_requests
  add column if not exists proveedor_factura_uploaded_by uuid
    references public.profiles (id),
  add column if not exists proveedor_factura_uploaded_by_role text,
  add column if not exists proveedor_factura_revisada_at timestamptz,
  add column if not exists proveedor_factura_revisada_por uuid
    references public.profiles (id);

alter table public.transaction_requests
  drop constraint if exists tr_proveedor_factura_uploaded_by_role_chk;

alter table public.transaction_requests
  add constraint tr_proveedor_factura_uploaded_by_role_chk
  check (
    proveedor_factura_uploaded_by_role is null
    or proveedor_factura_uploaded_by_role in ('importador', 'administrador')
  );

comment on column public.transaction_requests.proveedor_factura_uploaded_by is
  'profiles.id del autor real que adjuntó la factura del proveedor (importador o admin en carga asistida).';
comment on column public.transaction_requests.proveedor_factura_uploaded_by_role is
  'Rol del autor real de la factura del proveedor: importador | administrador.';
comment on column public.transaction_requests.proveedor_factura_revisada_at is
  'Momento en que Administración confirmó recepción/revisión de la factura del proveedor (no registra pago).';
comment on column public.transaction_requests.proveedor_factura_revisada_por is
  'Administrador que confirmó la recepción/revisión de la factura del proveedor.';

-- Backfill seguro de autoría para facturas del proveedor ya existentes.
update public.transaction_requests
set
  proveedor_factura_uploaded_by = coalesce(proveedor_factura_uploaded_by, importador_id),
  proveedor_factura_uploaded_by_role = coalesce(proveedor_factura_uploaded_by_role, 'importador')
where nullif(btrim(coalesce(proveedor_factura_storage_path, '')), '') is not null
  and proveedor_factura_uploaded_by_role is null;

-- ---------------------------------------------------------------------------
-- 4) Envíos de comprobante B2B → proveedor (historial + evidencia conservada)
-- ---------------------------------------------------------------------------
create table if not exists public.order_supplier_payment_submissions (
  id uuid primary key default gen_random_uuid(),
  anchor_request_id uuid not null references public.transaction_requests (id) on delete cascade,
  checkout_group_id uuid,
  importador_id uuid not null references public.profiles (id),
  storage_path text not null,
  file_name text,
  submitted_by uuid not null references public.profiles (id),
  submitted_at timestamptz not null default now(),
  status text not null default 'pendiente'
    check (status in ('pendiente', 'superseded', 'confirmado', 'rechazado')),
  responded_by uuid references public.profiles (id),
  responded_at timestamptz,
  rejection_reason text,
  created_at timestamptz not null default now()
);

create index if not exists osps_anchor_idx
  on public.order_supplier_payment_submissions (anchor_request_id, submitted_at desc);

create index if not exists osps_group_imp_idx
  on public.order_supplier_payment_submissions (checkout_group_id, importador_id, submitted_at desc);

alter table public.order_supplier_payment_submissions enable row level security;

drop policy if exists osps_select_admin_or_importer on public.order_supplier_payment_submissions;
create policy osps_select_admin_or_importer
  on public.order_supplier_payment_submissions for select
  to authenticated
  using (
    public._profiles_caller_is_admin ()
    or importador_id = auth.uid ()
  );

comment on table public.order_supplier_payment_submissions is
  'Historial de comprobantes B2B → proveedor por grupo de proveedor. Conserva evidencia rechazada y valida envío vigente.';

alter table public.transaction_requests
  add column if not exists proveedor_pago_submission_id uuid
    references public.order_supplier_payment_submissions (id) on delete set null;

alter table public.transaction_requests
  drop constraint if exists tr_proveedor_pago_revision_estado_chk;

alter table public.transaction_requests
  add constraint tr_proveedor_pago_revision_estado_chk
  check (
    proveedor_pago_revision_estado is null
    or proveedor_pago_revision_estado in ('pendiente', 'recibido', 'diferencia', 'rechazado')
  );

-- Backfill de envíos vigentes existentes sin submission_id.
do $$
declare
  v_rec record;
  v_sub_id uuid;
  v_sub_status text;
begin
  for v_rec in
    select distinct on (
      tr.importador_id,
      coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id)
    )
      tr.id as anchor_id,
      coalesce(tr.checkout_group_id, tr.original_checkout_group_id) as group_id,
      tr.importador_id,
      tr.proveedor_pago_comprobante_storage_path as storage_path,
      tr.proveedor_pago_comprobante_file_name as file_name,
      coalesce(tr.proveedor_pago_confirmado_por, tr.importador_id) as submitted_by,
      coalesce(tr.proveedor_pago_confirmado_at, tr.updated_at, now()) as submitted_at,
      tr.proveedor_pago_revision_estado as rev_estado,
      tr.proveedor_pago_revision_por as rev_por,
      tr.proveedor_pago_revision_at as rev_at,
      tr.proveedor_pago_revision_nota as rev_nota
    from public.transaction_requests tr
    where nullif(btrim(coalesce(tr.proveedor_pago_comprobante_storage_path, '')), '') is not null
      and tr.proveedor_pago_submission_id is null
    order by
      tr.importador_id,
      coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id),
      tr.created_at asc,
      tr.id asc
  loop
    v_sub_status := case lower(coalesce(v_rec.rev_estado, 'pendiente'))
      when 'recibido' then 'confirmado'
      when 'rechazado' then 'rechazado'
      when 'diferencia' then 'rechazado'
      else 'pendiente'
    end;

    insert into public.order_supplier_payment_submissions (
      anchor_request_id,
      checkout_group_id,
      importador_id,
      storage_path,
      file_name,
      submitted_by,
      submitted_at,
      status,
      responded_by,
      responded_at,
      rejection_reason
    )
    values (
      v_rec.anchor_id,
      v_rec.group_id,
      v_rec.importador_id,
      v_rec.storage_path,
      v_rec.file_name,
      v_rec.submitted_by,
      v_rec.submitted_at,
      v_sub_status,
      case when v_sub_status in ('confirmado', 'rechazado') then v_rec.rev_por else null end,
      case when v_sub_status in ('confirmado', 'rechazado') then v_rec.rev_at else null end,
      case when v_sub_status = 'rechazado' then v_rec.rev_nota else null end
    )
    returning id into v_sub_id;

    update public.transaction_requests tr
    set proveedor_pago_submission_id = v_sub_id
    where tr.importador_id = v_rec.importador_id
      and (
        tr.id = v_rec.anchor_id
        or (
          v_rec.group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_rec.group_id
        )
      )
      and tr.proveedor_pago_submission_id is null;
  end loop;
end
$$;

-- Habilitar Realtime en tablas nuevas si la publicación existe.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.order_reservation_proposals;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.order_supplier_payment_submissions;
    exception when duplicate_object then null;
    end;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 5) Storage RLS (order-invoices): carga asistida admin_factura_proveedor/*
-- ---------------------------------------------------------------------------
drop policy if exists "order_inv_insert_admin_factura_proveedor" on storage.objects;
create policy "order_inv_insert_admin_factura_proveedor"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_factura_proveedor'
  and public._profiles_caller_is_admin ()
  and exists (
    select 1
    from public.transaction_requests tr
    where tr.id::text = (storage.foldername (name))[2]
  )
);

drop policy if exists "order_inv_update_admin_factura_proveedor" on storage.objects;
create policy "order_inv_update_admin_factura_proveedor"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_factura_proveedor'
  and public._profiles_caller_is_admin ()
)
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_factura_proveedor'
  and public._profiles_caller_is_admin ()
);

drop policy if exists "order_inv_delete_admin_factura_proveedor" on storage.objects;
create policy "order_inv_delete_admin_factura_proveedor"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_factura_proveedor'
  and public._profiles_caller_is_admin ()
);

drop policy if exists "order_inv_select_admin_factura_proveedor" on storage.objects;
create policy "order_inv_select_admin_factura_proveedor"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_factura_proveedor'
  and (
    public._profiles_caller_is_admin ()
    or exists (
      select 1
      from public.transaction_requests tr
      where tr.id::text = (storage.foldername (name))[2]
        and tr.importador_id = auth.uid ()
    )
  )
);

-- Asegura que order_inv_select_participants excluye admin_factura_proveedor del branch genérico.
drop policy if exists "order_inv_select_participants" on storage.objects;
create policy "order_inv_select_participants"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (
    public._profiles_caller_is_admin ()
    or (
      (storage.foldername (name))[1] not in (
        'factura_b2b',
        'admin_proveedor_pago',
        'admin_factura_proveedor'
      )
      and (
        exists (
          select 1
          from public.transaction_requests tr
          where tr.id::text = (storage.foldername (name))[1]
            and tr.importador_id = auth.uid ()
        )
        or (
          (storage.foldername (name))[1] like 'bundle_%'
          and exists (
            select 1
            from public.transaction_requests tr
            where tr.checkout_group_id is not null
              and ('bundle_' || tr.checkout_group_id::text)
                    = (storage.foldername (name))[1]
              and tr.importador_id = auth.uid ()
          )
        )
      )
    )
    or (
      (storage.foldername (name))[1] = 'factura_b2b'
      and exists (
        select 1
        from public.transaction_requests tr
        where tr.id::text = (storage.foldername (name))[2]
          and tr.aliado_id = auth.uid ()
          and tr.factura_b2b_liberada_at is not null
          and nullif (btrim (tr.factura_b2b_storage_path), '') is not null
          and tr.factura_b2b_storage_path = name
      )
    )
  )
);

-- ---------------------------------------------------------------------------
-- 6) Trigger de integridad: bloqueo tras pago confirmado + autoría de factura
-- ---------------------------------------------------------------------------
create or replace function public.tr_guard_proveedor_compra_lock ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    -- Bloqueo absoluto de factura y pago al proveedor una vez confirmado por el importador.
    if old.proveedor_pago_revision_estado = 'recibido' then
      if new.proveedor_factura_storage_path is distinct from old.proveedor_factura_storage_path
         or new.proveedor_factura_file_name is distinct from old.proveedor_factura_file_name
         or new.proveedor_pago_comprobante_storage_path is distinct from old.proveedor_pago_comprobante_storage_path
         or new.proveedor_pago_comprobante_file_name is distinct from old.proveedor_pago_comprobante_file_name
         or new.proveedor_pago_confirmado_at is distinct from old.proveedor_pago_confirmado_at
         or new.proveedor_pago_revision_estado is distinct from old.proveedor_pago_revision_estado
         or new.proveedor_pago_submission_id is distinct from old.proveedor_pago_submission_id
         or new.proveedor_pago_condicion is distinct from old.proveedor_pago_condicion
      then
        raise exception
          'El pago al proveedor ya fue confirmado por el importador. La factura y el comprobante están bloqueados en solo lectura.'
          using errcode = 'P0001';
      end if;
    end if;

    -- Al adjuntar o reemplazar la factura del proveedor, registra autoría real
    -- y reinicia la confirmación de revisión de Admin.
    if new.proveedor_factura_storage_path is distinct from old.proveedor_factura_storage_path
       and nullif(btrim(coalesce(new.proveedor_factura_storage_path, '')), '') is not null
    then
      if new.proveedor_factura_uploaded_by is not distinct from old.proveedor_factura_uploaded_by
         or new.proveedor_factura_uploaded_by is null then
        if auth.uid () is not null then
          new.proveedor_factura_uploaded_by := auth.uid ();
        else
          new.proveedor_factura_uploaded_by := new.importador_id;
        end if;
      end if;

      if new.proveedor_factura_uploaded_by_role is not distinct from old.proveedor_factura_uploaded_by_role
         or new.proveedor_factura_uploaded_by_role is null then
        if auth.uid () is not null and public._profiles_caller_is_admin () then
          new.proveedor_factura_uploaded_by_role := 'administrador';
        else
          new.proveedor_factura_uploaded_by_role := 'importador';
        end if;
      end if;

      new.proveedor_factura_revisada_at := null;
      new.proveedor_factura_revisada_por := null;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists tr_guard_proveedor_compra_lock on public.transaction_requests;
create trigger tr_guard_proveedor_compra_lock
before update on public.transaction_requests
for each row
execute function public.tr_guard_proveedor_compra_lock ();

-- ---------------------------------------------------------------------------
-- 7) Helper canónico: ancla del grupo de proveedor
-- ---------------------------------------------------------------------------
create or replace function public._mc_provider_group_anchor_id (p_request_id uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_anchor uuid;
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    return p_request_id;
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  if v_group is null then
    return v_tr.id;
  end if;

  select tr.id
    into v_anchor
  from public.transaction_requests tr
  where tr.importador_id = v_tr.importador_id
    and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.created_at asc, tr.id asc
  limit 1;

  return coalesce(v_anchor, v_tr.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8) RPCs de Reserva: propuesta con fecha única + chat privado + respuesta
-- ---------------------------------------------------------------------------
create or replace function public.admin_propone_reserva_pedido (
  p_request_id uuid,
  p_vence_fecha date
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_today_ccs date := (now() at time zone 'America/Caracas')::date;
  v_expires_at timestamptz;
  v_existing public.order_reservation_proposals%rowtype;
  v_prop_id uuid;
  v_msg_id uuid;
  v_updated integer := 0;
  v_folio text;
  v_fecha_es text;
  v_locked boolean := false;
begin
  perform public._assert_administrador ();

  if p_vence_fecha is null then
    raise exception 'Indique la fecha de vencimiento de la reserva.'
      using errcode = 'P0001';
  end if;

  if p_vence_fecha < v_today_ccs then
    raise exception 'La fecha de vencimiento de la reserva no puede ser anterior a hoy.'
      using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede proponer reserva en un pedido cancelado.'
      using errcode = 'P0001';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_anchor := public._mc_provider_group_anchor_id(p_request_id);

  -- Bloquear filas hermanas de este proveedor en el pedido.
  perform 1
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  for update;

  -- Si existe una reserva aceptada por el importador y aún vigente, está bloqueada.
  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and tr.reserva_propuesta_estado = 'aceptada'
      and tr.reserva_vence_at is not null
      and tr.reserva_vence_at >= now()
  ) into v_locked;

  if v_locked then
    raise exception
      'La reserva ya fue aceptada por el importador y está bloqueada hasta su vencimiento.'
      using errcode = 'P0001';
  end if;

  -- Convención del proyecto: cierre del día en America/Caracas (23:59:59 VET).
  v_expires_at := ((p_vence_fecha::timestamp + time '23:59:59') at time zone 'America/Caracas');
  v_fecha_es := to_char(p_vence_fecha, 'DD/MM/YYYY');
  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));

  -- Idempotencia: si ya hay una propuesta pendiente vigente con la misma fecha, no duplicar.
  select * into v_existing
  from public.order_reservation_proposals p
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    )
  order by p.created_at desc
  limit 1;

  if found and v_existing.proposed_date = p_vence_fecha then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'proposal_id', v_existing.id,
      'message_id', v_existing.message_id,
      'proposed_date', v_existing.proposed_date,
      'expires_at', v_existing.expires_at,
      'status', v_existing.status
    );
  end if;

  -- Reemplaza cualquier propuesta pendiente anterior de este grupo de proveedor.
  update public.order_reservation_proposals p
  set status = 'superseded'
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    );

  insert into public.order_reservation_proposals (
    anchor_request_id,
    checkout_group_id,
    importador_id,
    proposed_date,
    expires_at,
    status,
    proposed_by
  )
  values (
    v_anchor,
    v_group,
    v_imp,
    p_vence_fecha,
    v_expires_at,
    'pendiente',
    v_uid
  )
  returning id into v_prop_id;

  -- Inserta tarjeta de propuesta en el chat privado Admin ↔ Importador del grupo exacto.
  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    body,
    audience
  )
  values (
    v_anchor,
    v_uid,
    'administrador',
    'Propuesta de reserva · vence ' || v_fecha_es || ' [reserva_propuesta:' || v_prop_id::text || ']',
    'admin_importador'
  )
  returning id into v_msg_id;

  update public.order_reservation_proposals
  set message_id = v_msg_id
  where id = v_prop_id;

  update public.transaction_requests tr
  set
    reserva_propuesta_id = v_prop_id,
    reserva_propuesta_estado = 'pendiente',
    reserva_propuesta_vence_at = v_expires_at,
    reserva_propuesta_respondida_at = null,
    reserva_propuesta_rechazo_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;

  -- Aviso deduplicado al importador apuntando al chat privado del grupo correcto.
  perform public.mc_insert_notification_dedup(
    v_imp,
    'Propuesta de reserva de B2B Conecta',
    format(
      'B2B Conecta propone vencer la reserva del pedido #%s el %s. Acepte o rechace en el chat privado.',
      v_folio,
      v_fecha_es
    ),
    'reserva_propuesta',
    v_anchor::text,
    'admin_importador',
    'reserva_propuesta:' || v_prop_id::text
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'proposal_id', v_prop_id,
    'message_id', v_msg_id,
    'proposed_date', p_vence_fecha,
    'expires_at', v_expires_at,
    'status', 'pendiente'
  );
end;
$$;

revoke all on function public.admin_propone_reserva_pedido (uuid, date) from public;
grant execute on function public.admin_propone_reserva_pedido (uuid, date) to authenticated;

comment on function public.admin_propone_reserva_pedido (uuid, date) is
  'Admin propone fecha de vencimiento de reserva (America/Caracas 23:59:59) en chat privado Admin↔Importador del grupo de proveedor.';

create or replace function public.importador_responde_reserva_propuesta (
  p_proposal_id uuid,
  p_decision text,
  p_motivo text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_prop public.order_reservation_proposals%rowtype;
  v_dec text := lower(btrim(coalesce(p_decision, '')));
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
  v_updated integer := 0;
  v_now timestamptz := now();
  v_folio text;
  v_fecha_es text;
  v_imp_name text;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.' using errcode = '42501';
  end if;

  if v_dec not in ('aceptada', 'rechazada') then
    raise exception 'Decisión inválida. Use aceptada o rechazada.'
      using errcode = 'P0001';
  end if;

  select * into v_prop
  from public.order_reservation_proposals p
  where p.id = p_proposal_id
  for update;

  if not found then
    raise exception 'Propuesta de reserva no encontrada.'
      using errcode = 'P0001';
  end if;

  if v_prop.importador_id is distinct from v_uid then
    raise exception 'Solo el importador de este grupo puede responder la propuesta de reserva.'
      using errcode = '42501';
  end if;

  -- Idempotencia: repetir la misma respuesta sobre una propuesta ya resuelta no crea otra decisión.
  if v_prop.status = v_dec then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'proposal_id', v_prop.id,
      'status', v_prop.status,
      'expires_at', v_prop.expires_at
    );
  end if;

  if v_prop.status = 'superseded' then
    raise exception
      'Esta propuesta fue reemplazada por una más reciente. Responda solo sobre la propuesta vigente.'
      using errcode = 'P0001';
  end if;

  if v_prop.status = 'aceptada' then
    raise exception 'Esta reserva ya fue aceptada y está bloqueada.'
      using errcode = 'P0001';
  end if;

  if v_prop.status = 'rechazada' then
    raise exception 'Esta propuesta ya fue rechazada. Espere una nueva propuesta de B2B Conecta.'
      using errcode = 'P0001';
  end if;

  if v_dec = 'aceptada' and v_prop.expires_at < v_now then
    raise exception
      'La fecha propuesta ya venció. Solicite a B2B Conecta una nueva propuesta.'
      using errcode = 'P0001';
  end if;

  update public.order_reservation_proposals
  set
    status = v_dec,
    responded_by = v_uid,
    responded_at = v_now,
    rejection_reason = case when v_dec = 'rechazada' then v_motivo else null end
  where id = v_prop.id;

  if v_dec = 'aceptada' then
    update public.transaction_requests tr
    set
      reserva_confirmada_at = v_now,
      reserva_vence_at = v_prop.expires_at,
      reserva_confirmada_por = v_prop.proposed_by,
      reserva_nota = null,
      reserva_propuesta_id = v_prop.id,
      reserva_propuesta_estado = 'aceptada',
      reserva_propuesta_vence_at = v_prop.expires_at,
      reserva_propuesta_respondida_at = v_now,
      reserva_propuesta_rechazo_nota = null,
      updated_at = v_now
    where tr.importador_id = v_prop.importador_id
      and (
        tr.id = v_prop.anchor_request_id
        or (
          v_prop.checkout_group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
                = v_prop.checkout_group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado');
  else
    update public.transaction_requests tr
    set
      reserva_propuesta_id = v_prop.id,
      reserva_propuesta_estado = 'rechazada',
      reserva_propuesta_vence_at = v_prop.expires_at,
      reserva_propuesta_respondida_at = v_now,
      reserva_propuesta_rechazo_nota = v_motivo,
      updated_at = v_now
    where tr.importador_id = v_prop.importador_id
      and (
        tr.id = v_prop.anchor_request_id
        or (
          v_prop.checkout_group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
                = v_prop.checkout_group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado');
  end if;

  get diagnostics v_updated = row_count;

  v_folio := public.mc_tr_notif_folio(
    coalesce(v_prop.checkout_group_id, v_prop.anchor_request_id)
  );
  v_fecha_es := to_char(v_prop.proposed_date, 'DD/MM/YYYY');
  v_imp_name := coalesce(public.mc_profile_label(v_uid), 'El importador');

  if v_dec = 'aceptada' then
    perform public.mc_notify_all_admins_dedup(
      'Reserva aceptada por el importador',
      format(
        '%s aceptó la reserva del pedido #%s (vence %s). La fecha quedó bloqueada.',
        v_imp_name,
        v_folio,
        v_fecha_es
      ),
      'reserva_respuesta',
      v_prop.anchor_request_id::text,
      'admin_importador',
      'reserva_resp:' || v_prop.id::text || ':aceptada'
    );
  else
    perform public.mc_notify_all_admins_dedup(
      'Propuesta de reserva rechazada',
      left(
        format(
          '%s rechazó la fecha %s del pedido #%s%s. Puede proponer una nueva fecha.',
          v_imp_name,
          v_fecha_es,
          v_folio,
          case when v_motivo is not null then ': ' || v_motivo else '' end
        ),
        280
      ),
      'reserva_respuesta',
      v_prop.anchor_request_id::text,
      'admin_importador',
      'reserva_resp:' || v_prop.id::text || ':rechazada'
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'proposal_id', v_prop.id,
    'status', v_dec,
    'expires_at', v_prop.expires_at
  );
end;
$$;

revoke all on function public.importador_responde_reserva_propuesta (uuid, text, text) from public;
grant execute on function public.importador_responde_reserva_propuesta (uuid, text, text) to authenticated;

comment on function public.importador_responde_reserva_propuesta (uuid, text, text) is
  'Importador acepta o rechaza la propuesta de reserva vigente de su grupo de proveedor.';

-- Compatibilidad: admin_set_pedido_reserva delega al flujo de propuesta con fecha única.
create or replace function public.admin_set_pedido_reserva (
  p_request_id uuid,
  p_vence_at timestamptz,
  p_nota text default null,
  p_cotizacion_vigencia_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_vence_at is null then
    raise exception 'Indique la fecha de vencimiento de la reserva.';
  end if;
  return public.admin_propone_reserva_pedido(
    p_request_id,
    (p_vence_at at time zone 'America/Caracas')::date
  );
end;
$$;

-- Bloquea limpiar una reserva aceptada mientras siga vigente.
create or replace function public.admin_clear_pedido_reserva (p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.reserva_propuesta_estado = 'aceptada'
     and v_tr.reserva_vence_at is not null
     and v_tr.reserva_vence_at >= now() then
    raise exception
      'La reserva aceptada por el importador está bloqueada hasta su vencimiento.'
      using errcode = 'P0001';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.order_reservation_proposals p
  set status = 'superseded'
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = p_request_id)
    );

  update public.transaction_requests tr
  set
    reserva_confirmada_at = null,
    reserva_vence_at = null,
    reserva_confirmada_por = null,
    reserva_nota = null,
    reserva_propuesta_id = null,
    reserva_propuesta_estado = null,
    reserva_propuesta_vence_at = null,
    reserva_propuesta_respondida_at = null,
    reserva_propuesta_rechazo_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;
  return jsonb_build_object('updated', v_updated, 'importador_id', v_imp);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9) RPCs de Factura del proveedor: confirmar recepción + carga asistida B2B
-- ---------------------------------------------------------------------------
create or replace function public.admin_confirma_recepcion_factura_proveedor (
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_path text;
  v_now timestamptz := now();
  v_updated integer := 0;
  v_folio text;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_anchor := public._mc_provider_group_anchor_id(p_request_id);

  -- Busca el path vigente en el grupo de proveedor (puede estar en otra línea hermana).
  select nullif(btrim(tr.proveedor_factura_storage_path), '')
    into v_path
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
    and nullif(btrim(coalesce(tr.proveedor_factura_storage_path, '')), '') is not null
  order by tr.proveedor_factura_submitted_at desc nulls last
  limit 1;

  if v_path is null then
    raise exception 'No hay factura del importador adjunta para confirmar.'
      using errcode = 'P0001';
  end if;

  -- Idempotencia: si ya fue confirmada para este archivo, no reenvía aviso.
  if v_tr.proveedor_factura_revisada_at is not null then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'revisada_at', v_tr.proveedor_factura_revisada_at
    );
  end if;

  -- Nunca registra un pago: solo marca recepción/revisión de factura.
  update public.transaction_requests tr
  set
    proveedor_factura_revisada_at = v_now,
    proveedor_factura_revisada_por = v_uid,
    updated_at = v_now
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;
  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));

  perform public.mc_insert_notification_dedup(
    v_imp,
    'Factura recibida por B2B Conecta',
    format(
      'B2B Conecta confirmó la recepción y revisión de su factura del pedido #%s. Esto no registra aún el pago.',
      v_folio
    ),
    'factura_proveedor_revisada',
    v_anchor::text,
    'admin_importador',
    'factura_prov_rev:' || v_imp::text || ':' || md5(v_path)
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'revisada_at', v_now
  );
end;
$$;

revoke all on function public.admin_confirma_recepcion_factura_proveedor (uuid) from public;
grant execute on function public.admin_confirma_recepcion_factura_proveedor (uuid) to authenticated;

comment on function public.admin_confirma_recepcion_factura_proveedor (uuid) is
  'Admin confirma recepción/revisión de la factura del importador (no registra pago) y notifica al importador.';

create or replace function public.admin_adjunta_factura_proveedor_asistida (
  p_request_id uuid,
  p_storage_path text,
  p_file_name text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_path text := nullif(btrim(coalesce(p_storage_path, '')), '');
  v_file text := nullif(btrim(coalesce(p_file_name, '')), '');
  v_now timestamptz := now();
  v_updated integer := 0;
  v_folio text;
begin
  perform public._assert_administrador ();

  if v_path is null then
    raise exception 'Indique la ruta del archivo de factura del importador.';
  end if;

  if v_path not like ('admin_factura_proveedor/' || p_request_id::text || '/%') then
    raise exception 'Ruta de factura asistida inválida.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede adjuntar factura en un pedido cancelado.';
  end if;

  if v_tr.proveedor_pago_revision_estado = 'recibido' then
    raise exception
      'El pago al proveedor ya fue confirmado y la factura está bloqueada en solo lectura.'
      using errcode = 'P0001';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_anchor := public._mc_provider_group_anchor_id(p_request_id);

  -- Registra autoría real: cargada por B2B (administrador). Nunca registra pago.
  update public.transaction_requests tr
  set
    proveedor_factura_storage_path = v_path,
    proveedor_factura_file_name = coalesce(v_file, tr.proveedor_factura_file_name),
    proveedor_factura_submitted_at = v_now,
    proveedor_factura_uploaded_by = v_uid,
    proveedor_factura_uploaded_by_role = 'administrador',
    proveedor_factura_revisada_at = null,
    proveedor_factura_revisada_por = null,
    updated_at = v_now
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;
  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));

  perform public.mc_insert_notification_dedup(
    v_imp,
    'Factura del importador cargada por B2B',
    format(
      'B2B Conecta registró en su nombre la factura del pedido #%s. Puede consultarla en Factura y pago.',
      v_folio
    ),
    'factura_proveedor_revisada',
    v_anchor::text,
    'admin_importador',
    'factura_prov_asistida:' || v_imp::text || ':' || md5(v_path)
  );

  return jsonb_build_object(
    'ok', true,
    'updated', v_updated,
    'storage_path', v_path,
    'uploaded_by_role', 'administrador'
  );
end;
$$;

revoke all on function public.admin_adjunta_factura_proveedor_asistida (uuid, text, text) from public;
grant execute on function public.admin_adjunta_factura_proveedor_asistida (uuid, text, text) to authenticated;

comment on function public.admin_adjunta_factura_proveedor_asistida (uuid, text, text) is
  'Carga asistida de factura del importador por B2B conservando autoría real (administrador). No registra pago.';

-- ---------------------------------------------------------------------------
-- 10) RPCs de Pago al proveedor: envíos vigentes + bloqueo tras confirmación
-- ---------------------------------------------------------------------------
create or replace function public._admin_apply_proveedor_pago_scope (
  p_request_id uuid,
  p_set jsonb
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
  v_new_path text;
  v_replace_proof boolean := false;
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_new_path := nullif (btrim (coalesce (p_set ->> 'pago_comprobante_path', '')), '');

  if v_new_path is not null
     and v_tr.proveedor_pago_comprobante_storage_path is distinct from v_new_path then
    v_replace_proof := true;
  end if;

  update public.transaction_requests tr
  set
    proveedor_pago_condicion = coalesce (
      p_set ->> 'condicion',
      tr.proveedor_pago_condicion
    ),
    proveedor_pago_condicion_nota = case
      when p_set ? 'condicion_nota' then nullif (btrim (p_set ->> 'condicion_nota'), '')
      else tr.proveedor_pago_condicion_nota
    end,
    proveedor_pago_condicion_at = coalesce (
      (p_set ->> 'condicion_at')::timestamptz,
      tr.proveedor_pago_condicion_at
    ),
    proveedor_pago_condicion_por = coalesce (
      nullif (p_set ->> 'condicion_por', '')::uuid,
      tr.proveedor_pago_condicion_por
    ),
    proveedor_pago_hito = case
      when p_set ? 'hito' then nullif (btrim (p_set ->> 'hito'), '')
      else tr.proveedor_pago_hito
    end,
    proveedor_pago_hito_fecha = case
      when p_set ? 'hito_fecha' then nullif (p_set ->> 'hito_fecha', '')::timestamptz
      else tr.proveedor_pago_hito_fecha
    end,
    proveedor_pago_confirmado_at = case
      when p_set ? 'pago_confirmado_at'
        then nullif (p_set ->> 'pago_confirmado_at', '')::timestamptz
      else tr.proveedor_pago_confirmado_at
    end,
    proveedor_pago_confirmado_por = case
      when p_set ? 'pago_confirmado_por'
        then nullif (p_set ->> 'pago_confirmado_por', '')::uuid
      else tr.proveedor_pago_confirmado_por
    end,
    proveedor_pago_confirmado_nota = case
      when p_set ? 'pago_confirmado_nota'
        then nullif (btrim (p_set ->> 'pago_confirmado_nota'), '')
      else tr.proveedor_pago_confirmado_nota
    end,
    proveedor_pago_referencia = case
      when p_set ? 'pago_referencia'
        then nullif (btrim (p_set ->> 'pago_referencia'), '')
      else tr.proveedor_pago_referencia
    end,
    proveedor_pago_comprobante_prev_storage_path = case
      when v_replace_proof
        and tr.proveedor_pago_comprobante_storage_path is not null
        then tr.proveedor_pago_comprobante_storage_path
      when p_set ? 'pago_comprobante_prev_path'
        then nullif (btrim (p_set ->> 'pago_comprobante_prev_path'), '')
      else tr.proveedor_pago_comprobante_prev_storage_path
    end,
    proveedor_pago_comprobante_prev_file_name = case
      when v_replace_proof
        and tr.proveedor_pago_comprobante_file_name is not null
        then tr.proveedor_pago_comprobante_file_name
      when p_set ? 'pago_comprobante_prev_file'
        then nullif (btrim (p_set ->> 'pago_comprobante_prev_file'), '')
      else tr.proveedor_pago_comprobante_prev_file_name
    end,
    proveedor_pago_comprobante_storage_path = case
      when p_set ? 'pago_comprobante_path'
        then nullif (btrim (p_set ->> 'pago_comprobante_path'), '')
      else tr.proveedor_pago_comprobante_storage_path
    end,
    proveedor_pago_comprobante_file_name = case
      when p_set ? 'pago_comprobante_file'
        then nullif (btrim (p_set ->> 'pago_comprobante_file'), '')
      else tr.proveedor_pago_comprobante_file_name
    end,
    proveedor_pago_submission_id = case
      when p_set ? 'submission_id'
        then nullif (p_set ->> 'submission_id', '')::uuid
      else tr.proveedor_pago_submission_id
    end,
    proveedor_pago_revision_estado = case
      when p_set ? 'revision_estado'
        then nullif (btrim (p_set ->> 'revision_estado'), '')
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then 'pendiente'
      else tr.proveedor_pago_revision_estado
    end,
    proveedor_pago_revision_at = case
      when p_set ? 'revision_at'
        then nullif (p_set ->> 'revision_at', '')::timestamptz
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_at
    end,
    proveedor_pago_revision_por = case
      when p_set ? 'revision_por'
        then nullif (p_set ->> 'revision_por', '')::uuid
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_por
    end,
    proveedor_pago_revision_nota = case
      when p_set ? 'revision_nota'
        then nullif (btrim (p_set ->> 'revision_nota'), '')
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_nota
    end,
    updated_at = now ()
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$$;

revoke all on function public._admin_apply_proveedor_pago_scope (uuid, jsonb) from public;

-- Admin envía (o reenvía tras rechazo) comprobante B2B → proveedor sin imponer momento fijo.
create or replace function public.admin_confirma_pago_proveedor (
  p_request_id uuid,
  p_nota text default null,
  p_referencia text default null,
  p_comprobante_path text default null,
  p_comprobante_file_name text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_updated integer;
  v_path text := nullif (btrim (coalesce (p_comprobante_path, '')), '');
  v_file text := nullif (btrim (coalesce (p_comprobante_file_name, '')), '');
  v_ref text := nullif (btrim (coalesce (p_referencia, '')), '');
  v_existing public.order_supplier_payment_submissions%rowtype;
  v_sub_id uuid;
  v_folio text;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede enviar comprobante en un pedido cancelado.';
  end if;

  if v_tr.proveedor_pago_revision_estado = 'recibido' then
    raise exception
      'El importador ya confirmó la recepción del pago. El comprobante está bloqueado en solo lectura.'
      using errcode = 'P0001';
  end if;

  if v_path is null then
    v_path := nullif (btrim (coalesce (v_tr.proveedor_pago_comprobante_storage_path, '')), '');
    v_file := coalesce (v_file, nullif (btrim (coalesce (v_tr.proveedor_pago_comprobante_file_name, '')), ''));
  end if;

  if v_path is null then
    raise exception 'Adjunte el comprobante de pago B2B → importador antes de enviar.'
      using errcode = 'P0001';
  end if;

  if v_path not like 'admin_proveedor_pago/%' then
    raise exception 'Ruta de comprobante inválida.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_anchor := public._mc_provider_group_anchor_id (p_request_id);

  -- Idempotencia: si el mismo archivo ya está pendiente de revisión, no duplicar ni reenviar aviso.
  select * into v_existing
  from public.order_supplier_payment_submissions s
  where s.importador_id = v_imp
    and s.status = 'pendiente'
    and (
      (v_group is not null and s.checkout_group_id = v_group)
      or (v_group is null and s.anchor_request_id = v_anchor)
    )
  order by s.submitted_at desc
  limit 1;

  if found and v_existing.storage_path = v_path then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'submission_id', v_existing.id,
      'confirmado', true,
      'tiene_comprobante', true,
      'revision_estado', 'pendiente'
    );
  end if;

  -- Si hubo rechazo, impedir reenviar exactamente el mismo archivo ya rechazado sin cambio.
  if v_tr.proveedor_pago_revision_estado in ('rechazado', 'diferencia')
     and v_tr.proveedor_pago_comprobante_storage_path = v_path then
    raise exception
      'Adjunte un nuevo comprobante para reenviar tras el rechazo del importador.'
      using errcode = 'P0001';
  end if;

  -- Marca envíos pendientes previos como superseded (conserva rechazados intactos).
  update public.order_supplier_payment_submissions s
  set status = 'superseded'
  where s.importador_id = v_imp
    and s.status = 'pendiente'
    and (
      (v_group is not null and s.checkout_group_id = v_group)
      or (v_group is null and s.anchor_request_id = v_anchor)
    );

  insert into public.order_supplier_payment_submissions (
    anchor_request_id,
    checkout_group_id,
    importador_id,
    storage_path,
    file_name,
    submitted_by,
    status
  )
  values (
    v_anchor,
    v_group,
    v_imp,
    v_path,
    v_file,
    v_uid,
    'pendiente'
  )
  returning id into v_sub_id;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_strip_nulls (
      jsonb_build_object(
        'pago_confirmado_at', now ()::text,
        'pago_confirmado_por', v_uid::text,
        'pago_confirmado_nota', coalesce (p_nota, ''),
        'pago_referencia', coalesce (v_ref, ''),
        'pago_comprobante_path', v_path,
        'pago_comprobante_file', v_file,
        'submission_id', v_sub_id::text,
        'revision_estado', 'pendiente'
      )
    )
  );

  v_folio := public.mc_tr_notif_folio (coalesce (v_group, v_anchor));
  perform public.mc_insert_notification_dedup (
    v_imp,
    'Comprobante de pago de B2B Conecta',
    format (
      'B2B Conecta envió un comprobante de pago del pedido #%s. Confirme la recepción o rechace el comprobante en Pedidos.',
      v_folio
    ),
    'pago_proveedor_revision',
    v_anchor::text,
    'admin_importador',
    'pago_prov_sub:' || v_sub_id::text
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'submission_id', v_sub_id,
    'confirmado', true,
    'tiene_comprobante', true,
    'tiene_referencia', v_ref is not null,
    'revision_estado', 'pendiente'
  );
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (uuid, text, text, text, text) from public;
grant execute on function public.admin_confirma_pago_proveedor (uuid, text, text, text, text) to authenticated;

-- Respuesta unificada del importador sobre el envío de comprobante vigente.
create or replace function public.importador_responde_pago_b2b (
  p_request_id uuid,
  p_decision text,
  p_motivo text default null,
  p_submission_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_dec text := lower(btrim(coalesce(p_decision, '')));
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
  v_sub public.order_supplier_payment_submissions%rowtype;
  v_group uuid;
  v_anchor uuid;
  v_now timestamptz := now();
  v_updated integer := 0;
  v_folio text;
  v_imp_name text;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.' using errcode = '42501';
  end if;

  if v_dec not in ('confirmado', 'rechazado') then
    raise exception 'Decisión inválida. Use confirmado o rechazado.'
      using errcode = 'P0001';
  end if;

  if v_dec = 'rechazado' and (v_motivo is null or char_length(v_motivo) < 4) then
    raise exception 'Indique el motivo del rechazo (mín. 4 caracteres).'
      using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el importador de este grupo puede responder sobre el pago.'
      using errcode = '42501';
  end if;

  if v_tr.proveedor_pago_confirmado_at is null
     and nullif(btrim(coalesce(v_tr.proveedor_pago_comprobante_storage_path, '')), '') is null then
    raise exception 'Aún no hay comprobante de pago enviado por B2B Conecta.'
      using errcode = 'P0001';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_anchor := public._mc_provider_group_anchor_id(p_request_id);

  -- Resuelve y valida envío vigente.
  if p_submission_id is not null then
    select * into v_sub
    from public.order_supplier_payment_submissions s
    where s.id = p_submission_id
    for update;

    if not found then
      raise exception 'Comprobante no encontrado.' using errcode = 'P0001';
    end if;

    if v_sub.importador_id is distinct from v_uid then
      raise exception 'No autorizado sobre este comprobante.' using errcode = '42501';
    end if;

    if v_tr.proveedor_pago_submission_id is not null
       and v_sub.id is distinct from v_tr.proveedor_pago_submission_id then
      raise exception
        'Solo puede responder sobre el comprobante vigente. Este envío fue reemplazado.'
        using errcode = 'P0001';
    end if;
  elsif v_tr.proveedor_pago_submission_id is not null then
    select * into v_sub
    from public.order_supplier_payment_submissions s
    where s.id = v_tr.proveedor_pago_submission_id
    for update;
  end if;

  -- Idempotencia si ya fue confirmado o rechazado con la misma decisión.
  if v_dec = 'confirmado'
     and (v_tr.proveedor_pago_revision_estado = 'recibido'
          or (v_sub.id is not null and v_sub.status = 'confirmado')) then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'estado', 'recibido',
      'submission_id', v_sub.id
    );
  end if;

  if v_dec = 'rechazado'
     and v_sub.id is not null
     and v_sub.status = 'rechazado' then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'estado', 'rechazado',
      'submission_id', v_sub.id
    );
  end if;

  -- Bloqueo: no se puede cambiar una confirmación ya registrada.
  if v_tr.proveedor_pago_revision_estado = 'recibido' then
    raise exception 'El pago ya fue confirmado y está bloqueado en solo lectura.'
      using errcode = 'P0001';
  end if;

  if v_sub.id is not null and v_sub.status <> 'pendiente' then
    raise exception 'Este comprobante ya fue respondido o reemplazado.'
      using errcode = 'P0001';
  end if;

  if v_sub.id is not null then
    update public.order_supplier_payment_submissions
    set
      status = v_dec,
      responded_by = v_uid,
      responded_at = v_now,
      rejection_reason = case when v_dec = 'rechazado' then v_motivo else null end
    where id = v_sub.id;
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'revision_estado', case when v_dec = 'confirmado' then 'recibido' else 'rechazado' end,
      'revision_at', v_now::text,
      'revision_por', v_uid::text,
      'revision_nota', case when v_dec = 'rechazado' then coalesce(v_motivo, '') else '' end
    )
  );

  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));
  v_imp_name := coalesce(public.mc_profile_label(v_uid), 'El importador');

  if v_dec = 'confirmado' then
    perform public.mc_notify_all_admins_dedup (
      'Pago al proveedor confirmado',
      format (
        '%s confirmó la recepción del pago del pedido #%s. Factura y comprobante quedaron bloqueados en solo lectura.',
        v_imp_name,
        v_folio
      ),
      'pago_proveedor_confirmado',
      v_anchor::text,
      'admin_importador',
      'pago_prov_resp:' || coalesce(v_sub.id::text, v_anchor::text) || ':confirmado'
    );
  else
    perform public.mc_notify_all_admins_dedup (
      'Comprobante de pago rechazado',
      left (
        format (
          '%s rechazó el comprobante del pedido #%s: %s. Adjunte y reenvíe un nuevo comprobante.',
          v_imp_name,
          v_folio,
          v_motivo
        ),
        280
      ),
      'pago_proveedor_diferencia',
      v_anchor::text,
      'admin_importador',
      'pago_prov_resp:' || coalesce(v_sub.id::text, v_anchor::text) || ':rechazado'
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'estado', case when v_dec = 'confirmado' then 'recibido' else 'rechazado' end,
    'submission_id', v_sub.id
  );
end;
$$;

revoke all on function public.importador_responde_pago_b2b (uuid, text, text, uuid) from public;
grant execute on function public.importador_responde_pago_b2b (uuid, text, text, uuid) to authenticated;

-- Wrappers retrocompatibles delegando al RPC unificado.
create or replace function public.importador_confirma_pago_b2b (p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public.importador_responde_pago_b2b(p_request_id, 'confirmado', null, null);
end;
$$;

create or replace function public.importador_reporta_diferencia_pago_b2b (
  p_request_id uuid,
  p_motivo text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public.importador_responde_pago_b2b(p_request_id, 'rechazado', p_motivo, null);
end;
$$;

-- Bloquea limpiar pago una vez confirmado por el importador.
create or replace function public.admin_clear_pago_proveedor_confirmacion (
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_updated integer;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.proveedor_pago_revision_estado = 'recibido' then
    raise exception
      'El pago ya fue confirmado por el importador y está bloqueado en solo lectura.'
      using errcode = 'P0001';
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'pago_confirmado_at', '',
      'pago_confirmado_por', '',
      'pago_confirmado_nota', '',
      'pago_referencia', '',
      'pago_comprobante_path', '',
      'pago_comprobante_file', '',
      'submission_id', '',
      'revision_estado', '',
      'revision_at', '',
      'revision_por', '',
      'revision_nota', ''
    )
  );

  return jsonb_build_object('updated', v_updated, 'confirmado', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 11) Previews de chat + triggers sin avisos duplicados + máscara H-01/H-02
-- ---------------------------------------------------------------------------
create or replace function public.mc_message_preview (
  p_body text,
  p_attachments jsonb default '[]'::jsonb
)
returns text
language plpgsql
immutable
as $$
declare
  v_text text := btrim(
    regexp_replace(coalesce(p_body, ''), '\s*\[reserva_propuesta:[0-9a-fA-F-]+\]\s*', ' ', 'g')
  );
  v_kind text;
begin
  if v_text = '' then
    v_kind := lower(coalesce(p_attachments->0->>'kind', ''));
    if v_kind = 'video' then
      return 'Te envió un video.';
    elsif v_kind in ('image', 'photo') then
      return 'Te envió una foto.';
    elsif jsonb_typeof(p_attachments) = 'array'
      and jsonb_array_length(p_attachments) > 0 then
      return 'Te envió un archivo.';
    end if;
    return 'Te escribió.';
  end if;
  if char_length(v_text) > 80 then
    return left(v_text, 77) || '…';
  end if;
  return v_text;
end;
$$;

-- Evita duplicar notificación genérica 'mensaje' cuando el RPC ya envió 'reserva_propuesta'.
create or replace function public.mc_notify_trm_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_status text;
  v_product text;
  v_name text;
  v_admin_name text;
  v_preview text;
  v_body text;
  v_admin uuid;
  v_audience text;
begin
  perform set_config('row_security', 'off', true);

  -- Las tarjetas de propuesta de reserva envían su propio aviso deduplicado 'reserva_propuesta'.
  if coalesce(new.body, '') like '%[reserva_propuesta:%' then
    return new;
  end if;

  select tr.aliado_id, tr.importador_id, tr.status, nullif(btrim(pr.name), '')
    into v_aliado, v_imp, v_status, v_product
  from public.transaction_requests tr
  left join public.products pr on pr.id = tr.product_id
  where tr.id = new.transaction_request_id;

  if v_aliado is null then
    return new;
  end if;

  v_audience := coalesce(nullif(btrim(new.audience), ''), 'shared');
  v_preview := public.mc_message_preview(new.body, new.attachments);
  if v_product is not null then
    v_body := 'En el pedido de ' || v_product || ': ' || v_preview;
  else
    v_body := 'En tu pedido: ' || v_preview;
  end if;

  v_admin_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');

  if new.author_role = 'aliado' and v_imp is not null then
    v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
    if v_audience = 'shared' then
      perform public.mc_insert_notification_with_channel(
        v_imp, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    elsif v_audience = 'admin_aliado' then
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification_with_channel(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'admin_aliado'
        );
      end loop;
    end if;
  elsif new.author_role = 'importador' then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    if v_audience = 'shared' then
      perform public.mc_insert_notification_with_channel(
        v_aliado, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    elsif v_audience = 'admin_importador' then
      v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification_with_channel(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'admin_importador'
        );
      end loop;
    end if;
  elsif new.author_role = 'administrador' then
    if v_audience in ('shared', 'admin_aliado') then
      perform public.mc_insert_notification_with_channel(
        v_aliado, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text, v_audience
      );
    end if;
    if v_imp is not null and v_audience in ('shared', 'admin_importador') then
      perform public.mc_insert_notification_with_channel(
        v_imp, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text, v_audience
      );
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado'
     and v_audience = 'shared' then
    for v_admin in
      select adm.id
      from public.profiles adm
      where adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and adm.id is distinct from v_aliado
        and adm.id is distinct from v_imp
    loop
      perform public.mc_insert_notification_with_channel(
        v_admin, v_admin_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    end loop;
  end if;

  return new;
end;
$$;

-- Aviso deduplicado y dirigido al grupo exacto cuando el importador sube factura.
create or replace function public.mc_notify_tr_pago_y_factura ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado_name text;
  v_imp_name text;
  v_anchor text;
  v_product text;
  v_nota text;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  select nullif (btrim (p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select coalesce (nullif (btrim (p.business_name), ''), 'Proveedor')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  v_anchor := public.mc_tr_notif_anchor_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.id)
  );

  -- Importador adjunta/actualiza factura → Admin (deduplicado y apuntando a la línea del grupo).
  if new.proveedor_factura_storage_path is not null
     and length (trim (new.proveedor_factura_storage_path)) > 0
     and coalesce (new.proveedor_factura_uploaded_by_role, 'importador') <> 'administrador'
     and (
       old.proveedor_factura_storage_path is null
       or length (trim (old.proveedor_factura_storage_path)) = 0
       or old.proveedor_factura_storage_path
            is distinct from new.proveedor_factura_storage_path
     )
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_notify_all_admins_dedup (
      case
        when old.proveedor_factura_storage_path is not null
             and length (trim (old.proveedor_factura_storage_path)) > 0
          then 'Factura del importador actualizada'
        else 'Factura del importador recibida'
      end,
      format (
        '%s adjuntó su factura para el pedido #%s (%s). Revísela en Compra al mayorista.',
        v_imp_name,
        v_folio,
        coalesce (v_product, 'pedido')
      ),
      'factura_proveedor_recibida',
      new.id::text,
      'admin_importador',
      'factura_prov_sub:' || new.importador_id::text || ':' || md5(new.proveedor_factura_storage_path)
    );
  end if;

  -- Admin libera factura B2B → solo la tienda (sin cambios de permisos).
  if new.factura_b2b_liberada_at is not null
     and old.factura_b2b_liberada_at is null
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Factura de B2B Conecta disponible',
      format (
        'B2B Conecta envió la factura del pedido #%s%s. Revise el monto en Pedidos.',
        v_folio,
        case
          when new.checkout_group_id is not null
            then ' (su bloque en este carrito)'
          else ''
        end
      ),
      'pago',
      v_anchor,
      'admin_aliado',
      'factura_b2b_lib:' || new.aliado_id::text || ':' || v_anchor
    );
  end if;

  -- Comprobante / efectivo minorista → B2B: solo Admin.
  if new.pago_estado_revision = 'en_revision'
     and old.pago_estado_revision is distinct from 'en_revision'
     and public.mc_tr_is_notification_anchor_row (new, 'importador_comprobante')
  then
    if new.comprobante_pago_storage_path is not null
       and length (trim (new.comprobante_pago_storage_path)) > 0
    then
      perform public.mc_notify_all_admins_dedup (
        'Comprobante de pago recibido',
        format (
          '%s adjuntó un comprobante del pedido #%s para revisar%s.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_anchor,
        'admin_aliado',
        'pago_aliado_rev:' || md5(new.comprobante_pago_storage_path)
      );
    elsif trim (coalesce (new.pago_metodo, '')) = 'efectivo' then
      perform public.mc_notify_all_admins (
        'Pago en efectivo declarado',
        format (
          '%s declaró pago en efectivo del pedido #%s%s. Confirme cuando haya recibido el dinero.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_anchor
      );
    end if;
  end if;

  -- Resultado de revisión del cobro → tienda.
  if new.pago_estado_revision is distinct from old.pago_estado_revision
     and new.pago_estado_revision in ('aprobado', 'rechazado')
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    v_nota := nullif (trim (new.pago_comprobante_rechazo_nota), '');

    if new.pago_estado_revision = 'aprobado' then
      perform public.mc_insert_notification (
        new.aliado_id,
        'Pago confirmado por B2B Conecta',
        format (
          'B2B Conecta confirmó el pago del pedido #%s%s.',
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_anchor
      );
    elsif new.pago_estado_revision = 'rechazado' then
      perform public.mc_insert_notification (
        new.aliado_id,
        'Comprobante rechazado por B2B Conecta',
        left (
          format (
            'B2B Conecta rechazó el comprobante del pedido #%s%s. Revise y vuelva a enviarlo en Pedidos.',
            v_folio,
            case when v_nota is not null then ': ' || v_nota else '' end
          ),
          280
        ),
        'pago',
        v_anchor
      );
    end if;
  end if;

  return new;
end;
$$;

-- Aislamiento H-01/H-02: también enmascara nuevas columnas de compra/reserva al Aliado.
create or replace function public.aliado_transaction_request_row (p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_row public.transaction_requests%rowtype;
  v_json jsonb;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_id
    and tr.aliado_id = v_uid;

  if not found then
    return null;
  end if;

  v_json := to_jsonb (v_row);
  v_json := v_json
    - 'factura_url'
    - 'reserva_confirmada_at'
    - 'reserva_vence_at'
    - 'reserva_confirmada_por'
    - 'reserva_nota'
    - 'cotizacion_vigencia_nota'
    - 'reserva_propuesta_id'
    - 'reserva_propuesta_estado'
    - 'reserva_propuesta_vence_at'
    - 'reserva_propuesta_respondida_at'
    - 'reserva_propuesta_rechazo_nota'
    - 'proveedor_factura_storage_path'
    - 'proveedor_factura_file_name'
    - 'proveedor_factura_submitted_at'
    - 'proveedor_factura_uploaded_by'
    - 'proveedor_factura_uploaded_by_role'
    - 'proveedor_factura_revisada_at'
    - 'proveedor_factura_revisada_por'
    - 'proveedor_pago_condicion'
    - 'proveedor_pago_condicion_nota'
    - 'proveedor_pago_condicion_at'
    - 'proveedor_pago_condicion_por'
    - 'proveedor_pago_hito'
    - 'proveedor_pago_hito_fecha'
    - 'proveedor_pago_confirmado_at'
    - 'proveedor_pago_confirmado_por'
    - 'proveedor_pago_confirmado_nota'
    - 'proveedor_pago_referencia'
    - 'proveedor_pago_comprobante_storage_path'
    - 'proveedor_pago_comprobante_file_name'
    - 'proveedor_pago_submission_id'
    - 'proveedor_pago_revision_estado'
    - 'proveedor_pago_revision_at'
    - 'proveedor_pago_revision_por'
    - 'proveedor_pago_revision_nota'
    - 'proveedor_pago_comprobante_prev_storage_path'
    - 'proveedor_pago_comprobante_prev_file_name';

  if v_row.factura_b2b_liberada_at is null then
    v_json := v_json
      - 'factura_b2b_storage_path'
      - 'factura_b2b_file_name'
      - 'factura_b2b_uploaded_at';
  end if;

  return v_json;
end;
$$;
