# Informe de integración

## Estado actualizado: cuenta universitaria aprovisionada

Actualización del 1 de diciembre de 2026, posterior a las verificaciones históricas descritas debajo.

- Los siete conflictos fueron revisados nuevamente y marcados como resueltos mediante git add exclusivamente sobre esos siete archivos, con autorización expresa. No quedan entradas sin fusionar. El resto del índice se conservó. No existe MERGE_HEAD: no hay que finalizar un merge mediante commit. Los commits y la publicación siguen pendientes de revisión manual en GitHub Desktop.
- User Secrets apunta a HotelDB en Jafet\\SQLEXPRESS. Se verificó nuevamente el respaldo con RESTORE VERIFYONLY. 008 y 009 ya estaban aplicadas y no se reejecutaron.
- Antes de registrar había cero usuarios, empleados y marcadores. El formulario interactivo se canceló antes de persistir datos. No había información personal real que sustituir.
- Se aprovisionó una única cuenta real con los datos ficticios autorizados: Jefe General, jefe@hotel.example, puesto Jefe General y rol JEFE. La identificación es alfanumérica de prueba, sin identidad de una persona real. Teléfono y cuenta IBAN quedan vacíos. Salario ficticio para demostración: 1.000,00 mensuales; fecha de ingreso ficticia: 2026-12-01. No son datos laborales reales.
- La contraseña inicial se obtuvo de User Secrets y se guardó con hash Identity; no se incorporó a código ni archivos versionados. La configuración personal sintética se pasó únicamente al proceso de aprovisionamiento, sin guardar datos del usuario.
- Se repitió el comando oficial: reconoció la cuenta existente y no recreó ni restableció datos. Resultado: un usuario, un empleado, un marcador, un puesto Jefe General y 240 habitaciones.
- Backend Release y compilación Angular de producción aprobados. La API quedó iniciada en https://localhost:7246. Angular ya estaba disponible en http://localhost:4200; una segunda instancia de npm start informó puerto ocupado, por lo que se reutilizó el servidor existente. El proxy /api/salud devolvió estado ok y HotelDB.
- Login real probado por HTTP: JWT recibido, rol JEFE, perfil ficticio correcto y 403 al intentar Habitaciones antes del cambio obligatorio.
- Navegador: login correcto, redirección a Mi perfil, nombre Jefe General y rol visibles, ausencia de aviso de sesión demostrativa y renovación correcta al recargar sobre HTTP localhost.
- Once comprobaciones adicionales sobre la cuenta existente en una transacción revertida: actualización segura de contraseña y sello, login nuevo, edición de perfil, renombrado con el mismo identificador, 240 habitaciones paginadas, filtro edificio/piso con diez resultados, guardado autorizado de habitación con nueva ROWVERSION, cuatro edificios y veinticuatro pisos. Se verificó la reversión: perfil, contraseña inicial y restricción originales conservados; sin cuentas adicionales.

**Paso que corresponde al usuario:** elegir y guardar una contraseña nueva en Mi perfil. La clave inicial sigue vigente únicamente hasta ese cambio. El backend bloquea Habitaciones mientras esté pendiente; no se eliminó ni evitó esa protección. Después debe iniciar sesión con la nueva contraseña. Las verificaciones visuales de Dashboard, filtros y administración con la sesión definitiva siguen pendientes de ese paso.

Para ejecutar posteriormente: desde la raíz, dotnet run --project Hotel.Api --launch-profile https; desde frontend/hotel-admin, npm start. No volver a aprovisionar para cambiar un perfil o restablecer credenciales.

---

## Revisión histórica previa al aprovisionamiento

Los estados de cero cuentas y los siete conflictos que aparecen en las secciones siguientes describen la revisión anterior; fueron reemplazados por el estado actualizado de arriba.



Fecha de revisión: 1 de diciembre de 2026. Rama: Pruebas. Base revisada: fa4d644.

## Aportes del compañero y reutilización

