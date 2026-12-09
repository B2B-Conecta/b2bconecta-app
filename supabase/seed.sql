-- =============================================================================
-- MotoConecta — datos de desarrollo (seed)
-- =============================================================================
-- Requisito: migraciones aplicadas (E1.1 catalog_boost, C4 ratings, bucket_v2, dimensiones rolling).
--
-- Carga:
--   supabase db query --linked -f supabase/seed.sql
--
-- Solo datos de pago importadores (sin re-seed):
--   supabase db query --linked -f supabase/scripts/patch_importer_pago_demo.sql
--
-- Contraseñas seed (solo desarrollo):
--   admin*@motoconecta.seed      → admin123
--   owner@motoconecta.seed       → admin123
--   importador*@motoconecta.seed → importador123
--   aliado*@motoconecta.seed     → aliado123
--
-- Incluye: 15 importadores (2 × 15 SKU + 10 × 5 SKU; 13–15 catálogo vacío para carga masiva),
-- datos de pago demo por método (Zelle, Pago Móvil, USDT, transferencia, efectivo),
-- 3 aliados (solo aliado1 con pedidos demo), 3 admins (incluye owner local),
-- pedidos entregados con pago aprobado + método de pago y comprobante,
-- valoraciones bucket_v2 de demo (admin / reputación importador) y
-- E3 tramos comisión: importador11 ≈ 4 500 USD/mes (5 %), importador12 ≈ 10 500 USD/mes (3 %).
--
-- Catálogo enriquecido (final del archivo / seed_enrich_catalog.sql):
--   · importador1: descripciones, custom_fields, ofertas, garantía, fotos propias
--   · variantes: Aceite 1L/4L, Pastillas Del/Tras, Bujía Iridium/Estándar
--   · resto de importadores: foto por categoría (Frenos / Motor / Transmisión)
--
-- Flujo recomendado (re-carga limpia en DEV):
--   bash scripts/upload_seed_product_images.sh staging
--   supabase link --project-ref kdrccmqcrruixuworlmz
--   supabase db query --linked -f supabase/scripts/clean_database_for_seed.sql
--   supabase db query --linked -f supabase/seed.sql
--   # o solo enrichment si el seed base ya está:
--   # supabase db query --linked -f supabase/scripts/seed_enrich_catalog.sql
--
-- Solo vaciar pedidos (conserva usuarios/catálogo):
--   supabase/scripts/reset_operational_data.sql
--   supabase/scripts/seed_catalog_stock.sql
--
-- Cuentas:
--   importador1@motoconecta.seed … importador15@motoconecta.seed
--   importador13–15: sin productos (plantilla carga masiva)
--   aliado1@motoconecta.seed … aliado3@motoconecta.seed (solo aliado1 con pedidos)
--   admin@motoconecta.seed, admin2@motoconecta.seed
--   owner@motoconecta.seed → pestaña Cuentas (super user local)
--
-- Contraseñas: admin123 | importador123 | aliado123 (según prefijo del email)
-- =============================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- Limpieza re-seed (usuarios @motoconecta.seed + catálogo + pedidos demo)
-- En remoto/PRODUCTION preferir antes: scripts/clean_database_for_seed.sql
-- ---------------------------------------------------------------------------
delete from public.order_ratings
where importador_id::text like 'c100000%'
   or aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid;

delete from public.aliado_pago_pendiente_reminder_sent
where aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid;

delete from public.sla_importer_pending_alert_sent
where importador_id::text like 'c100000%';

update public.transaction_requests
set commission_settlement_id = null
where importador_id::text like 'c100000%'
   or aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid;

delete from public.commission_settlements
where importador_id::text like 'c100000%';

delete from public.transaction_requests
where aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
   or importador_id in (
     'c1000001-0000-4000-8000-000000000001'::uuid,
     'c1000002-0000-4000-8000-000000000001'::uuid,
     'c1000003-0000-4000-8000-000000000001'::uuid,
     'c1000004-0000-4000-8000-000000000001'::uuid,
     'c1000005-0000-4000-8000-000000000001'::uuid,
     'c1000006-0000-4000-8000-000000000001'::uuid,
     'c1000007-0000-4000-8000-000000000001'::uuid,
     'c1000008-0000-4000-8000-000000000001'::uuid,
     'c1000009-0000-4000-8000-000000000001'::uuid,
     'c100000a-0000-4000-8000-000000000001'::uuid,
     'c100000b-0000-4000-8000-000000000001'::uuid,
     'c100000c-0000-4000-8000-000000000001'::uuid,
     'c100000d-0000-4000-8000-000000000001'::uuid,
     'c100000e-0000-4000-8000-000000000001'::uuid,
     'c100000f-0000-4000-8000-000000000001'::uuid
   );

delete from public.notifications
where user_id in (
  select id
  from auth.users
  where email like '%@motoconecta.seed'
);

delete from public.products
where owner_id in (
  'c1000001-0000-4000-8000-000000000001'::uuid,
  'c1000002-0000-4000-8000-000000000001'::uuid,
  'c1000003-0000-4000-8000-000000000001'::uuid,
  'c1000004-0000-4000-8000-000000000001'::uuid,
  'c1000005-0000-4000-8000-000000000001'::uuid,
  'c1000006-0000-4000-8000-000000000001'::uuid,
  'c1000007-0000-4000-8000-000000000001'::uuid,
  'c1000008-0000-4000-8000-000000000001'::uuid,
  'c1000009-0000-4000-8000-000000000001'::uuid,
  'c100000a-0000-4000-8000-000000000001'::uuid,
  'c100000b-0000-4000-8000-000000000001'::uuid,
  'c100000c-0000-4000-8000-000000000001'::uuid,
  'c100000d-0000-4000-8000-000000000001'::uuid,
  'c100000e-0000-4000-8000-000000000001'::uuid,
  'c100000f-0000-4000-8000-000000000001'::uuid
);

delete from public.profiles
where id in (
  'c1000001-0000-4000-8000-000000000001'::uuid,
  'c1000002-0000-4000-8000-000000000001'::uuid,
  'c1000003-0000-4000-8000-000000000001'::uuid,
  'c1000004-0000-4000-8000-000000000001'::uuid,
  'c1000005-0000-4000-8000-000000000001'::uuid,
  'c1000006-0000-4000-8000-000000000001'::uuid,
  'c1000007-0000-4000-8000-000000000001'::uuid,
  'c1000008-0000-4000-8000-000000000001'::uuid,
  'c1000009-0000-4000-8000-000000000001'::uuid,
  'c100000a-0000-4000-8000-000000000001'::uuid,
  'c100000b-0000-4000-8000-000000000001'::uuid,
  'c100000c-0000-4000-8000-000000000001'::uuid,
  'c2000001-0000-4000-8000-000000000001'::uuid,
  'c2000002-0000-4000-8000-000000000001'::uuid,
  'c2000003-0000-4000-8000-000000000001'::uuid,
  'c3000001-0000-4000-8000-000000000001'::uuid,
  'c3000002-0000-4000-8000-000000000001'::uuid,
  'c3000003-0000-4000-8000-000000000001'::uuid
);

delete from auth.identities
where user_id in (select id from auth.users where email like '%@motoconecta.seed');

delete from auth.users
where email like '%@motoconecta.seed';

-- ---------------------------------------------------------------------------
-- auth.users + identities (15 importadores, 3 aliados, 2 admins)
-- ---------------------------------------------------------------------------
with inst as (
  select coalesce(
    (select id from auth.instances limit 1),
    '00000000-0000-0000-0000-000000000000'::uuid
  ) as instance_id
),
seed_users (id, email) as (
  values
    ('c1000001-0000-4000-8000-000000000001'::uuid, 'importador1@motoconecta.seed'),
    ('c1000002-0000-4000-8000-000000000001'::uuid, 'importador2@motoconecta.seed'),
    ('c1000003-0000-4000-8000-000000000001'::uuid, 'importador3@motoconecta.seed'),
    ('c1000004-0000-4000-8000-000000000001'::uuid, 'importador4@motoconecta.seed'),
    ('c1000005-0000-4000-8000-000000000001'::uuid, 'importador5@motoconecta.seed'),
    ('c1000006-0000-4000-8000-000000000001'::uuid, 'importador6@motoconecta.seed'),
    ('c1000007-0000-4000-8000-000000000001'::uuid, 'importador7@motoconecta.seed'),
    ('c1000008-0000-4000-8000-000000000001'::uuid, 'importador8@motoconecta.seed'),
    ('c1000009-0000-4000-8000-000000000001'::uuid, 'importador9@motoconecta.seed'),
    ('c100000a-0000-4000-8000-000000000001'::uuid, 'importador10@motoconecta.seed'),
    ('c100000b-0000-4000-8000-000000000001'::uuid, 'importador11@motoconecta.seed'),
    ('c100000c-0000-4000-8000-000000000001'::uuid, 'importador12@motoconecta.seed'),
    ('c100000d-0000-4000-8000-000000000001'::uuid, 'importador13@motoconecta.seed'),
    ('c100000e-0000-4000-8000-000000000001'::uuid, 'importador14@motoconecta.seed'),
    ('c100000f-0000-4000-8000-000000000001'::uuid, 'importador15@motoconecta.seed'),
    ('c2000001-0000-4000-8000-000000000001'::uuid, 'aliado1@motoconecta.seed'),
    ('c2000002-0000-4000-8000-000000000001'::uuid, 'aliado2@motoconecta.seed'),
    ('c2000003-0000-4000-8000-000000000001'::uuid, 'aliado3@motoconecta.seed'),
    ('c3000001-0000-4000-8000-000000000001'::uuid, 'admin@motoconecta.seed'),
    ('c3000002-0000-4000-8000-000000000001'::uuid, 'admin2@motoconecta.seed'),
    ('c3000003-0000-4000-8000-000000000001'::uuid, 'owner@motoconecta.seed')
)
insert into auth.users (
  instance_id,
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at,
  confirmation_token,
  email_change,
  email_change_token_new,
  recovery_token
)
select
  inst.instance_id,
  s.id,
  'authenticated',
  'authenticated',
  s.email,
  case
    when s.email like 'admin%@motoconecta.seed'
      or s.email = 'owner@motoconecta.seed'
      then extensions.crypt('admin123', extensions.gen_salt('bf'))
    when s.email like 'importador%@motoconecta.seed'
      then extensions.crypt('importador123', extensions.gen_salt('bf'))
    when s.email like 'aliado%@motoconecta.seed'
      then extensions.crypt('aliado123', extensions.gen_salt('bf'))
    else extensions.crypt('seed123', extensions.gen_salt('bf'))
  end,
  now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  '{}'::jsonb,
  now(),
  now(),
  '',
  '',
  '',
  ''
from inst
cross join seed_users s;

insert into auth.identities (
  id,
  user_id,
  identity_data,
  provider,
  provider_id,
  last_sign_in_at,
  created_at,
  updated_at
)
select
  gen_random_uuid(),
  s.id,
  jsonb_build_object(
    'sub', s.id::text,
    'email', s.email,
    'email_verified', true,
    'phone_verified', false
  ),
  'email',
  s.email,
  now(),
  now(),
  now()
