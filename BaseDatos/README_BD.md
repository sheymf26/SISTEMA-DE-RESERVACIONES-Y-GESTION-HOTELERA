# Base de datos y ejecución local

Instrucciones vigentes tras integrar `0cbd573` (Catálogos) y `fa4d644` (Reservas). No ejecutar el script completo sobre una HotelDB existente. No se comparte información de SQL ni fotografías por Git.

## Actualizaciones SQL

Antes de cambiar una base existente: detener la API, confirmar instancia y base, crear un respaldo y verificarlo con RESTORE VERIFYONLY. Revisar `dbo.VersionEsquema` y los objetos existentes.

| Instalación | Orden |
| --- | --- |
| Base local con versiones 1–7 aplicadas | 008, 009, después 010 |
| Instalación nueva o base creada con el script aprobado actual | `HotelDB_Proyecto.sql`, 001, 008, 009, 010 |
| Instalación nueva completa (backend actual) | `HotelDB_Proyecto.sql`, 001, 008, 009, 010, 012 a 020 (011 es solo para el esquema legado) |
| Instalación nueva completa en un solo archivo | `BaseDatos/HotelDB_Instalacion_Completa_v20.sql` (misma secuencia concatenada; solo en un servidor sin HotelDB) |
| Producción (Hetzner, en 018) | 019 y 020, con `Precomprobacion_019_020.sql` antes: ver `BaseDatos/Migraciones/INTEGRACION_019_020.md` |
| Base que ya tiene 009 | 010 |
| Base antigua sin historial o parcialmente modificada | Revisar esquema y respaldo primero; aplicar 001 si faltan historial/fotografías y revisar 008 antes de ejecutarla |

001 crea fotografías e historial. 008 incorpora las extensiones vigentes de perfil, JEFE y habitaciones, reutiliza los procedimientos canónicos del compañero y adapta únicamente las firmas antiguas reconocidas. 009 permite bloquear una habitación para editarla desde rol_api sin conceder acceso directo al bloqueo interno de Reservas. 010 completa el backend: recepción, facturación, anulación de pagos y recuperación de contraseña (para bases creadas antes de que estuvieran en el script), apoyo a planilla (anular planilla, control de horas ya pagadas) y reportes (esquema `rep`). Además corrige `seg.sp_CrearUsuario` (con el Jefe General no se podía crear ningún usuario del personal) y `rh.sp_RegistrarEmpleado` (registraba empleados sin exigir permiso). Es idempotente y requiere el esquema con `dbo.Persona`.

002–007 se conservan como historial de instalaciones anteriores: no volver a aplicarlas ni utilizarlas en una instalación nueva del backend actual. En especial 004 y 005 no se deben ejecutar para reemplazar objetos ya integrados por 008. Los números de versión pueden tener saltos en instalaciones nuevas; no agregar registros falsos para rellenarlos. No modificar el significado de scripts ya aplicados.

Ejemplo local; sustituir la instancia según cada equipo:

```powershell
sqlcmd -S '.\SQLEXPRESS' -E -C -b -f 65001 -i BaseDatos/Migraciones/008_Integracion_Backend_Actualizado.sql
sqlcmd -S '.\SQLEXPRESS' -E -C -b -f 65001 -i BaseDatos/Migraciones/009_Bloqueo_Gestion_Habitaciones.sql
sqlcmd -S '.\SQLEXPRESS' -E -C -b -f 65001 -i BaseDatos/Migraciones/010_Recepcion_Cocina_Planilla_Reportes.sql
sqlcmd -S '.\SQLEXPRESS' -E -C -b -f 65001 -i BaseDatos/Comprobar_Habitaciones.sql
```

`-C` es para el certificado local de desarrollo. Producción requiere certificado válido. Las migraciones usan transacción, bloqueo y VersionEsquema. La base local antigua conserva sus datos en rh.Empleado; no se creó dbo.Persona ni se reconstruyó el esquema. La compatibilidad comprobada se limita a autenticación, perfil y gestión de habitaciones; los restantes flujos del backend requieren sus propias pruebas contra esta base antigua.

La cuenta de ejecución de la API debe pertenecer a rol_api. Se conservan los DENY originales y se deniega el aprovisionamiento a ese rol. El aprovisionamiento se ejecuta por separado con una identidad de instalación autorizada. No dar db_owner a la API para evitar errores de permisos.

## Secretos locales

Conservar el UserSecretsId existente de Hotel.Api. Cada integrante configura sus propios valores fuera de Git. No imprimir `dotnet user-secrets list` en registros compartidos.

```powershell
dotnet user-secrets set 'ConnectionStrings:HotelDB' 'Server=<INSTANCIA>;Database=HotelDB;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;' --project Hotel.Api
```

Si falta Jwt:Clave, generarla una sola vez, sin mostrarla:

```powershell
$claveJwtHotel = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(48))
dotnet user-secrets set 'Jwt:Clave' $claveJwtHotel --project Hotel.Api
Remove-Variable claveJwtHotel
```

No cambiar una clave existente en cada inicio. Producción recibe estos valores desde su almacén de secretos; User Secrets se carga en Development.


## Cuenta universitaria de esta instalación

La cuenta inicial ya está registrada realmente en HotelDB con nombre Jefe, apellidos General, correo jefe@hotel.example, puesto Jefe General y rol JEFE. Se usó una identificación alfanumérica sintética, teléfono/IBAN vacíos y salario de demostración de 1.000,00 MENSUAL con fecha ficticia 2026-12-01. No se requiere introducir información personal real para esta instalación universitaria.

El aprovisionamiento recibió estos campos mediante variables temporales del proceso y las credenciales desde User Secrets. No se agregaron cuentas ni contraseñas demostrativas al frontend. Repetir el comando reconoce el marcador y no restablece la cuenta.