Se revisaron fa4d644 (Reservas y cambios SQL), 0cbd573 (Catálogos), 37d4d8f (frontend) y 6194a82 (Seguridad), junto con los cambios locales restaurados. Stash no contiene entradas pendientes.

Se conservaron Reservas, Clientes, Descuentos, Catálogo de habitaciones, temporadas, bloqueos, ocupación, el worker MantenimientoReservasService, ParametrosSp, reglas de disponibilidad, traducción de errores y política Cliente. Se conservaron CORS, las claves de configuración existentes y el UserSecretsId.

El compañero ya cubría consultas de edificios/habitaciones, detalle operativo, cambio de tipo/estado/activa, amenidades, bloqueos y los procedimientos canónicos de sesión, administración y roles. Se reutilizó esa implementación. No se copiaron sobre ella los antiguos métodos de seguridad ni se registró un segundo sistema de autenticación.

Se agregaron perfil propio, aprovisionamiento local permanente, restricción de contraseña inicial, galería, registro de habitación, paginación y control de concurrencia como extensiones de las mismas interfaces, repositorios, servicios y controlador. Las clases partial separan archivos de una sola implementación. Las rutas originales GET /api/habitaciones y GET /api/habitaciones/{id} conservan sus respuestas; Angular consume /pagina y /{id}/gestion.

## Conflictos

Había siete archivos con conflictos en el índice:

- Hotel.AccesoDatos/Repositorios/RepositorioHabitaciones.cs
- Hotel.AccesoDatos/Repositorios/RepositorioSeguridad.cs
- Hotel.AccesoDatos/ServiciosAccesoDatos.cs
- Hotel.Api/Controllers/HabitacionesController.cs
- Hotel.LogicaNegocio/Habitaciones/ContratosHabitaciones.cs
- Hotel.LogicaNegocio/Habitaciones/ServicioHabitaciones.cs
- Hotel.LogicaNegocio/ServiciosLogicaNegocio.cs

Su contenido de trabajo se integró sin marcadores. Se tomó la implementación actual del compañero como base, se conservaron sus contratos y registros y se incorporaron las capacidades complementarias. Program también conserva su worker y añade un comando explícito que no aprovisiona durante el arranque normal.

**El índice de Git conserva los siete estados AA/UU**, porque el usuario prohibió git add y las demás operaciones de escritura de Git. Revisar y marcar personalmente las resoluciones con GitHub Desktop. Las etapas originales del índice se conservaron, además de un respaldo externo de los archivos reemplazados y las dos versiones de cada conflicto. No se hizo commit, push, cambio de rama ni restauración de Stash.

La preparación previa hotel-habitaciones-revision también se conservó. No contiene la integración final; la copia entregada es el repositorio real SISTEMA-DE-RESERVACIONES-Y-GESTION-HOTELERA.

## Base de datos

Se contrastó el SQL aprobado actual con HotelDB en la instancia local. La base sigue siendo la variante antigua, con datos personales en rh.Empleado y sin dbo.Persona. No se asumió que descargar el script mediante Git actualizara SQL Server.

Se verificó el respaldo COPY_ONLY con CHECKSUM mediante RESTORE VERIFYONLY:

`C:\Program Files\Microsoft SQL Server\MSSQL17.SQLEXPRESS\MSSQL\Backup\HotelDB_PreIntegracion_20261201_014202.bak`

Las versiones 1–7 ya estaban aplicadas. No se reejecutaron 004 ni 005 ni se modificó su significado. Se añadieron y aplicaron 008 y 009, primero validadas dentro de una transacción revertida. El script aprobado HotelDB_Proyecto.sql queda intacto.

008 agrega las extensiones faltantes y adapta firmas antiguas reconocidas. Los procedimientos canónicos del compañero se conservan cuando ya existen; las excepciones revisadas son el login de la variante antigua, refresh con firma anterior y el adaptador antiguo de amenidades. La variante moderna usa dbo.Persona. 009 conserva el DENY del bloqueo interno de Reservas y permite la edición autorizada por encadenamiento de propiedad, sin ampliar permisos globales.

