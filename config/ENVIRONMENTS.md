# Entornos Supabase — B2B Conecta

Clone y primer run: [`docs/GETTING_STARTED.md`](../docs/GETTING_STARTED.md). Mapa del repo: [`docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md).

Dos proyectos en la org **B2B Conecta C.A.**:

Además existe un sandbox de ensayos en la organización **B2B Conecta**, creado el 23/10/2026. La app local se configuró para usar este sandbox. Preparación y límites: [SANDBOX_SETUP.md](SANDBOX_SETUP.md).

| Rol | Proyecto Supabase | Uso de datos | Env en este repo |
|-----|-------------------|--------------|------------------|
| **Principal (main)** | `b2bconecta-db` (`fzugzjcwdzcwfxgviltw`) | Plantilla limpia + **solo seed** demo | `production` / `mobile-production` |
| **Dev** | `b2bconecta-db-dev` (`kdrccmqcrruixuworlmz`) | Data de trabajo / migración desde staging MotoLink | `staging` / `mobile-staging` |
| **Sandbox (org B2B Conecta)** | `b2bconecta-sandbox` (`czswojzpekcsisudgfsg`) | Réplica autorizada de datos/archivos de DEV; integraciones separadas | `sandbox` |
| **Local** | Docker (`supabase start`) | Seed vía `db reset` | `local` |

## Por qué dos proyectos

Cada entorno = un **project ref** distinto (URL + keys distintas).

## Puesta en marcha

### A) Principal — limpio + seed

```bash
supabase login   # cuenta B2B Conecta
supabase link --project-ref fzugzjcwdzcwfxgviltw
supabase db push
supabase migration list

supabase db query --linked -f supabase/scripts/clean_database_for_seed.sql
supabase db query --linked -f supabase/seed.sql
```

```bash
bash scripts/use_env.sh production
```

### B) Dev — schema (+ data)

```bash
supabase link --project-ref kdrccmqcrruixuworlmz
supabase db push
supabase migration list
```

Datos:

- Para QA aislado, usar el sandbox dedicado; no volver a ejecutar seeds sobre DEV como parte de estos ensayos.
- Opción rápida QA: `seed.sql` también en DEV (incluye enrichment de catálogo).
- Fotos del seed (generadas): `supabase/seed_assets/product-images/` →  
  `bash scripts/upload_seed_product_images.sh staging`  
  luego `supabase db query --linked -f supabase/scripts/seed_enrich_catalog.sql`  
  (o re-ejecutar `seed.sql` completo tras el upload).
- Opción real: dump/restore desde staging MotoLink (`lwrqjpqyitnveizshawc`).

```bash
bash scripts/use_env.sh staging
```

Auth: Site URL + Redirect URLs en **cada** Dashboard (main y dev).
Ver `config/supabase-auth-redirects.example`.

### SMTP (confirmación de correo + recuperación de contraseña)

Sender: `b2bconecta.ve@gmail.com` (Gmail App Password).

1. Copiar `config/smtp.env.example` → `config/smtp.env` y pegar `SMTP_PASS`.
2. Aplicar en remoto:
   ```bash
   bash scripts/configure_supabase_smtp.sh staging    # b2bconecta-db-dev
   bash scripts/configure_supabase_smtp.sh production # b2bconecta-db
   ```
3. Local: por defecto Inbucket (`http://127.0.0.1:54324`). Para Gmail real, ver comentarios en `supabase/config.toml` → `[auth.email.smtp]`.
4. Vercel / web: en runtime web la app usa `Uri.base.origin` (+ `/registro` en
   alta Gmail). `SUPABASE_AUTH_REDIRECT_URL` en Vercel documenta el origen
   canónico; el deep link móvil (`ve.com.b2bconecta.app://…`) solo aplica a
   builds `mobile-*`. Allow-list obligatorio en cada Dashboard:
   - Production Site URL → `https://app.b2bconecta.com.ve`
   - Redirect: `https://app.b2bconecta.com.ve/**`, `https://www.b2bconecta.com.ve/**`,
     `http://localhost:3000/**`, deep link móvil
   - Preview `dev` → `https://b2bconecta-app-git-dev-b2bconecta.vercel.app`
   - Si falta `localhost` en Redirect URLs, OAuth vuelve al Site URL (salto de dominio).


## Mapeo CLI ↔ app

| Comando | Apunta a |
|---------|----------|
| `bash scripts/use_env.sh production` | Main limpio + seed |
| `bash scripts/use_env.sh staging` | Dev (`kdrccmqcrruixuworlmz`) |
| `bash scripts/use_env.sh sandbox` | Sandbox (`czswojzpekcsisudgfsg`) |
| `bash scripts/use_env.sh mobile-production` | Main + deep link móvil |
| `bash scripts/use_env.sh mobile-staging` | Dev + deep link móvil |
| `bash scripts/use_env.sh local` | Docker |

## Refs históricos (MotoLink, solo referencia)

- Staging antiguo: `lwrqjpqyitnveizshawc`
- Production antigua: `ufrphhiynowsychgxvkn`

No mezclar keys de la org MotoLink con la org B2B Conecta.