from (
  values
    ('c1000001-0000-4000-8000-000000000001'::uuid, 'importador1@motoconecta.seed'),
    ('c1000002-0000-4000-8000-000000000001'::uuid, 'importador2@motoconecta.seed'),
    ('c1000003-0000-4000-8000-000000000001'::uuid, 'importador3@motoconecta.seed'),
    ('c1000004-0000-4000-8000-000000000001'::uuid, 'importador4@motoconecta.seed'),
    ('c1000005-0000-4000-8000-000000000001'::uuid, 'importador5@motoconecta.seed'),
    ('c1000006-0000-4000-8000-000000000001'::uuid, 'importador6@motoconecta.seed'),
    ('c1000007-0000-4000-8000-000000000001'::uuid, 'importador7@motoconecta.seed'),
    ('c1000008-0000-4000-8000-000000000001'::uuid, 'importador8@motoconecta.seed'),
    ('c1000009-0000-4000-8000-000000000001'::uuid, 'importador9@motoconecta.seed'),
    ('c100000a-0000-4000-8000-000000000001'::uuid, 'importador10@motoconecta.seed'),
    ('c100000b-0000-4000-8000-000000000001'::uuid, 'importador11@motoconecta.seed'),
    ('c100000c-0000-4000-8000-000000000001'::uuid, 'importador12@motoconecta.seed'),
    ('c100000d-0000-4000-8000-000000000001'::uuid, 'importador13@motoconecta.seed'),
    ('c100000e-0000-4000-8000-000000000001'::uuid, 'importador14@motoconecta.seed'), 
    ('c100000f-0000-4000-8000-000000000001'::uuid, 'importador15@motoconecta.seed'),
    ('c2000001-0000-4000-8000-000000000001'::uuid, 'aliado1@motoconecta.seed'),
    ('c2000002-0000-4000-8000-000000000001'::uuid, 'aliado2@motoconecta.seed'),
    ('c2000003-0000-4000-8000-000000000001'::uuid, 'aliado3@motoconecta.seed'),
    ('c3000001-0000-4000-8000-000000000001'::uuid, 'admin@motoconecta.seed'),
    ('c3000002-0000-4000-8000-000000000001'::uuid, 'admin2@motoconecta.seed'),
    ('c3000003-0000-4000-8000-000000000001'::uuid, 'owner@motoconecta.seed')
) as s(id, email)
where exists (select 1 from auth.users u where u.id = s.id)
  and not exists (
    select 1 from auth.identities i
    where i.user_id = s.id and i.provider = 'email'
  );

-- ---------------------------------------------------------------------------
-- Perfiles
-- ---------------------------------------------------------------------------
-- El guard de privilegios bloquea INSERT de administrador y auto-aprobación
-- sin b2b.profile_privilege_ok (set_config local a la transacción del DO).
do $seed_profiles$
begin
  perform public._allow_profile_privilege ();

  insert into public.profiles (
  id,
  business_name,
  rif,
  role,
  phone,
  logo_storage_path,
  estado,
  ciudad,
  direccion,
  fiscal_maps_url,
  latitude,
  longitude,
  rating_avg_received,
  rating_count_received,
  created_at
)
values
  (
    'c1000001-0000-4000-8000-000000000001',
    'Repuestos Delta Caracas C.A.',
    'J-401234567',
    'importador',
    '+58 424-1000001',
    null,
    'Distrito Capital',
    'Caracas',
    'Torre Empresarial Delta, Av. Francisco de Miranda, piso 4 ofic. 4-B, Urb. Los Palos Grandes, Caracas 1060 (referencia fiscal / almacén).',
    'https://www.google.com/maps?q=10.4969,-66.8488',
    10.4969,
    -66.8488,
    4.60,
    18,
    now()
  ),
  (
    'c1000002-0000-4000-8000-000000000001',
    'Distribuidora Omega Maracay C.A.',
    'J-402345678',
    'importador',
    '+58 424-1000002',
    null,
    'Aragua',
    'Maracay',
    'Av. Bolívar Norte, galpón 7, zona industrial San Jacinto (referencia fiscal / almacén).',
    'https://www.google.com/maps?q=10.2442,-67.6061',
    10.2442,
    -67.6061,
    4.40,
    12,
    now()
  ),
  (
    'c1000003-0000-4000-8000-000000000001',
    'Motopartes Los Teques 2020 C.A.',
    'J-403456789',
    'importador',
    '+58 424-1000003',
    null,
    'Miranda',
    'Los Teques',
    'Av. Principal de Los Teques, galpón 2.',
    'https://www.google.com/maps?q=10.3440,-67.0430',
    10.3440,
    -67.0430,
    4.80,
    40,
    now()
  ),
  (
    'c1000004-0000-4000-8000-000000000001',
    'Importadora Valencia Motor C.A.',
    'J-404567890',
    'importador',
    '+58 424-1000004',
    null,
    'Carabobo',
    'Valencia',
    'Zona industrial Norte, nave 12.',
    'https://www.google.com/maps?q=10.1620,-68.0070',
    10.1620,
    -68.0070,
    4.70,
    28,
    now()
  ),
  (
    'c1000005-0000-4000-8000-000000000001',
    'Barquisimeto Repuestos Biker C.A.',
    'J-405678901',
    'importador',
    '+58 424-1000005',
    null,
    'Lara',
    'Barquisimeto',
    'Av. Rotaria, sector industrial.',
    'https://www.google.com/maps?q=10.0640,-69.3570',
    10.0640,
    -69.3570,
    4.50,
    15,
    now()
  ),
  (
    'c1000006-0000-4000-8000-000000000001',
    'Zulia Cadena y Freno C.A.',
    'J-406789012',
    'importador',
    '+58 424-1000006',
    null,
    'Zulia',
    'Maracaibo',
    'Circunvalación 2, local 8.',
    'https://www.google.com/maps?q=10.6660,-71.6120',
    10.6660,
    -71.6120,
    4.30,
    9,
    now()
  ),
  (
    'c1000007-0000-4000-8000-000000000001',
    'Oriente Eléctrica Moto C.A.',
    'J-407890123',
    'importador',
    '+58 424-1000007',
    null,
    'Anzoátegui',
    'Barcelona',
    'Av. El Ejército, bodega 3.',
    'https://www.google.com/maps?q=10.1360,-64.6860',
    10.1360,
    -64.6860,
    4.20,
    6,
    now()
  ),
  (
    'c1000008-0000-4000-8000-000000000001',
    'Guayana Lubricantes y Filtros C.A.',
    'J-408901234',
    'importador',
    '+58 424-1000008',
    null,
    'Bolívar',
    'Ciudad Guayana',
    'Av. Atlántico, sector industrial.',
    'https://www.google.com/maps?q=8.3500,-62.6300',
    8.3500,
    -62.6300,
    4.10,
    4,
    now()
  ),
  (
    'c1000009-0000-4000-8000-000000000001',
    'Andes Transmisión San Cristóbal C.A.',
    'J-409012345',
    'importador',
    '+58 424-1000009',
    null,
    'Táchira',
    'San Cristóbal',
    'Carretera Panamericana, galpón 5.',
    'https://www.google.com/maps?q=7.7660,-72.2250',
    7.7660,
    -72.2250,
    3.90,
    2,
    now()
  ),
  (
    'c100000a-0000-4000-8000-000000000001',
    'Maturín Motos Arranque S.R.L.',
    'J-410123456',
    'importador',
    '+58 424-1000010',
    null,
    'Monagas',
    'Maturín',
    'Av. Alirio Ugarte Pelayo, local 1.',
    'https://www.google.com/maps?q=9.7460,-63.1830',
    9.7460,
    -63.1830,
    4.00,
    1,
    now()
  ),
  (
    'c100000b-0000-4000-8000-000000000001',
    'Accesorios Punto Fijo C.A.',
    'J-411234567',
    'importador',
    '+58 424-1000011',
    null,
    'Falcón',
    'Punto Fijo',
    'Av. José Silva Bautista, bodega 2.',
    'https://www.google.com/maps?q=11.6910,-70.1990',
    11.6910,
    -70.1990,
    null,
    0,
    now()
  ),
  (
    'c100000c-0000-4000-8000-000000000001',
    'Margarita Moto Base C.A.',
    'J-412345678',
    'importador',
    '+58 424-1000012',
    null,
    'Nueva Esparta',
    'Porlamar',
    'Av. 4 de Mayo, sector comercial.',
    'https://www.google.com/maps?q=10.9570,-63.8700',
    10.9570,
    -63.8700,
    null,
    0,
    now()
  ),
  (
    'c2000001-0000-4000-8000-000000000001',
    'Taller Moto Ruices C.A.',
    'J-501234567',
    'aliado',
    '+58 414-2000001',
    null,
    'Miranda',
    'Caracas',
    'Av. Francisco de Miranda, Los Ruices, local 14 (frente estación), sector fiscal Caracas 1070.',
    'https://www.google.com/maps?q=10.4289,-66.8092',
    10.4289,
    -66.8092,
    null,
    0,
    now()
  ),
  (
    'c3000001-0000-4000-8000-000000000001',
    'MotoLink Operaciones C.A.',
    'J-300123456',
    'administrador',
    '+58 212-3000001',
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    0,
    now()
  ),
  (
    'c100000d-0000-4000-8000-000000000001',
    'Cúcuta Motopartes Limpia C.A.',
    'J-413456789',
    'importador',
    '+58 424-1000013',
    null,
    'Táchira',
    'San Cristóbal',
    'Av. Universidad, galpón 1 (catálogo vacío; carga masiva desde plantilla).',
    'https://www.google.com/maps?q=7.7660,-72.2250',
    7.7660,
    -72.2250,
    null,
    0,
    now()
  ),
  (
    'c100000e-0000-4000-8000-000000000001',
    'Trujillo Cadena Express C.A.',
    'J-414567890',
    'importador',
    '+58 424-1000014',
    null,
    'Trujillo',
    'Valera',
    'Zona industrial Los Apamates, nave 4 (catálogo vacío; carga masiva).',
    'https://www.google.com/maps?q=9.3170,-70.6040',
    9.3170,
    -70.6040,
    null,
    0,
    now()
  ),
  (
    'c100000f-0000-4000-8000-000000000001',
    'Puerto Ordaz Lubricantes C.A.',
    'J-415678901',
    'importador',
    '+58 424-1000015',
    null,
    'Bolívar',
    'Puerto Ordaz',
    'Av. Venezuela, sector industrial (catálogo vacío; carga masiva).',
    'https://www.google.com/maps?q=8.2890,-62.7300',
    8.2890,
    -62.7300,
    null,
    0,
    now()
  ),
  (
    'c2000002-0000-4000-8000-000000000001',
    'Taller Moto La California C.A.',
    'J-502345678',
    'aliado',
    '+58 414-2000002',
    null,
    'Miranda',
    'Caracas',
    'Av. Francisco de Miranda, La California, local 3 (sin pedidos demo).',
    'https://www.google.com/maps?q=10.4750,-66.8350',
    10.4750,
    -66.8350,
    null,
    0,
    now()
  ),
  (
    'c2000003-0000-4000-8000-000000000001',
    'Servicio Biker El Hatillo C.A.',
    'J-503456789',
    'aliado',
    '+58 414-2000003',
    null,
    'Miranda',
    'El Hatillo',
    'Calle principal El Hatillo, local 7 (sin pedidos demo).',
    'https://www.google.com/maps?q=10.4250,-66.8250',
    10.4250,
    -66.8250,
    null,
    0,
    now()
  ),
  (
    'c3000002-0000-4000-8000-000000000001',
    'MotoLink Soporte Operaciones C.A.',
    'J-300234567',
    'administrador',
    '+58 212-3000002',
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    0,
    now()
  ),
  (
    'c3000003-0000-4000-8000-000000000001',
    'B2B Conecta Owner',
    'J-300000000',
    'administrador',
    '+58 212-3000000',
    null,
    'Distrito Capital',
    'Caracas',
    'Oficina B2B Conecta (cuenta owner local).',
    null,
    null,
    null,
    null,
    0,
    now()
  )
on conflict (id) do update set
  business_name = excluded.business_name,
  rif = excluded.rif,
  role = excluded.role,
  phone = excluded.phone,
  logo_storage_path = excluded.logo_storage_path,
  estado = excluded.estado,
  ciudad = excluded.ciudad,
  direccion = excluded.direccion,
  fiscal_maps_url = excluded.fiscal_maps_url,
  latitude = excluded.latitude,
  longitude = excluded.longitude,
  rating_avg_received = excluded.rating_avg_received,
  rating_count_received = excluded.rating_count_received;
end;
$seed_profiles$;

-- Seed: cuentas demo con acceso activo (gate aliado Fase 1).
do $seed_access$
begin
  perform public._allow_profile_privilege ();
  update public.profiles
  set
    account_access_status = 'active',
    kyc_status = coalesce(kyc_status, 'aprobado'),
    terms_accepted_at = coalesce(terms_accepted_at, now()),
    -- Debe coincidir con TermsConfig.currentVersion para evitar re-onboarding en demos.
    terms_version = '2026-06-13'
  where role in ('importador', 'administrador', 'aliado');
end;
$seed_access$;

-- Owner local (pestaña Cuentas). No pisa a gimenopueyo si el seed corre en DEV.
do $owner$
begin
  perform public._allow_profile_privilege ();
  update public.profiles
  set is_owner = true
  where id = 'c3000003-0000-4000-8000-000000000001'
    and not exists (
      select 1
      from public.profiles p
      where p.is_owner
        and p.id is distinct from 'c3000003-0000-4000-8000-000000000001'
    );
