-- Pasada 2: consistencia y atomicidad en pedidos multiproveedor (checkout_group_id × importador_id).
-- 1) Pagos del minorista (móvil y web):
--    - `aliado_submit_supplier_payment_v1`: exige factura B2B liberada (`factura_b2b_storage_path` +
--      `factura_b2b_liberada_at`), nunca `proveedor_factura_storage_path`.
--    - `aliado_registra_comprobante_pago_grupo` y `aliado_declara_pago_efectivo_grupo`:
--      registro atómico por proveedor con bloqueo determinístico, preservando precios congelados
--      cuando `discount_rules->>'checkout_pricing_version' = '1'`, compatibilidad con pedidos
--      históricos y validación coherente de efectivo frente a `accepted_pago_metodos` y
--      `pago_solo_divisas`.
--    - `aliado_registra_comprobante_pago` y `aliado_declara_pago_efectivo` delegan en las RPC
--      atómicas de grupo para garantizar las mismas reglas en pedidos de 1 línea y legacy.
-- 2) Cancelaciones atómicas de Aliado e Importador por almacén (`checkout_group_id × importador_id`):
--    - Procesan únicamente líneas activas elegibles (ignoran líneas retiradas por ajuste).
--    - Aliado valida factura B2B liberada en lugar de factura interna del proveedor.
--    - Bloqueo determinístico de `transaction_requests` y `products` con rollback completo.
-- 3) Incidencias de entrega (`entrega_fallida`):
--    - Al confirmar entrega (`status -> 'entregado'`), siempre cierra `entrega_fallida` del almacén
--      afectado, incluso cuando el pago ya estaba aprobado previamente, sin alterar otros almacenes.
-- 4) Visibilidad de chat Admin ↔ minorista:
--    - `mc_unhide_order_chat_on_message`: desoculta el hilo unificado del minorista por pedido
--      al recibir mensaje de Admin, manteniendo aislado `admin_importador` por proveedor.

-- ---------------------------------------------------------------------------
-- 1A) Pago móvil: alinear habilitación con factura B2B liberada
-- ---------------------------------------------------------------------------
create or replace function public.aliado_submit_supplier_payment_v1 (
  p_request_ids uuid[],
  p_metodo text,
  p_declaration jsonb,
  p_storage_path text default null,
  p_file_name text default null
)
returns void
language plpgsql
security definer
set search_path = ''
set row_security = 'on'
as $$
declare
  v_uid uuid := auth.uid ();
  v_owner uuid;
  v_group uuid;
  v_ids uuid[];
  v_first public.transaction_requests%rowtype;
  v_row public.transaction_requests%rowtype;
  v_method text := lower (trim (coalesce (p_metodo, '')));
  v_accepted text[];
  v_currency text;
  v_expected numeric := 0;
  v_total numeric;
  v_base numeric;
  v_decl jsonb;
  v_date date;
  v_amount numeric;
  v_cash boolean;
  v_versioned boolean;
  v_only boolean;
  v_count integer;
