-- Alertas manuales de Administración sobre pedidos activos, y recordatorios
-- de mensajes pendientes. Los dos interruptores nacen apagados y no se
-- encienden entre sí. El cron de recordatorios corre cada 5 minutos; si llega
-- más de 10 minutos tarde, esa franja se omite y no se recupera.

alter table public.profiles
  add column if not exists message_attention_at timestamptz,
  add column if not exists push_order_alerts boolean not null default true,
  add column if not exists push_message_reminders boolean not null default true;

comment on column public.profiles.message_attention_at is
  'Apertura, foco visible, uso, lectura o respuesta. No lo mueven el refresh de sesión, touch_my_presence ni una recepción silenciosa.';

create table if not exists public.alert_mechanism_switches (
  mechanism text primary key check (mechanism in ('manual_order_alerts', 'message_reminders')),
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

insert into public.alert_mechanism_switches (mechanism, enabled)
values ('manual_order_alerts', false), ('message_reminders', false)
on conflict (mechanism) do nothing;

alter table public.alert_mechanism_switches enable row level security;

create table if not exists public.admin_order_alerts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.transaction_requests (id) on delete cascade,
  reason text not null check (reason in ('pago', 'retiro', 'documentacion', 'disponibilidad', 'seguimiento')),
  body text not null check (char_length(body) between 1 and 240),
  audience text not null check (audience in ('mayorista', 'minorista', 'ambos')),
  created_by uuid not null references public.profiles (id),
  idempotency_key uuid not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.admin_order_alert_recipients (
  alert_id uuid not null references public.admin_order_alerts (id) on delete cascade,
  user_id uuid references public.profiles (id),
  party text not null check (party in ('mayorista', 'minorista')),
  outcome text not null,
  notification_id uuid references public.notifications (id),
  primary key (alert_id, party)
);

create table if not exists public.admin_order_alert_guards (
  order_id uuid not null,
  reason text not null,
  user_id uuid not null,
  locked_until timestamptz not null,
  alert_id uuid not null,
  primary key (order_id, reason, user_id)
);

create table if not exists public.notification_delivery_log (
  id bigserial primary key,
  notification_id uuid not null references public.notifications (id) on delete cascade,
  user_id uuid not null,
  kind text not null check (kind in ('creado', 'aceptado', 'abierto')),
  channel text,
  device_key text,
  created_at timestamptz not null default now()
);

create unique index if not exists notification_delivery_acceptance_key
  on public.notification_delivery_log (notification_id, channel, device_key)
  where kind = 'aceptado';

create unique index if not exists notification_delivery_open_key
  on public.notification_delivery_log (notification_id)
  where kind = 'abierto';

create table if not exists public.message_reminder_cycles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  anchor_at timestamptz not null,
  status text not null default 'abierto' check (status in ('abierto', 'cancelado', 'agotado')),
  cancel_reason text,
  thread_keys text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists message_reminder_one_open_cycle
  on public.message_reminder_cycles (user_id)
  where status = 'abierto';

create table if not exists public.message_reminder_dispatches (
  cycle_id uuid not null references public.message_reminder_cycles (id) on delete cascade,
  slot_at timestamptz not null,
  status text not null,
  notification_id uuid references public.notifications (id),
  primary key (cycle_id, slot_at)
);

alter table public.admin_order_alerts enable row level security;
alter table public.admin_order_alert_recipients enable row level security;
alter table public.admin_order_alert_guards enable row level security;
alter table public.notification_delivery_log enable row level security;
alter table public.message_reminder_cycles enable row level security;
alter table public.message_reminder_dispatches enable row level security;

create policy admin_order_alerts_read_admin on public.admin_order_alerts
  for select to authenticated
  using (exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'administrador' and p.deactivated_at is null
  ));

create policy admin_order_alert_recipients_read_admin on public.admin_order_alert_recipients
  for select to authenticated
  using (exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'administrador' and p.deactivated_at is null
  ));

create policy alert_switches_read_admin on public.alert_mechanism_switches
  for select to authenticated
  using (exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'administrador' and p.deactivated_at is null
  ));

