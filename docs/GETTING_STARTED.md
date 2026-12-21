# Getting started — B2B Conecta

Flutter + Supabase. Mapa del código: [`ARCHITECTURE.md`](ARCHITECTURE.md). Entornos: [`config/ENVIRONMENTS.md`](../config/ENVIRONMENTS.md).

En Windows/PowerShell: [`LOCAL_QA_WINDOWS.md`](LOCAL_QA_WINDOWS.md).

## Requisitos

- Flutter SDK (Dart `>=3.5.0`)
- Supabase CLI
- Docker (solo para backend local)
- Copia de keys: Dashboard → Project Settings → API (URL + publishable/anon). **Nunca** service_role en el cliente.

## 1. Clonar y entorno

```bash
git checkout dev
cp .env.example .env
# Keys reales: copiar config/env/<env>.env.local.example → config/env/<env>.env.local
bash scripts/use_env.sh local          # o staging | mobile-staging | production
```

`use_env.sh` escribe `.env`. Flutter **embebe** ese archivo: tras cambiar de entorno, reinicia la app (hot reload no recarga `.env`).

| Target | Para qué |
|--------|----------|
| `local` | Docker en tu máquina |
| `staging` | Web contra Supabase DEV |
| `mobile-staging` | APK/iOS QA contra DEV |
| `production` / `mobile-production` | MAIN / store — no usar mientras desarrollas |

## 2. Backend local

```bash
supabase start
bash scripts/use_env.sh local
supabase db reset --yes                 # aplica las migraciones vigentes + seed.sql (solo local)
bash scripts/run_web_local.sh           # http://localhost:3000
```

Sin `supabase start`, `db reset` responde `supabase start is not running`.

Usuarios seed (solo local):

| Rol | Email | Contraseña |
|-----|--------|------------|
| Owner (Cuentas) | `owner@motoconecta.seed` | `admin123` |
| Admin | `admin@motoconecta.seed` | `admin123` |
| Aliado | `aliado1@motoconecta.seed` | `aliado123` |
| Importador | `importador1@motoconecta.seed` | `importador123` |

Si el reset ya corrió y falta el owner, sin borrar el resto:

```bash
supabase db query -f supabase/scripts/seed_local_owner.sql
```

En DEV (proyecto linked), el mismo owner de prueba:

```bash
supabase db query --linked -f supabase/scripts/seed_local_owner.sql
```

No pisa a `gimenopueyo@gmail.com` si ya es owner. El seed completo (`seed.sql`) solo toca cuentas `@motoconecta.seed`.

## 3. Correr la app

```bash
flutter pub get
flutter run -d chrome                         # o un dispositivo
# web con el script del repo (puerto 3000, redirect de Auth):
bash scripts/run_web_local.sh
```

## 4. Rama de trabajo (no tocar `main`)

```bash
git checkout dev
git pull origin dev
git checkout -b feat/nombre-corto
```

- App: `local` o `staging`.
- SQL nuevo: archivo en `supabase/migrations/` con timestamp. Probar con `db reset` local.
- `supabase db push` **solo** al proyecto DEV (`kdrccmqcrruixuworlmz`) cuando el SQL esté estable.
- MAIN (`fzugzjcwdzcwfxgviltw`) solo vía merge `dev` → `main`.

## 5. QA web / móvil contra DEV

```bash
bash scripts/use_env.sh staging
bash scripts/run_web_local.sh

# APK QA:
bash scripts/use_env.sh mobile-staging
bash scripts/build_apk_release.sh
```

Preview Vercel de `dev`: `https://b2bconecta-app-git-dev-b2bconecta.vercel.app`.  
Producción: `https://www.b2bconecta.com.ve`.

Auth (recovery / confirmación): Site URL + Redirect URLs en **cada** Dashboard. Ver `config/supabase-auth-redirects.example`. SMTP: `config/smtp.env` + `bash scripts/configure_supabase_smtp.sh staging`.

## 6. Push (Android/iOS + PWA Web Push)

```bash
cp config/push.env.example config/push.env   # no commitear
npx web-push generate-vapid-keys             # público en Flutter; privado solo en Edge
bash scripts/configure_supabase_push_secrets.sh staging
```

Android/iOS nativo siguen usando FCM (`device_push_tokens`).

La web usa **Web Push estándar (VAPID)** (`web_push_subscriptions`), no FCM en el navegador:

- **Escritorio** (Safari 16+ en macOS 13+, Chrome/Edge): activar con el botón *Activar notificaciones en esta Mac/PC* (gesto de usuario obligatorio). Las alertas van al Centro de Notificaciones con la pestaña en segundo plano.
- **iPhone/iPad**: **Añadir a pantalla de inicio** y activar el permiso en Cuenta y seguridad.

Service worker: `web/firebase-messaging-sw.js` (scope raíz) + handlers en `web/push/handlers.js`. El build de producción también inyecta los handlers en `flutter_service_worker.js` (`scripts/inject_web_push_sw.sh`).

Variables:

| Dónde | Clave |
|-------|--------|
| `.env` / Vercel | `NEXT_PUBLIC_WEB_PUSH_VAPID_PUBLIC_KEY` |
| `config/push.env` + Edge secrets | `WEB_PUSH_VAPID_PRIVATE_KEY`, `WEB_PUSH_VAPID_SUBJECT` |

Prueba en local/DEV (no hace falta tocar MAIN): RPC `request_my_web_push_test` o el botón **Enviar prueba** en Cuenta.

## Scripts útiles

| Script | Uso |
|--------|-----|
| `scripts/use_env.sh` | Cambia `.env` |
| `scripts/run_web_local.sh` | Flutter web :3000 |
| `scripts/build_apk_release.sh` | APK |
| `scripts/build_ios_release.sh` | iOS |
| `scripts/build_web_vercel.sh` | Usado por Vercel |
| `scripts/serve_functions_local.sh` | Edge Functions locales |
| `supabase/scripts/reset_operational_data.sql` | Vacía operación y deja seed de usuarios/catálogo |

## Dónde no buscar

- **Schema vigente:** `supabase/migrations/`, no `docs/archive/motoconecta/`.
- **Keys:** `config/env/*.env.local` y `.env` (gitignored), no el código Dart.
- **Lógica de negocio crítica:** RPCs SQL + RLS, no solo widgets.
- **Llamadas al backend desde Flutter:** servicio de dominio (`OrdersService`, `CatalogService`, …). `SupabaseService` sigue existiendo como fachada.
