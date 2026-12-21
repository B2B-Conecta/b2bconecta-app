# Evaluación técnica inicial de B2B Conecta

Estado posterior: se completó la réplica autorizada de datos y los 34 archivos de DEV al sandbox. Los accesos ficticios de los tres roles y los hashes de archivos se verificaron, y el importador temporal quedó cerrado. La guía vigente es [SANDBOX_SETUP.md](../config/SANDBOX_SETUP.md); este documento conserva la evaluación inicial y su secuencia de hallazgos. La equivalencia de Google/SMTP/push y los recorridos completos siguen pendientes.

Fecha: 23 de octubre de 2026. Base: rama `dev`, commit `c421bfeb8e8975777f7ebbf930620262afde0829`.
Copia: `E:\B2B-Conecta-App`. Rama local: `audit/local-baseline-2026-10-23`.

## Alcance real

Se preparó la copia local, se trazaron los principales servicios, se ejecutaron la suite original y un build web, y se observaron pedidos/catálogo DEV desde una sesión de minorista.
Este documento no certifica cada línea, todos los recorridos ni todas las plataformas.
No se publicaron cambios en GitHub/Vercel ni se aplicaron migraciones, seeds o resets remotos.
La base aislada y la auditoría profunda de seguridad siguen pendientes.

## Mapa de producto y código

Marketplace B2B de repuestos de motos: el aliado/minorista compra a varios importadores/mayoristas; cada proveedor gestiona catálogo y despacho.
La plataforma añade acceso de empresas, seguimiento, chat, reputación, comisiones y posventa.

Cliente Flutter con backend Supabase: Auth PKCE, Postgres, RLS, funciones RPC, Storage, Realtime y tareas programadas.
No se encontró un servidor de aplicación separado. Las reglas críticas deben comprobarse también en el backend.

```text
main.dart -> AuthGate -> ProfileGate -> MainShell según rol
  -> servicio de dominio -> consulta/RPC Supabase -> modelo -> pantalla

Minorista: catálogo -> carrito multi-mayorista -> checkout RPC
  -> pendiente -> en_preparacion -> pedido_listo -> en_transito -> entregado
  -> pagos/flete, chat, valoración, comisión y posibles casos de posventa
```

| Área | Punto de entrada | Contratos relevantes |
|---|---|---|
| Sesión | `lib/main.dart`, `lib/core/auth/` | Entorno, PKCE, rutas, recuperación |
| Acceso/perfil | `lib/features/onboarding/`, `lib/features/profile/` | Rol, acceso aprobado, términos, documentos |
| Catálogo | `lib/features/catalog/catalog_service.dart` | Búsqueda, filtros, promoción, orden |
| Inventario | `lib/features/inventory/` | Excel, mínimos, stock, fotos, publicación |
| Carrito | `lib/features/cart/cart_service.dart`, `cart_screen.dart` | Cantidad, proveedor, descuento, logística |
| Pedidos | `lib/features/orders/shared/orders_service.dart` | RPC, estados, concurrencia, cancelación |
| Pagos | `lib/features/payments/payments_service.dart` | Comprobantes, revisión, moneda, crédito |
| Logística | `lib/features/logistics/` | Transportista, recogida, flete, destino, ETA |
| Comisiones | `lib/features/commissions/` | Devengo, liquidación, factura |
| Reputación | `lib/features/reputation/` | Cuestionarios, agregados, moderación |
| KYC | `lib/features/kyc/` | Aprobación, rechazo, reenvío |
| Administración | `lib/features/admin/` | Reportes, campañas, cuentas, presencia |
| Notificaciones/chat | `lib/core/notifications/`, `lib/features/orders/shared/` | Suscripciones, adjuntos, no leídos |
| Soporte/referidos | `lib/features/support/`, `lib/features/referrals/` | Tickets, atribución, códigos |
| Backend | `supabase/migrations/`, `supabase/functions/` | SQL vigente y contratos Flutter |

`SupabaseService` es una fachada de compatibilidad extensa. La arquitectura pide añadir funcionalidad a servicios de dominio.

### Volumen medido en el commit inicial

| Superficie | Archivos | Líneas |
|---|---:|---:|
| Cliente Dart | 445 | 111 344 |
| Migraciones SQL | 178 | 42 790 |
| Pruebas Dart | 49 | 5 713 |

Pedidos concentra 83 archivos/25 341 líneas; catálogo 43/13 194; inventario 31/11 907; administración 27/9 961.
Los valores no representan porcentaje revisado ni cobertura de pruebas.

## Evidencia de ejecución