revoke all on public.alert_mechanism_switches, public.admin_order_alerts,
  public.admin_order_alert_recipients, public.admin_order_alert_guards,
  public.notification_delivery_log, public.message_reminder_cycles,
  public.message_reminder_dispatches
  from public, anon, authenticated;

grant select on public.alert_mechanism_switches, public.admin_order_alerts,
  public.admin_order_alert_recipients to authenticated;
grant select on public.notification_delivery_log to service_role;

create or replace function public._alert_mechanism_enabled(p_mechanism text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select enabled from public.alert_mechanism_switches where mechanism = p_mechanism
  ), false);
$$;

create or replace function public.admin_set_alert_mechanism(p_mechanism text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._assert_administrador();
  if p_mechanism not in ('manual_order_alerts', 'message_reminders') then
    raise exception 'mecanismo_desconocido';
  end if;
  update public.alert_mechanism_switches
  set enabled = p_enabled, updated_at = now()
  where mechanism = p_mechanism;
end;
$$;

create or replace function public.set_my_push_preferences(
  p_order_alerts boolean,
  p_message_reminders boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;
  update public.profiles
  set push_order_alerts = p_order_alerts,
      push_message_reminders = p_message_reminders
  where id = auth.uid();
end;
$$;

create or replace function public._user_has_push_channel(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.device_push_tokens t where t.user_id = p_user
  ) or exists (
    select 1 from public.web_push_subscriptions w
    where w.user_id = p_user and w.is_active
  );
$$;

create or replace function public._push_allowed(p_user uuid, p_type text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_orders boolean;
  v_messages boolean;
begin
  select p.push_order_alerts, p.push_message_reminders
    into v_orders, v_messages
  from public.profiles p
  where p.id = p_user;
  if p_type = 'alerta_pedido' and coalesce(v_orders, true) is not true then
    return false;
  end if;
  if p_type = 'recordatorio_mensaje' and coalesce(v_messages, true) is not true then
    return false;
  end if;
  return public._user_has_push_channel(p_user);
end;
$$;

create or replace function public.trg_notifications_dispatch_push()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.type in ('alerta_pedido', 'recordatorio_mensaje')
     and not public._push_allowed(new.user_id, new.type) then
    return new;
  end if;
  perform public._dispatch_push_notification(
    new.user_id, new.title, new.body, new.type, new.related_id, new.id
  );
  return new;
end;
$$;

create or replace function public._cancel_message_reminder(p_user uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user is null then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('message-reminder:' || p_user::text, 0));
  update public.profiles
  set message_attention_at = clock_timestamp()
  where id = p_user;
  update public.message_reminder_cycles
  set status = 'cancelado',
      cancel_reason = p_reason,
      updated_at = clock_timestamp()
  where user_id = p_user
    and status = 'abierto';
end;
$$;

create or replace function public.note_message_attention(p_kind text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return;
  end if;
  if p_kind not in ('apertura', 'foco', 'uso', 'lectura', 'respuesta') then
    return;
  end if;
  perform public._cancel_message_reminder(auth.uid(), p_kind);
end;
$$;

create or replace function public.trg_cancel_reminder_on_message_read()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.is_read and not old.is_read
     and new.type in ('mensaje', 'mensaje_directo', 'admin_directo') then
    perform public._cancel_message_reminder(new.user_id, 'lectura');
  end if;
  return new;
end;
$$;

drop trigger if exists notifications_cancel_reminder_on_read on public.notifications;
create trigger notifications_cancel_reminder_on_read
  after update of is_read on public.notifications
  for each row
  execute function public.trg_cancel_reminder_on_message_read();

create or replace function public.trg_cancel_reminder_on_reply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._cancel_message_reminder(new.author_id, 'respuesta');
  return new;
end;
$$;

drop trigger if exists trm_cancel_reminder_on_reply on public.transaction_request_messages;
create trigger trm_cancel_reminder_on_reply
  after insert on public.transaction_request_messages
  for each row
  execute function public.trg_cancel_reminder_on_reply();

create or replace function public.trg_cancel_reminder_on_direct_reply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._cancel_message_reminder(new.sender_id, 'respuesta');
  return new;
end;
$$;

drop trigger if exists direct_admin_cancel_reminder_on_reply on public.direct_admin_messages;
create trigger direct_admin_cancel_reminder_on_reply
  after insert on public.direct_admin_messages
  for each row
  execute function public.trg_cancel_reminder_on_direct_reply();

create or replace function public.trg_cancel_reminder_on_direct_read()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._cancel_message_reminder(new.user_id, 'lectura');
  return new;
end;
$$;

drop trigger if exists direct_admin_cancel_reminder_on_read on public.direct_admin_reads;
create trigger direct_admin_cancel_reminder_on_read
  after insert or update on public.direct_admin_reads
  for each row
  execute function public.trg_cancel_reminder_on_direct_read();

create or replace function public._message_thread_key(p_type text, p_related text)
returns text
language sql
immutable
as $$
  select case p_type
    when 'mensaje' then 'pedido:' || nullif(btrim(p_related), '')
    when 'admin_directo' then 'directo:' || nullif(btrim(p_related), '')
    when 'mensaje_directo' then 'consulta:' || nullif(btrim(p_related), '')
  end;
$$;

create or replace function public.record_push_channel_result(
  p_notification uuid,
  p_channel text,
  p_device_key text,
  p_accepted boolean
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note public.notifications%rowtype;
  v_key text;
  v_cycle uuid;
  v_anchor timestamptz;
  v_log bigint;
begin
  if p_channel not in ('fcm', 'web_push') or nullif(btrim(p_device_key), '') is null then
    return 'ignorado';
  end if;
  select * into v_note from public.notifications where id = p_notification;
  if not found then
    return 'ausente';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('message-reminder:' || v_note.user_id::text, 0));

  if not p_accepted then
    return 'rechazado';
  end if;

  v_log := null;
  insert into public.notification_delivery_log (
    notification_id, user_id, kind, channel, device_key
  )
  values (v_note.id, v_note.user_id, 'aceptado', p_channel, btrim(p_device_key))
  on conflict (notification_id, channel, device_key) where kind = 'aceptado' do nothing
  returning id into v_log;
  if v_log is null then
    return 'ya_aceptado';
  end if;

  if v_note.type not in ('mensaje', 'mensaje_directo', 'admin_directo') then
    return 'aceptado';
  end if;

  if v_note.is_read then
    return 'aceptado';
  end if;

  if exists (
    select 1 from public.profiles p
    where p.id = v_note.user_id
      and p.message_attention_at is not null
      and p.message_attention_at >= v_note.created_at
  ) then
    return 'aceptado';
  end if;

  v_key := public._message_thread_key(v_note.type, v_note.related_id);
  if v_key is null then
    return 'aceptado';
  end if;

  select id, anchor_at into v_cycle, v_anchor
  from public.message_reminder_cycles
  where user_id = v_note.user_id and status = 'abierto'
  for update;

  if v_cycle is null then
    insert into public.message_reminder_cycles (user_id, anchor_at, thread_keys)
    values (v_note.user_id, clock_timestamp(), array[v_key]);
  else
    update public.message_reminder_cycles
    set thread_keys = (
      select coalesce(array_agg(distinct item), '{}')
      from unnest(thread_keys || array[v_key]) as item
    ),
    updated_at = clock_timestamp()
    where id = v_cycle
      and anchor_at = v_anchor;
  end if;
  return 'aceptado';
end;
$$;

create or replace function public.record_notification_opened(p_notification uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note public.notifications%rowtype;
begin
  if auth.uid() is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;
  select * into v_note
  from public.notifications
  where id = p_notification and user_id = auth.uid();
  if not found then
    return;
  end if;
  insert into public.notification_delivery_log (notification_id, user_id, kind)
  values (v_note.id, v_note.user_id, 'abierto')
  on conflict do nothing;
  if v_note.type in ('mensaje', 'mensaje_directo', 'admin_directo', 'recordatorio_mensaje') then
    perform public._cancel_message_reminder(v_note.user_id, 'apertura');
  end if;
end;
$$;

create or replace function public.admin_send_order_alert(
  p_order uuid,
  p_audience text,
  p_reason text,
  p_body text,
  p_idempotency uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing uuid;
  v_status text;
  v_aliado uuid;
  v_importador uuid;
  v_alert uuid;
  v_party text;
  v_user uuid;
  v_outcome text;
  v_nid uuid;
  v_title text := 'Aviso de Administración';
  v_body text := left(btrim(coalesce(p_body, '')), 240);
  v_results jsonb := '[]'::jsonb;
  v_any boolean := false;
  v_locked timestamptz;
begin
  perform public._assert_administrador();
  if not public._alert_mechanism_enabled('manual_order_alerts') then
    raise exception 'alertas_desactivadas';
  end if;
  if p_audience not in ('mayorista', 'minorista', 'ambos') then
    raise exception 'audiencia_invalida';
  end if;
  if p_reason not in ('pago', 'retiro', 'documentacion', 'disponibilidad', 'seguimiento') then
    raise exception 'motivo_invalido';
  end if;
  if p_idempotency is null or char_length(v_body) < 1 then
    raise exception 'alerta_invalida';
  end if;

  select id into v_existing
  from public.admin_order_alerts
  where idempotency_key = p_idempotency;
  if v_existing is not null then
    return public._admin_order_alert_payload(v_existing, true);
  end if;

  select tr.status, tr.aliado_id, tr.importador_id
    into v_status, v_aliado, v_importador
  from public.transaction_requests tr
  where tr.id = p_order
  for update;
  if not found or v_status not in (
    'pendiente', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado'
  ) then
    raise exception 'pedido_no_activo';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_order::text || ':' || p_reason, 0));

  insert into public.admin_order_alerts (
    order_id, reason, body, audience, created_by, idempotency_key
  )
  values (p_order, p_reason, v_body, p_audience, auth.uid(), p_idempotency)
  on conflict (idempotency_key) do nothing
  returning id into v_alert;

  if v_alert is null then
    select id into v_existing
    from public.admin_order_alerts
    where idempotency_key = p_idempotency;
    return public._admin_order_alert_payload(v_existing, true);
  end if;

  foreach v_party in array (
    case p_audience
      when 'mayorista' then array['mayorista']
      when 'minorista' then array['minorista']
      else array['minorista', 'mayorista']
    end
  ) loop
    v_user := case v_party when 'minorista' then v_aliado else v_importador end;
    v_nid := null;
    if v_user is null then
      v_outcome := 'omitido';
    else
      select g.locked_until into v_locked
      from public.admin_order_alert_guards g
      where g.order_id = p_order and g.reason = p_reason and g.user_id = v_user
      for update;
      if v_locked is not null and v_locked > clock_timestamp() then
        v_outcome := 'bloqueado';
      else
        if not coalesce((
          select push_order_alerts from public.profiles where id = v_user
        ), true) then
          v_outcome := 'preferencia';
        elsif not public._user_has_push_channel(v_user) then
          v_outcome := 'aviso_sin_push';
        else
          v_outcome := 'encolado';
        end if;
        insert into public.notifications (user_id, title, body, type, related_id)
        values (v_user, v_title, v_body, 'alerta_pedido', p_order::text)
        returning id into v_nid;
        insert into public.notification_delivery_log (notification_id, user_id, kind)
        values (v_nid, v_user, 'creado');
        insert into public.admin_order_alert_guards (order_id, reason, user_id, locked_until, alert_id)
        values (p_order, p_reason, v_user, clock_timestamp() + interval '30 minutes', v_alert)
        on conflict (order_id, reason, user_id) do update
        set locked_until = excluded.locked_until, alert_id = excluded.alert_id;
        v_any := true;
      end if;
    end if;
    insert into public.admin_order_alert_recipients (alert_id, user_id, party, outcome, notification_id)
    values (v_alert, v_user, v_party, v_outcome, v_nid);
    v_results := v_results || jsonb_build_array(jsonb_build_object(
      'party', v_party,
      'user_id', v_user,
      'outcome', v_outcome,
      'notification_id', v_nid
    ));
  end loop;

  if not v_any then
    delete from public.admin_order_alerts where id = v_alert;
    return jsonb_build_object(
      'alert_id', null,
      'repeated', true,
      'partial', true,
      'recipients', v_results
    );
  end if;

  return public._admin_order_alert_payload(v_alert, false);
end;
$$;

create or replace function public._admin_order_alert_payload(p_alert uuid, p_repeated boolean)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'alert_id', a.id,
    'repeated', p_repeated,
    'order_id', a.order_id,
    'reason', a.reason,
    'body', a.body,
    'audience', a.audience,
    'created_at', a.created_at,
    'partial', (
      select count(distinct r.outcome) > 1
      from public.admin_order_alert_recipients r
      where r.alert_id = a.id
    ),
    'recipients', coalesce((
      select jsonb_agg(jsonb_build_object(
        'party', r.party,
        'user_id', r.user_id,
        'outcome', r.outcome,
        'notification_id', r.notification_id
      ) order by r.party)
      from public.admin_order_alert_recipients r
      where r.alert_id = a.id
    ), '[]'::jsonb)
  )
  from public.admin_order_alerts a
  where a.id = p_alert;
$$;

create or replace function public.admin_list_order_alerts(p_order uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public._assert_administrador();
  return coalesce((
    select jsonb_agg(public._admin_order_alert_payload(a.id, false) order by a.created_at desc)
    from public.admin_order_alerts a
    where a.order_id = p_order
  ), '[]'::jsonb);
end;
$$;

create or replace function public.message_reminder_slot_times(p_anchor timestamptz)
returns table (n integer, slot_at timestamptz)
language sql
stable
set search_path = public
as $$
  with threshold as (
    select p_anchor + interval '72 hours' as at
  ),
  days as (
    select generate_series(
      ((select timezone('America/Caracas', at) from threshold)::date - 1),
      ((select timezone('America/Caracas', at) from threshold)::date + 8),
      interval '1 day'
    )::date as day
  ),
  slots as (
    select ((day + time '10:30') at time zone 'America/Caracas') as slot_at from days
    union all
    select ((day + time '18:30') at time zone 'America/Caracas') from days
  )
  select row_number() over (order by slot_at)::integer, slot_at
  from slots
  where slot_at >= (select at from threshold)
  order by slot_at
  limit 4;
$$;

create or replace function public._pending_message_keys(p_user uuid)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(distinct public._message_thread_key(n.type, n.related_id)), '{}')
  from public.notifications n
  where n.user_id = p_user
    and not n.is_read
    and n.type in ('mensaje', 'mensaje_directo', 'admin_directo')
    and public._message_thread_key(n.type, n.related_id) is not null;
$$;

create or replace function public.run_message_reminder_dispatch(p_now timestamptz default now())
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cycle public.message_reminder_cycles%rowtype;
  v_slot timestamptz;
  v_reserved timestamptz;
  v_keys text[];
  v_related text;
  v_nid uuid;
  v_sent integer := 0;
  v_attention timestamptz;
  v_pref boolean;
begin
  if not pg_try_advisory_xact_lock(hashtext('run_message_reminder_dispatch')::bigint) then
    return 0;
  end if;
  if not public._alert_mechanism_enabled('message_reminders') then
    return 0;
  end if;

  for v_cycle in
    select * from public.message_reminder_cycles
    where status = 'abierto'
    order by anchor_at
    for update
  loop
    select p.message_attention_at, p.push_message_reminders
      into v_attention, v_pref
    from public.profiles p
    where p.id = v_cycle.user_id
    for update;

    if v_attention is not null and v_attention >= v_cycle.anchor_at then
      update public.message_reminder_cycles
      set status = 'cancelado', cancel_reason = 'actividad', updated_at = p_now
      where id = v_cycle.id;
      continue;
    end if;

    for v_slot in
      select s.slot_at
      from public.message_reminder_slot_times(v_cycle.anchor_at) s
      order by s.n
    loop
      if v_slot > p_now then
        continue;
      end if;
      v_reserved := null;
      insert into public.message_reminder_dispatches (cycle_id, slot_at, status)
      values (v_cycle.id, v_slot, 'reservado')
      on conflict (cycle_id, slot_at) do nothing
      returning slot_at into v_reserved;
      if v_reserved is null then
        continue;
      end if;

      select p.message_attention_at, p.push_message_reminders
        into v_attention, v_pref
      from public.profiles p
      where p.id = v_cycle.user_id;

      if p_now > v_slot + interval '10 minutes'
         or (v_attention is not null and v_attention >= v_cycle.anchor_at) then
        update public.message_reminder_dispatches
        set status = 'omitido'
        where cycle_id = v_cycle.id and slot_at = v_slot;
        if v_attention is not null and v_attention >= v_cycle.anchor_at then
          update public.message_reminder_cycles
          set status = 'cancelado', cancel_reason = 'actividad', updated_at = p_now
          where id = v_cycle.id and status = 'abierto';
          exit;
        end if;
        continue;
      end if;

      v_keys := public._pending_message_keys(v_cycle.user_id);
      if coalesce(array_length(v_keys, 1), 0) = 0
         or coalesce(v_pref, true) is not true
         or not public._user_has_push_channel(v_cycle.user_id) then
        update public.message_reminder_dispatches
        set status = 'omitido'
        where cycle_id = v_cycle.id and slot_at = v_slot;
        continue;
      end if;

      v_related := case when array_length(v_keys, 1) = 1 then v_keys[1] else 'pendientes' end;
      insert into public.notifications (user_id, title, body, type, related_id)
      values (
        v_cycle.user_id,
        'Mensajes pendientes',
        'Tienes mensajes pendientes.',
        'recordatorio_mensaje',
        v_related
      )
      returning id into v_nid;
      insert into public.notification_delivery_log (notification_id, user_id, kind)
      values (v_nid, v_cycle.user_id, 'creado');
      update public.message_reminder_dispatches
      set status = 'enviado', notification_id = v_nid
      where cycle_id = v_cycle.id and slot_at = v_slot;
      v_sent := v_sent + 1;
    end loop;

    if (
      select count(*) from public.message_reminder_dispatches d
      where d.cycle_id = v_cycle.id
    ) >= 4 then
      update public.message_reminder_cycles
      set status = 'agotado', updated_at = p_now
      where id = v_cycle.id and status = 'abierto';
    end if;
  end loop;

  return v_sent;
end;
$$;

revoke all on function public._alert_mechanism_enabled(text),
  public.admin_set_alert_mechanism(text, boolean),
  public.set_my_push_preferences(boolean, boolean),
  public._user_has_push_channel(uuid),
  public._push_allowed(uuid, text),
  public._cancel_message_reminder(uuid, text),
  public.note_message_attention(text),
  public._message_thread_key(text, text),
  public.record_push_channel_result(uuid, text, text, boolean),
  public.record_notification_opened(uuid),
  public.admin_send_order_alert(uuid, text, text, text, uuid),
  public._admin_order_alert_payload(uuid, boolean),
  public.admin_list_order_alerts(uuid),
  public.message_reminder_slot_times(timestamptz),
  public._pending_message_keys(uuid),
  public.run_message_reminder_dispatch(timestamptz)
  from public, anon, authenticated;

grant execute on function public.admin_set_alert_mechanism(text, boolean),
  public.admin_send_order_alert(uuid, text, text, text, uuid),
  public.admin_list_order_alerts(uuid) to authenticated;

grant execute on function public.set_my_push_preferences(boolean, boolean),
  public.note_message_attention(text),
  public.record_notification_opened(uuid) to authenticated;

grant execute on function public.record_push_channel_result(uuid, text, text, boolean),
  public.run_message_reminder_dispatch(timestamptz) to service_role;

do $cron$
begin
  create extension if not exists pg_cron with schema extensions;
exception
  when insufficient_privilege then
    raise notice 'pg_cron: sin privilegio para crear extensión (omitir en local).';
  when others then
    raise notice 'pg_cron: %', sqlerrm;
end;
$cron$;

do $schedule$
declare
  v_job_id bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron no instalado; programe run_message_reminder_dispatch cada 5 minutos.';
    return;
  end if;
  select jobid into v_job_id
  from cron.job
  where jobname = 'b2b_message_reminder_slots'
  limit 1;
  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;
  perform cron.schedule(
    'b2b_message_reminder_slots',
    '*/5 * * * *',
    $cmd$select public.run_message_reminder_dispatch();$cmd$
  );
exception
  when undefined_table then
    raise notice 'cron.job no disponible; omitiendo schedule de recordatorios.';
  when others then
    raise notice 'pg_cron recordatorios: %', sqlerrm;
end;
$schedule$;
