# Ionic, Capacitor, PWA y Firebase Hosting

Esta guía corresponde únicamente a frontend/hotel-admin. No utiliza el proyecto, ID, secretos ni código de Tetris. Firebase aloja archivos estáticos; SQL Server y JWT siguen en ASP.NET Core. No se publicó ningún sitio ni se activó facturación.

## Estado y versiones

Ionic ya estaba integrado con componentes standalone, IonApp, IonModal, provideIonicAngular, estilos core y el tema verde/blanco. Se conservó esa implementación y el router Angular. La versión instalada expone sus componentes desde @ionic/angular; no fue necesario convertir pantallas ni reemplazar sus imports.

- Angular y Service Worker: 22.2.3.
- Ionic Angular/Core: 9.0.14.
- Capacitor Core, CLI y Android: 9.0.0.
- Firebase CLI disponible en este equipo: 15.34.1; no se reinstaló.
- Node utilizado: 24.21.0. El proyecto ahora requiere ^24.15.0 o >=26 porque Capacitor CLI 9 requiere Node 24.

Las dependencias y sus versiones quedan en package.json y package-lock.json. No se agregó Firebase SDK, Authentication, Firestore, Functions ni App Hosting.

## Desarrollo local

Desde frontend/hotel-admin:

```powershell
npm ci
npm start
```

Se conserva el comando original: Angular en http://localhost:4200, HTTP y apertura automática del navegador. El proxy de desarrollo sigue enviando /api a https://localhost:7246. El backend se inicia por separado con su perfil https; no se cambiaron sus certificados, CORS, secretos ni configuración JWT.

En desarrollo el cliente usa las rutas relativas /api existentes, sin leer una URL pública. El Service Worker está deshabilitado en desarrollo. No utilizar npm start como servidor de producción.

## Configuración pública de la API

El archivo fuente es **public/assets/configuracion-publica.json**, copiado durante la compilación a **dist/hotel-admin/browser/assets/configuracion-publica.json**.

```json
{
  "apiBaseUrl": null
}
```

Cuando se decida el alojamiento, sustituir null por la URL HTTPS real que incluya el prefijo /api. No colocar cadenas SQL, claves JWT, contraseñas ni tokens. El validador solo admite apiBaseUrl. No hay una URL definitiva inventada.

PublicConfigurationService carga este archivo antes de iniciar la aplicación publicada y no lo almacena en caché. apiEndpointInterceptor aplica el destino a las rutas /api de todos los servicios, incluidas autenticación, perfil y fotos. apiInterceptor conserva la gestión del JWT en memoria y las reglas anteriores; no envía tokens a solicitudes ajenas a /api. Se envían credenciales para la cookie de renovación y ngsw-bypass para excluir las llamadas de API del Service Worker.

Con apiBaseUrl vacío, la interfaz publicada se puede previsualizar, pero una operación real muestra un error claro de configuración y no realiza una petición a un backend ficticio. Si la API configurada está desconectada, se conserva el mensaje de conexión existente.

**Backend preparado para Internet:** Production ahora dispone de CORS explícito para https://sistema-del-hotel.web.app y una cookie SameSite=None, Secure y HttpOnly con comprobación adicional de Origin. Development conserva Strict. No se cambió el código del frontend ni JWT. Configurar el alojamiento real, el proxy y SQL sigue pendiente; las políticas del navegador todavía pueden bloquear cookies de terceros. Véase [la guía del backend](../../Hotel.Api/DESPLIEGUE.md).

Si se elige un proxy bajo el mismo origen en otro alojamiento, el runtime admite /api explícitamente; la configuración estática actual de Firebase no implementa ese proxy y el validador de publicación exige una URL absoluta HTTPS. No se habilitaron Cloud Run, Functions, túneles ni servicios de pago.

## PWA

- Manifiesto: public/manifest.webmanifest.
- Nombre: Sistema de Reservaciones y Gestión Hotelera.
- Nombre corto: Gestión Hotelera.
- Inicio: /login; modo standalone; tema verde oscuro y fondo blanco.
- Iconos de la marca Hotel Paraíso: public/favicon.ico, public/icons/favicon-64.png, hotel-192.png, hotel-512.png y hotel-180.png, más el logo en public/brand/. Se regeneran con Marca/generar_variantes.py.
- Política: ngsw-config.json.
- Registro: provideServiceWorker en app.config.ts, solo producción web; no en npm start ni en el WebView nativo de Capacitor.

