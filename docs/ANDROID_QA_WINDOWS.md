# Android de pruebas en Windows

Preparación iniciada el 23/10/2026 y retomada el 24 y el 26/10/2026. Se utiliza el sandbox de Supabase czswojzpekcsisudgfsg. No es una publicación en Google Play ni una prueba ya completada en un teléfono.

## Ubicación de las herramientas

Todas las herramientas nuevas, descargas grandes, cachés y datos del emulador se guardan en E:/B2B-Conecta-App/.local-tools/. Esta carpeta está excluida de Git y queda fuera de build/, por lo que limpiar una compilación Flutter no elimina el SDK.

| Componente | Carpeta en E:/B2B-Conecta-App/ |
|---|---|
| Flutter 3.24.4 / Dart 3.5.4 | .local-tools/flutter/ |
| Dependencias de Dart | .local-tools/pub-cache/ |
| Java 17, Eclipse Temurin | .local-tools/android/java/ |
| SDK y herramientas Android | .local-tools/android/sdk/ |
| Caché Gradle | .local-tools/android/gradle/ |
| Datos del emulador | .local-tools/android/avd/ |
| Preferencias y claves locales Android | .local-tools/android/user-home/ |
| Archivos temporales de los procesos de QA | .local-tools/android/tmp/ |

Los scripts cambian variables únicamente en su proceso o sesión; no modifican permanentemente PATH ni la configuración global de Flutter. Flutter usa un perfil de configuración privado en .local-tools/android/user-home/flutter-config/ mediante APPDATA del proceso. En ese perfil se selecciona Android y se desactiva el destino de escritorio Windows, por lo que esta preparación no exige habilitar el modo de desarrollador de Windows para crear enlaces de plugins de escritorio. La copia de Flutter utilizada previamente para la web en C: se conserva. Las referencias internas del Flutter de Android y las de la aplicación se regeneraron para usar las dependencias de E:.

El componente «Plataforma de hipervisor de Windows» pertenece al sistema operativo y se instala donde está Windows. No es el SDK ni contiene el disco del Android virtual.

## Uso habitual

Desde una terminal PowerShell, en E:/B2B-Conecta-App:

    .\scripts\android_qa.ps1 -Action doctor

Para compilar un APK de ensayo para el emulador x64:

    .\scripts\android_qa.ps1 -Action build

Para incluir también dispositivos ARM en el APK:

    .\scripts\android_qa.ps1 -Action build -TargetPlatform 'android-arm,android-arm64,android-x64'

Salida estándar de Flutter: build/app/outputs/flutter-apk/app-debug.apk. Es un APK debug de pruebas, no un paquete de tienda. El identificador actual de aplicación es ve.com.b2bconecta.app; el script de ejecución usa exclusivamente emuladores para no sustituir automáticamente una instalación en un teléfono personal.

Para verificar el APK generado:

    .\scripts\verify_android_apk.ps1

Este comando comprueba la firma, el manifiesto, las arquitecturas y la configuración pública empaquetada. Rechaza una URL distinta del sandbox, un retorno distinto del móvil, claves de servidor o archivos privados de QA. Guarda el tamaño y SHA-256 en build/local-audit/android-apk-verification.json. Esta verificación no sustituye el arranque y las pruebas de la aplicación.

Para iniciar el Android virtual preparado:

    .\scripts\android_qa.ps1 -Action emulator

Y, en otra terminal, ejecutar la aplicación:

    .\scripts\android_qa.ps1 -Action run -Device emulator-5554

El identificador del dispositivo puede variar si hay otros emuladores abiertos. El comando doctor también muestra los dispositivos conectados.

## Configuración de pruebas

android_qa.ps1 reutiliza la validación de configuración pública de local_qa.ps1, comprueba la URL del sandbox y usa el retorno móvil ve.com.b2bconecta.app://auth-callback. Al finalizar restaura el archivo .env anterior, para conservar la configuración de la vista web.

También guarda una copia recuperable en .local-tools/android/qa-environment-backup.json mientras compila o ejecuta la app. Si el proceso se cierra de golpe, el siguiente comando build o run recupera esa copia antes de continuar. Un bloqueo de archivo impide que dos ejecuciones del script cambien .env a la vez. La restauración se comprobó en cinco escenarios aislados: finalización normal, compilación fallida, interrupción anterior, ausencia de un .env previo y ejecución simultánea. No ejecutar otros comandos que cambien .env mientras compila Android.

Las contraseñas de las cuentas QA y los secretos de las integraciones no se incluyen en el APK. El archivo config/env/qa.env.local sigue siendo independiente de la configuración pública del cliente. Google, correo y notificaciones de sandbox requieren sus comprobaciones específicas cuando se completen sus credenciales.

## Aceleración y recursos

El equipo dispone de aproximadamente 8 GB de RAM y un Intel i5-7500 con virtualización de firmware activada. El dispositivo creado se llama B2B_Sandbox_API_36 y utiliza el perfil Pixel 5, Android 16/API 36, Google APIs y ABI x86_64. Se usa una configuración contenida: emulador con 1.536 MB y dos núcleos, renderizado SwiftShader y partición de datos de 4 GB; Gradle con un trabajador y máximo local de 1.536 MB para su heap Java. Conviene compilar antes de abrir el emulador y cerrar aplicaciones que consuman mucha memoria si Windows empieza a usar intensamente el disco.