begin
  if not exists (
    select 1
    from public.profiles
    where id = v_uid
      and role = 'aliado'
      and account_access_status = 'active'
      and deactivated_at is null
      and kyc_status = 'aprobado'
  ) then
    raise exception 'Acceso reservado a tiendas habilitadas.'
      using errcode = '42501';
  end if;

  if coalesce (cardinality (p_request_ids), 0) not between 1 and 100
     or array_position (p_request_ids, null) is not null then
    raise exception 'Seleccione los productos de un proveedor.'
      using errcode = '22023';
  end if;

  select array_agg (distinct id order by id)
    into v_ids
  from unnest (p_request_ids) as id;

  if cardinality (v_ids) <> cardinality (p_request_ids) then
    raise exception 'Hay productos repetidos en el pago.'
      using errcode = '22023';
  end if;

  select *
    into v_first
  from public.transaction_requests
  where id = v_ids[1];

  if v_first.aliado_id is distinct from v_uid then
    raise exception 'Pedido no disponible.'
      using errcode = '42501';
  end if;

  v_owner := v_first.importador_id;
  v_group := v_first.checkout_group_id;

  -- Bloqueo determinístico por id.
  perform 1
  from public.transaction_requests
  where id = any (v_ids)
  order by id
  for update;

  select count (*)
    into v_count
  from public.transaction_requests
  where id = any (v_ids)
    and aliado_id = v_uid
    and importador_id = v_owner
    and checkout_group_id is not distinct from v_group;

  if v_count <> cardinality (v_ids) or (v_group is null and v_count <> 1) then
    raise exception 'El pago debe pertenecer a un único proveedor y pedido.'
      using errcode = '22023';
  end if;

  if v_group is not null and exists (
    select 1
    from public.transaction_requests tr
    where tr.checkout_group_id = v_group
      and tr.importador_id = v_owner
      and tr.aliado_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
      and not coalesce (tr.cancelado_por_aliado, false)
      and not coalesce (tr.anulado_por_motolink, false)
      and not (tr.id = any (v_ids))
  ) then
    raise exception 'Actualiza el pedido: deben incluirse todos los productos de este proveedor.'
      using errcode = '22023';
  end if;

  if jsonb_typeof (p_declaration) is distinct from 'object'
     or coalesce (p_declaration ->> 'submission_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or coalesce (p_declaration ->> 'paid_on', '') !~ '^\d{4}-\d{2}-\d{2}$'
     or jsonb_typeof (p_declaration -> 'amount') is distinct from 'number' then
    raise exception 'Revisa los datos del comprobante.'
      using errcode = '22023';
  end if;

  v_date := (p_declaration ->> 'paid_on')::date;
  v_amount := (p_declaration ->> 'amount')::numeric;

  if v_date > (now () at time zone 'America/Caracas')::date
     or v_date < date '2000-01-01'
     or not (v_amount > 0 and v_amount <= 1000000000000)
     or v_amount <> round (v_amount, 2)
     or length (coalesce (p_declaration ->> 'reference', '')) > 100
     or length (coalesce (p_declaration ->> 'note', '')) > 1000 then
    raise exception 'Revisa la fecha, referencia y monto pagado.'
      using errcode = '22023';
  end if;

  v_cash := v_method = 'efectivo';
  if not v_cash and nullif (trim (p_declaration ->> 'reference'), '') is null then
    raise exception 'Indica la referencia del pago.'
      using errcode = '22023';
  end if;

  if not (v_method = any (array['pago_movil', 'transferencia', 'zelle_divisas', 'usdt', 'efectivo'])) then
    raise exception 'Método no disponible.'
      using errcode = '22023';
  end if;

  v_currency := case when v_method in ('pago_movil', 'transferencia') then 'BS' else 'USD' end;
  if p_declaration ->> 'currency' is distinct from v_currency then
    raise exception 'La moneda no corresponde al método de pago.'
      using errcode = '22023';
  end if;

  v_decl := jsonb_build_object (
    'submission_id', p_declaration ->> 'submission_id',
    'previous_submission_id', coalesce (p_declaration ->> 'previous_submission_id', ''),
    'reference', trim (coalesce (p_declaration ->> 'reference', '')),
    'paid_on', v_date::text,
    'amount', v_amount,
    'currency', v_currency,
    'note', trim (coalesce (p_declaration ->> 'note', ''))
  );

  -- Idempotencia ante reintento con el mismo submission_id.
  if exists (
    select 1
    from public.transaction_requests
    where id = any (v_ids)
      and pago_declaracion ->> 'submission_id' = v_decl ->> 'submission_id'
  ) then
    if exists (
      select 1
      from public.transaction_requests
      where id = any (v_ids)
        and (
          pago_declaracion - 'expected_amount' <> v_decl
          or pago_metodo is distinct from v_method
          or comprobante_pago_storage_path is distinct from nullif (trim (p_storage_path), '')
        )
    ) then
      raise exception 'Esta referencia de envío ya tiene otros datos.'
        using errcode = '22023';
    end if;
    return;
  end if;

  if exists (
    select 1
    from public.transaction_requests
    where id = any (v_ids)
      and coalesce (pago_declaracion ->> 'submission_id', '')
          is distinct from v_decl ->> 'previous_submission_id'
  ) then
    raise exception 'El comprobante cambió. Actualiza el pedido antes de corregirlo.'
      using errcode = '22023';
  end if;

  -- Regla alineada: requiere únicamente factura B2B liberada (no factura interna del proveedor).
  if not exists (
    select 1
    from public.transaction_requests
    where id = any (v_ids)
      and nullif (trim (coalesce (factura_b2b_storage_path, '')), '') is not null
      and factura_b2b_liberada_at is not null
  ) then
    raise exception 'Espere a que B2B Conecta envíe la factura a la tienda antes de registrar el pago.'
      using errcode = '22023';
  end if;

  if not v_cash and nullif (trim (p_storage_path), '') is null then
    raise exception 'Adjunta el comprobante de pago.'
      using errcode = '22023';
  end if;

  if nullif (trim (p_storage_path), '') is not null and (
    not exists (
      select 1
      from storage.objects o
      where o.bucket_id = 'order-payment-proofs'
        and o.name = p_storage_path
        and split_part (o.name, '/', 1) = any (v_ids::text[])
        and o.metadata ->> 'mimetype' in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')
        and (o.metadata ->> 'size')::bigint between 1 and 8388608
    )
    or nullif (trim (p_file_name), '') is null
    or length (p_file_name) > 255
  ) then
    raise exception 'El archivo no pertenece a este pedido o no terminó de cargarse.'
      using errcode = '22023';
  end if;

  select accepted_pago_metodos, coalesce (pago_solo_divisas, false)
    into v_accepted, v_only
  from public.profiles
  where id = v_owner;

  if (coalesce (cardinality (v_accepted), 0) > 0 and not (v_method = any (v_accepted)))
     or (v_only and v_currency = 'BS') then
    raise exception 'El método de pago seleccionado no está habilitado para este pedido.'
      using errcode = '22023';
  end if;

  for v_row in
    select *
    from public.transaction_requests
    where id = any (v_ids)
    order by id
  loop
    if v_row.status not in (
         'pendiente',
         'aprobado_admin',
         'en_preparacion',
         'pedido_listo',
         'en_transito',
         'entregado'
       )
       or coalesce (v_row.cancelado_por_aliado, false)
       or coalesce (v_row.anulado_por_motolink, false)
       or v_row.pago_estado_revision = 'aprobado' then
      raise exception 'El pago de este pedido ya no puede modificarse.'
        using errcode = '22023';
    end if;

    if v_row.pago_estado_revision = 'en_revision'
       and v_row.pago_metodo is distinct from v_method then
      raise exception 'Durante la revisión solo puedes corregir el comprobante del mismo método.'
        using errcode = '22023';
    end if;

    if v_row.metodo_pago_moneda in ('DIVISAS', 'BOLIVARES')
       and (v_row.metodo_pago_moneda = 'BOLIVARES') <> (v_currency = 'BS') then
      raise exception 'Conserva la moneda elegida para este almacén.'
        using errcode = '22023';
    end if;

    v_versioned := coalesce (v_row.discount_rules ->> 'checkout_pricing_version', '') = '1';
    v_base := coalesce (v_row.precio_base_aliado_total, v_row.precio_total_usd);
    v_total := case
      when v_versioned then v_row.precio_total_usd
      when v_only then v_base
      else public.motoconecta_order_total_for_pago_metodo (v_base, v_row.discount_rules, v_method)
    end;

    if v_currency = 'BS' then
      if v_versioned and v_row.total_bs is not null then
        v_expected := v_expected + v_row.total_bs;
      elsif coalesce (v_row.tasa_bcv_aplicada, 0) > 0 then
        v_expected := v_expected + round (v_total * v_row.tasa_bcv_aplicada, 2);
      else
        raise exception 'El pedido no tiene tasa BCV aplicada. Consulta con B2B Conecta.'
          using errcode = '22023';
      end if;
    else
      v_expected := v_expected + v_total;
    end if;

    -- Preservar precios congelados en checkout_pricing_version = '1';
    -- mantener recálculo legacy para pedidos históricos.
    if not coalesce (v_versioned, false) then
      update public.transaction_requests
      set
        precio_total_usd = v_total,
        precio_unitario_aliado = round (v_total / greatest (v_row.cantidad, 1), 6),
        precio_base_aliado_total = v_base,
        discount_rules = public.motoconecta_enrich_discount_rules_pago_metodo (
          v_row.discount_rules,
          v_method,
          v_total < v_base
        ),
        comision_devengada_usd = case
          when comision_devengada_at is null and coalesce (v_row.commission_rate_snapshot, 0) > 0
            then round (v_total * v_row.commission_rate_snapshot, 2)
          else comision_devengada_usd
        end
      where id = v_row.id;
    end if;
  end loop;

  update public.transaction_requests
  set
    pago_metodo = v_method,
    comprobante_pago_storage_path = nullif (trim (p_storage_path), ''),
    comprobante_pago_file_name = nullif (trim (p_file_name), ''),
    comprobante_pago_submitted_at = now (),
    pago_estado_revision = 'en_revision',
    pago_comprobante_rechazo_nota = null,
    pago_declaracion = v_decl || jsonb_build_object ('expected_amount', round (v_expected, 2))
  where id = any (v_ids);

  perform public._aliado_register_pago_frecuente (v_uid, v_owner, v_method);
end;
$$;

-- ---------------------------------------------------------------------------
-- 1B) Pago web/escritorio atómico por proveedor: comprobante y efectivo
-- ---------------------------------------------------------------------------
create or replace function public.aliado_registra_comprobante_pago_grupo (
  p_request_ids uuid[],
  p_metodo text,
  p_storage_path text,
  p_file_name text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_metodo text := lower (btrim (coalesce (p_metodo, '')));
  v_storage_path text := nullif (btrim (coalesce (p_storage_path, '')), '');
  v_file_name text := nullif (btrim (coalesce (p_file_name, '')), '');
  v_allowed_global text[] := public.motoconecta_all_pago_metodos ();
  v_bs text[] := public.motoconecta_pago_metodos_bolivares ();
  v_ids uuid[];
  v_first public.transaction_requests%rowtype;
  v_row public.transaction_requests%rowtype;
  v_imp uuid;
  v_group uuid;
  v_count integer;
  v_accepted text[];
  v_solo_divisas boolean := false;
  v_is_bs boolean;
  v_versioned boolean;
  v_base numeric;
  v_total numeric;
  v_unit numeric;
  v_pct numeric;
  v_applied boolean;
  v_rules_out jsonb;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if v_metodo = '' or not (v_metodo = any (v_allowed_global)) then
    raise exception 'Método de pago no permitido';
  end if;

  if v_storage_path is null then
    raise exception 'Adjunta el comprobante de pago.';
  end if;

  if coalesce (cardinality (p_request_ids), 0) not between 1 and 100
     or array_position (p_request_ids, null) is not null then
    raise exception 'Seleccione las líneas activas de un único almacén.';
  end if;

  select array_agg (distinct id order by id)
    into v_ids
  from unnest (p_request_ids) as id;

  if cardinality (v_ids) <> cardinality (p_request_ids) then
    raise exception 'Hay líneas repetidas en el registro del pago.';
  end if;

  -- Bloqueo determinístico de todas las filas objetivo.
  perform 1
  from public.transaction_requests tr
  where tr.id = any (v_ids)
  order by tr.id
  for update;

  select *
    into v_first
  from public.transaction_requests tr
  where tr.id = v_ids[1];

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_first.aliado_id is distinct from v_uid then
    raise exception 'No autorizado';
  end if;

  v_imp := v_first.importador_id;
  v_group := v_first.checkout_group_id;

  select count (*)
    into v_count
  from public.transaction_requests tr
  where tr.id = any (v_ids)
    and tr.aliado_id = v_uid
    and tr.importador_id = v_imp
    and tr.checkout_group_id is not distinct from v_group;

  if v_count <> cardinality (v_ids) or (v_group is null and v_count <> 1) then
    raise exception 'El comprobante debe aplicarse a un único almacén y pedido.';
  end if;

  select
    coalesce (p.accepted_pago_metodos, public.motoconecta_all_pago_metodos ()),
    coalesce (p.pago_solo_divisas, false)
    into v_accepted, v_solo_divisas
  from public.profiles p
  where p.id = v_imp;

  v_is_bs := v_metodo = any (v_bs);

  if v_solo_divisas and v_is_bs then
    raise exception
      'Este almacén solo acepta pagos en divisas (USD). Elija un método en divisas habilitado (como Zelle, USDT o efectivo).';
  end if;

  if not (v_metodo = any (v_accepted)) then
    raise exception
      'El método de pago seleccionado no está habilitado para este almacén. Elija uno de los métodos aceptados.';
  end if;

  -- Validar todas las filas antes de modificar ninguna (atomicidad estricta).
  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_ids)
    order by tr.id
  loop
    if v_row.status in ('rechazado', 'cancelado')
       or coalesce (v_row.cancelado_por_aliado, false)
       or coalesce (v_row.anulado_por_motolink, false) then
      raise exception 'Una de las líneas está rechazada o cancelada.';
    end if;

    if coalesce (btrim (v_row.pago_estado_revision), '') = 'aprobado'
       or v_row.pago_aprobado_at is not null then
      raise exception 'El pago ya fue confirmado; no puede modificar el comprobante.';
    end if;

    if v_row.factura_b2b_liberada_at is null
       or nullif (btrim (coalesce (v_row.factura_b2b_storage_path, '')), '') is null then
      raise exception
        'Espere a que B2B Conecta envíe la factura a la tienda antes de registrar el pago.';
    end if;

    if upper (btrim (coalesce (v_row.metodo_pago_moneda, ''))) in ('DIVISAS', 'BOLIVARES')
       and (upper (btrim (v_row.metodo_pago_moneda)) = 'BOLIVARES') <> v_is_bs then
      raise exception 'Conserva la moneda elegida para este almacén.';
    end if;
  end loop;

  -- Aplicar actualización por fila dentro de la misma transacción.
  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_ids)
    order by tr.id
  loop
    v_versioned := coalesce (v_row.discount_rules ->> 'checkout_pricing_version', '') = '1';

    if v_versioned then
      -- Preservar precios congelados del checkout v1 sin recalcular.
      update public.transaction_requests
      set
        pago_metodo = v_metodo,
        comprobante_pago_storage_path = v_storage_path,
        comprobante_pago_file_name = v_file_name,
        comprobante_pago_submitted_at = now (),
        pago_estado_revision = 'en_revision',
        pago_comprobante_rechazo_nota = null,
        updated_at = now ()
      where id = v_row.id;
    else
      -- Compatibilidad con pedidos históricos sin checkout_pricing_version = '1'.
      v_base := coalesce (v_row.precio_base_aliado_total, v_row.precio_total_usd);
      v_pct := public.motoconecta_usd_discount_pct (v_row.discount_rules);
      v_applied := not v_solo_divisas
        and v_metodo = any (public.motoconecta_usd_discount_metodos ())
        and v_pct > 0;
      v_total := case
        when v_solo_divisas then v_base
        else public.motoconecta_order_total_for_pago_metodo (v_base, v_row.discount_rules, v_metodo)
      end;
      v_unit := round ((v_total / greatest (coalesce (v_row.cantidad, 1), 1))::numeric, 6);
      v_rules_out := public.motoconecta_enrich_discount_rules_pago_metodo (
        v_row.discount_rules,
        v_metodo,
        v_applied
      );

      update public.transaction_requests
      set
        pago_metodo = v_metodo,
        comprobante_pago_storage_path = v_storage_path,
        comprobante_pago_file_name = v_file_name,
        comprobante_pago_submitted_at = now (),
        pago_estado_revision = 'en_revision',
        pago_comprobante_rechazo_nota = null,
        precio_base_aliado_total = v_base,
        precio_total_usd = v_total,
        precio_unitario_aliado = v_unit,
        discount_rules = v_rules_out,
        comision_devengada_usd = case
          when comision_devengada_at is null and coalesce (v_row.commission_rate_snapshot, 0) > 0
            then round ((v_total * v_row.commission_rate_snapshot)::numeric, 2)
          else comision_devengada_usd
        end,
        updated_at = now ()
      where id = v_row.id;
    end if;
  end loop;

  perform public._aliado_register_pago_frecuente (v_uid, v_imp, v_metodo);

  return cardinality (v_ids);
