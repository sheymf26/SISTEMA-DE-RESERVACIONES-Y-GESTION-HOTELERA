# APK Android de prueba — Hotel Paraíso Admin

Generado el 14 de diciembre de 2026, Costa Rica, a partir del panel administrativo existente `frontend/hotel-admin`. Base Git: `127e4422419f560ddc2ebc75532b7f16ecf8329c`, más los ajustes Android locales descritos aquí. No se creó otra aplicación ni se utilizó `hotel-cliente`.

## Archivo físico de entrega

- APK: [../../outputs/SistemaHotelero-Android-debug.apk](../../outputs/SistemaHotelero-Android-debug.apk).
- Ruta absoluta: `C:\Users\jafet\Documents\GitHub\SISTEMA-DE-RESERVACIONES-Y-GESTION-HOTELERA\outputs\SistemaHotelero-Android-debug.apk`.
- Tamaño: **7.494.497 bytes**, 7,49 MB (7,15 MiB).
- SHA-256: `44332813FEC6BA4F8BE0ABFC9416B1D0D941AEBAD0DB9FB43E8601FDC07B2ECF`.
- [Archivo SHA-256](../../outputs/SistemaHotelero-Android-debug.apk.sha256) y [evidencia JSON](../../outputs/SistemaHotelero-Android-debug.json).
- Paquete: **com.programacionv.hotel.admin**. Nombre: **Hotel Paraíso Admin**.
- Versión Android: **1.0**, versionCode **1**. Mínimo declarado: **Android 8.0 / API 26**. Target y compile SDK: **37**.
- APK único debug, firmado automáticamente con el certificado local **Android Debug**. Firma APK v2 verificada mediante apksigner; paquete/versión/permisos verificados mediante aapt. No se generó una firma de producción ni se distribuyó un keystore.

## Herramientas y compilaciones reales

Node 24.21.0; npm 11.19.0; Java/JBR 21.0.11; Gradle 9.8.2; AGP 9.4.1; Android SDK 37. Angular 22.2.3, Ionic 9.0.14 y Capacitor 9.0.0, sin cambiar sus versiones ni reinstalar node_modules.

El wrapper descargó únicamente la distribución Gradle declarada que faltaba en caché. Se usaron el JDK y SDK existentes; la sincronización actualizó los assets Android generados, sin publicar Hosting.

| Comprobación | Resultado |
| --- | --- |
| npm test | **180 pruebas**, 28 archivos, aprobadas |
| npm run android:sync | Angular producción, verificador estático/PWA y Capacitor sync aprobados |
| Gradle :app:assembleDebug | **Aprobado** |
| Gradle :app:testDebugUnitTest | **1 prueba de plantilla**, 0 fallos; no constituye una prueba funcional del hotel |
| Gradle :app:lintDebug | **Aprobado: 0 errores, 24 advertencias** |
| apksigner verify | Firma debug válida, APK Signature Scheme v2 |
| aapt + ZIP | Paquete, mínimo/target SDK, actividad de inicio y permisos correctos; CRC válido |
| Recursos empaquetados | **85 archivos web** idénticos por SHA-256 al build de producción; referencias iniciales presentes |
| Configuración pública empaquetada | Únicamente apiBaseUrl HTTPS; sin servidor de desarrollo remoto |
| Material privado | Sin BAK/BACPAC, SQL, claves privadas, keystores ni patrones de secretos detectados |

Angular advierte que el bundle inicial es 530,16 kB frente al aviso de 500 kB; sigue bajo el límite de error de 1 MB. No se aumentó ese presupuesto.

El primer intento de Lint falló al exportar SARIF: `SarifReporter.computeContext`, `ArrayIndexOutOfBoundsException: Index 24 out of bounds for length 19`. Se mantuvieron el análisis, abortOnError y los informes HTML/XML/texto, y se evitó únicamente ese formato defectuoso. La repetición aprobó; no se suprimieron comprobaciones ni se creó un baseline para esconder errores. Las 24 advertencias incluyen orden del manifest, recursos/iconos heredados, reglas modernas de extracción de datos y avisos de versiones. No impiden generar o verificar este APK. Los informes están en `android/app/build/reports/lint-results-debug.*`.

## Conexión, sesión y permisos

El APK carga su interfaz desde los assets empaquetados. `https://localhost` es el **origen interno del WebView Capacitor**, no una dependencia de un servidor en la PC. No existe server.url ni live reload. La API configurada es exclusivamente:

`https://hotel-api-cr.duckdns.org/api`

Solo la API accede a HotelDB en Hetzner; el APK no incluye un cliente SQL, una cadena de conexión SQL ni credenciales de servidor. No se accedió ni modificó la base de datos durante esta tarea.

Se comprobaron desde el equipo, con TLS validado: `/health` **200**, `/health/ready` **200**, `/api/habitaciones` sin token **401**. El preflight de login para origen `https://localhost` devuelve **204**, el mismo origen permitido y credenciales habilitadas. Estas lecturas no equivalen a probar la red dentro de un celular.