Guardar las herramientas en E: no aumenta la RAM del equipo. En la revisión del 26/10 había aproximadamente 447 MB de RAM libre; esto puede ralentizar la compilación aunque el disco E: tenga espacio suficiente. No se cerraron aplicaciones del usuario automáticamente.

La plataforma de hipervisor de Windows fue habilitada con autorización del usuario. Tras el reinicio del 26/10 se comprobó HypervisorPresent=true y emulator -accel-check terminó con código 0: WHPX instalado y utilizable. El agente no inició el reinicio; Windows lo registró como un cierre inesperado y la compilación interrumpida se reanudó con un límite de memoria más bajo.

Si después de reiniciar sigue fallando, revisar la activación del hipervisor al arrancar y el estado de Windows Hypervisor Platform. Evitar instalar varios controladores de virtualización como solución automática. El script scripts/enable_android_acceleration.ps1 requiere una terminal con permisos de administrador y registra el resultado en .local-tools/android/windows-acceleration.json.

Durante el empaquetado se produjo un AccessDeniedException al renombrar una entrada temporal de la caché de Gradle. Se recuperó esa entrada concreta, una vez cerrado Gradle, conservando sus metadatos generados. El error tiene antecedentes en [Gradle sobre Windows](https://github.com/gradle/gradle/issues/28948); esa similitud no demuestra qué proceso bloqueó el archivo en este equipo. El registro local es build/local-audit/android-cache-recovery.json.

## Descargas y verificación

Las herramientas de línea de comandos proceden de Google; Java procede de Eclipse Adoptium. Sus archivos iniciales se verificaron con SHA-256. Para los paquetes Android se utilizan los checksums publicados en los metadatos oficiales de Google. Algunos metadatos antiguos usan SHA-1; no se inventa una firma adicional para ellos.

Los paquetes grandes que se detuvieron se descargan mediante fragmentos reanudables con comprobación de rango, tamaño y checksum del archivo completo. scripts/download_android_package.ps1 utiliza PowerShell 7 y solo admite el repositorio HTTPS oficial de Android y destinos dentro de .local-tools/android/.

La licencia principal del SDK fue aceptada con autorización explícita del usuario. Flutter doctor también informa de siete acuerdos no aceptados del catálogo general: Google TV, XR, ARM DBT, SDK preview, GDK, MicroXR y MIPS. Esos componentes no están instalados ni forman parte de esta configuración; no se aceptaron contratos adicionales para borrar una advertencia del diagnóstico. Las referencias de licencia registradas para los paquetes instalados se conservaron en build/local-audit/android-installed-license-refs.json. No se activaron versiones preview o canary.

El NDK fijado por el proyecto es 26.1.10909125; la plataforma de compilación es API 36. El proyecto utiliza AGP 8.6.0 y Gradle 8.7; AGP 8.6 documenta soporte hasta API 35, por lo que la compatibilidad con API 36 debe observarse en la compilación y no darse por certificada solo por tener instalado el SDK. Android Studio no se instaló: esta preparación usa las herramientas oficiales de línea de comandos.

La compilación también solicitó las plataformas 33, 34 y 35 porque algunos complementos fijan sus propias versiones. Se instalan en el mismo SDK de E: utilizando la licencia principal ya aceptada. No cambia la versión de Android objetivo de la aplicación.

Referencias oficiales: [preparación Android para Flutter](https://docs.flutter.dev/platform-integration/android/setup), [aceleración del emulador](https://developer.android.com/studio/run/emulator-acceleration) y [compatibilidad de AGP 8.6](https://developer.android.com/build/releases/agp-8-6-0-release-notes).

## Estado de verificación

- Java, Flutter, SDK, NDK, Gradle y cachés de dependencias preparados en E:.
- Distribución Gradle 8.7 verificada con el SHA-256 publicado por su proveedor.
- Dependencias de Flutter obtenidas respetando pubspec.lock; no se actualizaron versiones de la aplicación.
- SDK Manager reconoce los componentes instalados y emulator -list-avds reconoce B2B_Sandbox_API_36.
- APK debug universal generado el 26/10/2026: build/app/outputs/flutter-apk/app-debug.apk, versión 1.3.24+39, 235.011.768 bytes. Registro correcto: build/local-audit/android-build-after-restart-2026-10-26.txt.
- Firma del APK, configuración pública del sandbox y retorno móvil verificados. Manifiesto: API mínima 24 y objetivo 36. Informe con arquitecturas y SHA-256: build/local-audit/android-apk-verification.json.
- Aceleración WHPX comprobada y Android 16 arrancado. APK instalado en emulator-5554; el registro de Flutter confirmó la inicialización de Supabase dentro de la app. Esto no comprueba todavía un ingreso autenticado ni un recorrido de compra.
- Revisión visual pendiente: el control de pantalla encuentra la ventana Qt del emulador, pero la captura falla con «window capture timed out» o «FrameArrived timed out»; un intento de clic accesible devolvió «coordinate input geometry is unavailable». El usuario confirmó que la ventana estaba visible. Reabrir el emulador con ventana normal, probar la otra conexión de control y restablecer su sesión no resolvieron la captura. La app está ejecutándose y Flutter conectó con su servicio de depuración; no se han validado visualmente sus pantallas nativas.
- Estado resumido para retomar el trabajo: build/local-audit/android-preparation.json.