end;
$owner$;

-- Demo E2.1: ventana rolling = histórico mientras no hay order_ratings en seed.
update public.profiles
set
  rating_avg_received_rolling100 = rating_avg_received,
  rating_count_received_rolling100 = rating_count_received
where rating_avg_received is not null;

-- Importadores demo: métodos aceptados + datos de cuenta (visible al aliado al pagar).
-- Requiere migración 20260805120000_importer_pago_metodo_instrucciones.sql
update public.profiles p
set
  accepted_pago_metodos = array[
    'zelle_divisas',
    'pago_movil',
    'usdt',
    'transferencia',
    'efectivo'
  ]::text[],
  pago_metodo_instrucciones = jsonb_build_object(
    'zelle_divisas',
      format(
        E'Email Zelle: importador%s@zelle.demo\nTitular: %s\nBanco emisor (opcional): Bank of America',
        regexp_replace(coalesce(p.phone, ''), '.*-', ''),
        coalesce(p.business_name, 'Importador demo')
      ),
    'pago_movil',
      format(
        E'Banco: Banco de Venezuela\nTeléfono: %s\nCédula/RIF del titular: %s\nTitular: %s',
        coalesce(p.phone, '0414-0000000'),
        coalesce(p.rif, 'J-000000000'),
        coalesce(p.business_name, 'Importador demo')
      ),
    'transferencia',
      format(
        E'Banco: Banco Mercantil\nTipo de cuenta: Corriente\nNúmero: 0105-%s-01-1234567890\nTitular: %s\nRIF: %s',
        lpad(right(regexp_replace(coalesce(p.phone, ''), '\D', '', 'g'), 4), 4, '0'),
        coalesce(p.business_name, 'Importador demo'),
        coalesce(p.rif, 'J-000000000')
      ),
    'usdt',
      format(
        E'Red: TRC20\nWallet: T%sDemoWallet%s\nTitular: %s\nNota: Enviar solo USDT por TRC20',
        upper(regexp_replace(coalesce(p.rif, 'J000000000'), '[^A-Z0-9]', '', 'g')),
        regexp_replace(coalesce(p.phone, ''), '.*-', ''),
        coalesce(p.business_name, 'Importador demo')
      ),
    'efectivo',
      format(
        E'Entrega en almacén: %s, %s\nHorario: Lun–Vie 8:00 am – 4:00 pm\nContacto: %s · %s',
        coalesce(p.ciudad, 'Ciudad'),
        coalesce(p.direccion, 'Dirección fiscal del importador'),
        coalesce(p.business_name, 'Importador demo'),
        coalesce(p.phone, '0414-0000000')
      )
  )
where p.role = 'importador';