VersionEsquema local contiene 1–9. Se conservan 240 habitaciones, sus ubicaciones y cero usuarios permanentes. No se insertaron datos personales reales ni cuentas de demostración. Las pruebas sintéticas se revirtieron. Los campos de camas desconocidos permanecen NULL y se muestran como Sin registrar.

Instalación actual: 008 + 009. Nueva base previamente creada con el script actual: 001 + 008 + 009. 002–007 quedan como historial, sin necesidad de ejecutarlas en una instalación nueva del backend actual. Véase la guía única en BaseDatos/README_BD.md.

No se reconstruyó la base, no se eliminaron tablas y no se modificaron registros hoteleros para crear lugares vacantes.

## Implementado

- JWT y refresh existentes, roles múltiples y permisos reales de SQL, revocación y comprobación de SecurityStamp.
- JEFE con jerarquía sobre ADMIN; perfil propio no asigna roles.
- Aprovisionamiento explícito desde terminal, hash Identity, marcador permanente por IdUsuario y rechazo a reinicialización anónima.
- Datos personales solicitados localmente según esquema; sin información inventada.
- Cambio inicial obligatorio con restricción también en el backend; cambio de contraseña verifica el hash esperado, confirma cuando se envía confirmación y revoca sesiones.
- Mi perfil: lectura, datos personales, nombre de usuario, contraseña, foto y roles; actualización de la sesión y avatar del Dashboard.
- Sesión real en desarrollo y producción; proveedores demostrativos retirados, sin credenciales iniciales en Angular/C# ni contraseña en almacenamiento del navegador.
- Habitaciones: listado y filtros reales, detalle, catálogos, alta validada en ubicación libre, edición mediante reglas existentes, fotos y ROWVERSION.
- Menú, saludo en Dashboard, estilos existentes y 25 módulos conservados. npm start mantiene HTTP localhost y apertura automática configurada.

## Probado

| Verificación | Resultado |
| --- | --- |
| Backend Debug y Release | Compila, cero errores y advertencias |
| Backend/HTTP sin sesión | 37 comprobaciones aprobadas: protección 401, inicialización retirada 404, mapeo EF, validación y rutas de archivos |
| Integración con SQL Server | 24 comprobaciones aprobadas, dentro de una transacción revertida |
| TypeScript | npm run typecheck aprobado |
| Angular | 33 pruebas aprobadas en seis archivos |
| Angular producción | npm run build aprobado, bundle inicial aproximado 488 kB |
| Migraciones 008 y 009 | Validación con reversión y posterior aplicación en la base local |
| Conservación | 240 habitaciones, cero cuentas permanentes al terminar |

La suite SQL comprueba hash, JWT firmado con emisor/audiencia/vigencia correctos, login real de prueba con JEFE, contraseña incorrecta, refresh, restricción inicial, cambio de nombre conservando IdUsuario, no recreación, perfil, referencia y archivo físico de foto, confirmación incorrecta, contraseña nueva y revocación. También prueba sesión/perfil, consulta paginada, edición y referencias de galería con una identidad SQL temporal de rol_api. El usuario SQL de prueba se elimina al revertir la transacción. La foto de prueba se elimina al terminar.

El worker se deshabilitó únicamente en el proceso de prueba HTTP; la configuración normal del compañero permanece.

## Pendiente y límites