end;
$$;

revoke all on function public.aliado_registra_comprobante_pago_grupo (uuid[], text, text, text) from public;
grant execute on function public.aliado_registra_comprobante_pago_grupo (uuid[], text, text, text) to authenticated;

create or replace function public.aliado_registra_comprobante_pago (
  p_request_id uuid,
  p_metodo text,
  p_storage_path text,
  p_file_name text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.aliado_registra_comprobante_pago_grupo (
    array[p_request_id],
    p_metodo,
    p_storage_path,
    p_file_name
  );
end;
$$;

create or replace function public.aliado_declara_pago_efectivo_grupo (
  p_request_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_metodo constant text := 'efectivo';
  v_ids uuid[];
  v_first public.transaction_requests%rowtype;
  v_row public.transaction_requests%rowtype;
  v_imp uuid;
  v_group uuid;
  v_count integer;
  v_accepted text[];
  v_solo_divisas boolean := false;
  v_versioned boolean;
  v_base numeric;
  v_total numeric;
  v_unit numeric;
  v_pct numeric;
  v_applied boolean;
  v_rules_out jsonb;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if coalesce (cardinality (p_request_ids), 0) not between 1 and 100
     or array_position (p_request_ids, null) is not null then
    raise exception 'Seleccione las líneas activas de un único almacén.';
  end if;

  select array_agg (distinct id order by id)
    into v_ids
  from unnest (p_request_ids) as id;

  if cardinality (v_ids) <> cardinality (p_request_ids) then
    raise exception 'Hay líneas repetidas en la declaración de pago.';
  end if;

  -- Bloqueo determinístico de todas las filas objetivo.
  perform 1
  from public.transaction_requests tr
  where tr.id = any (v_ids)
  order by tr.id
  for update;

  select *
    into v_first
  from public.transaction_requests tr
  where tr.id = v_ids[1];

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_first.aliado_id is distinct from v_uid then
    raise exception 'No autorizado';
  end if;

  v_imp := v_first.importador_id;
  v_group := v_first.checkout_group_id;

  select count (*)
    into v_count
  from public.transaction_requests tr
  where tr.id = any (v_ids)
    and tr.aliado_id = v_uid
    and tr.importador_id = v_imp
    and tr.checkout_group_id is not distinct from v_group;

  if v_count <> cardinality (v_ids) or (v_group is null and v_count <> 1) then
    raise exception 'La declaración de efectivo debe aplicarse a un único almacén y pedido.';
  end if;

  select
    coalesce (p.accepted_pago_metodos, public.motoconecta_all_pago_metodos ()),
    coalesce (p.pago_solo_divisas, false)
    into v_accepted, v_solo_divisas
  from public.profiles p
  where p.id = v_imp;

  -- Efectivo es un método aceptado en divisas/USD cuando está incluido en `accepted_pago_metodos`
  -- (no debe bloquearse por `pago_solo_divisas = true`).
  if not (v_metodo = any (v_accepted)) then
    raise exception
      'El pago en efectivo no está habilitado para este almacén. Elija uno de los métodos aceptados.';
  end if;

  -- Validar todas las filas antes de modificar ninguna.
  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_ids)
    order by tr.id
  loop
    if v_row.status in ('rechazado', 'cancelado')
       or coalesce (v_row.cancelado_por_aliado, false)
       or coalesce (v_row.anulado_por_motolink, false) then
      raise exception 'Una de las líneas está rechazada o cancelada.';
    end if;

    if coalesce (btrim (v_row.pago_estado_revision), '') = 'aprobado'
       or v_row.pago_aprobado_at is not null then
      raise exception 'El pago ya fue confirmado.';
    end if;

    if v_row.factura_b2b_liberada_at is null
       or nullif (btrim (coalesce (v_row.factura_b2b_storage_path, '')), '') is null then
      raise exception
        'Espere a que B2B Conecta envíe la factura a la tienda antes de registrar el pago.';
    end if;

    if upper (btrim (coalesce (v_row.metodo_pago_moneda, ''))) = 'BOLIVARES' then
      raise exception 'Este almacén fue confirmado en bolívares; use un método en bolívares habilitado.';
    end if;
  end loop;

  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_ids)
    order by tr.id
  loop
    v_versioned := coalesce (v_row.discount_rules ->> 'checkout_pricing_version', '') = '1';

    if v_versioned then
      update public.transaction_requests
      set
        pago_metodo = v_metodo,
        comprobante_pago_submitted_at = coalesce (comprobante_pago_submitted_at, now ()),
        pago_estado_revision = 'en_revision',
        pago_comprobante_rechazo_nota = null,
        updated_at = now ()
      where id = v_row.id;
    else
      v_base := coalesce (v_row.precio_base_aliado_total, v_row.precio_total_usd);
      v_pct := public.motoconecta_usd_discount_pct (v_row.discount_rules);
      v_applied := not v_solo_divisas
        and v_metodo = any (public.motoconecta_usd_discount_metodos ())
        and v_pct > 0;
      v_total := case
        when v_solo_divisas then v_base
        else public.motoconecta_order_total_for_pago_metodo (v_base, v_row.discount_rules, v_metodo)
      end;
      v_unit := round ((v_total / greatest (coalesce (v_row.cantidad, 1), 1))::numeric, 6);
      v_rules_out := public.motoconecta_enrich_discount_rules_pago_metodo (
        v_row.discount_rules,
        v_metodo,
        v_applied
      );

      update public.transaction_requests
      set
        pago_metodo = v_metodo,
        comprobante_pago_submitted_at = coalesce (comprobante_pago_submitted_at, now ()),
        pago_estado_revision = 'en_revision',
        pago_comprobante_rechazo_nota = null,
        precio_base_aliado_total = v_base,
        precio_total_usd = v_total,
        precio_unitario_aliado = v_unit,
        discount_rules = v_rules_out,
        comision_devengada_usd = case
          when comision_devengada_at is null and coalesce (v_row.commission_rate_snapshot, 0) > 0
            then round ((v_total * v_row.commission_rate_snapshot)::numeric, 2)
          else comision_devengada_usd
        end,
        updated_at = now ()
      where id = v_row.id;
    end if;
  end loop;

  perform public._aliado_register_pago_frecuente (v_uid, v_imp, v_metodo);

  return cardinality (v_ids);