-- ---------------------------------------------------------------------------
-- Catálogo: importador1/2 → 15 SKU; importador3–12 → 5 SKU; importador13–15 → vacío (plantilla Excel)
-- ---------------------------------------------------------------------------
insert into public.products (
  id,
  owner_id,
  name,
  description,
  compatibility,
  sku,
  category,
  price_usd,
  stock,
  is_active
)
values
  ('d1000001-0000-4000-8000-000000000001', 'c1000001-0000-4000-8000-000000000001', 'Kit embrague completo 125 cc', 'Juego disco, campana y resortes.', 'Honda CG 125 / Titan 150 / Wave 110', 'DELTA-EMB-125', 'Transmisión', 45.0000, 120, true),
  ('d1000001-0000-4000-8000-000000000002', 'c1000001-0000-4000-8000-000000000001', 'Cadena DID 428 × 118 eslabones', 'Cadena reforzada con retenes.', 'Empire Keeway Aragua 110–150 cc', 'DID-428-118', 'Transmisión', 32.0000, 200, true),
  ('d1000001-0000-4000-8000-000000000003', 'c1000001-0000-4000-8000-000000000001', 'Pastillas freno delantero Ferodo', 'Compuesto orgánico.', 'Yamaha YBR 125 / Crypton', 'FERODO-FP187', 'Frenos', 18.0000, 85, true),
  ('d1000001-0000-4000-8000-000000000004', 'c1000001-0000-4000-8000-000000000001', 'Disco freno delantero 245 mm', 'Acero inoxidable.', 'Suzuki GN 125 / Haojue 150', 'EBC-MD2001', 'Frenos', 52.0000, 40, true),
  ('d1000001-0000-4000-8000-000000000005', 'c1000001-0000-4000-8000-000000000001', 'Cable acelerador 1.20 m', 'Nylon interior.', 'Universal 125–150 cc', 'ALL-BAL-120', 'Transmisión', 6.0000, 150, true),
  ('d1000001-0000-4000-8000-000000000006', 'c1000001-0000-4000-8000-000000000001', 'Cable embrague reforzado', 'Recubierto teflón.', 'Universal 125–150 cc', 'ALL-CLU-120', 'Transmisión', 8.0000, 130, true),
  ('d1000001-0000-4000-8000-000000000007', 'c1000001-0000-4000-8000-000000000001', 'Aceite Mobil 4T 20W50 1 L', 'Sintético API SL.', '4T 125–200 cc', 'MOB-4T-20W50-1L', 'Motor', 8.5000, 280, true),
  ('d1000001-0000-4000-8000-000000000008', 'c1000001-0000-4000-8000-000000000001', 'Bujía NGK Iridium CR7HSA', 'Encendido estable.', 'Honda Wave / Biz 125', 'NGK-CR7HSA', 'Motor', 5.2000, 320, true),
  ('d1000001-0000-4000-8000-000000000009', 'c1000001-0000-4000-8000-000000000001', 'Filtro aire espuma K&N', 'Lavable.', 'CG 125 / Titan', 'K&N-RC-1200', 'Transmisión', 12.0000, 140, true),
  ('d1000001-0000-4000-8000-000000000010', 'c1000001-0000-4000-8000-000000000001', 'Batería Yuasa 12N9-BS gel', 'Sellada.', '125–150 cc estándar', 'YUASA-12N9-BS', 'Motor', 62.0000, 35, true),
  ('d1000001-0000-4000-8000-000000000011', 'c1000001-0000-4000-8000-000000000001', 'Bobina CDI 2 pin', 'Alta tensión.', 'CG 125 / Yamaha 125', 'NGK-COP-2P', 'Motor', 5.2000, 70, true),
  ('d1000001-0000-4000-8000-000000000012', 'c1000001-0000-4000-8000-000000000001', 'Regulador 12 V 8 cables', 'Con tierra.', 'Universal chino 125–150', 'REG-12V-8C', 'Motor', 19.0000, 60, true),
  ('d1000001-0000-4000-8000-000000000013', 'c1000001-0000-4000-8000-000000000001', 'Amortiguador trasero 325 mm', '5 posiciones.', 'Underbone 125–150', 'YSS-325-ADJ', 'Motor', 88.0000, 22, true),
  ('d1000001-0000-4000-8000-000000000014', 'c1000001-0000-4000-8000-000000000001', 'Kit rodamiento rueda delantera', 'Par sellado.', 'Honda CG / Yamaha YBR', 'SKF-6202-2RS', 'Transmisión', 16.0000, 100, true),
  ('d1000001-0000-4000-8000-000000000015', 'c1000001-0000-4000-8000-000000000001', 'Silenciador 125 cc homologado', 'Acero inox.', 'CG 125 / Empire', 'PRO-EX-125', 'Transmisión', 95.0000, 12, true),
  ('d1000002-0000-4000-8000-000000000001', 'c1000002-0000-4000-8000-000000000001', 'Kit embrague 150 cc reforzado', 'Uso comercial.', 'Bera Sbr 150 / Owen 150', 'OMEGA-EMB-150', 'Transmisión', 45.0000, 120, true),
  ('d1000002-0000-4000-8000-000000000002', 'c1000002-0000-4000-8000-000000000001', 'Cadena RK 520 O-ring 120 eslab.', 'Alta resistencia.', 'TVS Apache 160 / Pulsar 150', 'RK-520-120', 'Transmisión', 35.0000, 200, true),
  ('d1000002-0000-4000-8000-000000000003', 'c1000002-0000-4000-8000-000000000001', 'Pastillas sinterizadas delanteras', 'Brembo compatible.', 'Pulsar 135 / FZ 150', 'BREMBO-SIN-03', 'Frenos', 45.0000, 85, true),
  ('d1000002-0000-4000-8000-000000000004', 'c1000002-0000-4000-8000-000000000001', 'Disco flotante 260 mm', 'Acero flotante.', 'Pulsar 160 / NS 160', 'GALFER-DF260', 'Frenos', 18.0000, 40, true),
  ('d1000002-0000-4000-8000-000000000005', 'c1000002-0000-4000-8000-000000000001', 'Cable acelerador 1.35 m', 'Reforzado.', '150–200 cc', 'ALL-BAL-135', 'Transmisión', 6.0000, 150, true),
  ('d1000002-0000-4000-8000-000000000006', 'c1000002-0000-4000-8000-000000000001', 'Cable embrague teflón', 'Baja fricción.', '150 cc', 'ALL-CLU-TEF', 'Transmisión', 8.0000, 130, true),
  ('d1000002-0000-4000-8000-000000000007', 'c1000002-0000-4000-8000-000000000001', 'Aceite Shell Advance 15W50', 'Semi-sintético 1 L.', '4T 150–200 cc', 'SHELL-15W50-1L', 'Motor', 9.1000, 280, true),
  ('d1000002-0000-4000-8000-000000000008', 'c1000002-0000-4000-8000-000000000001', 'Bujía NGK Platino CR8E', 'Mayor duración.', 'Pulsar / FZ / Gixxer', 'NGK-CR8E', 'Motor', 5.2000, 320, true),
  ('d1000002-0000-4000-8000-000000000009', 'c1000002-0000-4000-8000-000000000001', 'Filtro aire Mann C 14', 'Papel alto flujo.', 'Pulsar 150', 'MANN-C-14', 'Transmisión', 10.5000, 140, true),
  ('d1000002-0000-4000-8000-000000000010', 'c1000002-0000-4000-8000-000000000001', 'Batería Yuasa 12N12-BS AGM', 'Mayor CCA.', '150–180 cc', 'YUASA-12N12', 'Motor', 62.0000, 35, true),
  ('d1000002-0000-4000-8000-000000000011', 'c1000002-0000-4000-8000-000000000001', 'Bobina 3 pin performance', 'CDI racing.', 'Pulsar NS / RS', 'NGK-COP-3P', 'Motor', 5.2000, 70, true),
  ('d1000002-0000-4000-8000-000000000012', 'c1000002-0000-4000-8000-000000000001', 'Rectificador 11 cables', 'Completo.', '150–200 cc', 'REG-12V-11C', 'Motor', 19.0000, 60, true),
  ('d1000002-0000-4000-8000-000000000013', 'c1000002-0000-4000-8000-000000000001', 'Amortiguador gas 330 mm', 'Nitrógeno.', 'Underbone 150', 'YSS-330-GAS', 'Motor', 88.0000, 22, true),
  ('d1000002-0000-4000-8000-000000000014', 'c1000002-0000-4000-8000-000000000001', 'Rodamiento rueda trasera', 'Par 6301.', 'Pulsar / FZ', 'SKF-6301-2RS', 'Transmisión', 16.0000, 100, true),
  ('d1000002-0000-4000-8000-000000000015', 'c1000002-0000-4000-8000-000000000001', 'Escape corto 150 cc', 'Deportivo.', 'Pulsar 150', 'PRO-EX-150', 'Transmisión', 95.0000, 12, true),
  ('d1000003-0000-4000-8000-000000000001', 'c1000003-0000-4000-8000-000000000001', 'Cadena DID 428 estándar', '118 eslabones.', 'CG 125 / Aragua', 'LTEK-DID-428', 'Transmisión', 32.0000, 80, true),
  ('d1000003-0000-4000-8000-000000000002', 'c1000003-0000-4000-8000-000000000001', 'Pastillas Ferodo delanteras', 'Orgánico.', 'YBR 125', 'LTEK-FER-FP', 'Frenos', 18.0000, 90, true),
  ('d1000003-0000-4000-8000-000000000003', 'c1000003-0000-4000-8000-000000000001', 'Aceite Mobil 4T 1 L', '20W50.', '125 cc', 'LTEK-MOB-1L', 'Motor', 8.5000, 120, true),
  ('d1000003-0000-4000-8000-000000000004', 'c1000003-0000-4000-8000-000000000001', 'Bujía NGK CR7HSA', 'Iridium.', 'Wave / Biz', 'LTEK-NGK-7', 'Motor', 5.2000, 150, true),
  ('d1000003-0000-4000-8000-000000000005', 'c1000003-0000-4000-8000-000000000001', 'Filtro espuma K&N', 'Lavable.', 'CG / Titan', 'LTEK-KN-FOAM', 'Transmisión', 9.9000, 100, true),
  ('d1000004-0000-4000-8000-000000000001', 'c1000004-0000-4000-8000-000000000001', 'Cadena RK 520 O-ring', '120 eslabones.', '150–160 cc', 'VAL-RK-520', 'Transmisión', 35.0000, 80, true),
  ('d1000004-0000-4000-8000-000000000002', 'c1000004-0000-4000-8000-000000000001', 'Disco EBC 245 mm', 'Inox.', 'GN 125', 'VAL-EBC-245', 'Frenos', 52.0000, 90, true),
  ('d1000004-0000-4000-8000-000000000003', 'c1000004-0000-4000-8000-000000000001', 'Cable acelerador 1.35 m', 'Universal.', '150 cc', 'VAL-BAL-135', 'Transmisión', 6.0000, 120, true),
  ('d1000004-0000-4000-8000-000000000004', 'c1000004-0000-4000-8000-000000000001', 'Batería 12N9-BS gel', 'Sellada.', '125–150', 'VAL-YUA-12N9', 'Motor', 62.0000, 150, true),
  ('d1000004-0000-4000-8000-000000000005', 'c1000004-0000-4000-8000-000000000001', 'Bobina CDI 2 pin', 'OEM tipo.', 'CG 125', 'VAL-CDI-2P', 'Motor', 12.0000, 100, true),
  ('d1000005-0000-4000-8000-000000000001', 'c1000005-0000-4000-8000-000000000001', 'Kit embrague 125', 'Completo.', 'CG / Empire', 'BAR-EMB-125', 'Transmisión', 45.0000, 80, true),
  ('d1000005-0000-4000-8000-000000000002', 'c1000005-0000-4000-8000-000000000001', 'Pastillas sinterizadas', 'Delantero.', 'Pulsar 135', 'BAR-SIN-PAD', 'Frenos', 12.0000, 90, true),
  ('d1000005-0000-4000-8000-000000000003', 'c1000005-0000-4000-8000-000000000001', 'Aceite Shell 15W50 1 L', 'Semi-sintético.', '150 cc', 'BAR-SHL-15W', 'Transmisión', 12.0000, 120, true),
  ('d1000005-0000-4000-8000-000000000004', 'c1000005-0000-4000-8000-000000000001', 'Regulador 8 cables', '12 V.', '125–150', 'BAR-REG-8C', 'Motor', 19.0000, 150, true),
  ('d1000005-0000-4000-8000-000000000005', 'c1000005-0000-4000-8000-000000000001', 'Rodamiento 6202 2RS', 'Par delantero.', 'CG / YBR', 'BAR-SKF-6202', 'Transmisión', 16.0000, 100, true),
  ('d1000006-0000-4000-8000-000000000001', 'c1000006-0000-4000-8000-000000000001', 'Cadena 520 reforzada', '120 eslab.', '150 cc', 'ZUL-RK-520', 'Transmisión', 35.0000, 80, true),
  ('d1000006-0000-4000-8000-000000000002', 'c1000006-0000-4000-8000-000000000001', 'Pastillas orgánicas Ferodo', 'Delantero.', '125 cc', 'ZUL-FER-ORG', 'Frenos', 18.0000, 90, true),
  ('d1000006-0000-4000-8000-000000000003', 'c1000006-0000-4000-8000-000000000001', 'Aceite mineral 4T 1 L', '20W50.', '125–150', 'ZUL-MIN-1L', 'Motor', 12.0000, 120, true),
  ('d1000006-0000-4000-8000-000000000004', 'c1000006-0000-4000-8000-000000000001', 'Bujía NGK CR7HS', 'Estándar.', 'Universal', 'ZUL-NGK-STD', 'Motor', 5.2000, 150, true),
  ('d1000006-0000-4000-8000-000000000005', 'c1000006-0000-4000-8000-000000000001', 'Filtro aceite Mann', 'Cartucho.', 'CG / Smash', 'ZUL-OIL-FIL', 'Transmisión', 12.0000, 100, true),
  ('d1000007-0000-4000-8000-000000000001', 'c1000007-0000-4000-8000-000000000001', 'Bobina 3 pin', 'Alta tensión.', 'Pulsar', 'ORI-COP-3P', 'Motor', 24.0000, 80, true),
  ('d1000007-0000-4000-8000-000000000002', 'c1000007-0000-4000-8000-000000000001', 'CDI digital', 'Programable.', '150 cc', 'ORI-CDI-DIG', 'Motor', 12.0000, 90, true),
  ('d1000007-0000-4000-8000-000000000003', 'c1000007-0000-4000-8000-000000000001', 'Batería 12N12 AGM', 'Sellada.', '150–180', 'ORI-YUA-12N12', 'Motor', 62.0000, 120, true),
  ('d1000007-0000-4000-8000-000000000004', 'c1000007-0000-4000-8000-000000000001', 'Relé arranque 12 V', '4 patas.', 'Universal', 'ORI-REL-ARR', 'Motor', 12.0000, 150, true),
  ('d1000007-0000-4000-8000-000000000005', 'c1000007-0000-4000-8000-000000000001', 'Kit fusibles moto', '10 piezas.', '12 V', 'ORI-FUS-KIT', 'Motor', 12.0000, 100, true),
  ('d1000008-0000-4000-8000-000000000001', 'c1000008-0000-4000-8000-000000000001', 'Aceite Mobil 20W50 1 L', '4T.', '125–200', 'GUY-MOB-20W50', 'Motor', 8.5000, 80, true),
  ('d1000008-0000-4000-8000-000000000002', 'c1000008-0000-4000-8000-000000000001', 'Filtro aire espuma', 'Lavable.', 'CG', 'GUY-KN-FOAM', 'Motor', 9.9000, 90, true),
  ('d1000008-0000-4000-8000-000000000003', 'c1000008-0000-4000-8000-000000000001', 'Filtro aceite Mann', 'Cartucho.', 'Smash / CG', 'GUY-MANN-OIL', 'Motor', 10.5000, 120, true),
  ('d1000008-0000-4000-8000-000000000004', 'c1000008-0000-4000-8000-000000000001', 'Tapón cárter 14 mm', 'Magnético.', 'Universal', 'GUY-TAP-14', 'Motor', 12.0000, 150, true),
  ('d1000008-0000-4000-8000-000000000005', 'c1000008-0000-4000-8000-000000000001', 'Aditivo 4T 60 ml', 'Anti-desgaste.', '4T', 'GUY-ADD-4T', 'Motor', 12.0000, 100, true),
  ('d1000009-0000-4000-8000-000000000001', 'c1000009-0000-4000-8000-000000000001', 'Piñón 15 dientes', 'Acero.', '428 cadena', 'AND-PIN-15T', 'Transmisión', 12.0000, 80, true),
  ('d1000009-0000-4000-8000-000000000002', 'c1000009-0000-4000-8000-000000000001', 'Corona 38 dientes', 'Acero.', 'CG / YBR', 'AND-COR-38T', 'Transmisión', 12.0000, 90, true),
  ('d1000009-0000-4000-8000-000000000003', 'c1000009-0000-4000-8000-000000000001', 'Cadena 428H reforzada', '110 eslab.', '125 cc', 'AND-CHN-428H', 'Transmisión', 32.0000, 120, true),
  ('d1000009-0000-4000-8000-000000000004', 'c1000009-0000-4000-8000-000000000001', 'Tensor cadena', 'Tornillo.', 'Underbone', 'AND-TEN-110', 'Transmisión', 12.0000, 150, true),
  ('d1000009-0000-4000-8000-000000000005', 'c1000009-0000-4000-8000-000000000001', 'Kit retenes horquilla', '35 mm.', '125 cc', 'AND-RET-KIT', 'Transmisión', 12.0000, 100, true),
  ('d100000a-0000-4000-8000-000000000001', 'c100000a-0000-4000-8000-000000000001', 'Bendix arranque 125', 'OEM tipo.', 'CG / Wave', 'MAT-BEN-125', 'Motor', 12.0000, 80, true),
  ('d100000a-0000-4000-8000-000000000002', 'c100000a-0000-4000-8000-000000000001', 'Solenoide arranque', '12 V.', '125–150', 'MAT-SOL-12V', 'Motor', 12.0000, 90, true),
  ('d100000a-0000-4000-8000-000000000003', 'c100000a-0000-4000-8000-000000000001', 'Motor de arranque', '12 V 0.9 kW.', 'CG 125', 'MAT-STR-MTR', 'Motor', 12.0000, 120, true),
  ('d100000a-0000-4000-8000-000000000004', 'c100000a-0000-4000-8000-000000000001', 'Cable batería 30 cm', 'Par.', 'Universal', 'MAT-CBL-BAT', 'Motor', 12.0000, 150, true),
  ('d100000a-0000-4000-8000-000000000005', 'c100000a-0000-4000-8000-000000000001', 'Porta fusibles inline', 'Con tapa.', '12 V', 'MAT-FUS-HLD', 'Motor', 12.0000, 100, true),
  ('d100000b-0000-4000-8000-000000000001', 'c100000b-0000-4000-8000-000000000001', 'Espejo retrovisor izquierdo', 'Rosca 10 mm.', 'Universal', 'PFJ-MIR-L', 'Accesorios', 12.0000, 80, true),
  ('d100000b-0000-4000-8000-000000000002', 'c100000b-0000-4000-8000-000000000001', 'Manilla freno derecha', 'Aluminio.', '125 cc', 'PFJ-LEV-R', 'Frenos', 12.0000, 90, true),
  ('d100000b-0000-4000-8000-000000000003', 'c100000b-0000-4000-8000-000000000001', 'Grip 22 mm par', 'Goma.', 'Universal', 'PFJ-GRP-22', 'Accesorios', 12.0000, 120, true),
  ('d100000b-0000-4000-8000-000000000004', 'c100000b-0000-4000-8000-000000000001', 'LED stop 12 V', 'Homologado.', '125–150', 'PFJ-LED-STP', 'Accesorios', 12.0000, 150, true),
  ('d100000b-0000-4000-8000-000000000005', 'c100000b-0000-4000-8000-000000000001', 'Tapa tanque gasolina', 'Con llave.', 'CG / Smash', 'PFJ-CAP-GAS', 'Accesorios', 12.0000, 100, true),
  ('d100000c-0000-4000-8000-000000000001', 'c100000c-0000-4000-8000-000000000001', 'Tuerca eje 12 mm', 'Grado 8.', 'Rueda delantera', 'NEM-NUT-12', 'Transmisión', 12.0000, 80, true),
  ('d100000c-0000-4000-8000-000000000002', 'c100000c-0000-4000-8000-000000000001', 'Arandela plana 10 mm', 'Inox ×10.', 'Universal', 'NEM-WSH-10', 'Transmisión', 12.0000, 90, true),
  ('d100000c-0000-4000-8000-000000000003', 'c100000c-0000-4000-8000-000000000001', 'Grasa litio 500 g', 'Multiuso.', 'Rodamientos', 'NEM-GRE-LI', 'Motor', 12.0000, 120, true),
  ('d100000c-0000-4000-8000-000000000004', 'c100000c-0000-4000-8000-000000000001', 'Limpiador cadena 400 ml', 'Aerosol.', '428 / 520', 'NEM-CHN-CLN', 'Transmisión', 12.0000, 150, true),
  ('d100000c-0000-4000-8000-000000000005', 'c100000c-0000-4000-8000-000000000001', 'Kit tornillos M6', '50 pzas.', 'Carrocería', 'NEM-BLT-KIT', 'Transmisión', 12.0000, 100, true)
on conflict (id) do update set
  owner_id = excluded.owner_id,
  name = excluded.name,
  description = excluded.description,
  compatibility = excluded.compatibility,
  sku = excluded.sku,
  category = excluded.category,
  price_usd = excluded.price_usd,
  stock = excluded.stock,
  is_active = excluded.is_active;