1. **Aprovisionar el Jefe real**: faltan sus datos personales y laborales reales. El comando ya los pide localmente; no se bloqueó el desarrollo ni se inventó una cuenta.
2. **Prueba completa en navegador con esa cuenta**, incluidos primer login, cambio obligatorio, Dashboard, perfil, fotos y persistencia tras reiniciar ambos procesos. Las pruebas Angular usan HTTP simulado y no equivalen a E2E con SQL. La suite SQL prueba persistencia y relectura dentro de una transacción; no afirma haber conservado una cuenta real tras reiniciar.
3. Verificar en el navegador elegido la cookie Secure sobre HTTP localhost. No se debilitó Secure ni se alteró HTTPS de producción.
4. Alta con ubicación libre, conflicto de dos sesiones simultáneas y escenarios completos con reservas existentes requieren una base de prueba preparada y autorizada. No se liberaron habitaciones locales para ensayarlos.
5. La instalación de 001 + 008 + 009 sobre una base moderna recién creada no se ejecutó aquí; se revisaron las ramas de compatibilidad, mientras la verificación efectiva se hizo sobre la base local antigua.
6. Los flujos completos de Reservas, Clientes y Descuentos se preservaron y compilan, pero requieren sus pruebas específicas contra el esquema correspondiente. La compatibilidad local no representa una migración completa de todos los esquemas antiguos al modelo moderno.
7. Marcar las siete resoluciones en GitHub Desktop y revisar todos los cambios antes del commit manual.
8. La eliminación de referencias de foto conserva archivos anteriores para recuperación; la retención/limpieza automática no está implementada.

## Primer registro, ejecución y colaboración

Desde la raíz del repositorio real, ejecutar:

```powershell
dotnet run --project Hotel.Api --launch-profile https -- --aprovisionar-jefe --interactivo
```

El comando lee primero los secretos existentes. Solicita únicamente datos obligatorios faltantes del esquema local. Debe utilizar una identidad SQL de instalación autorizada, separada de rol_api. Las credenciales iniciales solicitadas ya están en User Secrets de este equipo; no están en el repositorio.

Luego iniciar normalmente la API con el perfil https y, en frontend/hotel-admin, ejecutar npm start. El frontend abrirá http://localhost:4200; su proxy apunta a https://localhost:7246. La primera sesión exige cambiar la contraseña en Mi perfil; después se inicia sesión con la nueva contraseña.

La guía completa y única, con conexión, JWT, orden SQL, fotos, comandos y pruebas, está en [BaseDatos/README_BD.md](BaseDatos/README_BD.md).

El compañero debe descargar los cambios una vez que el usuario los revise y publique personalmente, revisar su historial SQL, respaldar/verificar su propia base, aplicar el orden correspondiente y configurar sus propios secretos. Los datos SQL, la clave JWT, credenciales y fotografías no llegan mediante Pull. No volver a ejecutar el script completo sobre una base existente.

## Archivos entregados

Esta lista refleja los cambios adicionales de esta integración frente al árbol local restaurado; los archivos anteriores sin cambios se conservan. Incluye este informe. Las diferencias de fin de línea sin cambio de contenido no se copian.