end;
$$;

revoke all on function public.aliado_declara_pago_efectivo_grupo (uuid[]) from public;
grant execute on function public.aliado_declara_pago_efectivo_grupo (uuid[]) to authenticated;

create or replace function public.aliado_declara_pago_efectivo (
  p_request_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.aliado_declara_pago_efectivo_grupo (array[p_request_id]);
end;
$$;

-- ---------------------------------------------------------------------------
-- 2A) Cancelación atómica por almacén del Aliado (factura B2B liberada + solo activas)
-- ---------------------------------------------------------------------------
create or replace function public.aliado_cancela_pedido_pendiente (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_motivo text := btrim (coalesce (p_motivo, ''));
  v_active_ids uuid[];
  v_anchor_id uuid;
  v_row public.transaction_requests%rowtype;
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select role into v_role
  from public.profiles
  where id = v_uid
    and deactivated_at is null;

  if v_role is distinct from 'aliado' then
    raise exception 'Solo el aliado puede cancelar este pedido de esta forma';
  end if;

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length (v_motivo) < 3 then
    raise exception 'Debe indicar un motivo de al menos 3 caracteres';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_tr.aliado_id is distinct from v_uid then
    raise exception 'Este pedido no corresponde a su cuenta';
  end if;

  v_group := v_tr.checkout_group_id;
  v_imp := v_tr.importador_id;

  -- Bloqueo determinístico estrictamente limitado a este almacén del pedido.
  perform 1
  from public.transaction_requests tr
  where tr.aliado_id = v_uid
    and tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (v_group is not null and tr.checkout_group_id = v_group)
    )
  order by tr.id
  for update;

  -- Seleccionar únicamente las líneas activas elegibles (excluye retiradas/rechazadas por ajuste).
  select coalesce (
    array_agg (tr.id order by tr.created_at asc nulls last, tr.id asc),
    array[]::uuid[]
  )
    into v_active_ids
  from public.transaction_requests tr
  where tr.aliado_id = v_uid
    and tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (v_group is not null and tr.checkout_group_id = v_group)
    )
    and tr.status not in ('rechazado', 'cancelado');

  if v_active_ids is null or cardinality (v_active_ids) = 0 then
    raise exception 'El pedido ya está cerrado';
  end if;

  -- Validar TODAS las líneas activas antes de actualizar (rollback completo ante cualquier bloqueo).
  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_active_ids)
    order by tr.id
  loop
    if v_row.status in ('entregado', 'en_transito', 'enviado', 'rechazado', 'cancelado')
       or coalesce (v_row.anulado_por_motolink, false) then
      raise exception 'El pedido ya no puede cancelarse en su estado actual';
    end if;

    -- Regla de negocio: solo bloquea la factura B2B liberada al minorista,
    -- nunca la factura interna de compra del proveedor.
    if v_row.factura_b2b_liberada_at is not null
       and nullif (btrim (coalesce (v_row.factura_b2b_storage_path, '')), '') is not null then
      raise exception
        'No puede cancelar después de que B2B Conecta liberó la factura del pedido';
    end if;

    if coalesce (v_row.qty_adjustment_status, '') = 'pendiente_aliado' then
      raise exception
        'Responda primero a la propuesta de cantidad antes de cancelar';
    end if;
  end loop;

  v_anchor_id := v_active_ids[1];

  -- Bloqueo determinístico de inventario antes de restituir stock vía trigger.
  perform 1
  from public.products p
  where p.id in (
    select tr.product_id
    from public.transaction_requests tr
    where tr.id = any (v_active_ids)
      and coalesce (tr.checkout_stock_debited_qty, 0) > 0
  )
  order by p.id
  for no key update;

  -- Actualización atómica de todas las líneas activas de este almacén.
  update public.transaction_requests
  set
    status = 'rechazado',
    at_rechazado = now (),
    cancelado_por_aliado = true,
    aliado_cancelacion_motivo = v_motivo,
    importador_cancelacion_motivo = null,
    original_checkout_group_id = coalesce (original_checkout_group_id, checkout_group_id),
    checkout_group_id = null,
    updated_at = now ()
  where id = any (v_active_ids);

  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    audience,
    body
  )
  values (
    v_anchor_id,
    v_uid,
    'aliado',
    'admin_aliado',
    format ('Pedido cancelado por la tienda minorista. Motivo: %s', v_motivo)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 2B) Cancelación atómica por almacén del Importador (solo líneas activas)