-- E4 demo: oferta directa y/o tramos por unidades (importadores 1–12)
with seed_e4_pricing (
  product_id,
  sale_price_usd,
  discount_rules
) as (
  values
    -- importador1 (15 SKU en catálogo; aquí 8 con política comercial)
    (
      'd1000001-0000-4000-8000-000000000001'::uuid,
      41.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3},{"min_units":20,"percent_discount":6}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000002'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5},{"min_units":48,"percent_discount":10}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000003'::uuid,
      15.5000,
      '{"volume_tiers":[{"min_units":10,"percent_discount":8}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000007'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":24,"percent_discount":5},{"min_units":72,"percent_discount":8}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000008'::uuid,
      4.2000,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5},{"min_units":48,"percent_discount":8}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000009'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000011'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":15,"percent_discount":4}]}'::jsonb
    ),
    (
      'd1000001-0000-4000-8000-000000000014'::uuid,
      14.0000,
      '{"volume_tiers":[{"min_units":8,"percent_discount":6}]}'::jsonb
    ),
    -- importador2 (8 productos)
    (
      'd1000002-0000-4000-8000-000000000001'::uuid,
      42.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3},{"min_units":18,"percent_discount":7}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000002'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":5},{"min_units":40,"percent_discount":9}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000003'::uuid,
      40.0000,
      '{"volume_tiers":[{"min_units":8,"percent_discount":7}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000007'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":20,"percent_discount":5},{"min_units":60,"percent_discount":8}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000008'::uuid,
      4.5000,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000009'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":6}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000012'::uuid,
      17.0000,
      '{"volume_tiers":[{"min_units":10,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000002-0000-4000-8000-000000000014'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":6,"percent_discount":4},{"min_units":24,"percent_discount":8}]}'::jsonb
    ),
    -- importador3 (3 SKU)
    (
      'd1000003-0000-4000-8000-000000000001'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5},{"min_units":48,"percent_discount":9}]}'::jsonb
    ),
    (
      'd1000003-0000-4000-8000-000000000002'::uuid,
      16.5000,
      '{"volume_tiers":[{"min_units":8,"percent_discount":4}]}'::jsonb
    ),
    (
      'd1000003-0000-4000-8000-000000000004'::uuid,
      4.9000,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5}]}'::jsonb
    ),
    -- importador4
    (
      'd1000004-0000-4000-8000-000000000001'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000004-0000-4000-8000-000000000002'::uuid,
      48.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3}]}'::jsonb
    ),
    (
      'd1000004-0000-4000-8000-000000000003'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":20,"percent_discount":4}]}'::jsonb
    ),
    -- importador5
    (
      'd1000005-0000-4000-8000-000000000001'::uuid,
      42.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3},{"min_units":18,"percent_discount":6}]}'::jsonb
    ),
    (
      'd1000005-0000-4000-8000-000000000002'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":15,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000005-0000-4000-8000-000000000005'::uuid,
      14.5000,
      '{"volume_tiers":[{"min_units":8,"percent_discount":5}]}'::jsonb
    ),
    -- importador6
    (
      'd1000006-0000-4000-8000-000000000002'::uuid,
      16.0000,
      '{"volume_tiers":[{"min_units":10,"percent_discount":7}]}'::jsonb
    ),
    (
      'd1000006-0000-4000-8000-000000000003'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":24,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000006-0000-4000-8000-000000000004'::uuid,
      4.8000,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5}]}'::jsonb
    ),
    -- importador7
    (
      'd1000007-0000-4000-8000-000000000001'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":8,"percent_discount":4}]}'::jsonb
    ),
    (
      'd1000007-0000-4000-8000-000000000003'::uuid,
      58.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3}]}'::jsonb
    ),
    (
      'd1000007-0000-4000-8000-000000000005'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":20,"percent_discount":6}]}'::jsonb
    ),
    -- importador8
    (
      'd1000008-0000-4000-8000-000000000001'::uuid,
      7.8000,
      '{"volume_tiers":[{"min_units":24,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000008-0000-4000-8000-000000000002'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":5}]}'::jsonb
    ),
    (
      'd1000008-0000-4000-8000-000000000003'::uuid,
      9.5000,
      '{"volume_tiers":[{"min_units":12,"percent_discount":4}]}'::jsonb
    ),
    -- importador9
    (
      'd1000009-0000-4000-8000-000000000001'::uuid,
      11.0000,
      '{"volume_tiers":[{"min_units":15,"percent_discount":4}]}'::jsonb
    ),
    (
      'd1000009-0000-4000-8000-000000000003'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5},{"min_units":36,"percent_discount":8}]}'::jsonb
    ),
    (
      'd1000009-0000-4000-8000-000000000004'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":20,"percent_discount":5}]}'::jsonb
    ),
    -- importador10
    (
      'd100000a-0000-4000-8000-000000000001'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5}]}'::jsonb
    ),
    (
      'd100000a-0000-4000-8000-000000000002'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":4}]}'::jsonb
    ),
    (
      'd100000a-0000-4000-8000-000000000003'::uuid,
      11.0000,
      '{"volume_tiers":[{"min_units":6,"percent_discount":3}]}'::jsonb
    ),
    -- importador11
    (
      'd100000b-0000-4000-8000-000000000002'::uuid,
      10.5000,
      '{"volume_tiers":[{"min_units":8,"percent_discount":5}]}'::jsonb
    ),
    (
      'd100000b-0000-4000-8000-000000000004'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":15,"percent_discount":6}]}'::jsonb
    ),
    (
      'd100000b-0000-4000-8000-000000000005'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":10,"percent_discount":4}]}'::jsonb
    ),
    -- importador12
    (
      'd100000c-0000-4000-8000-000000000003'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":12,"percent_discount":5}]}'::jsonb
    ),
    (
      'd100000c-0000-4000-8000-000000000004'::uuid,
      null::numeric,
      '{"volume_tiers":[{"min_units":18,"percent_discount":7}]}'::jsonb
    ),
    (
      'd100000c-0000-4000-8000-000000000005'::uuid,
      10.0000,
      '{"volume_tiers":[{"min_units":20,"percent_discount":5}]}'::jsonb
    )
)
update public.products p
set
  sale_price_usd = v.sale_price_usd,
  discount_rules = v.discount_rules
from seed_e4_pricing v
where p.id = v.product_id;

