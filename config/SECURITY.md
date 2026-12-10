# Security — MotoLink Pro App

## What belongs in the client app

| Variable | Safe in APK/web bundle? | Notes |
|----------|-------------------------|-------|
| `NEXT_PUBLIC_SUPABASE_URL` | Yes | Public API endpoint |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | Yes | Anon/publishable key; RLS protects data |
| `SUPABASE_AUTH_REDIRECT_URL` | Yes | Redirect allow-list is enforced server-side |

Never embed **service_role**, **FCM server keys**, **VAPID private keys**, or **webhook secrets** in Flutter or commit them to git.

## Gitignored files (never commit)

- `.env` — active environment for local `flutter run` / builds
- `config/push.env` — FCM + Supabase service role for push setup scripts
- `config/env/*.env.local` — real publishable keys per environment

## Committed templates

Files under `config/env/*.env` and `config/*.example` use placeholders (`YOUR_*_PUBLISHABLE_KEY`).  
Copy `config/env/<env>.env.local.example` → `config/env/<env>.env.local` and fill keys from Supabase Dashboard.

## Supabase

- Row Level Security (RLS) is the real boundary; publishable key alone must not grant admin access.
- Rotate keys in Dashboard if a **service_role** or webhook secret was ever exposed.
- Register every auth redirect in **Authentication → URL Configuration** (staging + production).

## Firebase (FCM)

- `google-services.json` / `GoogleService-Info.plist` are client config; restrict API keys in Google Cloud Console by package/bundle ID.
- FCM credentials for Edge Functions live only in `config/push.env` and Supabase secrets.
- Web Push: only `NEXT_PUBLIC_WEB_PUSH_VAPID_PUBLIC_KEY` may live in the Flutter bundle. `WEB_PUSH_VAPID_PRIVATE_KEY` stays in Edge Function secrets.

## Builds

- Release APK/iOS default: `mobile-staging` (QA). Production store builds: `MOTOLINK_BUILD_ENV=mobile-production`.
- After `use_env.sh`, restart Flutter; hot reload does not reload `.env`.
- Flutter embebe `.env` como asset. `scripts/assert_client_env_safe.sh` rechaza claves privilegiadas (`service_role`, `sb_secret_`, claves privadas, secretos SMTP/webhook) y cualquier variable fuera de la lista pública del cliente.
- `scripts/write_build_env.sh` solo escribe URL, clave publicable, redirect y la clave VAPID pública.

## Auth

`supabase/config.toml` aplica al stack local. DEV y producción usan el Dashboard de cada proyecto; hay que comparar ambos antes de desplegar.

- Mínimo de contraseña del servidor local: 6, alineado con login, registro y recuperación. Ajustes pide 8 caracteres y un dígito al cambiar la contraseña.
- El cambio desde Ajustes reautentica con la contraseña actual. `secure_password_change` permanece desactivado hasta validar recuperación en DEV.
- MFA/TOTP de Supabase está desactivado. El login no tiene pantalla de segundo factor.
- Sesión: JWT de 1 hora, rotación de refresh token activa, confirmación de correo activa, PKCE en el cliente.
- Google OAuth usa el origen web actual o el deep link móvil. Esas URLs deben seguir en Redirect URLs del Dashboard.
- La configuración alojada no se cambia desde este repositorio. Revisar en el Dashboard de DEV y de producción que el mínimo, la reautenticación y MFA coincidan con estos flujos.

## Cabeceras web

`vercel.json` envía `nosniff`, `Referrer-Policy`, `X-Frame-Options: SAMEORIGIN`, HSTS, `Permissions-Policy` y `Cross-Origin-Opener-Policy: same-origin-allow-popups`.

La CSP va en `Content-Security-Policy-Report-Only` para observar violaciones sin bloquear Flutter Web, CanvasKit, Supabase, Google OAuth, Web Push ni el píxel de Meta. Cuando los reportes de DEV estén limpios, se puede pasar la misma política a `Content-Security-Policy`.

## Validar antes de desplegar

DEV:

- Login con correo y contraseña, registro, recuperación y confirmación en el mismo navegador.
- Continuar con Google en web y el retorno al origen de DEV.
- Carga de Flutter Web, fotos, mapas si se usan, y Web Push.
- En la consola del navegador, revisar reportes de CSP sin bloquear esos flujos.
- `bash scripts/assert_client_env_safe.sh` sobre el `.env` del build.

Producción:

- Los mismos flujos contra `https://www.b2bconecta.com.ve` y el deep link `ve.com.b2bconecta.app://auth-callback`.
- Confirmar en el Dashboard de producción el mínimo de contraseña, confirmación de correo, MFA y URLs de redirect.
- Verificar que la respuesta de producción incluye las cabeceras y que Google OAuth y Supabase siguen funcionando.
- Confirmar que el artefacto publicado no contiene `service_role`, secretos VAPID privados ni `SMTP_PASS`.
