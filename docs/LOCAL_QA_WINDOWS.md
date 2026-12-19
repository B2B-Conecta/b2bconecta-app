# Pruebas locales en Windows

Preparado el 23 de octubre de 2026 en `E:\B2B-Conecta-App`, desde `dev` en el commit `c421bfeb8e8975777f7ebbf930620262afde0829`.
Rama de trabajo: `audit/local-baseline-2026-10-23`.

## Entorno actual

El cliente se ejecuta en este equipo y se conecta al **sandbox dedicado de Supabase**, `czswojzpekcsisudgfsg`, en la organización B2B Conecta.
Compras, mensajes, archivos y modificaciones hechos desde esta compilación local se guardan en el sandbox.
La base está alojada en Supabase y requiere Internet. Después de la autorización del usuario se copiaron los datos y los 34 archivos de DEV, incluidos los accesos autorizados. Es una réplica de datos en un proyecto separado; no es una base Docker local. Las integraciones externas todavía requieren configuración propia.
Detalle de preparación y límites: [SANDBOX_SETUP.md](../config/SANDBOX_SETUP.md).

Flutter instalado: **3.24.4 / Dart 3.5.4**, igual al valor predeterminado del build de Vercel.
El SDK está fuera del repositorio y no se cambió la configuración permanente de Windows.

## Arranque en PowerShell

Para utilizar el paquete compilado, desde la carpeta del repositorio:

```powershell
node scripts/preview_web_local.cjs
```

Abra `http://localhost:3001`. Esta vista previa sirve `build/web`, admite solo builds LOCAL/DEV/SANDBOX y escucha únicamente en `127.0.0.1`.
Para reflejar cambios de código, vuelva a compilar antes de recargar. No ofrece hot reload ni reproduce todos los servicios de Vercel.

Para desarrollo con Flutter:

Desde la carpeta del repositorio:

```powershell
$env:B2B_FLUTTER_SDK = 'C:\Users\DMIN\.codex\visualizations\2026\10\23\01a168d2-257d-7433-85c1-be8a98e290e4\tools\flutter'
$env:PUB_CACHE = 'C:\Users\DMIN\.codex\visualizations\2026\10\23\01a168d2-257d-7433-85c1-be8a98e290e4\tools\pub-cache'
.\scripts\local_qa.ps1 -Action serve -Environment sandbox
```

Abra `http://localhost:3000` en Chrome o Edge. Ctrl+C detiene el servidor.
El lanzador usa `web-server` y no abre otro perfil de navegador. Reinicie Flutter cuando cambie el entorno.

## Configuración

| Archivo | Uso |
|---|---|
| `config/env/sandbox.env` | Plantilla compartida del sandbox dedicado |
| `config/env/sandbox.env.local` | Configuración pública real del sandbox, excluida de Git |
| `config/env/staging.env` | Plantilla compartida de DEV |
| `config/env/staging.env.local` | Configuración pública real de DEV, excluida de Git |
| `.env` | Configuración pública que Flutter empaqueta |
| `config/env/qa.env.local` | Credenciales ficticias, excluidas de Git y del paquete Flutter |

El lanzador admite solo LOCAL/DEV/SANDBOX, usa sandbox por defecto, valida la URL, rechaza claves secretas y copia una lista explícita de variables públicas.
No copie credenciales QA o secretos de servidor al `.env` de Flutter.
Para OAuth, confirmación y recuperación, el sandbox debe permitir `http://localhost:3000` entre sus URLs de retorno; pendiente de configurar y verificar.
Un login correcto no verifica por sí solo esos recorridos de correo.
Si usa la vista previa en el puerto 3001, también deberá permitir ese origen para comprobar enlaces de correo/OAuth.

En esta revisión, el servidor de desarrollo de Flutter dejó de servir `.env` y `FontManifest.json` al recargar. La vista previa del paquete compilado se añadió para verificar esos recursos por separado.

## Verificación repetible

```powershell
.\scripts\local_qa.ps1 -Action verify -Environment sandbox -Port 3001
```

Ejecuta analizador, suite Flutter completa y compilación web de release. Registros en `build/local-audit/`, excluido de Git.
El analizador usa `--no-fatal-infos`: errores y advertencias siguen siendo fallos; las sugerencias informativas quedan visibles sin bloquear.
El registro inicial, anterior a la corrección, está en `build/local-audit/baseline/`.

Para comprobar Auth, catálogo y lectura de pedidos de los tres roles contra el sandbox, y respuestas básicas de las cuatro funciones:

```powershell
.\scripts\sandbox_smoke.ps1
```

Lee las cuentas de `qa.env.local`, cierra sus sesiones al terminar y guarda resultados sin tokens ni contraseñas en `build/local-audit/`.
No sustituye una prueba de compra ni una auditoría completa de permisos.

En una nueva copia, prepare las dependencias con:

```powershell
.\scripts\local_qa.ps1 -Action prepare -Environment sandbox
```

En este equipo la descarga concluyó, pero Flutter avisó que falta soporte de enlaces simbólicos para complementos nativos de Windows.
Las pruebas y el build web inicial pudieron ejecutarse con las dependencias descargadas. No se cambió el Modo de desarrollador.
La compilación directa de Flutter no reproduce por sí sola los rewrites de Vercel ni la inyección de Web Push de `scripts/build_web_vercel.sh`.

## Base completamente local y otras plataformas: pendientes

No se encontraron Docker ni Supabase CLI. Para aislar los datos hay que instalar/iniciar esas herramientas y verificar el destino antes de cualquier reset.
`supabase/config.toml` tiene SMTP externo activado, aunque la guía describe Inbucket como predeterminado local.
Debe seleccionarse correo local de captura antes de un ensayo aislado: la configuración actual podría requerir credenciales o enviar correos reales.
Después de obtener las claves públicas locales, complete `config/env/local.env.local` y seleccione `-Environment local`.

El SDK/JDK de Android y un dispositivo virtual se prepararon en E: con un perfil separado de Flutter. Uso, estado de compilación y activación pendiente de la aceleración: [ANDROID_QA_WINDOWS.md](ANDROID_QA_WINDOWS.md). iOS requiere macOS/Xcode.
Una compilación web no certifica esas plataformas; tener el SDK tampoco sustituye ejecutar la app nativa.