-- ---------------------------------------------------------------------------
create or replace function public.importer_cancela_pedido_en_gestion (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_motivo text := btrim (coalesce (p_motivo, ''));
  v_active_ids uuid[];
  v_anchor_id uuid;
  v_row public.transaction_requests%rowtype;
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select role into v_role
  from public.profiles
  where id = v_uid
    and deactivated_at is null;

  if v_role is distinct from 'importador' then
    raise exception 'Solo el importador puede cancelar este pedido';
  end if;

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length (v_motivo) < 3 then
    raise exception 'Debe indicar un motivo de al menos 3 caracteres';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Este pedido no pertenece a su inventario';
  end if;

  v_group := v_tr.checkout_group_id;

  -- Bloqueo determinístico estrictamente limitado a las filas de este proveedor en el pedido.
  perform 1
  from public.transaction_requests tr
  where tr.importador_id = v_uid
    and (
      tr.id = p_request_id
      or (v_group is not null and tr.checkout_group_id = v_group)
    )
  order by tr.id
  for update;

  -- Solo líneas activas (ignora retiradas/rechazadas por ajuste previo).
  select coalesce (
    array_agg (tr.id order by tr.created_at asc nulls last, tr.id asc),
    array[]::uuid[]
  )
    into v_active_ids
  from public.transaction_requests tr
  where tr.importador_id = v_uid
    and (
      tr.id = p_request_id
      or (v_group is not null and tr.checkout_group_id = v_group)
    )
    and tr.status not in ('rechazado', 'cancelado');

  if v_active_ids is null or cardinality (v_active_ids) = 0 then
    raise exception 'El pedido ya está cerrado';
  end if;

  for v_row in
    select *
    from public.transaction_requests tr
    where tr.id = any (v_active_ids)
    order by tr.id
  loop
    if v_row.status not in ('pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo') then
      raise exception
        'Solo se puede cancelar mientras el pedido está pendiente, aprobado, en preparación o listo para despacho';
    end if;
  end loop;

  v_anchor_id := v_active_ids[1];

  -- Bloqueo determinístico de inventario antes de restituir stock vía trigger.
  perform 1
  from public.products p
  where p.id in (
    select tr.product_id
    from public.transaction_requests tr
    where tr.id = any (v_active_ids)
      and coalesce (tr.checkout_stock_debited_qty, 0) > 0
  )
  order by p.id
  for no key update;

  -- Actualización atómica de todas las líneas activas del proveedor.
  update public.transaction_requests
  set
    status = 'rechazado',
    at_rechazado = now (),
    importador_cancelacion_motivo = v_motivo,
    qty_adjustment_status = null,
    qty_adjustment_offered = null,
    qty_adjustment_note = null,
    qty_adjustment_solicitada_snapshot = null,
    original_checkout_group_id = coalesce (original_checkout_group_id, checkout_group_id),
    checkout_group_id = null,
    updated_at = now ()
  where id = any (v_active_ids);

  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    audience,
    body
  )
  values (
    v_anchor_id,
    v_uid,
    'importador',
    'admin_importador',
    format ('Pedido cancelado por el proveedor. Motivo: %s', v_motivo)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 3) Incidencias de entrega: cerrar `entrega_fallida` aunque el pago ya esté aprobado
