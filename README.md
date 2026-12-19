# B2B Conecta

B2B Conecta is a Flutter marketplace for wholesale auto parts. Retail workshops buy from wholesalers, wholesalers manage catalog and fulfillment, and the platform team reviews accounts, orders, and commercial operations.

The public product name is **B2B Conecta**. The Flutter package name remains `motolink_pro_app` for historical reasons.

| Documento | Contenido |
|-----------|-----------|
| [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md) | Clone, entornos, local, ramas |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Mapa del código, flujo de pedido, convenciones |
| [`docs/LOCAL_QA_WINDOWS.md`](docs/LOCAL_QA_WINDOWS.md) | Arranque y verificación local en Windows |
| [`docs/REVISION_TECNICA_2026-10-23.md`](docs/REVISION_TECNICA_2026-10-23.md) | Evaluación inicial, evidencia y trabajo pendiente |
| [`config/ENVIRONMENTS.md`](config/ENVIRONMENTS.md) | Proyectos Supabase MAIN vs DEV |
| [`config/SECURITY.md`](config/SECURITY.md) | Qué puede ir en el cliente vs secretos |

## What the product covers

- Retail catalog browsing, favorites, cart, and multi-supplier checkout
- Wholesale inventory, order handling, shipping rules, and pickup points
- Order lifecycle from confirmation through preparation, transit, and delivery
- Payments, receipts, freight, order chat, and post-sale follow-up
- Reputation, ratings, referrals, support tickets, and in-app notifications
- Account profile, fiscal details, document review, and security settings
- Administration for accounts, orders, commissions, reports, and support

## Roles

| Role | Who uses it | Main work |
|------|-------------|-----------|
| Retailer (`aliado`) | Workshop or retail buyer | Browse suppliers, place orders, complete account verification, and manage the store profile |
| Wholesaler (`importador`) | Supplier | Publish inventory, fulfill orders, set commercial conditions, and manage the business profile |
| Administrator (`administrador`) | Platform operator | Review accounts, monitor orders, handle support, and configure platform operations |

Each signed-in account lands in the workspace that matches its role. Access depends on a valid role, a complete profile where required, accepted terms, and an active account status.

## Architecture

The client is a Flutter application for web and mobile. Layouts switch between desktop and mobile shells at the shared breakpoint used by the app.

The backend is Supabase:

- Auth for sign-in, recovery, and session handling
- Postgres with Row Level Security and database functions for business rules
- Storage for logos, documents, and product media
- Realtime updates where the product needs live state
- Edge Functions for notifications, account email, and public catalog views

Domain calls from the client go through feature services such as `OrdersService`, `CatalogService`, and `ProfileService`. `SupabaseService` remains a compatibility facade.

```
lib/
  main.dart
  app/                 bootstrap, shell, theme
  core/                auth, data access, layout, shared widgets
  features/            product domains (catalog, orders, profile, admin, ...)
supabase/
  migrations/          current schema
  functions/           server-side handlers
  seed.sql             local demo data
```

Theme colors come from `B2BThemeExtension`, including light and dark surfaces. New UI should use those tokens rather than fixed colors.

## Development

Requirements:

- Flutter SDK with Dart 3.5 or newer
- Supabase CLI
- Docker, for the local backend

1. Install dependencies:

```bash
flutter pub get
```

2. Copy the environment template and place real values only in gitignored local files:

```bash
cp .env.example .env
bash scripts/use_env.sh local
```

Use `local` while developing. Other targets exist for staging and release builds. After changing the active environment, restart the app. A hot reload does not reload `.env`.

3. Start the local backend and run the web app:

```bash
supabase start
bash scripts/use_env.sh local
supabase db reset --yes
bash scripts/run_web_local.sh
```

The local web script serves the app on port 3000.

You can also run a device or browser target directly:

```bash
flutter run -d chrome
```

Work from a feature branch based on `dev`. Keep schema changes in new migration files, and apply them locally before sharing them.

## Tests

Run the Flutter test suite with:

```bash
flutter test
```

Some tests expect a local Supabase instance. Start the local backend first when a test talks to Auth or the database.

Static analysis:

```bash
flutter analyze
```

## Configuration and secrets

Client builds may include only the public configuration required to reach the API, such as the project URL, the publishable key, and the auth redirect setting. Privileged keys, service-role credentials, private push keys, SMTP secrets, and webhook secrets must stay out of the app bundle and out of git.

Real values belong in gitignored files such as `.env` and `config/env/*.env.local`. Templates under `config/env/` and `config/*.example` use placeholders.

Further reading:

| Document | Contents |
|----------|----------|
| [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md) | Local setup and day-to-day commands |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Code map and order flow |
| [`config/ENVIRONMENTS.md`](config/ENVIRONMENTS.md) | Environment selection |
| [`config/SECURITY.md`](config/SECURITY.md) | Client configuration and secret handling |
