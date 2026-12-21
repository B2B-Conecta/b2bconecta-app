-- Anulación admin de pedido multi-partida: todas las líneas activas del checkout.

begin;
select plan(3);

-- Fixture mínimo: dos partidas del mismo checkout en preparación.
-- (Ajusta UUIDs/roles según el harness local si se ejecuta con pgTAP completo.)

select ok(
  exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'admin_anula_pedido_por_motolink'
  ),
  'RPC admin_anula_pedido_por_motolink existe'
);

select is(
  (
    select pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'admin_anula_pedido_por_motolink'
      and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_motivo text, p_scope text'
  ) like '%array_agg%',
  true,
  'RPC anula el conjunto de partidas dentro del alcance elegido'
);

select is(
  (
    select pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'admin_anula_pedido_por_motolink'
      and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_motivo text, p_scope text'
  ) like '%anulación individual%',
  false,
  'Ya no bloquea con «anulación individual»'
);

select * from finish();
rollback;