| Comprobación | Resultado |
|---|---|
| Flutter/Dart | 3.24.4 / 3.5.4 |
| Dependencias bloqueadas | Descargadas; aviso de symlinks nativos en Windows |
| Analizador original estricto | 138 observaciones: 137 informativas y 1 advertencia; sin errores reportados |
| Suite original | 252 pruebas correctas y 1 fallida |
| Build web original | Correcto |
| Acceso/registro corregidos | 13 pruebas específicas correctas, incluidos 12 casos nuevos |
| Analizador posterior | 137 informativas; sin errores ni advertencias |
| Suite completa posterior | 265 pruebas correctas, ninguna fallida |
| Build posterior | Correcto; 98,6 s en la ejecución final |
| Arranque visual local | Correcto en Chrome; sesión ficticia de aliado, 92 productos y 87 pedidos en el histórico; catálogo adaptable a 390 px |
| Android/iOS | No ejecutados |
| Base aislada | No disponible |

Logs iniciales: `build/local-audit/baseline/`. Logs actuales: `build/local-audit/`.
El lanzador `scripts/local_qa.ps1 -Action serve -Environment staging` permitió comprobar `http://localhost:3000`. Al recargar se observaron respuestas 404 para assets existentes; el servidor de desarrollo no se considera estable todavía.
Se añadió `scripts/preview_web_local.cjs`: sirve el paquete release desde `http://localhost:3001`, con acceso limitado a localhost y builds LOCAL/DEV. Se comprobaron respuestas 200 y tipos correctos para el HTML, el manifiesto de fuentes, la configuración pública y `/registro`. La comprobación inicial de assets permitió corregir el fallback SPA para que `.env` se sirva como archivo. Se verificó la recuperación de sesión y la carga del catálogo a 390 px, con dos columnas y navegación inferior. Se restauró el tamaño normal del navegador después de la prueba.
Recorrido comprobado: formulario local → Auth DEV → perfil del aliado → catálogo → histórico de pedidos.
No se generaron pedidos, mensajes, pagos ni cargas manuales de archivos para esta comprobación.
Al abrir el servidor antes de terminar su compilación inicial se obtuvo una página vacía; tras terminar y recargar, el arranque fue correcto. La consola conservó ese error anterior y un aviso de depuración de DWDS; no se interpretan como fallos del build release.
Una ejecución intermedia quedó interrumpida por fallos de acceso/escritura en E:; se reinició después de verificar una escritura correcta. Esa ejecución interrumpida no cuenta como resultado de la suite.
Las pruebas existentes cubren cálculos, modelos y widgets, sin demostrar una compra completa.
No se encontró `integration_test` ni una suite SQL de contratos/permisos.
Las pruebas de `supabase/functions/profit-stock-sync/handler_test.ts` no se ejecutaron.

## Hallazgos técnicos y prioridades

| Prioridad | Evidencia y consecuencia | Estado o siguiente acción |
|---|---|---|
| Alta | La prueba del login produjo un overflow horizontal de 14 px en el botón Google | Corregido con texto flexible y pruebas a 320, 390, 800, 839, 840 y 1280 px; caso con texto al 130% |
| Alta | El ciclo incluye varias empresas, documentos, pagos, comisiones y posventa; la suite no lo recorre contra una base aislada | Crear matriz por rol y pruebas de transiciones/concurrencia |
| Alta | Varios métodos de `OrdersService` cargan pedidos sin `range`; la interfaz pagina después | Probar con más de 1000 pedidos y mover filtros/paginación al servidor; límite remoto real no consultado |
| Media | El catálogo limita filas y ordena/pagina parte del resultado en memoria | Probar conjuntos grandes y ranking global; medir solicitudes y volumen |
| Media | El arranque estaba documentado con scripts Bash | Añadido `scripts/local_qa.ps1` y guía Windows |
| Media | SMTP externo activo en configuración local, pero documentación describe Inbucket | Alinear antes de iniciar la base local; sin modificar aún |
| Media | Documentación hablaba de 114/116 migraciones; existen 178 | Retirados los recuentos fijos obsoletos; fechas del nombre no prueban fechas de despliegue |
| Media | Pantallas de inventario/perfil superan 60–79 KB y la fachada de datos ronda 70 KB | Separar responsabilidades gradualmente con pruebas |
| Media | La web comercial habla de pagos dentro de la app; código/UI describen pagos al proveedor y comprobantes | Contrastar redacción con el recorrido; no se certificó una pasarela integrada |
| Media | La accesibilidad DEV siguió mostrando controles de login mientras la imagen mostraba el panel | Reproducir con teclado/lector de pantalla; accesibilidad del panel sin validar |
| Baja | Consola DEV avisó de caracteres sin fuentes Noto adecuadas | Reproducir visualmente y añadir fuente si procede |

Los riesgos de paginación son observaciones del código; no se demostró pérdida de datos con un conjunto grande.

## Metadatos reales de DEV

Consulta de solo lectura en el navegador, proyecto `kdrccmqcrruixuworlmz`:

| Dato | Valor |
|---|---|
| PostgreSQL | 17.6 |
| Tablas públicas / sin RLS | 37 / ninguna |
| Políticas públicas | 64 |
| Funciones públicas / SECURITY DEFINER | 314 / 262 |
| Migraciones | 178; última `20261202120000` |
| Perfiles agrupados por rol | 4 aliados, 21 importadores, 3 administradores |
| Buckets públicos | product-images y promo-campaigns |
| Otros buckets observados | Privados |

