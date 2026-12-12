# Sistema de Gestión Hotelera — Angular + Ionic

Frontend Angular 22.2.3 e Ionic 9.0.14, con componentes standalone y el diseño existente
en verde oscuro y blanco. El login utiliza exclusivamente la API de ASP.NET Core y
los permisos almacenados en SQL Server. No hay cuentas ni contraseñas demostrativas.

## Ejecutar

Desde `frontend/hotel-admin`, con Node compatible con `package.json`:

```powershell
npm ci
npm start
```

Se inicia `http://localhost:4200` y se abre el navegador predeterminado. El proxy
envía `/api/**` a `https://localhost:7246`; iniciar la API con su perfil https.
No se modifica la configuración HTTPS de producción ni se publican credenciales SQL.

## Autenticación y perfil

`SESSION_GATEWAY` utiliza `ApiSessionService` en desarrollo y producción. El JWT
de acceso vive en memoria; la renovación utiliza la cookie HttpOnly existente.
Los roles, nombre y fotografía se obtienen del backend, no del nombre de usuario.

Cuando SQL indica un cambio obligatorio de contraseña, la navegación dirige a
Mi perfil y el backend deniega permisos administrativos hasta completarlo.
Mi perfil permite modificar campos personales autorizados, usuario, contraseña
con confirmación y fotografía propia. No contiene controles para asignar roles.

Los cambios guardados actualizan la sesión y el Dashboard. El saludo por hora,
avatar, botones del Jefe y menú lateral mantienen su diseño. Los 25 módulos se
conservan. Habitaciones consulta datos reales con filtros y paginación, mantiene
sus permisos de API y controla concurrencia mediante ROWVERSION.

La cuenta inicial se aprovisiona por consola con secretos locales y datos reales,
siguiendo [las instrucciones de configuración](../../BaseDatos/README_BD.md).
La conexión SQL permanece únicamente en el backend. No utilizar localStorage como
base de datos ni incluir las credenciales iniciales en el frontend.

## Comprobar

```powershell
npm run typecheck
npm test
npm run build
```

La suite verifica login mediante HTTP simulado, roles devueltos por la API,
restricción inicial, rutas, Dashboard, Mi perfil, formularios y módulos existentes.
Las pruebas de SQL reales se ejecutan en el proyecto .NET indicado en la guía.

El resultado de producción queda en `dist/hotel-admin/browser`. El alojamiento
debe devolver index.html para las rutas de la SPA y publicar API/frontend bajo HTTPS.
No se generan APK/AAB ni se cambian dependencias móviles.

## Ionic, Capacitor, PWA y Firebase Hosting

Las validaciones de formularios preparadas, su cobertura de pruebas y los pendientes se describen en [VALIDACIONES_FORMULARIOS.md](VALIDACIONES_FORMULARIOS.md).

La configuración de publicación, Android, URL pública de la API, versiones,
pruebas y límites se documenta en [PUBLICACION.md](PUBLICACION.md).
El desarrollo conserva npm start en HTTP localhost; la publicación se prepara
con npm run build:hosting y se prueba con npm run hosting:preview.
No hay un proyecto Firebase real asociado ni una API pública inventada.
No ejecutar despliegues hasta configurar ambos y autorizar la publicación.