-- ---------------------------------------------------------------------------
create or replace function public.tr_order_entregado_milestones ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  if new.status = 'entregado' and old.status is distinct from 'entregado' then
    -- Garantiza independencia de hitos: la entrega no confirma cobros.
    new.pago_estado_revision := old.pago_estado_revision;
    new.pago_aprobado_at := old.pago_aprobado_at;
    new.confirmado_por := old.confirmado_por;
    new.proveedor_pago_confirmado_at := old.proveedor_pago_confirmado_at;
    new.proveedor_pago_confirmado_por := old.proveedor_pago_confirmado_por;
    new.proveedor_pago_confirmado_nota := old.proveedor_pago_confirmado_nota;

    -- Una entrega exitosa cierra el estado de fallo previo de esta línea.
    new.entrega_fallida_at := null;
    new.entrega_fallida_nota := null;
    new.entrega_fallida_por := null;
    new.incidencia_entrega_fallida_abierta := false;
  end if;

  return new;
end;
$$;

create or replace function public.tr_order_entregado_open_sin_cobro ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if new.status = 'entregado'
     and old.status is distinct from 'entregado' then
    -- Siempre cerrar cualquier incidencia `entrega_fallida` abierta de este almacén,
    -- independientemente de si el pago ya estaba aprobado o aún sigue pendiente.
    perform public._admin_resolve_order_incidents_of_kind (
      new.id,
      'entrega_fallida',
      null,
      'Entrega física confirmada posteriormente.'
    );

    if coalesce (new.pago_estado_revision, '') is distinct from 'aprobado' then
      perform public._admin_open_order_incident (
        new.id,
        'entrega_sin_cobro',
        case
          when new.minorista_pago_condicion = 'contra_entrega' then
            'Entrega física confirmada · cobro contra entrega pendiente.'
          else
            'Entrega física confirmada · cobro al minorista aún no confirmado.'
        end,
        null
      );
    end if;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4) Chat Admin ↔ minorista: desocultar hilo unificado del minorista por pedido