- `BaseDatos/Comprobar_Habitaciones.sql` (Copiar)
- `BaseDatos/Migraciones/004_Compatibilidad_Habitaciones.sql` (Copiar)
- `BaseDatos/Migraciones/005_Autenticacion_Perfil_Jefe.sql` (Copiar)
- `BaseDatos/Migraciones/006_Perfil_Contexto_Seguro.sql` (Copiar)
- `BaseDatos/Migraciones/007_Compatibilidad_Refresh.sql` (Copiar)
- `BaseDatos/Migraciones/008_Integracion_Backend_Actualizado.sql` (Copiar)
- `BaseDatos/Migraciones/009_Bloqueo_Gestion_Habitaciones.sql` (Copiar)
- `BaseDatos/README_BD.md` (Copiar)
- `frontend/hotel-admin/angular.json` (Copiar)
- `frontend/hotel-admin/README.md` (Copiar)
- `frontend/hotel-admin/src/app/app.routes.ts` (Copiar)
- `frontend/hotel-admin/src/app/app.spec.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/models/user.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/navigation/module-catalog.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/session/api-session.service.spec.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/session/api-session.service.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/session/api.interceptor.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/session/demo-session.service.ts` (EliminarDemo)
- `frontend/hotel-admin/src/app/core/session/development-session.service.spec.ts` (EliminarDemo)
- `frontend/hotel-admin/src/app/core/session/development-session.service.ts` (EliminarDemo)
- `frontend/hotel-admin/src/app/core/session/session-gateway.ts` (Copiar)
- `frontend/hotel-admin/src/app/core/session/session-provider.development.ts` (EliminarDemo)
- `frontend/hotel-admin/src/app/core/session/session.guard.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/login/login.component.html` (Copiar)
- `frontend/hotel-admin/src/app/features/login/login.component.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/profile/profile-api.service.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/profile/profile.component.html` (Copiar)
- `frontend/hotel-admin/src/app/features/profile/profile.component.scss` (Copiar)
- `frontend/hotel-admin/src/app/features/profile/profile.component.spec.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/profile/profile.component.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/rooms/models/room-api.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/rooms/room-details/room-details.component.html` (Copiar)
- `frontend/hotel-admin/src/app/features/rooms/room-editor/room-editor.component.html` (Copiar)
- `frontend/hotel-admin/src/app/features/rooms/rooms-api.service.ts` (Copiar)
- `frontend/hotel-admin/src/app/features/rooms/rooms.component.spec.ts` (Copiar)
- `Hotel.AccesoDatos/Repositorios/RepositorioHabitaciones.cs` (Copiar)
- `Hotel.AccesoDatos/Repositorios/RepositorioHabitaciones.Gestion.cs` (Copiar)
- `Hotel.AccesoDatos/Repositorios/RepositorioPerfil.cs` (Copiar)
- `Hotel.AccesoDatos/Repositorios/RepositorioSeguridad.cs` (Copiar)
- `Hotel.AccesoDatos/ServiciosAccesoDatos.cs` (Copiar)
- `Hotel.Api/Controllers/AuthController.cs` (Copiar)
- `Hotel.Api/Controllers/HabitacionesController.cs` (Copiar)
- `Hotel.Api/Controllers/HabitacionesGestionController.cs` (Copiar)
- `Hotel.Api/Controllers/PerfilController.cs` (Copiar)
- `Hotel.Api/Habitaciones/AlmacenFotos.cs` (Copiar)
- `Hotel.Api/Program.cs` (Copiar)
- `Hotel.Api/README_Desarrollo.md` (Copiar)
- `Hotel.Api/Seguridad/AprovisionamientoJefe.cs` (Copiar)
- `Hotel.Api/Seguridad/Permisos.cs` (Copiar)
- `Hotel.Api/Seguridad/ServiciosSeguridad.cs` (Copiar)
- `Hotel.Dominio/Entidades/TipoHabitacion.cs` (Copiar)
- `Hotel.LogicaNegocio/Habitaciones/AbstraccionesHabitaciones.cs` (Copiar)
- `Hotel.LogicaNegocio/Habitaciones/ContratosGestionHabitaciones.cs` (Copiar)
- `Hotel.LogicaNegocio/Habitaciones/ContratosHabitaciones.cs` (Copiar)
- `Hotel.LogicaNegocio/Habitaciones/ServicioHabitaciones.cs` (Copiar)
- `Hotel.LogicaNegocio/Habitaciones/ServicioHabitaciones.Gestion.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/AbstraccionesSeguridad.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/ContratosPerfil.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/ContratosSeguridad.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/ServicioAutenticacion.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/ServicioPerfil.cs` (Copiar)
- `Hotel.LogicaNegocio/Seguridad/ServicioUsuarios.cs` (Copiar)
- `Hotel.LogicaNegocio/ServiciosLogicaNegocio.cs` (Copiar)
- `Hotel.Pruebas.Habitaciones/Program.cs` (Copiar)
- `Hotel.Pruebas.Habitaciones/PruebasSeguridadSql.cs` (Copiar)
- `INFORME_HABITACIONES.md` (Copiar)
- INFORME_INTEGRACION.md (Copiar)
