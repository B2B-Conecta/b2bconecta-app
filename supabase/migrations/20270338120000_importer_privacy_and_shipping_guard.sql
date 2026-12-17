-- =============================================================================
-- Migración: Privacidad reforzada para el Importador y bloqueo de flete manual
--            en pedidos intermediados (H-01 / H-02).
--
-- 1) `importer_aliado_credit_balances()`: enmascara `aliado_name` como
--    'B2B Conecta' para no exponer `profiles.business_name` del minorista vía
--    SECURITY DEFINER.
-- 2) `mc_notify_store_supplier_message()`: las notificaciones de consulta al
--    Importador usan título 'B2B Conecta' en lugar del nombre comercial de la
--    tienda minorista.
-- 3) `importer_set_order_shipping()`: impide que el Importador modifique
--    `shipping_included` / `shipping_cost_usd` en pedidos intermediados
--    (el despacho y flete los gestiona B2B Conecta), conservando el tratamiento
--    previsto para registros históricos pre-mediación.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1) Saldos a favor consultados por el Importador: sin nombre del minorista
-- ---------------------------------------------------------------------------
create or replace function public.importer_aliado_credit_balances ()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'aliado_id', n.aliado_id,
        'aliado_name', 'B2B Conecta',
        'remaining', n.remaining
      )
      order by n.remaining desc, n.aliado_id
    ),
    '[]'::jsonb
  )
  from (
    select aliado_id, sum(remaining) as remaining
    from public.aliado_importer_credit_notes
    where importador_id = auth.uid()
      and status = 'vigente'
      and remaining > 0
    group by aliado_id
  ) n;
$$;

revoke all on function public.importer_aliado_credit_balances () from public;
grant execute on function public.importer_aliado_credit_balances () to authenticated;

-- ---------------------------------------------------------------------------
-- 2) Notificaciones de consulta de catálogo al Importador: sin PII del Aliado
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_store_supplier_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_product text;
  v_name text;
  v_preview text;
  v_body text;
begin
  perform set_config('row_security', 'off', true);

  select t.aliado_id, t.importador_id
    into v_aliado, v_imp
  from public.store_supplier_threads t
  where t.id = new.thread_id;

  v_product := nullif(btrim(coalesce(new.product_name, '')), '');
  v_preview := public.mc_message_preview(new.body, '[]'::jsonb);

  if new.author_role = 'aliado' and v_imp is not null then
    -- Privacidad H-02: nunca exponer business_name del minorista al importador.
    v_name := 'B2B Conecta';
    v_body := case
      when v_product is not null then
        'Consulta intermediada sobre ' || v_product || ': ' || v_preview
      else
        'Consulta intermediada sobre tu catálogo: ' || v_preview
    end;
    perform public.mc_insert_notification(
      v_imp,
      v_name,
      v_body,
      'mensaje_directo',
      new.thread_id::text
    );
  elsif new.author_role = 'importador' and v_aliado is not null then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    v_body := case
      when v_product is not null then
        'Sobre ' || v_product || ': ' || v_preview
      else
        'Sobre su catálogo: ' || v_preview
    end;
    perform public.mc_insert_notification(
      v_aliado,
      v_name,
      v_body,
      'mensaje_directo',
      new.thread_id::text
    );
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3) Bloqueo de `importer_set_order_shipping` en pedidos intermediados
-- ---------------------------------------------------------------------------
create or replace function public.importer_set_order_shipping (
  p_request_ids uuid[],
  p_shipping_included boolean,
  p_shipping_cost_usd numeric default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_row public.transaction_requests%rowtype;
  v_rate numeric;
  v_cost_usd numeric;
  v_cost_bs numeric;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.role = 'importador'
      and p.deactivated_at is null
  ) then
    raise exception 'Solo el proveedor puede definir el flete'
      using errcode = '42501';
  end if;

  if p_request_ids is null or cardinality(p_request_ids) < 1 then
    raise exception 'Indique al menos un pedido.';
  end if;

  if p_shipping_included is null then
    raise exception 'Indique si el flete está incluido.';
  end if;

  if p_shipping_included then
    v_cost_usd := null;
    v_cost_bs := null;
  else
    if p_shipping_cost_usd is null or p_shipping_cost_usd < 0 then
      raise exception 'Indique el costo de envío en USD (0 o mayor).';
    end if;
    v_cost_usd := round(p_shipping_cost_usd, 2);
  end if;

  foreach v_id in array p_request_ids
  loop
    select *
      into v_row
    from public.transaction_requests tr
    where tr.id = v_id;

    if v_row.id is null then
      raise exception 'Pedido no encontrado.';
    end if;

    if v_row.importador_id is distinct from v_uid then
      raise exception 'No autorizado para este pedido.';
    end if;

    -- En pedidos intermediados el despacho y el flete los gestiona B2B Conecta.
    if not public._tr_is_historical_pre_mediation(v_row) then
      raise exception 'El despacho y el flete de pedidos intermediados los gestiona B2B Conecta.'
        using errcode = '42501';
    end if;

    if v_row.status in (
      'entregado',
      'rechazado',
      'cancelado_por_aliado',
      'cancelado_por_importador',
      'anulado_motolink'
    ) then
      raise exception 'No se puede editar el flete de un pedido cerrado.';
    end if;

    v_rate := v_row.tasa_bcv_aplicada;
    if not p_shipping_included then
      if v_rate is null or v_rate <= 0 then
        select c.value_numeric
          into v_rate
        from public.app_global_config c
        where c.key = 'tasa_bcv';
      end if;
      if v_rate is null or v_rate <= 0 then
        raise exception 'No hay tasa BCV para calcular el flete en bolívares.';
      end if;
      v_cost_bs := round(v_cost_usd * v_rate, 4);
    end if;

    update public.transaction_requests
    set
      shipping_included = p_shipping_included,
      shipping_cost_usd = v_cost_usd,
      shipping_cost_bs = v_cost_bs,
      updated_at = now()
    where id = v_id;
  end loop;
end;
$$;

revoke all on function public.importer_set_order_shipping (uuid[], boolean, numeric)
  from public;
grant execute on function public.importer_set_order_shipping (uuid[], boolean, numeric)
  to authenticated;
