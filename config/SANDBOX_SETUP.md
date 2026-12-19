# Sandbox de B2B Conecta

Estado actualizado el 23/10/2026. La base y los archivos de DEV fueron replicados al sandbox con autorización del usuario. **La equivalencia de integraciones externas y las pruebas completas de negocio siguen pendientes.**

## Destinos

| Uso | Proyecto | Organización / conexión |
|---|---|---|
| DEV, referencia de lectura | kdrccmqcrruixuworlmz | B2B Conecta C.A. / B2B CONECTA C.A. |
| Sandbox, destino de ensayos | czswojzpekcsisudgfsg | B2B Conecta / Primary |

Dashboard: https://supabase.com/dashboard/project/czswojzpekcsisudgfsg
App local: http://localhost:3001

El código se ejecuta en Windows; la base está alojada en Supabase y requiere Internet. El proyecto sandbox se creó en us-east-1 con coste adicional cotizado de US$0/mes en Free. DEV está en ca-central-1 y un plan distinto: esto no es una réplica de infraestructura/rendimiento.

## Qué se trasladó

| Elemento | Resultado |
|---|---|
| Tablas públicas | 37, todas con RLS |
| Columnas / restricciones / índices | 505 / 216 / 116 |
| Políticas public y storage / triggers públicos | 100 / 48 |
| Funciones SQL | 314 definiciones coincidentes al normalizar saltos de línea |
| Permisos examinados | Coinciden 733 grants de tablas y ACL de 314 funciones; vistas también coinciden |
| Migraciones | 178 versiones y nombres coincidentes |
| Productos / pedidos | 209 / 116 |
| Perfiles / usuarios Auth / identidades | 28 / 29 / 29 |
| Archivos Storage | 34 objetos, 64.134.229 bytes, en seis de los ocho buckets |
| Verificación de archivos | Descarga desde DEV, carga en sandbox y comparación SHA-256 de los 34 objetos |
| Relaciones de datos | Comprobación de claves foráneas sin filas huérfanas |
| Secuencias de identificadores | Alineadas con los máximos importados |

El usuario autorizó expresamente copiar identificadores, correos, identidades y hashes de contraseña, excluyendo sesiones y tokens activos. Se copiaron solo esos campos de autenticación y los estados de confirmación/bloqueo necesarios. Los metadatos de presentación de Auth no se duplicaron íntegramente. El perfil comercial permanece copiado.

Las 35 tablas de negocio examinadas se copiaron desde una instantánea de DEV. Las dos tablas de destinos push quedaron vacías. En la comparación posterior, 32 tablas coincidieron por hash textual; las diferencias de JSON numérico en descuentos y valoraciones resultaron equivalentes al normalizar su escala (144 registros examinados, cero diferencias semánticas). El acceso de prueba añadió un evento de login y actualizó la actividad de un perfil en sandbox. Las tareas programadas también pueden hacer evolucionar sus datos.

Los enlaces de Storage que contenían la URL de DEV se adaptaron a la URL del sandbox. Los paths se conservaron para mantener las relaciones con facturas, mensajes, comprobantes, logos y documentos.

## Aislamiento que se conserva

- Cada proyecto utiliza sus propias claves y sesiones.
- No se copiaron tokens de dispositivos, suscripciones Web Push, sesiones, refresh tokens ni códigos de recuperación/confirmación activos.
- La instalación Profit copiada permanece deshabilitada con una credencial inutilizable; hace falta una instalación o credencial exclusiva de ensayo antes de conectarla.
- Vault del sandbox sigue sin secretos de DEV. No está activado el despacho externo de notificaciones.
- Site URL del sandbox: http://localhost:3001. Se verificaron seis retornos: localhost y 127.0.0.1 en puertos 3000/3001, y los dos enlaces móviles observados en DEV. Los destinos de DEV/producción no se añadieron a los retornos del sandbox.
- No se modificaron tablas ni configuración de DEV. La descarga usó un acceso ficticio de administrador y cerró su sesión al terminar.

## Funciones Edge

Las fuentes desplegadas de push en DEV coinciden con el repositorio. DEV tiene push y Profit; sandbox incluye además map-coverage y product-share-preview que ya se habían preparado.

| Función | Estado |
|---|---|
| send-push-notification | Desplegada; sin autorización responde 401. Faltan credenciales propias de FCM/VAPID y Vault para entrega |
| profit-stock-sync | Admite exactamente DEV y sandbox; MAIN sigue bloqueado. Sin credencial responde 401. Falta lote real con instalación de prueba |
| map-coverage | Desplegada; sin token responde 401. Falta token de prueba |
| product-share-preview | Responde 200 y genera enlaces locales para sandbox; requiere alojamiento público para compartir fuera de este equipo |
| sandbox-storage-import | Importador temporal finalizado. Código reemplazado por respuesta 410; no realiza cargas. Su token local se eliminó |
| send-account-email | Sin código de entrada en este checkout; no desplegada |