La contraseña inicial requiere un cambio desde Mi perfil. Mientras esté pendiente, el servidor rechaza operaciones administrativas sensibles. Elegir la contraseña nueva directamente en la interfaz y volver a iniciar sesión. El perfil se puede modificar después y no se recrea la cuenta al renombrarla.


## Primera cuenta real del Jefe en otra instalación

Ejecutar desde una terminal local interactiva con conexión de instalación autorizada:

```powershell
dotnet run --project Hotel.Api --launch-profile https -- --aprovisionar-jefe --interactivo
```

Se leen primero los secretos `Aprovisionamiento:Jefe:NombreUsuario` y `Aprovisionamiento:Jefe:Password`; si faltan, se solicitan localmente. La contraseña no se muestra mientras se escribe. En este equipo ya están configuradas las credenciales iniciales solicitadas, exclusivamente en User Secrets.

El comando pide identificación, nombre, apellidos, correo, IdPuesto activo, salario, tipo salarial y fecha de ingreso. Solo pide TipoIdentificacion cuando existe dbo.Persona y su esquema lo exige. Teléfono y CuentaIBAN son opcionales mediante secretos. En una instalación universitaria se pueden utilizar datos sintéticos autorizados; no usar identidades de terceros. Consultar los puestos existentes con una identidad autorizada antes de ejecutar el comando. La conexión normal de rol_api no puede aprovisionar.

El comando inserta una cuenta SQL con hash Identity y rol JEFE, junto con un marcador permanente ligado al identificador interno. No se ejecuta al iniciar normalmente. Repetirlo no recrea ni restablece la cuenta, incluso después de renombrarla. Fuera de Development también exige la política fuerte de contraseña; la clave inicial débil solo se acepta para el aprovisionamiento universitario en Development.

El primer login dirige a Mi perfil para cambiar la contraseña. El backend bloquea permisos administrativos mientras el cambio está pendiente. El cambio guarda el hash, rota SecurityStamp y revoca sesiones; se debe iniciar sesión de nuevo. El endpoint anónimo `/api/auth/inicializar` responde 404.

Después del aprovisionamiento, eliminar los secretos de aprovisionamiento que ya no se necesiten:

```powershell
dotnet user-secrets remove 'Aprovisionamiento:Jefe:Password' --project Hotel.Api
dotnet user-secrets remove 'Aprovisionamiento:Jefe:NombreUsuario' --project Hotel.Api
```

No hay cuentas demostrativas en Angular ni credenciales iniciales activas en C#. Los roles y permisos provienen de SQL. Mi perfil no permite autoasignar roles; el backend protege la jerarquía JEFE > ADMIN > empleados.

## Ejecutar

Desde la raíz:

```powershell
dotnet dev-certs https --trust
dotnet run --project Hotel.Api --launch-profile https
```

En otra terminal:

```powershell
cd frontend/hotel-admin
npm ci
npm start
```

Angular usa **http://localhost:4200** y abre el navegador predeterminado. El proxy local envía /api a https://localhost:7246. Se conservan Secure y HttpOnly en la cookie de renovación. La comprobación de persistencia de cookies en el navegador concreto queda dentro de la validación manual final; si su política rechaza Secure sobre HTTP localhost, usar HTTPS local de confianza para esa prueba. No quitar Secure ni desactivar validaciones globales.

Para producción, servir frontend y API bajo el mismo origen HTTPS con certificados válidos. No utilizar ng serve.

## Fotos y conservación de datos

Las fotos se guardan fuera de wwwroot: `Hotel.Api/App_Data/habitaciones` y `Hotel.Api/App_Data/perfiles`. Puede configurar Fotografias:Directorio en el servidor para habitaciones; los perfiles conservan su directorio propio. La identidad del proceso necesita acceso de escritura. Respaldar SQL y ambos directorios persistentes; no versionar archivos subidos.

La API valida extensión, MIME, firma y tamaño máximo 5 MB. JPG, PNG y WebP. Las lecturas requieren sesión y las de habitaciones también permiso Ver. SQL conserva referencias, no rutas recibidas del cliente. Eliminar una foto de habitación retira la referencia; los archivos anteriores se conservan para recuperación. No hay limpieza automática de huérfanos.

Habitaciones usa datos reales, páginas y filtros. Se mantienen los contratos públicos originales del compañero. La UI utiliza rutas adicionales /api/habitaciones/pagina y /{id}/gestion. La edición y galería controlan ROWVERSION; la condición activa conserva el permiso Anular del backend original. No se modifica la tarifa del tipo desde la habitación. Las 240 ubicaciones locales están ocupadas; no borrar habitaciones para probar altas. Los datos de camas desconocidos se muestran como Sin registrar.

## Pruebas

```powershell
dotnet build Hotel.Api/Hotel.Api.csproj
dotnet run --project Hotel.Pruebas.Habitaciones
dotnet run --project Hotel.Pruebas.Habitaciones -- --integracion-seguridad
cd frontend/hotel-admin
npm run typecheck
npm test
npm run build
```

La suite SQL requiere secretos y una base autorizada **sin Jefe aprovisionado**. Crea datos sintéticos solo dentro de una transacción revertida y elimina su archivo de prueba; se niega a ejecutarse si existe una cuenta inicial. No utilizarla contra una base en operación. Prueba procedimientos bajo rol_api además de la conexión de instalación. Las pruebas HTTP anónimas usan una API temporal con worker deshabilitado solo en ese proceso. La configuración normal del worker de Reservas se conserva.

Consultar [el informe de integración](../INFORME_INTEGRACION.md) para resultados y límites de verificación. Compilar no sustituye una prueba completa de navegador con una cuenta real.