Se almacenan únicamente index, JS, CSS, manifiesto e iconos. dataGroups está vacío. No se almacenan respuestas privadas de /api, fotos autenticadas, credenciales, tokens, datos personales ni configuración pública. Las navegaciones /api y assets quedan excluidas del fallback del Service Worker. El shell offline no permite iniciar sesión ni consultar disponibilidad real sin conexión. No hay otra base de datos local.

Firebase proporciona HTTPS en el sitio publicado. El emulador HTTP de loopback sirve para pruebas locales; la instalación final depende del navegador y debe verificarse cuando exista el dominio definitivo. La disponibilidad de habitaciones siempre depende de la API y SQL.

## Capacitor y Android

capacitor.config.ts utiliza:

- appId: com.programacionv.hotel.admin.
- appName: Gestión Hotelera.
- webDir: dist/hotel-admin/browser.
- Origen Android HTTPS y tráfico en claro deshabilitado.
- Sin server.url remota, sin túneles y sin navegación global a dominios externos.

Se generó **android/** con la plantilla oficial de Capacitor. Es el contenedor del panel administrativo existente; no es una aplicación de huéspedes ni incorpora su navegación. Si se desarrolla una app de huéspedes, tendrá otro frontend e identificador.

Se prepararon nombre, paquete, iconos y recursos de inicio propios. Los recursos se encuentran en android/app/src/main/res. Se conservan las rutas y el diseño web. La plantilla declara minSdk 26 y compile/target SDK 37; son requisitos de una futura compilación de Capacitor 9, no SDK instalados o comprobados aquí.

Para actualizar los archivos web del contenedor:

```powershell
npm run android:sync
```

Este comando compila la web y ejecuta cap sync android. No ejecuta Gradle ni genera APK/AAB. No ejecutar cap add otra vez si android ya existe.

Se excluyen de Git assets web copiados, configuración generada, cachés, builds, rutas SDK y firmas privadas. Después de clonar, npm ci y android:sync recrean los archivos ignorados. No se abrió Android Studio ni se ejecutó una compilación nativa.

El dispositivo necesita una API HTTPS accesible y una política de sesión/CORS compatible con su origen (por defecto https://localhost). localhost del teléfono no es el equipo de desarrollo. Sin API pública y sin resolver la renovación de cookies, el contenedor está preparado técnicamente pero no se considera una integración móvil autenticada verificada.

## Firebase Hosting

firebase.json publica únicamente **dist/hotel-admin/browser**, donde Angular genera index.html. No se reutiliza www. Las rutas /login, /dashboard, /habitaciones y /mi-perfil se reescriben hacia index.html. /api, assets e icons quedan fuera del fallback para no devolver HTML en lugar de una respuesta API o de un recurso inexistente.

Se configuran revalidación de recursos, no-store para configuración pública, nosniff y política de referente. En el emulador instalado las respuestas no expusieron los encabezados personalizados: la configuración está revisada, pero los encabezados HTTP finales se deberán comprobar después de un despliegue autorizado. La exclusión del Service Worker y fetch con no-store no dependen de esos encabezados.

El proyecto Firebase comunicado es sistema-del-hotel. .firebaserc sigue pendiente de asociación local con ese proyecto existente. Se ignora localmente para evitar asociar accidentalmente el proyecto de otro trabajo. demo-hotel-admin se utiliza **solo como identificador del emulador**, no corresponde a un proyecto Firebase creado ni desplegado.

## Comandos

| Comando | Resultado |
| --- | --- |
| npm start | Desarrollo HTTP local con apertura de navegador |
| npm run build | Compilación Angular de producción y PWA |
| npm run build:hosting | Compilación y validación de archivos, iconos y política de caché |
| npm run hosting:preview | Compilación y emulador Hosting en http://127.0.0.1:5005 |
| npm run hosting:deploy -- --project ID_REAL_DEL_HOTEL | Publicación explícita, solo después de configurar y autorizar |
| npm run android:sync | Compila la web y sincroniza assets Android; no genera binarios |
| npm run typecheck | TypeScript |
| npm test | Pruebas Angular |

hosting:deploy exige un ID explícito idéntico a projects.default de .firebaserc, rechaza identificadores demo o que contengan Tetris, verifica la API y compila antes de invocar Firebase. También hay una comprobación predeploy. No existe ninguna publicación por GitHub Actions ni al hacer commits. No se ejecutó el comando de despliegue durante este trabajo.

La previsualización funciona sin una API configurada para revisar la interfaz estática; esto no implica que las funciones administrativas puedan operar sin backend.

## Asociar el proyecto real

1. En [Firebase Console](https://console.firebase.google.com/), abrir el proyecto existente sistema-del-hotel.
2. Confirmar el identificador sistema-del-hotel. No elegir Tetris ni copiar sus configuraciones.
3. Mantener el plan Spark, sin cuenta de facturación. Analytics es opcional y no lo requiere este frontend.
4. Abrir Hosting y completar su configuración inicial. No hace falta añadir Firebase Authentication ni Firestore, ni introducir un SDK Firebase en Angular.
5. En una terminal local de frontend/hotel-admin, ejecutar firebase login y firebase use --add. Seleccionar el proyecto real del hotel y asignar el alias default. Esto genera .firebaserc con su ID, sin contraseñas.
6. No ejecutar firebase init sobre los archivos preparados: puede sobrescribir la configuración de Hosting.
7. Configurar la URL pública real de la API y acordar CORS/cookies con el compañero.
8. Ejecutar build:hosting y hosting:preview, comprobar las funciones con el backend público y revisar la PWA.
9. Solo cuando se autorice publicar, ejecutar hosting:deploy con ese ID explícito.

Cada integrante configura su asociación y secretos localmente. Git no comparte la base SQL ni las fotos del backend. Si Firebase CLI no está instalado en otro equipo, instalarlo desde las instrucciones oficiales y autenticar esa cuenta localmente.

## Verificación realizada y límites

**Aprobado:**

- Compilación TypeScript y Angular producción.
- 40 pruebas en siete archivos: navegación, sesión, perfil, habitaciones y siete pruebas nuevas de configuración/destino/credenciales/error.
- Directorio de salida compartido por Angular, Firebase y Capacitor validado.
- Generación de estructura Android y diagnóstico cap doctor android satisfactorio.
- Emulador Hosting: las cuatro rutas SPA devuelven 200 HTML; manifiesto, iconos, configuración y scripts de Service Worker devuelven su tipo de contenido correcto.
- /api/auth/login devuelve 404 en Hosting sin backend, no una página SPA.
- Manifiesto, tamaños PNG y ngsw.json validados; sin dataGroups ni caché de API/configuración.
- Scripts de publicación sin proyecto/API preparados para rechazar un despliegue incompleto.
- npm start conserva exactamente su comando HTTP y apertura automática configurada. La segunda instancia encontró el puerto 4200 ocupado; se respetó ese servidor y se comprobó que http://localhost:4200/login responde 200 sin redirección a HTTPS. La apertura gráfica automática no se verificó visualmente en esta sesión.

**Pendiente:**

- Asociar localmente el proyecto existente sistema-del-hotel con .firebaserc.
- Alojar API y SQL; resolver dominios, certificados, CORS y cookies. El frontend publicado no puede usar el localhost del desarrollador.
- Prueba completa real de login, Dashboard, perfil, habitaciones y responsive contra la API publicada.
- Verificación visual e instalación PWA en navegador: la herramienta de navegador falló antes de completar esta comprobación. No se afirma instalación ni activación observada del Service Worker.
- Compilación/ejecución Android: fuera del alcance solicitado; no hubo APK, AAB, Gradle ni Android Studio.
- La compilación emite un aviso de tamaño inicial (~505 kB frente al umbral de aviso de 500 kB); permanece por debajo del máximo de error de 1 MB. No se aumentó el presupuesto para ocultarlo.
- npm audit reportó tres avisos en herramientas de desarrollo (Angular/Vite y tar de Capacitor CLI). No se forzaron cambios incompatibles; revisar actualizaciones compatibles antes de publicar. cap doctor también informa scripts npm bloqueados para watcher/esbuild/lmdb/msgpackr; las compilaciones y pruebas actuales funcionaron, pero no se aprobaron automáticamente scripts adicionales.

No se modificó backend, SQL, roles, permisos ni contratos JWT. Tampoco se modificó Tetris, se hicieron commits o se ejecutó push.

## Referencias oficiales

- [Service Workers Angular](https://angular.dev/ecosystem/service-workers/config)
- [Configuración Capacitor](https://capacitorjs.com/docs/config)
- [Configuración Firebase Hosting](https://firebase.google.com/docs/hosting/full-config)
- [Probar Hosting localmente](https://firebase.google.com/docs/hosting/test-preview-deploy)