-- E4 demo: descuento en línea USD (pago Zelle/divisas; % sobre precio REF del catálogo)
with seed_e4_usd_payment_discount (product_id, pct) as (
  values
    -- importador1
    ('d1000001-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000003'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000005'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000007'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000008'::uuid, 3.0),
    ('d1000001-0000-4000-8000-000000000009'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000011'::uuid, 2.0),
    ('d1000001-0000-4000-8000-000000000014'::uuid, 2.5),
    -- importador2
    ('d1000002-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000003'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000005'::uuid, 1.5),
    ('d1000002-0000-4000-8000-000000000007'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000008'::uuid, 3.0),
    ('d1000002-0000-4000-8000-000000000009'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000012'::uuid, 2.0),
    ('d1000002-0000-4000-8000-000000000014'::uuid, 2.0),
    -- importador3
    ('d1000003-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000003-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000003-0000-4000-8000-000000000004'::uuid, 2.5),
    ('d1000003-0000-4000-8000-000000000005'::uuid, 2.5),
    -- importador4
    ('d1000004-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000004-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000004-0000-4000-8000-000000000003'::uuid, 1.5),
    ('d1000004-0000-4000-8000-000000000004'::uuid, 3.0),
    -- importador5
    ('d1000005-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000005-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000005-0000-4000-8000-000000000005'::uuid, 2.0),
    -- importador6
    ('d1000006-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000006-0000-4000-8000-000000000003'::uuid, 2.0),
    ('d1000006-0000-4000-8000-000000000004'::uuid, 2.0),
    ('d1000006-0000-4000-8000-000000000005'::uuid, 1.5),
    -- importador7
    ('d1000007-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000007-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000007-0000-4000-8000-000000000003'::uuid, 2.0),
    ('d1000007-0000-4000-8000-000000000005'::uuid, 2.0),
    -- importador8
    ('d1000008-0000-4000-8000-000000000001'::uuid, 3.0),
    ('d1000008-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d1000008-0000-4000-8000-000000000003'::uuid, 2.0),
    -- importador9
    ('d1000009-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d1000009-0000-4000-8000-000000000003'::uuid, 2.5),
    ('d1000009-0000-4000-8000-000000000004'::uuid, 2.0),
    -- importador10
    ('d100000a-0000-4000-8000-000000000001'::uuid, 2.0),
    ('d100000a-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d100000a-0000-4000-8000-000000000003'::uuid, 2.0),
    -- importador11
    ('d100000b-0000-4000-8000-000000000002'::uuid, 2.0),
    ('d100000b-0000-4000-8000-000000000004'::uuid, 2.0),
    ('d100000b-0000-4000-8000-000000000005'::uuid, 2.0),
    -- importador12
    ('d100000c-0000-4000-8000-000000000003'::uuid, 4.0),
    ('d100000c-0000-4000-8000-000000000004'::uuid, 2.0),
    ('d100000c-0000-4000-8000-000000000005'::uuid, 2.0)
)
update public.products p
set
  discount_rules = coalesce(p.discount_rules, '{}'::jsonb)
    || jsonb_build_object('usd_payment_discount_pct', v.pct)
from seed_e4_usd_payment_discount v
where p.id = v.product_id;

-- ---------------------------------------------------------------------------
-- Pedidos demo E1.1: pago aprobado por importador (confirmado_por = importador_id)
-- cantidad >= 5 (piso de plataforma / min_order_qty).
-- paid_lines = líneas que cuentan en catalog_paid_orders_30d (ventana 30 días)
-- ---------------------------------------------------------------------------
with seed_boost_targets (importador_id, paid_lines) as (
  values
    ('c1000001-0000-4000-8000-000000000001'::uuid, 8),
    ('c1000002-0000-4000-8000-000000000001'::uuid, 4),
    ('c1000003-0000-4000-8000-000000000001'::uuid, 14),
    ('c1000004-0000-4000-8000-000000000001'::uuid, 11),
    ('c1000005-0000-4000-8000-000000000001'::uuid, 9),
    ('c1000006-0000-4000-8000-000000000001'::uuid, 7),
    ('c1000007-0000-4000-8000-000000000001'::uuid, 5),
    ('c1000008-0000-4000-8000-000000000001'::uuid, 3),
    ('c1000009-0000-4000-8000-000000000001'::uuid, 2),
    ('c100000a-0000-4000-8000-000000000001'::uuid, 1),
    ('c100000b-0000-4000-8000-000000000001'::uuid, 0),
    ('c100000c-0000-4000-8000-000000000001'::uuid, 0)
),
paid_lines as (
  select
    t.importador_id,
    g.n as line_no
  from seed_boost_targets t
  cross join lateral generate_series(1, t.paid_lines) as g(n)
  where t.paid_lines > 0
),
product_pick as (
  select
    pl.importador_id,
    pl.line_no,
    pick.id as product_id,
    pick.price_usd as unit_price
  from paid_lines pl
  cross join lateral (
    select p.id, p.price_usd
    from public.products p
    where p.owner_id = pl.importador_id
    order by p.sku
    offset (
      (pl.line_no - 1) % greatest(
        (select count(*)::int from public.products p2 where p2.owner_id = pl.importador_id),
        1
      )
    )
    limit 1
  ) pick
)
insert into public.transaction_requests (
  aliado_id,
  importador_id,
  product_id,
  status,
  cantidad,
  precio_total_usd,
  commission_rate_snapshot,
  pago_metodo,
  comprobante_pago_storage_path,
  comprobante_pago_file_name,
  comprobante_pago_submitted_at,
  pago_estado_revision,
  confirmado_por,
  pago_aprobado_at,
  at_entregado,
  created_at,
  updated_at
)
select
  'c2000001-0000-4000-8000-000000000001'::uuid,
  pp.importador_id,
  pp.product_id,
  'entregado'::text,
  5 + (pp.line_no % 3),
  round((pp.unit_price * (5 + (pp.line_no % 3)))::numeric, 4),
  0.05,
  (array['transferencia', 'pago_movil', 'zelle_divisas', 'efectivo', 'usdt'])[
    1 + (pp.line_no % 5)
  ],
  'seed/comprobantes/aliado-demo.pdf',
  'comprobante-seed.pdf',
  now() - ((pp.line_no % 25) || ' days')::interval + interval '3 hours',
  'aprobado'::text,
  pp.importador_id,
  now() - ((pp.line_no % 25) || ' days')::interval,
  now() - ((pp.line_no % 25) || ' days')::interval,
  now() - ((pp.line_no % 28) || ' days')::interval,
  now() - ((pp.line_no % 28) || ' days')::interval
from product_pick pp
where pp.product_id is not null;

-- Fuera de ventana 30d (cerrado y pagado; no suma al boost)
insert into public.transaction_requests (
  aliado_id,
  importador_id,
  product_id,
  status,
  cantidad,
  precio_total_usd,
  commission_rate_snapshot,
  pago_metodo,
  pago_estado_revision,
  confirmado_por,
  pago_aprobado_at,
  at_entregado,
  comprobante_pago_storage_path,
  comprobante_pago_file_name,
  comprobante_pago_submitted_at,
  created_at,
  updated_at
)
select
  'c2000001-0000-4000-8000-000000000001'::uuid,
  'c1000003-0000-4000-8000-000000000001'::uuid,
  p.id,
  'entregado',
  5,
  round((p.price_usd * 5)::numeric, 4),
  0.05,
  'transferencia',
  'aprobado',
  'c1000003-0000-4000-8000-000000000001'::uuid,
  now() - interval '45 days',
  now() - interval '44 days',
  'seed/comprobantes/antiguo.pdf',
  'comprobante-antiguo.pdf',
  now() - interval '45 days' + interval '2 hours',
  now() - interval '46 days',
  now() - interval '44 days'
from public.products p
where p.owner_id = 'c1000003-0000-4000-8000-000000000001'::uuid
order by p.sku
limit 2;

-- ---------------------------------------------------------------------------
-- E3: tramos comisión por volumen mensual (mes en curso)
-- importador11 — Accesorios Punto Fijo: ~4 500 USD devengado → tramo 5 %
-- importador12 — Margarita Moto Base: ~10 500 USD devengado → tramo 3 %
-- Sin override en profiles.commission_rate_pct (NULL).
-- ---------------------------------------------------------------------------
with e3_month as (
  select
    (
      date_trunc('month', timezone('America/Caracas', now()))
      + interval '5 days'
    ) at time zone 'America/Caracas' as devengo_base
)
insert into public.transaction_requests (
  id,
  aliado_id,
  importador_id,
  product_id,
  status,
  cantidad,
  precio_total_usd,
  commission_rate_snapshot,
  comision_devengada_usd,
  comision_devengada_at,
  pago_metodo,
  comprobante_pago_storage_path,
  comprobante_pago_file_name,
  comprobante_pago_submitted_at,
  pago_estado_revision,
  confirmado_por,
  pago_aprobado_at,
  at_entregado,
  created_at,
  updated_at
)
select
  v.id,
  'c2000001-0000-4000-8000-000000000001'::uuid,
  v.importador_id,
  v.product_id,
  'entregado'::text,
  5,
  v.precio_total_usd,
  v.commission_rate_snapshot,
  round((v.precio_total_usd * v.commission_rate_snapshot)::numeric, 4),
  m.devengo_base + (v.line_no * interval '1 day'),
  (array['pago_movil', 'zelle_divisas', 'transferencia', 'efectivo', 'usdt'])[
    1 + (v.line_no % 5)
  ],
  'seed/comprobantes/e3-tramo-demo.pdf',
  'comprobante-e3-tramo.pdf',
  m.devengo_base + (v.line_no * interval '1 day') - interval '8 hours',
  'aprobado'::text,
  v.importador_id,
  m.devengo_base + (v.line_no * interval '1 day') - interval '6 hours',
  m.devengo_base + (v.line_no * interval '1 day'),
  m.devengo_base + (v.line_no * interval '1 day') - interval '1 day',
  m.devengo_base + (v.line_no * interval '1 day')
from e3_month m
cross join (
  values
    (
      'e3b00001-0000-4000-8000-000000000001'::uuid,
      'c100000b-0000-4000-8000-000000000001'::uuid,
      'd100000b-0000-4000-8000-000000000001'::uuid,
      1,
      2000.0000::numeric,
      0.05::numeric
    ),
    (
      'e3b00002-0000-4000-8000-000000000002'::uuid,
      'c100000b-0000-4000-8000-000000000001'::uuid,
      'd100000b-0000-4000-8000-000000000002'::uuid,
      2,
      1500.0000::numeric,
      0.05::numeric
    ),
    (
      'e3b00003-0000-4000-8000-000000000003'::uuid,
      'c100000b-0000-4000-8000-000000000001'::uuid,
      'd100000b-0000-4000-8000-000000000003'::uuid,
      3,
      1000.0000::numeric,
      0.05::numeric
    ),
    (
      'e3c00001-0000-4000-8000-000000000001'::uuid,
      'c100000c-0000-4000-8000-000000000001'::uuid,
      'd100000c-0000-4000-8000-000000000001'::uuid,
      1,
      5500.0000::numeric,
      0.03::numeric
    ),
    (
      'e3c00002-0000-4000-8000-000000000002'::uuid,
      'c100000c-0000-4000-8000-000000000001'::uuid,
      'd100000c-0000-4000-8000-000000000002'::uuid,
      2,
      3000.0000::numeric,
      0.03::numeric
    ),
    (
      'e3c00003-0000-4000-8000-000000000003'::uuid,
      'c100000c-0000-4000-8000-000000000001'::uuid,
      'd100000c-0000-4000-8000-000000000003'::uuid,
      3,
      2000.0000::numeric,
      0.03::numeric
    )
) as v(id, importador_id, product_id, line_no, precio_total_usd, commission_rate_snapshot)
on conflict (id) do update set
  importador_id = excluded.importador_id,
  product_id = excluded.product_id,
  status = excluded.status,
  cantidad = excluded.cantidad,
  precio_total_usd = excluded.precio_total_usd,
  commission_rate_snapshot = excluded.commission_rate_snapshot,
  comision_devengada_usd = excluded.comision_devengada_usd,
  comision_devengada_at = excluded.comision_devengada_at,
  pago_metodo = excluded.pago_metodo,
  pago_estado_revision = excluded.pago_estado_revision,
  confirmado_por = excluded.confirmado_por,
  pago_aprobado_at = excluded.pago_aprobado_at,
  comprobante_pago_submitted_at = excluded.comprobante_pago_submitted_at,
  at_entregado = excluded.at_entregado,
  updated_at = now();

-- Asegurar factura importador, método y comprobante en pedidos demo entregados (aliado1)
update public.transaction_requests tr
set
  proveedor_factura_storage_path = coalesce(
    tr.proveedor_factura_storage_path,
    'seed/facturas/importador-demo.pdf'
  ),
  proveedor_factura_file_name = coalesce(
    tr.proveedor_factura_file_name,
    'factura-importador-seed.pdf'
  ),
  proveedor_factura_submitted_at = coalesce(
    tr.proveedor_factura_submitted_at,
    tr.created_at + interval '1 day',
    tr.updated_at
  ),
  pago_metodo = coalesce(
    tr.pago_metodo,
    (array['transferencia', 'pago_movil', 'zelle_divisas', 'efectivo', 'usdt'])[
      1 + (abs(hashtext(tr.id::text)) % 5)
    ]
  ),
  pago_estado_revision = coalesce(tr.pago_estado_revision, 'aprobado'),
  comprobante_pago_storage_path = coalesce(
    tr.comprobante_pago_storage_path,
    'seed/comprobantes/aliado-demo.pdf'
  ),
  comprobante_pago_file_name = coalesce(
    tr.comprobante_pago_file_name,
    'comprobante-seed.pdf'
  ),
  comprobante_pago_submitted_at = coalesce(
    tr.comprobante_pago_submitted_at,
    tr.pago_aprobado_at - interval '4 hours',
    tr.at_entregado - interval '1 day'
  ),
  confirmado_por = coalesce(tr.confirmado_por, tr.importador_id),
  pago_aprobado_at = coalesce(
    tr.pago_aprobado_at,
    tr.at_entregado,
    tr.updated_at
  )
where tr.aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
  and tr.status = 'entregado';

-- Devengo C1 en el resto de pedidos entregados del seed (fechas históricas de at_entregado)
update public.transaction_requests tr
set
  commission_rate_snapshot = coalesce(tr.commission_rate_snapshot, 0.05),
  comision_devengada_usd = round(
    (tr.precio_total_usd * coalesce(tr.commission_rate_snapshot, 0.05))::numeric,
    4
  ),
  comision_devengada_at = coalesce(tr.comision_devengada_at, tr.at_entregado, tr.updated_at, now())
where tr.aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
  and tr.status = 'entregado'
  and tr.comision_devengada_at is null;

-- ---------------------------------------------------------------------------
-- Valoraciones demo (bucket_v2) — solo sobre pedidos entregados y pagados
-- ---------------------------------------------------------------------------
with seed_rate_targets as (
  select
    tr.id,
    tr.importador_id,
    tr.aliado_id,
    tr.at_entregado,
    tr.pago_aprobado_at,
    tr.created_at,
    row_number() over (
      partition by tr.importador_id
      order by tr.created_at desc
    ) as rn
  from public.transaction_requests tr
  where tr.aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
    and tr.status = 'entregado'
    and tr.pago_estado_revision = 'aprobado'
    and tr.confirmado_por = tr.importador_id
),
seed_rate_pick as (
  select *
  from seed_rate_targets t
  where (t.importador_id = 'c1000001-0000-4000-8000-000000000001'::uuid and t.rn <= 8)
     or (t.importador_id = 'c1000002-0000-4000-8000-000000000001'::uuid and t.rn <= 4)
     or (
       t.importador_id in (
         'c1000003-0000-4000-8000-000000000001'::uuid,
         'c1000004-0000-4000-8000-000000000001'::uuid,
         'c1000005-0000-4000-8000-000000000001'::uuid,
         'c1000006-0000-4000-8000-000000000001'::uuid,
         'c1000007-0000-4000-8000-000000000001'::uuid
       )
       and t.rn = 1
     )
)
insert into public.order_ratings (
  transaction_request_id,
  importador_id,
  aliado_id,
  rater_role,
  ratee_role,
  overall_stars,
  comment,
  questionnaire_version,
  answers,
  submitted_at
)
select
  p.id,
  p.importador_id,
  p.aliado_id,
  'aliado',
  'importador',
  case (p.rn % 3)
    when 0 then 5
    when 1 then 4
    else 5
  end,
  case (p.rn % 3)
    when 0 then 'Entrega puntual y producto conforme al catálogo.'
    when 1 then 'Buen despacho; empaque mejorable en una caja.'
    else 'Servicio B2B recomendable para el taller.'
  end,
  'bucket_v2',
  case (p.rn % 3)
    when 0 then '{
      "product_quality": 5,
      "dispatch_time": 5,
      "packaging_condition": 5,
      "communication": 5,
      "supplier_b2b_experience": 5
    }'::jsonb
    when 1 then '{
      "product_quality": 4,
      "dispatch_time": 4,
      "packaging_condition": 3,
      "communication": 4,
      "supplier_b2b_experience": 4
    }'::jsonb
    else '{
      "product_quality": 5,
      "dispatch_time": 4,
      "packaging_condition": 5,
      "communication": 5,
      "supplier_b2b_experience": 5
    }'::jsonb
  end,
  coalesce(p.at_entregado, p.pago_aprobado_at, p.created_at) + interval '12 hours'
from seed_rate_pick p
where not exists (
  select 1
  from public.order_ratings r
  where r.transaction_request_id = p.id
    and r.rater_role = 'aliado'
);

-- Valoración mutua importador → aliado (muestra admin)
with seed_imp_rate as (
  select
    tr.id,
    tr.importador_id,
    tr.aliado_id,
    tr.at_entregado,
    tr.pago_aprobado_at,
    tr.created_at,
    row_number() over (order by tr.created_at desc) as rn
  from public.transaction_requests tr
  where tr.aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
    and tr.importador_id = 'c1000001-0000-4000-8000-000000000001'::uuid
    and tr.status = 'entregado'
    and tr.pago_estado_revision = 'aprobado'
    and tr.confirmado_por = tr.importador_id
  limit 2
)
insert into public.order_ratings (
  transaction_request_id,
  importador_id,
  aliado_id,
  rater_role,
  ratee_role,
  overall_stars,
  comment,
  questionnaire_version,
  answers,
  submitted_at
)
select
  s.id,
  s.importador_id,
  s.aliado_id,
  'importador',
  'aliado',
  4,
  'Aliado cumplió plazos de pago y comunicación clara.',
  'bucket_v2',
  '{"communication": 4, "payment_punctuality_transparency": 5}'::jsonb,
  coalesce(s.at_entregado, s.pago_aprobado_at, s.created_at) + interval '1 day'
from seed_imp_rate s
where not exists (
  select 1
  from public.order_ratings r
  where r.transaction_request_id = s.id
    and r.rater_role = 'importador'
);

update public.transaction_requests tr
set
  aliado_experience_stars = r.overall_stars,
  aliado_experience_comment = r.comment,
  aliado_experience_submitted_at = r.submitted_at,
  updated_at = greatest(tr.updated_at, r.submitted_at)
from public.order_ratings r
where r.transaction_request_id = tr.id
  and r.rater_role = 'aliado';

do $$
declare
  v_id uuid;
begin
  for v_id in
    select distinct p.id
    from public.profiles p
    where p.role in ('importador', 'aliado')
      and exists (
        select 1
        from public.order_ratings r
        where r.importador_id = p.id
           or r.aliado_id = p.id
      )
  loop
    perform public.refresh_profile_rating_aggregates(v_id);
  end loop;
end;
$$;

-- Aliado demo: pagos frecuentes por importador (historial entregados con pago).
insert into public.aliado_importador_pago_frecuente (
  aliado_id,
  importador_id,
  pago_metodo,
  use_count,
  last_used_at
)
select
  tr.aliado_id,
  tr.importador_id,
  lower(trim(tr.pago_metodo)),
  count(*)::integer,
  max(coalesce(tr.comprobante_pago_submitted_at, tr.pago_aprobado_at, tr.updated_at))
from public.transaction_requests tr
where tr.aliado_id = 'c2000001-0000-4000-8000-000000000001'::uuid
  and tr.pago_metodo is not null
  and trim(tr.pago_metodo) <> ''
  and tr.status = 'entregado'
group by tr.aliado_id, tr.importador_id, lower(trim(tr.pago_metodo))
on conflict (aliado_id, importador_id, pago_metodo) do update
set
  use_count = excluded.use_count,
  last_used_at = excluded.last_used_at;

-- Reconciliar agregados E1 (por si triggers se omitieron en carga masiva)
select public.refresh_all_importer_catalog_boost ();

-- Referencia boost (catalog_paid_orders_30d) tras seed — importador3=14, importador4=11, … importador11/12=0:
-- select p.business_name, p.catalog_paid_orders_30d
-- from public.profiles p
-- where p.role = 'importador'
-- order by p.catalog_paid_orders_30d desc, p.business_name;
--
-- Referencia E3 tramos (volumen del mes + tasa efectiva):
-- select
--   p.business_name,
--   u.email,
--   public.motoconecta_importer_monthly_sales_volume_usd(p.id) as volumen_usd_mes,
--   public.motoconecta_commission_rate_for_importador(p.id) as tasa_efectiva
-- from public.profiles p
-- join auth.users u on u.id = p.id
-- where p.id in (
--   'c100000b-0000-4000-8000-000000000001'::uuid,
--   'c100000c-0000-4000-8000-000000000001'::uuid
-- );
-- Esperado: importador11 ~4500 → 0.05; importador12 ~10500 → 0.03

-- ---------------------------------------------------------------------------
-- Aliado demo: KYC aprobado (directorio importadores / evaluación crédito B2B)
-- ---------------------------------------------------------------------------
do $seed_aliado_kyc$
begin
  perform public._allow_profile_privilege ();
  update public.profiles
  set
    kyc_status = 'aprobado',
    rating_as_payer_avg_rolling100 = 4.20,
    rating_as_payer_count_rolling100 = 5
  where id = 'c2000001-0000-4000-8000-000000000001'::uuid;
end;
$seed_aliado_kyc$;

delete from public.profile_documents
where profile_id = 'c2000001-0000-4000-8000-000000000001'::uuid;

insert into public.profile_documents (
  profile_id,
  doc_type,
  storage_path,
  file_name,
  is_current,
  review_status,
  reviewed_at
)
values
  (
    'c2000001-0000-4000-8000-000000000001'::uuid,
    'foto_tienda',
    'c2000001-0000-4000-8000-000000000001/seed-foto-tienda.jpg',
    'foto-tienda-demo.jpg',
    true,
    'aprobado',
    now()
  ),
  (
    'c2000001-0000-4000-8000-000000000001'::uuid,
    'registro_mercantil',
    'c2000001-0000-4000-8000-000000000001/seed-registro-mercantil.pdf',
    'registro-mercantil-demo.pdf',
    true,
    'aprobado',
    now()
  ),
  (
    'c2000001-0000-4000-8000-000000000001'::uuid,
    'cedula_propietario',
    'c2000001-0000-4000-8000-000000000001/seed-cedula-propietario.jpg',
    'cedula-propietario-demo.jpg',
    true,
    'aprobado',
    now()
  );

-- ---------------------------------------------------------------------------
-- Transportistas demo (importador1 / importador2) — requiere perfiles seed
-- ---------------------------------------------------------------------------
insert into public.importer_carriers (
  importador_id,
  company_name,
  contact_name,
  contact_phone,
  contact_email,
  coverage_estados,
  coverage_ciudades,
  base_estado,
  base_ciudad,
  base_latitude,
  base_longitude,
  accepted_pago_metodos,
  pago_metodo_instrucciones,
  flete_pago_modo,
  eta_base_hours,
  eta_hours_per_km,
  max_coverage_km,
  flat_fee_usd,
  price_per_km_usd,
  notes,
  sort_order
)
values
  (
    'c1000001-0000-4000-8000-000000000001'::uuid,
    'Envíos Rápidos Delta C.A.',
    'Luis Mendoza',
    '+58 424-5550101',
    'logistica@delta-demo.seed',
    array['Distrito Capital', 'Miranda', 'Aragua']::text[],
    array['Caracas', 'Los Teques', 'Maracay']::text[],
    'Distrito Capital',
    'Caracas',
    10.4969,
    -66.8488,
    array['efectivo', 'zelle_divisas', 'pago_movil']::text[],
    jsonb_build_object(
      'efectivo', 'Cobro en USD al momento de la entrega. Contacto: Luis +58 424-5550101',
      'zelle_divisas', 'Zelle: logistica@delta-demo.seed · Titular: Envíos Rápidos Delta C.A.',
      'pago_movil', 'Banco de Venezuela · 0414-5550101 · RIF J-12345678-9'
    ),
    'incluido_factura',
    12,
    0.12,
    350,
    5.00,
    0.08,
    'Entrega puerta a puerta en el área metropolitana.',
    1
  ),
  (
    'c1000001-0000-4000-8000-000000000001'::uuid,
    'Motocargas Express',
    'Ana Rivas',
    '+58 412-5550102',
    'dispatch@motocargas.seed',
    array['Distrito Capital', 'Miranda']::text[],
    array['Caracas', 'Petare', 'Guarenas']::text[],
    'Miranda',
    'Los Teques',
    10.3440,
    -67.0430,
    array['efectivo', 'transferencia']::text[],
    jsonb_build_object(
      'efectivo', 'Efectivo USD contra entrega en zona oeste. Ana Rivas +58 412-5550102',
      'transferencia', 'Banco Mercantil · Cta corriente 0105-0123-45-6789012345 · Motocargas Express C.A.'
    ),
    'pago_separado',
    8,
    0.18,
    120,
    3.50,
    0.10,
    'Ideal para pedidos urgentes en zona metropolitana oeste.',
    2
  ),
  (
    'c1000002-0000-4000-8000-000000000001'::uuid,
    'Omega Encomiendas C.A.',
    'Pedro Salazar',
    '+58 424-5550201',
    'envios@omega-demo.seed',
    array['Aragua', 'Carabobo', 'Lara']::text[],
    array['Maracay', 'Valencia', 'Barquisimeto']::text[],
    'Aragua',
    'Maracay',
    10.2442,
    -67.6061,
    array['efectivo', 'zelle_divisas', 'usdt']::text[],
    jsonb_build_object(
      'efectivo', 'Cobro en USD al entregar. Coordinar por WhatsApp +58 424-5550201',
      'zelle_divisas', 'Zelle: envios@omega-demo.seed · Omega Encomiendas C.A.',
      'usdt', 'Red TRC20 · Wallet: TOmegaDemoWallet123456789'
    ),
    'incluido_factura',
    24,
    0.10,
    500,
    8.00,
    0.06,
    'Cobertura centro-oeste con rastreo por WhatsApp.',
    1
  );

insert into public.importer_carrier_drivers (
  carrier_id,
  importador_id,
  driver_name,
  contact_phone,
  license_id,
  sort_order
)
select
  c.id,
  c.importador_id,
  v.driver_name,
  v.contact_phone,
  v.license_id,
  v.sort_order
from public.importer_carriers c
join (
  values
    ('Envíos Rápidos Delta C.A.', 'Carlos Pérez', '+58 414-7000101', 'V-12.345.678', 1),
    ('Envíos Rápidos Delta C.A.', 'María González', '+58 424-7000102', 'V-98.765.432', 2),
    ('Motocargas Express', 'José Herrera', '+58 412-7000201', null, 1),
    ('Omega Encomiendas C.A.', 'Ricardo Blanco', '+58 416-7000301', 'V-11.223.344', 1)
) as v(company_name, driver_name, contact_phone, license_id, sort_order)
  on c.company_name = v.company_name;


-- =============================================================================
-- Enrichment automático: campos completos, variantes e imágenes (DEV).
-- Requiere assets subidos: bash scripts/upload_seed_product_images.sh staging
-- =============================================================================

do $cfg$
begin
  perform set_config(
    'seed.image_base',
    coalesce(
      nullif(current_setting('seed.image_base', true), ''),
      'https://kdrccmqcrruixuworlmz.supabase.co/storage/v1/object/public/product-images/seed'
    ),
    true
  );
end;
$cfg$;

-- ---------------------------------------------------------------------------
-- 1) Completar filas seed existentes (descripciones, mínimos, oferta, garantía,
--    custom_fields e imagen por SKU o por categoría).
-- ---------------------------------------------------------------------------
with catalog (
  sku,
  image_file,
  sale_price_usd,
  min_order_qty,
  has_warranty,
  description,
  custom_fields
) as (
  values
    (
      'DELTA-EMB-125',
      'DELTA-EMB-125.jpg',
      41.5000::numeric,
      5,
      true,
      'Kit de embrague completo para motores 125 cc: discos, campana y resortes calibrados para uso urbano y mensajería.',
      '{"marca":"Delta","origen":"Importado","unidad":"kit"}'::jsonb
    ),
    (
      'DID-428-118',
      'DID-428-118.jpg',
      29.5000::numeric,
      5,
      true,
      'Cadena de transmisión 428 con 118 eslabones y retenes. Ideal para scooters y underbone 110–150 cc.',
      '{"marca":"DID","paso":"428","eslabones":"118"}'::jsonb
    ),
    (
      'FERODO-FP187',
      'FERODO-FP187.jpg',
      16.5000::numeric,
      10,
      false,
      'Par de pastillas delanteras compuesto orgánico. Bajo ruido y buen mordiente en frío.',
      '{"marca":"Ferodo","posicion":"delantero","compuesto":"organico"}'::jsonb
    ),
    (
      'EBC-MD2001',
      'EBC-MD2001.jpg',
      47.0000::numeric,
      5,
      true,
      'Disco de freno delantero 245 mm en acero inoxidable. Ranurado para mejor evacuación de calor.',
      '{"marca":"EBC","diametro_mm":"245","material":"inox"}'::jsonb
    ),
    (
      'ALL-BAL-120',
      'ALL-BAL-120.jpg',
      null::numeric,
      10,
      false,
      'Cable de acelerador 1.20 m con funda nylon. Extremos metálicos listos para instalación.',
      '{"largo_m":"1.20","uso":"acelerador"}'::jsonb
    ),
    (
      'ALL-CLU-120',
      'ALL-CLU-120.jpg',
      null::numeric,
      10,
      false,
      'Cable de embrague reforzado con recubrimiento teflón para menor fricción.',
      '{"largo_m":"1.20","uso":"embrague","revestimiento":"teflon"}'::jsonb
    ),
    (
      'MOB-4T-20W50-1L',
      'MOB-4T-20W50-1L.jpg',
      7.9000::numeric,
      12,
      false,
      'Aceite 4T 20W50 sintético API SL en presentación de 1 L. Protección térmica para motores refrigerados por aire.',
      '{"viscosidad":"20W50","presentacion":"1L","api":"SL"}'::jsonb
    ),
    (
      'NGK-CR7HSA',
      'NGK-CR7HSA.jpg',
      4.8000::numeric,
      20,
      true,
      'Bujía iridium CR7HSA. Encendido estable y mayor vida útil frente a la bujía estándar.',
      '{"marca":"NGK","tipo":"iridium","rosca":"CR7HSA"}'::jsonb
    ),
    (
      'K&N-RC-1200',
      'KN-RC-1200.jpg',
      11.0000::numeric,
      5,
      false,
      'Filtro de aire de espuma lavable alto flujo. Reutilizable con kit de mantenimiento.',
      '{"marca":"K&N","tipo":"espuma","mantenimiento":"lavable"}'::jsonb
    ),
    (
      'YUASA-12N9-BS',
      'YUASA-12N9-BS.jpg',
      57.0000::numeric,
      5,
      true,
      'Batería gel sellada 12N9-BS. Libre de mantenimiento, alta capacidad de arranque.',
      '{"marca":"Yuasa","tipo":"gel","referencia":"12N9-BS"}'::jsonb
    ),
    (
      'NGK-COP-2P',
      'NGK-COP-2P.jpg',
      null::numeric,
      5,
      true,
      'Bobina CDI de 2 pines alta tensión. Reemplazo directo en CG 125 y equivalentes.',
      '{"pines":"2","sistema":"CDI"}'::jsonb
    ),
    (
      'REG-12V-8C',
      'REG-12V-8C.jpg',
      17.5000::numeric,
      5,
      true,
      'Regulador/rectificador 12 V con 8 cables y tierra. Compatible con flotas 125–150 cc.',
      '{"voltaje":"12V","cables":"8"}'::jsonb
    ),
    (
      'YSS-325-ADJ',
      'YSS-325-ADJ.jpg',
      79.0000::numeric,
      5,
      true,
      'Amortiguador trasero 325 mm con 5 posiciones de precarga. Uso urbano y carga ligera.',
      '{"marca":"YSS","largo_mm":"325","ajustes":"5"}'::jsonb
    ),
    (
      'SKF-6202-2RS',
      'SKF-6202-2RS.jpg',
      14.5000::numeric,
      10,
      true,
      'Kit de rodamientos de rueda delantera sellados 6202-2RS (par).',
      '{"marca":"SKF","medida":"6202-2RS","contenido":"par"}'::jsonb
    ),
    (
      'PRO-EX-125',
      'PRO-EX-125.jpg',
      88.0000::numeric,
      5,
      true,
      'Silenciador homologado 125 cc en acero inoxidable. Mejora de flujo sin spoilear el sensor de ruido local.',
      '{"material":"inox","cilindrada":"125","homologado":"si"}'::jsonb
    )
)
update public.products p
set
  description = coalesce(c.description, p.description),
  sale_price_usd = c.sale_price_usd,
  min_order_qty = greatest(c.min_order_qty, 5),
  has_warranty = c.has_warranty,
  custom_fields = coalesce(p.custom_fields, '{}'::jsonb) || c.custom_fields,
  image_url = current_setting('seed.image_base') || '/' || c.image_file,
  image_urls = jsonb_build_array(
    current_setting('seed.image_base') || '/' || c.image_file
  ),
  is_active = true
from catalog c
where p.owner_id = 'c1000001-0000-4000-8000-000000000001'::uuid
  and p.sku = c.sku;

-- Imágenes por categoría para el resto del catálogo seed (sin foto propia).
update public.products p
set
  image_url = current_setting('seed.image_base') || '/' || case
    when lower(coalesce(p.category, '')) like '%freno%' then 'CAT-FRENOS.jpg'
    when lower(coalesce(p.category, '')) like '%motor%' then 'CAT-MOTOR.jpg'
    else 'CAT-TRANSMISION.jpg'
  end,
  image_urls = jsonb_build_array(
    current_setting('seed.image_base') || '/' || case
      when lower(coalesce(p.category, '')) like '%freno%' then 'CAT-FRENOS.jpg'
      when lower(coalesce(p.category, '')) like '%motor%' then 'CAT-MOTOR.jpg'
      else 'CAT-TRANSMISION.jpg'
    end
  ),
  min_order_qty = greatest(coalesce(p.min_order_qty, 5), 5),
  custom_fields = coalesce(p.custom_fields, '{}'::jsonb) || jsonb_build_object(
    'seed_enriched',
    true,
    'foto',
    'categoria'
  )
where p.owner_id::text like 'c100000%'
  and (
    p.image_url is null
    or btrim(p.image_url) = ''
    or p.image_urls is null
    or p.image_urls = '[]'::jsonb
  );

-- Ofertas suaves en importador2 (sin pisar las ya definidas).
update public.products
set
  sale_price_usd = round(price_usd * 0.92, 4),
  has_warranty = coalesce(has_warranty, false) or category in ('Frenos', 'Motor'),
  min_order_qty = greatest(coalesce(min_order_qty, 5), 5),
  description = coalesce(
    nullif(btrim(description), ''),
    name || ' — stock mayorista listo para reposición semanal.'
  )
where owner_id = 'c1000002-0000-4000-8000-000000000001'::uuid
  and sale_price_usd is null
  and price_usd > 8;

-- ---------------------------------------------------------------------------
-- 2) Variantes reales (Aceite Mobil 1L/4L y Pastillas delantero/trasero).
-- ---------------------------------------------------------------------------

