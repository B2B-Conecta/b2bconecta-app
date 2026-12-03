-- Solo en Supabase local con cuentas de prueba. Ejecutar con ON_ERROR_STOP.
begin;
set local plpgsql.check_asserts = on;
-- Los cuatro UUID corresponden a perfiles existentes y se resuelven antes de asumir el rol de cliente.
do $$
declare
 admins uuid[];
 sample public.transaction_requests;
begin
 select array_agg(id order by id) into admins from public.profiles where role='administrador'
   and deactivated_at is null and account_access_status is distinct from 'rejected';
 select o.* into sample from public.transaction_requests o
 join public.profiles m on m.id=o.importador_id and m.role='importador'
 join public.profiles r on r.id=o.aliado_id and r.role='aliado'
 where m.account_access_status='active' and m.deactivated_at is null
 and r.account_access_status='active' and r.deactivated_at is null limit 1;
 assert cardinality(admins)>=2 and sample.id is not null,
   'Se requieren dos administradores habilitados y un pedido de prueba entre dos comercios activos';
 perform set_config('qa.admin_a',admins[1]::text,true);
 perform set_config('qa.admin_b',admins[2]::text,true);
 perform set_config('qa.supplier',sample.importador_id::text,true);
 perform set_config('qa.retailer',sample.aliado_id::text,true);
 perform set_config('qa.order',sample.id::text,true);
 insert into public.direct_admin_assignments values(sample.importador_id,admins[1])
 on conflict(merchant_id) do update set admin_id=excluded.admin_id;
end
$$;
set local role authenticated;
do $$
declare
 a uuid:=current_setting('qa.admin_a')::uuid;
 b uuid:=current_setting('qa.admin_b')::uuid;
 m uuid:=current_setting('qa.supplier')::uuid;
 r uuid:=current_setting('qa.retailer')::uuid;
 ord uuid:=current_setting('qa.order')::uuid;
 mt uuid; rt uuid; n bigint; k uuid:=gen_random_uuid(); outsider uuid;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 mt:=public.direct_admin_open(m); rt:=public.direct_admin_open(r);
 assert mt<>rt and mt=public.direct_admin_open(m);
 n:=public.direct_admin_send(mt,k,'Prueba privada del mayorista',ord);
 assert n=public.direct_admin_send(mt,k,'Prueba privada del mayorista',ord);
 assert (select count(*) from public.direct_admin_messages where thread_id=mt and client_id=k)=1;
 perform public.direct_admin_send(rt,gen_random_uuid(),'Prueba privada del minorista',ord);
 foreach outsider in array array[b,r] loop
   perform set_config('request.jwt.claim.sub',outsider::text,true);
   assert not public.direct_admin_member(mt);
   assert not exists(select 1 from public.direct_admin_inbox(mt));
   assert not exists(select 1 from public.direct_admin_messages where thread_id=mt);
   begin perform public.direct_admin_read(mt,n); raise exception 'Lectura indebida';
   exception when insufficient_privilege then null; end;
   begin perform public.direct_admin_send(mt,gen_random_uuid(),'Prueba',null); raise exception 'Envío indebido';
   exception when insufficient_privilege then null; end;
 end loop;
 perform set_config('request.jwt.claim.sub',m::text,true);
 assert mt=public.direct_admin_open(null);
 assert not public.direct_admin_member(rt);
 assert (select unread from public.direct_admin_inbox(mt))>=1;
 perform public.direct_admin_read(mt,n);
 assert (select unread from public.direct_admin_inbox(mt))=0;
 perform public.direct_admin_send(mt,gen_random_uuid(),'Respuesta de prueba');
 assert (select unread from public.direct_admin_inbox(mt))=0;
 begin perform public.direct_admin_send(mt,gen_random_uuid(),'Referencia de prueba',gen_random_uuid());
   raise exception 'Referencia inválida aceptada'; exception when insufficient_privilege then null; end;
 assert not has_function_privilege('anon','public.direct_admin_send(uuid,uuid,text,uuid)','execute');
 assert not has_table_privilege('authenticated','public.direct_admin_messages','insert');
end
$$;
rollback;