Los buckets de facturas, comprobantes y facturas de comisión tenían tamaño/MIME específicos en null.
Esto no descarta límites globales ni demuestra por sí solo una vulnerabilidad.
Coinciden cantidad y última versión de las migraciones; no se compararon hashes de todo el esquema.
RLS activada no equivale a haber validado cada política o función.

## Seguridad: cobertura incompleta

El primer intento de análisis profundo no accedió a E:. Tras reconectar la unidad, el segundo terminó con:

```text
Deep Scan stopped after 3 consecutive unsuccessful discovery workers (limit: 3);
last failure (transient_error): You’ve hit your usage limit.
```

No se recibió un manifiesto exitoso. El complemento dejó de estar disponible y no se pudieron consultar posibles checkpoints.
No hay un informe válido de ese escaneo ni se afirma ausencia de vulnerabilidades.
Consumo de tokens del escaneo: no disponible.
El aviso previo de Daybreak indicó acceso no concedido (`https://chatgpt.com/cyber`).

## Matriz siguiente

| Rol o escenario | Comprobar |
|---|---|
| Minorista | Login, búsqueda, mínimos, carrito, checkout, recepción, valoración |
| Mayorista | Excel, publicación, cantidades, factura, logística, despacho, pagos |
| Administrador | Cuentas, documentos, pagos, comisiones, moderación, reportes |
| Fallos | Doble envío, desconexión, stock concurrente, precio cambiado, sesión vencida |
| Posventa | Comprobante rechazado, cancelación, devolución, reemplazo, crédito |
| Plataformas | Chrome/Edge, Android real, Safari/iOS/PWA; cámara, QR, archivos, enlaces, push |

En la primera comprobación de DEV solo se usó la cuenta ficticia de aliado facilitada por el usuario. Los otros roles no se probaron sobre DEV.

## Sandbox dedicado preparado posteriormente

Por petición del usuario se creó `b2bconecta-sandbox` (`czswojzpekcsisudgfsg`) en la organización B2B Conecta. Se aplicaron las 178 migraciones y el seed del repositorio únicamente en la base nueva, sin copiar datos reales ni modificar DEV/producción.
Quedaron 80 productos, 72 pedidos ficticios, 21 usuarios y 8 buckets vacíos. Las cuentas demo de aliado, importador y administrador creadas por ese seed se comprobaron mediante Auth y REST; las contraseñas permanecen fuera de Git. Los tres roles leen catálogo y sus pedidos según las políticas actuales; el mayorista de prueba ve 8. Esta comprobación no valida por completo el aislamiento entre empresas.

La compilación local ahora apunta al sandbox y responde en `http://localhost:3001`. Se repitieron analizador, 265 pruebas Flutter y build web con resultado correcto (137 avisos informativos; cero errores/advertencias). Se verificó el destino del `.env` empaquetado y la ausencia de credenciales de servidor/QA en él. La automatización del navegador no respondió, por lo que aún falta recorrer visualmente el sandbox.

Se desplegaron cuatro Edge Functions desde sus fuentes, sin trasladar secretos. Los probes verificaron 401 para map-coverage y push sin autorización, 200 para la vista previa pública y 403 para Profit, cuya restricción de entorno sigue admitiendo solo DEV. SMTP, OAuth, entrega de push, carga de archivos y compras completas siguen pendientes. La vista previa pública conserva enlaces al dominio configurado en su código.

Los asesores de seguridad del sandbox señalan 46 funciones sin search_path fijo, 244 SECURITY DEFINER ejecutables por anon y 248 por authenticated, además de siete tablas con RLS sin políticas y protección de contraseñas filtradas desactivada. Las categorías de funciones se superponen. Son señales para revisión de permisos/autorización, no vulnerabilidades confirmadas ni sustituto del escaneo profundo que falló.

Actualización posterior: se adaptaron y desplegaron en sandbox las funciones de Profit y vista previa. Profit admite DEV y sandbox mediante lista exacta, mantiene MAIN bloqueado y devuelve 401 sin credencial. La vista previa genera enlaces locales para sandbox. Pasaron 16 pruebas de funciones y dos recorridos reversibles de Storage (productos y logos), con limpieza de objetos. Esto sustituye los límites de restricción DEV y enlaces de producción descritos en el párrafo anterior. Sigue pendiente el envío de un lote Profit con instalación de prueba y el alojamiento público de los enlaces del sandbox.

El acceso MCP a DEV sigue denegado; el usuario lo solicitará al otro desarrollador. No se puede certificar equivalencia con la configuración efectiva de DEV hasta disponer de esa comparación.

Detalle reproducible, historial normalizado de migraciones, límites y enlaces de remediación: [SANDBOX_SETUP.md](../config/SANDBOX_SETUP.md).

Comandos y límites: [LOCAL_QA_WINDOWS.md](LOCAL_QA_WINDOWS.md).