-- Aceite: la fila 1L pasa a ser variante del maestro mobil-4t-20w50.
update public.products
set
  parent_sku = 'mobil-4t-20w50',
  variant_attribute_name = 'Presentación',
  variant_attribute_value = '1 Litro',
  variant_attributes = '{"Presentación":"1 Litro"}'::jsonb,
  name = 'Aceite Mobil 4T 20W50',
  description = 'Aceite 4T 20W50 sintético API SL. Elija presentación 1 L o 4 L.'
where owner_id = 'c1000001-0000-4000-8000-000000000001'::uuid
  and sku = 'MOB-4T-20W50-1L';

insert into public.products (
  id,
  owner_id,
  name,
  description,
  compatibility,
  sku,
  category,
  price_usd,
  sale_price_usd,
  stock,
  min_order_qty,
  is_active,
  has_warranty,
  image_url,
  image_urls,
  custom_fields,
  parent_sku,
  variant_attribute_name,
  variant_attribute_value,
  variant_attributes
)
values (
  'd1000001-0000-4000-8000-000000000101',
  'c1000001-0000-4000-8000-000000000001',
  'Aceite Mobil 4T 20W50',
  'Aceite 4T 20W50 sintético API SL. Presentación económica de 4 litros para talleres.',
  '4T 125–200 cc',
  'MOB-4T-20W50-4L',
  'Motor',
  29.5000,
  27.0000,
  90,
  5,
  true,
  false,
  current_setting('seed.image_base') || '/MOB-4T-20W50-1L.jpg',
  jsonb_build_array(current_setting('seed.image_base') || '/MOB-4T-20W50-1L.jpg'),
  '{"viscosidad":"20W50","presentacion":"4L","api":"SL"}'::jsonb,
  'mobil-4t-20w50',
  'Presentación',
  '4 Litros',
  '{"Presentación":"4 Litros"}'::jsonb
)
on conflict (id) do update set
  price_usd = excluded.price_usd,
  sale_price_usd = excluded.sale_price_usd,
  stock = excluded.stock,
  image_url = excluded.image_url,
  image_urls = excluded.image_urls,
  parent_sku = excluded.parent_sku,
  variant_attribute_name = excluded.variant_attribute_name,
  variant_attribute_value = excluded.variant_attribute_value,
  variant_attributes = excluded.variant_attributes,
  custom_fields = excluded.custom_fields,
  is_active = true;

