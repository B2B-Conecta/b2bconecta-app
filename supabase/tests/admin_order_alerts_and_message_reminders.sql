-- Solo en Supabase local. Cubre roles, aislamiento, pedido cerrado, doble clic,
-- dos workers, éxito solo Web, falta de permiso, actividad en otro dispositivo,
-- reapertura sin leer, mensajes extra, umbral en la franja, cron tarde y el fin
-- de los cuatro avisos. El recordatorio no mueve pedidos ni mensajes reales.
begin;
set local plpgsql.check_asserts = on;

do $$
declare
  admins uuid[];
  sample public.transaction_requests;
begin
  select array_agg(id order by id) into admins
  from public.profiles
  where role = 'administrador' and deactivated_at is null
    and account_access_status is distinct from 'rejected';
  select o.* into sample
  from public.transaction_requests o
  join public.profiles m on m.id = o.importador_id and m.role = 'importador'
  join public.profiles r on r.id = o.aliado_id and r.role = 'aliado'
  where o.status in ('pendiente', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado')
    and m.deactivated_at is null and r.deactivated_at is null
  limit 1;
  assert cardinality(admins) >= 1 and sample.id is not null,
    'Se requiere un administrador y un pedido activo entre dos comercios';
  perform set_config('qa.admin', admins[1]::text, true);
  perform set_config('qa.supplier', sample.importador_id::text, true);
  perform set_config('qa.retailer', sample.aliado_id::text, true);
  perform set_config('qa.order', sample.id::text, true);
  perform set_config('qa.status', sample.status, true);
  update public.profiles
  set push_order_alerts = true, push_message_reminders = true, message_attention_at = null
  where id in (sample.aliado_id, sample.importador_id);
  delete from public.device_push_tokens where user_id in (sample.aliado_id, sample.importador_id);
  delete from public.web_push_subscriptions where user_id in (sample.aliado_id, sample.importador_id);
  update public.notifications
  set is_read = true
  where user_id in (sample.aliado_id, sample.importador_id)
    and type in ('mensaje', 'mensaje_directo', 'admin_directo')
    and not is_read;
  update public.profiles
  set message_attention_at = null
  where id in (sample.aliado_id, sample.importador_id);
end
$$;

do $$
declare
  admin uuid := current_setting('qa.admin')::uuid;
  supplier uuid := current_setting('qa.supplier')::uuid;
  retailer uuid := current_setting('qa.retailer')::uuid;
  ord uuid := current_setting('qa.order')::uuid;
  key uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  first jsonb;
  second jsonb;
  blocked jsonb;
  orders_before integer;
  messages_before integer;
  direct_before integer;
  note uuid;
  extra uuid;
  anchor timestamptz;
  slot timestamptz;
  late timestamptz;
  slots timestamptz[];
  sent integer;
  i integer;
begin
  perform set_config('request.jwt.claim.sub', retailer::text, true);
  begin
    perform public.admin_send_order_alert(ord, 'minorista', 'seguimiento', 'No debe', key);
    raise exception 'El minorista no puede alertar';
  exception when insufficient_privilege then null;
  end;
  assert not exists (select 1 from public.admin_order_alerts), 'El minorista no ve alertas';

  perform set_config('request.jwt.claim.sub', admin::text, true);
  perform public.admin_set_alert_mechanism('manual_order_alerts', true);
  perform public.admin_set_alert_mechanism('message_reminders', false);
  assert public._alert_mechanism_enabled('manual_order_alerts');
  assert not public._alert_mechanism_enabled('message_reminders');

  insert into public.web_push_subscriptions (user_id, endpoint, p256dh, auth, is_active)
  values (retailer, 'https://push.test/retailer', 'k', 'a', true);
  first := public.admin_send_order_alert(ord, 'ambos', 'pago', 'Confirma el pago de hoy.', key);
  assert (first->>'repeated')::boolean = false;
  assert (first->>'partial')::boolean;
  assert exists (
    select 1 from jsonb_array_elements(first->'recipients') r
    where r->>'party' = 'minorista' and r->>'outcome' = 'encolado'
  );
  assert exists (
    select 1 from jsonb_array_elements(first->'recipients') r
    where r->>'party' = 'mayorista' and r->>'outcome' = 'aviso_sin_push'
  );
  assert (
    select count(*) from public.notifications
    where type = 'alerta_pedido' and related_id = ord::text
  ) = 2;
  assert exists (
    select 1 from public.notification_delivery_log l
    join public.notifications n on n.id = l.notification_id
    where n.user_id = retailer and n.type = 'alerta_pedido' and l.kind = 'creado'
  );

  second := public.admin_send_order_alert(ord, 'ambos', 'pago', 'Confirma el pago de hoy.', key);
  assert (second->>'repeated')::boolean;
  assert (second->>'alert_id') = (first->>'alert_id');
  assert (
    select count(*) from public.admin_order_alerts where idempotency_key = key
  ) = 1;

  blocked := public.admin_send_order_alert(ord, 'minorista', 'pago', 'Otro intento.', other);
  assert blocked->>'alert_id' is null;
  assert exists (
    select 1 from jsonb_array_elements(blocked->'recipients') r
    where r->>'outcome' = 'bloqueado'
  );
  assert (
    select count(*) from public.notifications
    where type = 'alerta_pedido' and user_id = retailer
  ) = 1;

  update public.transaction_requests set status = 'entregado' where id = ord;
  begin
    perform public.admin_send_order_alert(ord, 'minorista', 'retiro', 'Pedido ya cerrado.', gen_random_uuid());
    raise exception 'Aceptó un pedido cerrado';
  exception when others then
    assert sqlerrm = 'pedido_no_activo';
  end;
  assert not exists (
    select 1 from public.admin_order_alerts where reason = 'retiro'
  );

  perform set_config('request.jwt.claim.sub', supplier::text, true);
  set local row_security = on;
  set local role authenticated;
  assert exists (
    select 1 from public.notifications
    where user_id = supplier and type = 'alerta_pedido' and related_id = ord::text
  );
  perform set_config('request.jwt.claim.sub', retailer::text, true);
  assert not exists (
    select 1 from public.notifications
    where user_id = supplier and type = 'alerta_pedido'
  );
  assert not exists (select 1 from public.admin_order_alerts);
  reset role;

  perform set_config('request.jwt.claim.sub', retailer::text, true);
  select n.id into note
  from public.notifications n
  where n.user_id = retailer and n.type = 'alerta_pedido'
  order by n.created_at desc
  limit 1;
  perform set_config('request.jwt.claim.role', 'service_role', true);
  assert public.record_push_channel_result(note, 'web_push', 'https://push.test/retailer', true) = 'aceptado';
  assert not exists (
    select 1 from public.message_reminder_cycles where user_id = retailer
  ), 'La alerta manual no inicia un ciclo';

  insert into public.notifications (user_id, title, body, type, related_id)
  values (retailer, 'Nuevo mensaje', 'Hola', 'mensaje', ord::text)
  returning id into note;
  assert public.record_push_channel_result(note, 'web_push', 'https://push.test/retailer', true) = 'aceptado';
  assert public.record_push_channel_result(note, 'fcm', 'token-ausente', false) = 'rechazado';
  select anchor_at into anchor
  from public.message_reminder_cycles
  where user_id = retailer and status = 'abierto';
  assert anchor is not null;

  insert into public.notifications (user_id, title, body, type, related_id)
  values (retailer, 'Nuevo mensaje', 'Sigo aquí', 'mensaje', ord::text)
  returning id into extra;
  assert public.record_push_channel_result(note, 'web_push', 'https://push.test/retailer', true) = 'ya_aceptado';
  assert public.record_push_channel_result(extra, 'web_push', 'https://push.test/otro', true) = 'aceptado';
  assert (
    select anchor_at = anchor and 'pedido:' || ord::text = any(thread_keys)
    from public.message_reminder_cycles
    where user_id = retailer and status = 'abierto'
  );

  perform set_config('request.jwt.claim.role', '', true);
  perform set_config('request.jwt.claim.sub', retailer::text, true);
  perform public.note_message_attention('refresh');
  perform public.note_message_attention('heartbeat');
  perform public.note_message_attention('recepcion_silenciosa');
  assert (
    select status from public.message_reminder_cycles
    where user_id = retailer order by created_at desc limit 1
  ) = 'abierto';
  perform public.note_message_attention('foco');
  assert (
    select status from public.message_reminder_cycles
    where user_id = retailer order by created_at desc limit 1
  ) = 'cancelado';
  assert exists (
    select 1 from public.notifications
    where id = note and is_read = false
  ), 'Reabrir no marca el mensaje como leído';

  perform set_config('request.jwt.claim.role', 'service_role', true);
  assert public.record_push_channel_result(note, 'web_push', 'https://push.test/tarde', true) = 'aceptado';
  assert not exists (
    select 1 from public.message_reminder_cycles
    where user_id = retailer and status = 'abierto'
  ), 'La confirmación tardía no reabre el ciclo';

  update public.profiles set message_attention_at = null where id = retailer;
  select (slot_at - interval '72 hours') into anchor
  from public.message_reminder_slot_times(clock_timestamp())
  limit 1;
  select slot_at into slot
  from public.message_reminder_slot_times(anchor)
  order by n
  limit 1;
  assert slot = anchor + interval '72 hours', 'El umbral justo cae en la franja';
  perform public.admin_set_alert_mechanism('message_reminders', true);

  update public.message_reminder_cycles
  set status = 'cancelado', cancel_reason = 'prueba'
  where status = 'abierto';
  insert into public.message_reminder_cycles (user_id, anchor_at, thread_keys)
  values (retailer, slot - interval '72 hours', array['pedido:' || ord::text]);
  perform public.run_message_reminder_dispatch(slot + interval '11 minutes');
  assert (
    select d.status from public.message_reminder_dispatches d
    join public.message_reminder_cycles c on c.id = d.cycle_id
    where c.user_id = retailer and c.status = 'abierto'
    order by d.slot_at
    limit 1
  ) = 'omitido';
  perform public.run_message_reminder_dispatch(slot + interval '2 hours');
  assert (
    select count(*) from public.notifications
    where user_id = retailer and type = 'recordatorio_mensaje'
  ) = 0, 'No recupera la franja vencida';

  update public.message_reminder_cycles
  set status = 'cancelado', cancel_reason = 'prueba'
  where user_id = retailer and status = 'abierto';
  update public.profiles set push_message_reminders = false where id = retailer;
  insert into public.message_reminder_cycles (user_id, anchor_at, thread_keys)
  values (retailer, slot - interval '72 hours', array['pedido:' || ord::text])
  returning anchor_at into anchor;
  perform public.run_message_reminder_dispatch(slot + interval '5 minutes');
  assert not exists (
    select 1 from public.notifications
    where user_id = retailer and type = 'recordatorio_mensaje'
  ), 'Sin preferencia no despacha';

  update public.profiles set push_message_reminders = true where id = retailer;
  update public.message_reminder_cycles set status = 'cancelado' where user_id = retailer and status = 'abierto';
  delete from public.web_push_subscriptions where user_id = retailer;
  delete from public.device_push_tokens where user_id = retailer;
  insert into public.message_reminder_cycles (user_id, anchor_at, thread_keys)
  values (retailer, slot - interval '72 hours', array['pedido:' || ord::text]);
  perform public.run_message_reminder_dispatch(slot + interval '5 minutes');
  assert (
    select d.status from public.message_reminder_dispatches d
    join public.message_reminder_cycles c on c.id = d.cycle_id
    where c.user_id = retailer and c.status = 'abierto'
  ) = 'omitido';

  update public.message_reminder_cycles set status = 'cancelado' where user_id = retailer and status = 'abierto';
  insert into public.web_push_subscriptions (user_id, endpoint, p256dh, auth, is_active)
  values (retailer, 'https://push.test/retailer-2', 'k', 'a', true);
  insert into public.message_reminder_cycles (user_id, anchor_at, thread_keys)
  values (retailer, slot - interval '72 hours', array['pedido:' || ord::text])
  returning id into note;
  select array_agg(s.slot_at order by s.n) into slots
  from public.message_reminder_slot_times(slot - interval '72 hours') s;
  select count(*) into orders_before from public.transaction_requests where status = 'pendiente';
  select count(*) into messages_before from public.transaction_request_messages;
  select count(*) into direct_before from public.direct_admin_messages;
  perform public.admin_set_alert_mechanism('message_reminders', true);
  sent := 0;
  for i in 1..4 loop
    sent := sent + public.run_message_reminder_dispatch(slots[i] + interval '5 minutes');
  end loop;
  assert sent = 4, format('enviados=%s franjas=%s', sent, slots);
  assert (
    select count(*) from public.notifications
    where user_id = retailer and type = 'recordatorio_mensaje'
  ) = 4, 'cuatro avisos';
  assert (
    select status from public.message_reminder_cycles where id = note
  ) = 'agotado', 'ciclo agotado';
  assert public.run_message_reminder_dispatch(slots[4] + interval '1 day') = 0, 'sin quinto aviso';
  assert (select count(*) from public.transaction_requests where status = 'pendiente') = orders_before, 'pedidos';
  assert (select count(*) from public.transaction_request_messages) = messages_before, 'mensajes de pedido';
  assert (select count(*) from public.direct_admin_messages) = direct_before, 'mensajes privados';
  assert (
    select count(*) from public.notifications
    where user_id = retailer and type = 'recordatorio_mensaje' and related_id like 'pedido:%'
  ) = 4, 'un hilo';

  perform set_config('request.jwt.claim.role', '', true);
  perform set_config('request.jwt.claim.sub', retailer::text, true);
  assert public.count_order_badge('aliado') >= 0;
  perform public.note_message_attention('foco');
end
$$;

rollback;
