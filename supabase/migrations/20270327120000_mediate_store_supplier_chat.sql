-- Intermediación: sin chat abierto minorista ↔ mayorista en vitrina.
-- Los hilos históricos quedan en solo lectura; consultas nuevas van por Direct Admin.

create or replace function public.open_store_supplier_thread (p_importador_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception
    'Las consultas de catálogo ahora las gestiona B2B Conecta. Escribe a Administración.';
end;
$$;

revoke all on function public.open_store_supplier_thread (uuid) from public;
grant execute on function public.open_store_supplier_thread (uuid) to authenticated;

comment on function public.open_store_supplier_thread (uuid) is
  'Deprecado: intermediación. Lanza error; usar chat privado con Administración.';

-- Bloquea mensajes nuevos (legado: SELECT sigue permitido).
drop policy if exists store_supplier_messages_insert on public.store_supplier_messages;

create or replace function public.mc_guard_store_supplier_message_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception
    'Chat de vitrina en solo lectura. Las consultas nuevas van por B2B Conecta.';
end;
$$;

drop trigger if exists trg_mc_guard_store_supplier_message_insert
  on public.store_supplier_messages;

create trigger trg_mc_guard_store_supplier_message_insert
before insert on public.store_supplier_messages
for each row
execute function public.mc_guard_store_supplier_message_insert ();

-- Deja de notificar al otro rol (marketplace).
create or replace function public.mc_notify_store_supplier_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  return new;
end;
$$;

comment on table public.store_supplier_threads is
  'Legado: hilos tienda↔proveedor en solo lectura. Consultas nuevas → Direct Admin.';
