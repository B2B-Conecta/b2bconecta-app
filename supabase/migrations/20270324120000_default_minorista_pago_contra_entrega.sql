-- Pedidos intermediados: cobro al minorista por defecto = contra entrega.
-- Admin puede cambiar a «anticipado» por pedido/proveedor.

-- Default de columna para inserts nuevos.
alter table public.transaction_requests
  alter column minorista_pago_condicion set default 'contra_entrega';

comment on column public.transaction_requests.minorista_pago_condicion is
  'Condición de cobro a la tienda: anticipado | contra_entrega. Default intermediado: contra_entrega.';

-- Backfill: null → contra_entrega (pedidos sin condición explícita).
update public.transaction_requests
set
  minorista_pago_condicion = 'contra_entrega',
  minorista_pago_condicion_at = coalesce (minorista_pago_condicion_at, now ()),
  updated_at = now ()
where minorista_pago_condicion is null;

-- Garantiza default en INSERT si el cliente omite la columna.
create or replace function public.tr_default_minorista_pago_contra_entrega ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.minorista_pago_condicion is null
     or btrim (new.minorista_pago_condicion) = '' then
    new.minorista_pago_condicion := 'contra_entrega';
    new.minorista_pago_condicion_at := coalesce (new.minorista_pago_condicion_at, now ());
  end if;
  return new;
end;
$$;

drop trigger if exists tr_default_minorista_pago_contra_entrega
  on public.transaction_requests;

create trigger tr_default_minorista_pago_contra_entrega
before insert on public.transaction_requests
for each row
execute function public.tr_default_minorista_pago_contra_entrega ();

-- Al adjuntar factura del proveedor por primera vez, si aún no hay condición, COD.
create or replace function public.tr_factura_proveedor_default_cod ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if (old.proveedor_factura_storage_path is null
      or btrim (old.proveedor_factura_storage_path) = '')
     and new.proveedor_factura_storage_path is not null
     and btrim (new.proveedor_factura_storage_path) <> ''
     and (new.minorista_pago_condicion is null
          or btrim (new.minorista_pago_condicion) = '') then
    new.minorista_pago_condicion := 'contra_entrega';
    new.minorista_pago_condicion_at := coalesce (new.minorista_pago_condicion_at, now ());
    if new.minorista_pago_condicion_nota is null
       or btrim (new.minorista_pago_condicion_nota) = '' then
      new.minorista_pago_condicion_nota :=
        'Cobro contra entrega (default al registrar factura B2B).';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists tr_factura_proveedor_default_cod on public.transaction_requests;

create trigger tr_factura_proveedor_default_cod
before update of proveedor_factura_storage_path on public.transaction_requests
for each row
execute function public.tr_factura_proveedor_default_cod ();

notify pgrst, 'reload schema';