El importador temporal exigía un token de un solo ensayo, sesión del administrador ficticio, proyecto exacto y uno de los 34 paths/tamaños autorizados; tenía caducidad. Se cerró explícitamente al verificar la transferencia.

## Verificación repetible

Desde el repositorio en PowerShell, con Flutter configurado según docs/LOCAL_QA_WINDOWS.md:

```powershell
.\scripts\local_qa.ps1 -Action verify -Environment sandbox -Port 3001
.\scripts\sandbox_smoke.ps1
node --test scripts/test_sandbox_functions.mjs
node scripts/test_sandbox_storage.mjs
node scripts/preview_web_local.cjs
```

Últimos resultados:
- Suite Flutter previa a la copia de datos: 265 pruebas aprobadas y build web correcto.
- Analizador: 137 avisos informativos; cero errores o advertencias.
- Funciones: 16 pruebas aprobadas.
- Acceso REST de aliado, importador y administrador correcto tras copiar datos. Catálogo visible por REST: 95 productos; pedidos visibles: 89, 33 y 116 respectivamente. Las cantidades totales de SQL y las visibles por RLS/UI tienen distinto alcance.
- Probes de las cuatro funciones esperadas correctos.
- El .env servido por localhost respondió 200 y apuntó a sandbox, sin referencia al proyecto DEV.
- La vista visual local mostró el catálogo del aliado. Todavía no se certificó compra completa ni el recorrido visual de los otros dos roles.
- SQL de integridad reproducible: supabase/scripts/verify_sandbox_replica.sql.

Las interrupciones de turnos no implicaron pérdida de la transferencia. Hubo errores transitorios de red; los scripts reutilizaron descargas verificadas y la carga terminó 34/34 con hashes iguales.

## Pendiente para equivalencia completa

1. **Correo:** DEV usa SMTP externo (Gmail, puerto 587). La contraseña guardada está oculta. Configurar credenciales propias de ensayo y comprobar confirmación/recuperación.
2. **Google:** DEV tiene Google habilitado. Hace falta su configuración de ensayo y autorizar el callback https://czswojzpekcsisudgfsg.supabase.co/auth/v1/callback en Google Cloud.
3. **Push móvil/web:** preparar credenciales de Firebase y VAPID, secretos de despacho y pruebas con dispositivos del sandbox.
4. **Profit:** crear credencial de instalación exclusiva y verificar un lote con el conector, duplicados, conflictos y stock.
5. **Alojamiento:** preparar un destino público de pruebas y sus rewrites; localhost no reproduce el alojamiento de Vercel ni permite crawlers externos.
6. **Recorridos de negocio/plataformas:** compras, cantidades, pagos, facturas, mensajes, despacho, administración y posventa; Android/iOS en dispositivos.
7. **Seguridad:** revisar los avisos existentes sobre funciones SECURITY DEFINER y search_path. Replicar permisos no certifica su seguridad.

El archivo config/env/sandbox-integrations.env.local está preparado y excluido de Git para configurar las integraciones. No debe empaquetarse con Flutter. Supabase es accesible; lo pendiente son credenciales de proveedores externos que no se pueden volver a leer completas desde su configuración guardada.

## Evidencia y recuperación

Los respaldos de antes de la copia, la instantánea autorizada y los registros de archivos están en build/local-audit/replica-private/, excluido de Git. Contienen información privada; no publicarlos ni incluirlos en el build web. Los tokens de sesión de las operaciones se mantuvieron en memoria.

Manifiestos de estructura: build/local-audit/dev-sandbox-manifests.json. Comparación posterior: build/local-audit/replica-table-hashes.json. Resultados de los archivos: build/local-audit/replica-private/storage-upload-results.json.

La preparación del esquema aplicó las primeras 15 migraciones individualmente y el resto en lotes ordenados. Su historial se normalizó con las 178 versiones/nombres originales; statements no conserva el SQL individual. Los archivos de migración del repositorio son la fuente.

No volver a ejecutar supabase/seed.sql para restaurar esta réplica: el seed sustituye datos demo y no reproduce la instantánea ni restaura los archivos. No existe todavía un reset completo automatizado. Antes de una restauración, verificar siempre que el destino sea czswojzpekcsisudgfsg y usar el respaldo correspondiente.