-- ---------------------------------------------------------------------------
create or replace function public.mc_unhide_order_chat_on_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_status text;
  v_order_key text;
  v_audience text;
begin
  perform set_config ('row_security', 'off', true);

  select
    tr.aliado_id,
    tr.importador_id,
    tr.status,
    coalesce (tr.checkout_group_id, tr.original_checkout_group_id, tr.id)::text
    into v_aliado, v_imp, v_status, v_order_key
  from public.transaction_requests tr
  where tr.id = new.transaction_request_id;

  if v_order_key is null then
    return new;
  end if;

  v_audience := coalesce (nullif (btrim (new.audience), ''), 'shared');

  if new.author_role = 'aliado' then
    if v_audience = 'admin_aliado' and v_aliado is not null then
      delete from public.user_chat_inbox_visibility v
      using public.profiles adm
      where v.user_id = adm.id
        and adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and v.thread_kind = 'order'
        and v.thread_key = v_order_key || '|admin_aliado|' || v_aliado::text;
    elsif v_audience = 'shared' and v_imp is not null then
      delete from public.user_chat_inbox_visibility
      where user_id = v_imp
        and thread_kind = 'order'
        and thread_key = v_order_key || '|importador|' || v_imp::text;
    end if;
  elsif new.author_role = 'importador' then
    if v_audience = 'admin_importador' and v_imp is not null then
      delete from public.user_chat_inbox_visibility v
      using public.profiles adm
      where v.user_id = adm.id
        and adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and v.thread_kind = 'order'
        and v.thread_key = v_order_key || '|admin_importador|' || v_imp::text;
    elsif v_audience = 'shared' and v_aliado is not null then
      delete from public.user_chat_inbox_visibility
      where user_id = v_aliado
        and thread_kind = 'order'
        and thread_key like v_order_key || '|aliado|%';
    end if;
  elsif new.author_role = 'administrador' then
    if v_aliado is not null and v_audience in ('shared', 'admin_aliado') then
      delete from public.user_chat_inbox_visibility
      where user_id = v_aliado
        and thread_kind = 'order'
        and thread_key like v_order_key || '|aliado|%';
    end if;
    if v_imp is not null and v_audience in ('shared', 'admin_importador') then
      delete from public.user_chat_inbox_visibility
      where user_id = v_imp
        and thread_kind = 'order'
        and thread_key = v_order_key || '|importador|' || v_imp::text;
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado'
     and v_audience = 'shared' then
    delete from public.user_chat_inbox_visibility v
    using public.profiles adm
    where v.user_id = adm.id
      and adm.role = 'administrador'
      and adm.deactivated_at is null
      and adm.id is distinct from new.author_id
      and adm.id is distinct from v_aliado
      and adm.id is distinct from v_imp
      and v.thread_kind = 'order'
      and v.thread_key in (
        v_order_key || '|admin_aliado|' || coalesce (v_aliado::text, ''),
        v_order_key || '|admin_importador|' || coalesce (v_imp::text, '')
      );
  end if;

  return new;
end;
$$;

notify pgrst, 'reload schema';