El panel conserva su contrato **WEB** y los permisos que devuelve la API. El access token permanece en memoria y la renovación usa la cookie HttpOnly existente. Se habilitó la aceptación de esa cookie entre el origen interno y la API, y se solicita flush al pasar la actividad a pausa. Android bloquea cookies de terceros por defecto para aplicaciones modernas; se ajustó únicamente este WebView, según [CookieManager de Android](https://developer.android.com/reference/android/webkit/CookieManager#setAcceptThirdPartyCookies(android.webkit.WebView,%20boolean)). No se copian tokens a JavaScript/localStorage ni se cambió autenticación del backend.

El manifest bloquea tráfico HTTP claro y solicita `allowBackup=false`; no se validaron transferencias entre dispositivos de fabricantes concretos. Permisos empaquetados: **INTERNET** y el permiso interno de receptor con protección **signature** generado por AndroidX. No se agregaron permisos de almacenamiento, cámara, ubicación, micrófono o notificaciones. El Service Worker está deshabilitado en plataforma nativa, como ya disponía el frontend.

## Pruebas pendientes en Android real y límites

**No había dispositivo ADB conectado ni AVD configurado.** No se instalaron imágenes de emulador ni se afirma haber instalado, iniciado sesión o navegado físicamente en Android.

- Las pruebas HTTP simuladas aprobaron login, permisos, renovación concurrente y cierre de sesión. Persistencia tras cerrar/reabrir el APK, expiración y teclado/rotación requieren validación física.
- El menú y los formularios conservan el diseño responsive implementado; no se alteraron pantallas. Revisar visualmente login, Dashboard, Recepción, habitaciones, reservas, Cocina y Facturación con una cuenta existente, según sus permisos, sin crear registros durante la prueba.
- Pérdida/recuperación de red: se conserva el tratamiento de errores y reconexión existente, pero no se simuló modo avión en un dispositivo. No es un cliente con operaciones sin conexión: necesita Internet para consultar o guardar datos del hotel.
- Recuperación de contraseña: el panel usa el flujo WEB y el enlace público de Firebase `/restablecer-password`, revisado anteriormente. No hay un deep link que regrese automáticamente al APK. No se enviaron correos ni se restablecieron contraseñas reales.
- **PDF/descargas/impresión:** el panel actual descarga XML mediante Blob y crea una ventana HTML para imprimir comprobantes/cotizaciones. No incluye Filesystem/Share/lector PDF ni un gestor nativo de descargas. Guardar archivos y `window.open/print` no están garantizados en WebView; revisar esas acciones en Android o usar el panel web en un navegador con impresión/guardar como PDF. No se agregó esa funcionalidad. El generador PDF del backend no se modificó.
- Imágenes, sonidos e iconos locales están empaquetados; fotos privadas y reproducción/alertas sonoras requieren la sesión y prueba física. No se agregó un servicio Android para garantizar alertas de Cocina en segundo plano.
- Mantener Android System WebView actualizado; la compatibilidad funcional en un equipo Android 8 concreto no se probó, aunque ese es el mínimo del manifest.

## Instalación en el celular

1. Copiar **SistemaHotelero-Android-debug.apk** al teléfono por USB o un medio privado elegido por el propietario.
2. Abrir el archivo desde Archivos/Descargas. Si Android lo solicita, permitir «Instalar aplicaciones desconocidas» para esa aplicación de archivos.
3. Instalar **Hotel Paraíso Admin** y abrirla, con conexión a Internet.
4. Ingresar con una cuenta existente. Confirmar módulos/roles; cerrar y volver a abrir la app para validar sesión. Probar pérdida y recuperación de red y las acciones de archivo indicadas arriba. No compartir contraseñas por chat.

Para repetir la compilación desde `frontend/hotel-admin`: `npm run android:sync`; luego en `android`, con JAVA_HOME apuntando al JDK 21 y ANDROID_HOME al SDK existente, ejecutar `gradlew.bat :app:assembleDebug :app:testDebugUnitTest :app:lintDebug --no-daemon --max-workers=2 --console=plain`. El APK original queda en `android/app/build/outputs/apk/debug/app-debug.apk`.

## Cambios locales de esta tarea

- `android/app/src/main/java/com/programacionv/hotel/admin/MainActivity.java`: política de cookies del WebView y flush de sesión.
- `android/app/src/main/AndroidManifest.xml`: HTTP claro bloqueado y allowBackup=false.
- `android/app/build.gradle`: corrección del formato de informe SARIF, sin desactivar Lint.
- `.gitignore` del repositorio: excluir el APK, SHA-256 y JSON generados en outputs.
- Este informe. Assets y configuración sincronizados son archivos generados ya ignorados.

Se conservó la rama Pruebas y la base Git. No se hicieron commit/push ni publicaciones; no se modificaron Oracle, Hetzner, Azure, Firebase, credenciales o funcionalidades del backend. El APK entregado es una compilación **debug para pruebas**, no una publicación en Google Play.