-- Pastillas: delantero existente + trasero nuevo.
update public.products
set
  parent_sku = 'ferodo-pastillas-125',
  variant_attribute_name = 'Posición',
  variant_attribute_value = 'Delantero',
  variant_attributes = '{"Posición":"Delantero"}'::jsonb,
  name = 'Pastillas freno Ferodo'
where owner_id = 'c1000001-0000-4000-8000-000000000001'::uuid
  and sku = 'FERODO-FP187';

insert into public.products (
  id,
  owner_id,
  name,
  description,
  compatibility,
  sku,
  category,
  price_usd,
  sale_price_usd,
  stock,
  min_order_qty,
  is_active,
  has_warranty,
  image_url,
  image_urls,
  custom_fields,
  parent_sku,
  variant_attribute_name,
  variant_attribute_value,
  variant_attributes
)
values (
  'd1000001-0000-4000-8000-000000000102',
  'c1000001-0000-4000-8000-000000000001',
  'Pastillas freno Ferodo',
  'Par de pastillas traseras compuesto orgánico Ferodo para 125 cc.',
  'Yamaha YBR 125 / Crypton / CG 125',
  'FERODO-RP188',
  'Frenos',
  15.0000,
  13.5000,
  70,
  10,
  true,
  false,
  current_setting('seed.image_base') || '/FERODO-FP187.jpg',
  jsonb_build_array(current_setting('seed.image_base') || '/FERODO-FP187.jpg'),
  '{"marca":"Ferodo","posicion":"trasero","compuesto":"organico"}'::jsonb,
  'ferodo-pastillas-125',
  'Posición',
  'Trasero',
  '{"Posición":"Trasero"}'::jsonb
)
on conflict (id) do update set
  price_usd = excluded.price_usd,
  sale_price_usd = excluded.sale_price_usd,
  stock = excluded.stock,
  image_url = excluded.image_url,
  image_urls = excluded.image_urls,
  parent_sku = excluded.parent_sku,
  variant_attribute_name = excluded.variant_attribute_name,
  variant_attribute_value = excluded.variant_attribute_value,
  variant_attributes = excluded.variant_attributes,
  custom_fields = excluded.custom_fields,
  is_active = true;

-- Bujías: iridium existente + estándar como segunda variante.
update public.products
set
  parent_sku = 'ngk-bujia-125',
  variant_attribute_name = 'Tipo',
  variant_attribute_value = 'Iridium',
  variant_attributes = '{"Tipo":"Iridium"}'::jsonb,
  name = 'Bujía NGK 125'
where owner_id = 'c1000001-0000-4000-8000-000000000001'::uuid
  and sku = 'NGK-CR7HSA';

insert into public.products (
  id,
  owner_id,
  name,
  description,
  compatibility,
  sku,
  category,
  price_usd,
  sale_price_usd,
  stock,
  min_order_qty,
  is_active,
  has_warranty,
  image_url,
  image_urls,
  custom_fields,
  parent_sku,
  variant_attribute_name,
  variant_attribute_value,
  variant_attributes
)
values (
  'd1000001-0000-4000-8000-000000000103',
  'c1000001-0000-4000-8000-000000000001',
  'Bujía NGK 125',
  'Bujía NGK estándar CR7HS para reposición económica en flotas 125 cc.',
  'Honda Wave / Biz 125 / CG 125',
  'NGK-CR7HS-STD',
  'Motor',
  3.2000,
  null,
  400,
  20,
  true,
  false,
  current_setting('seed.image_base') || '/NGK-CR7HSA.jpg',
  jsonb_build_array(current_setting('seed.image_base') || '/NGK-CR7HSA.jpg'),
  '{"marca":"NGK","tipo":"estandar","rosca":"CR7HS"}'::jsonb,
  'ngk-bujia-125',
  'Tipo',
  'Estándar',
  '{"Tipo":"Estándar"}'::jsonb
)
on conflict (id) do update set
  price_usd = excluded.price_usd,
  stock = excluded.stock,
  image_url = excluded.image_url,
  image_urls = excluded.image_urls,
  parent_sku = excluded.parent_sku,
  variant_attribute_name = excluded.variant_attribute_name,
  variant_attribute_value = excluded.variant_attribute_value,
  variant_attributes = excluded.variant_attributes,
  custom_fields = excluded.custom_fields,
  is_active = true;
