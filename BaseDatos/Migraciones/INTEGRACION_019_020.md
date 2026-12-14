# Integración de 019 y 020 en la HotelDB de producción (Hetzner, versión 018)

Preparado el 2026-12-14 en local. **No se tocó Hetzner, Oracle, Azure ni Firebase, ni se hizo commit o push.** Este documento es para quien aplique los cambios (incluido Codex).

## 1. Resultado

| | |
| --- | --- |
| Punto de partida | Producción en **018**: 82 tablas, 178 procedimientos, 240 habitaciones. |
| Destino | **020**. Se aplican **019** y después **020**; no hay otra migración pendiente. |
| Cambios de BD sin migración | **Ninguno.** Los 163 procedimientos, funciones y vistas que llama el backend existen en la estructura final, y ninguna columna que lee EF falta en producción. |
| Error de producción encontrado | `fac.FacturaDetalle.CK_FD_Tipo` en el esquema heredado no admite `CARGO_SERVICIO`: hoy, en Hetzner, **un check-out con pedidos de servicio a la habitación falla (error 547)**. Corregido dentro de 020 (punto 21 de [README_020.md](README_020.md)). |
| Cambios que pierden datos | **Ninguno.** No se elimina ni se modifica ninguna fila existente. |
| Compatibilidad | SQL Server 2025 Express; sin dependencias de Azure, del Agente SQL, de CLR ni de usuarios contenidos. |
| Ventana de despliegue | La API publicada (`135d2f7`) funciona contra la base en 020, así que se puede migrar primero y publicar después sin cortar el servicio. |

## 2. Cómo se probó sin una copia real de producción

No hay copia de Hetzner en este equipo. Se **reconstruyó la estructura de producción** siguiendo el mismo camino que siguió esa base:

1. `HotelDB_Proyecto.sql` del commit `a75eefd` (esquema anterior, sin `dbo.Persona`), con intercalación `Modern_Spanish_CI_AS` como el origen.
2. Migraciones 001 a 009 y una cuenta Jefe sintética con `IdUsuario = 12` (la precondición de 011).
3. **011** (puente del esquema heredado), en una transacción, igual que `Aplicar_Compatibilidad_Local.ps1`.
   - Resultado: **51 tablas, 89 procedimientos, 11 funciones, 3 vistas y 30 triggers**, idéntico a lo que reportó la migración a Azure (`MigracionAzure/INFORME_FINAL.txt`).
4. 012 a 018 con las columnas nuevas en `SQL_Latin1_General_CP1_CI_AS`, como quedaron al aplicarse en Azure.
   - Resultado: **82 tablas y 178 procedimientos**, idéntico a Hetzner.
   - Los SHA-256 de 013 a 018 coinciden con `EVIDENCIA_ENSAYO_013_018.json`: los archivos no cambiaron desde que se aplicaron.

Además se usó **`HotelDB_CopiaAzure`**, una copia real de la base de Azure en versión 11 (datos reales e intercalación `SQL_Latin1_General_CP1_CI_AS`):
- Se restauró con otro nombre; la original no se modificó.
- Se le aplicaron las migraciones reales 012 a 018. En 018 quedó con **82 tablas y 178 procedimientos**, el mismo punto de partida que Hetzner.
- Sobre ella se aplicaron 019 y 020. La copia de Azure confirma el error de `CK_FD_Tipo`: su CHECK no tiene `CARGO_SERVICIO`.

Límites (no se afirma más de lo probado):
- **Copia de Azure:** es de antes de 012 (9 de diciembre); los datos que se cargaron después en Azure o en Hetzner no están.
- **Datos:** los de la copia son sintéticos, no los 568 registros reales.
- **Plataforma:** el motor es SQL Server 2025 Express (17.0) en Windows. Hetzner es la misma versión en Ubuntu, sin diferencias conocidas para estos scripts, pero no se probó en Linux. `Precomprobacion_019_020.sql` comprueba en el propio servidor lo que depende de la plataforma (`FORMAT 'es-CR'`, zona horaria de Costa Rica).

## 3. Cambios de 019

- **Tabla nueva `hab.VehiculoReserva`.**
  - Columnas: `IdVehiculo` (PK, IDENTITY), `IdReserva` (FK a `res.Reserva`), `Placa`, `TipoVehiculo`, `Descripcion`, `RegistradoPor` (FK a `seg.Usuario`) y `FechaRegistro`.
  - Restricciones: única por `(IdReserva, Placa)` y CHECKs de tipo y formato de placa.
  - Columnas de texto en `Modern_Spanish_CI_AS` explícita, igual que el resto.
- **Procedimientos nuevos:** `hab.sp_EmitirLlaveCliente`, `hab.sp_RevocarLlaveCliente`, `hab.sp_RegistrarVehiculoReserva`, `hab.sp_EliminarVehiculoReserva` y `hab.sp_ListarVehiculosReserva`.
- **Objetos modificados:**
  - `hab.trg_Tarjeta_Validar`: llave de la app `APP-…`, una por habitación.
  - `hab.sp_BuscarReservasParqueo`: columna `VehiculosAnunciados` y búsqueda por placa.
- **Permisos de `rol_api`:** EXECUTE en los 5 procedimientos y DENY INSERT, UPDATE y DELETE sobre `hab.VehiculoReserva`.
- **Datos:** no modifica ninguno.

Detalle: [README_019.md](README_019.md).

## 4. Cambios de 020

- **Objetos nuevos:** `dbo.fn_Colones`, `fac.sp_AsignarMedioPago` y `adm.sp_ExigirSinSolicitudPendiente`. Los dos procedimientos son internos: `rol_api` tiene DENY EXECUTE.
- **30 procedimientos y triggers redefinidos**, de reservas, check-out, facturación, cocina, aprobaciones, planilla y notificaciones.
  - Se compararon uno por uno contra producción (v18): la lógica de partida es idéntica, solo cambian comentarios, así que no se pierde nada propio del esquema heredado.
- **Restricciones:**
  - `CK_ColaCorreo_Tipo` y `CK_PreferenciaNotificacion_Tipo` amplían la lista: no-show y respuesta de Hacienda.
  - `CK_FD_Tipo` solo se amplía si le falta `CARGO_SERVICIO`, que es el caso de producción.
- **Datos:**
  - `dbo.VersionEsquema`: se registra la 20.
  - `seg.RolModulo`: el MESERO pasa a tener `SERVICIO_HABITACION:C`.
  - `rh.Puesto`: "Jefe General" se agrega **solo en instalaciones nuevas**. Producción, que ya tiene Jefe, conserva sus puestos.
- **Reglas de negocio aprobadas por el equipo** (cambian el comportamiento, no los datos guardados):
  - La salida anticipada cobra todas las noches reservadas.
  - Hay menos notificaciones, según las opciones A y B.
  - No se pueden repetir cambios mientras haya una aprobación pendiente (50269).

Detalle de los 21 puntos: [README_020.md](README_020.md).

## 5. Diferencias de producción frente a una base creada con el script actual

Vienen de la 011, son intencionales y no afectan el funcionamiento; se verificó en ejecución.

- **Columnas heredadas obligatorias.**
  - `res.Cliente`, `rh.Empleado` y `seg.Usuario` conservan columnas personales (nombre, correo, identificación…) que los adaptadores de la 011 llenan.
  - Todas las altas (`seg.sp_CrearUsuario`, `rh.sp_RegistrarEmpleado`, `res.sp_RegistrarCliente`) pasan por esos adaptadores, y ni 019 ni 020 los redefinen.
- **Columnas calculadas de compatibilidad:** `res.ReservaHabitacion.MontoTotalLegado` y `fac.FacturaDetalle.Total`.
- **CHECKs y UNIQUE heredados:** sobre `dbo.Persona` (cuenta inicial de prueba), `seg.IntentoLogin` (`LEG`), correo único de `seg.Usuario`, etc.
- **Intercalación mixta.** Las columnas creadas por 012 a 018 sin COLLATE explícito están en `SQL_Latin1_General_CP1_CI_AS`, por ejemplo en `adm.Notificacion` y `fac.PerfilFiscalVersion`. No provocan conflictos en los flujos probados.
- **Lo que solo tiene la base nueva:** `CK_Rol_Ambito` y los valores por defecto de `hab.TipoHabitacion.CantidadCamas/TipoCama`. En producción esas columnas aceptan NULL y la API muestra "Sin registrar".
- **Usuario de la API:** el de producción se llama `hotel_api_oracle`, según las pruebas del compañero, y es miembro de `rol_api`. Las migraciones solo otorgan permisos a `rol_api`, así que no hay que tocarlo.

## 6. Dependencias con el backend

- **Esquema mínimo:** `deploy/VerificarDespliegue/esquema-minimo.txt` pide **20**. La API nueva no arranca contra 18 ni 19.
- **Pide 019:**
  - Llave digital y vehículos de la app: `MiEstadiaController`, en `/api/mis-reservas/{id}/llaves` y `/vehiculos`.
  - Códigos 50440 a 50449 en `ManejadorErroresSql`.
- **Pide 020:**
  - El mesero registra pedidos: `POST /api/servicio-habitacion/pedidos`.
  - Bloqueo por aprobación pendiente: 50269, que se traduce a 409.
  - Medio de pago de la factura normal.
  - PDF de la factura adjunto al correo (`ComprobantePdf.cs`, QuestPDF).
  - Correos de no-show y de Hacienda.
- **Sin cambios de contrato:** el resto de controladores y repositorios usan los mismos procedimientos y columnas.

## 7. Pruebas realizadas

| Prueba | Resultado |
| --- | --- |
| 019 + 020 sobre la estructura de producción en 018 | Aplican sin errores: 20 y 72 lotes. |
| Fallo provocado antes del COMMIT, en 019 y en 020 | Todo revierte: versión, objetos, permisos y huellas de todas las tablas idénticos. |
| Segunda ejecución de 019 y 020 | No cambia nada; huellas idénticas. |
| Copia real de Azure (v11 → 012…018 → 019 → 020), 474 filas originales en 51 tablas | De 11 a 18 solo cambian catálogos, roles, módulos y parámetros de las migraciones. De 18 a 20: versión, permiso del mesero y tabla nueva. `Verificar_020` 33 OK. La repetición no cambia nada. |
| Filas que cambian de 018 a 020 | Solo `dbo.VersionEsquema` (+2), `seg.RolModulo` (permiso del mesero) y la tabla nueva vacía. |
| `Verificar_019.sql` y `Verificar_020.sql` | 019: 8 objetos OK y permisos correctos. 020: 33 objetos OK, `CK_FD_Tipo` OK, la sonda devuelve 20. |
| API actual contra la estructura de producción en 020 | Ciclo completo: altas de personal y de cliente desde la app; reserva, pago, check-in, llave digital y vehículo; pedido del mesero y del cliente; cocina y entrega; check-out y factura PAGADA con cargo por servicio; cambio de habitación y cancelación; aprobación por encima del 15 % y bloqueo 50269; baja y reingreso de empleado; reportes y parqueo por placa. |
| API publicada `135d2f7` contra la base en 020 | Reserva, pago, check-in, pedido, check-out, cancelación, reportes y notificaciones: correctos. |
| Pruebas del compañero sobre LocalDB `HotelFiscalCodex`, con la estructura de producción en 020 | Reglas 54, Operaciones 41, Facturación 38, Notificaciones 41 y Entrega 31: **todas aprobadas**. |
| Pruebas sin base | Habitaciones 37, Nube 117 y contratos de Entrega: aprobadas. |
| Compilación (`Hotel.slnx` y los proyectos de pruebas) | 0 errores, 0 advertencias. |
| Instalador completo en una base nueva | 636 lotes OK. Mismos objetos, código, restricciones, permisos y datos iniciales que la HotelDB local en 20. |

Antes de la 020, Operaciones y Notificaciones fallaban: esperaban la salida anticipada recortada y un aviso por cada etapa del pedido, que son las reglas anteriores. Sobre 018 esas dos pruebas pasaban, lo que confirma que el cambio viene de la 020 y de las decisiones aprobadas. Se actualizaron las dos comprobaciones a las reglas vigentes, con un comentario en el código.

**No se ejecutó** `Hotel.Pruebas.Compatibilidad`, que exige la instancia `Jafet\SQLEXPRESS`; corresponde al puente 011, ya aplicado.

## 8. Orden exacto en Hetzner

En el servidor de Hetzner, con una identidad administrativa (no la de la API). En Linux, `sqlcmd` lee UTF-8; si la versión instalada acepta `-f 65001`, usarlo.

1. **Ventana de mantenimiento.** Aplicar el procedimiento habitual de drenaje.
   - No es obligatorio detener la API: la versión publicada funciona con la 020.
   - Sí conviene que nadie esté operando, para que el respaldo sea el punto de regreso exacto.
2. **Respaldo verificado:**
   ```sql
   BACKUP DATABASE HotelDB TO DISK = N'/var/opt/mssql/backup/HotelDB_v18_antes_019_020.bak' WITH COPY_ONLY, CHECKSUM, INIT;
   RESTORE VERIFYONLY FROM DISK = N'/var/opt/mssql/backup/HotelDB_v18_antes_019_020.bak' WITH CHECKSUM;
   ```
3. **Precomprobación:** `sqlcmd ... -d HotelDB -i Precomprobacion_019_020.sql`.
   - Debe concluir "Se puede continuar con 019", sin ninguna fila DETENER.
   - Antes de la 020 se espera "CK_FD_Tipo admite CARGO_SERVICIO = no (020 lo corrige)".
4. **019:** `sqlcmd ... -b -I -d HotelDB -i 019_Llave_Digital_Vehiculos.sql`, luego `-i Verificar_019.sql`. Todo OK.
5. **020:** `sqlcmd ... -b -I -d HotelDB -i 020_Correcciones_Pruebas_Integrales.sql`, luego `-i Verificar_020.sql`.
   - Esperado: 33 `Definicion020 = OK`, `CK_FD_Tipo` OK y la sonda en 20.
   - Las habitaciones, reservas, pagos, comprobantes y usuarios deben quedar con los mismos conteos que antes.
6. **Push** a `Pruebas`. El CI publica la API en Oracle y el frontend en Firebase; la API nueva exige 20.
7. **Comprobaciones:**
   - `/health` responde.
   - Funcionan el login, el Dashboard y Recepción.
   - Un check-out con un pedido entregado factura sin error.
8. **Marca:** en el panel, en Configuración → Hotel, poner el nombre "Hotel Paraíso". Es un dato, no una migración: el nombre sale de ahí en los correos y en el PDF.

## 9. Recuperación ante fallos

- **Si una migración falla:** cada una es una sola transacción con `XACT_ABORT` y un candado (`HotelDB.Actualizaciones`). Ante cualquier error se revierte completa y la base queda como estaba; se probó con un fallo provocado. Corregir la causa y volver a ejecutarla.
- **Si 019 entró y 020 falló:** la base queda en 19. La API publicada sigue funcionando, porque pide 18. Corregir y reintentar la 020.
- **Si después del push la API nueva falla:** volver a publicar la imagen anterior (`135d2f7`) sin tocar la base, porque esa versión funciona con la 020.
- **Si hay que volver la base a 18:** restaurar el respaldo del paso 2 con `RESTORE DATABASE HotelDB ... WITH REPLACE`, con la API detenida.
  - Se pierde lo que se haya escrito después del respaldo; por eso la ventana de mantenimiento.
  - No hay scripts de reversión. La restauración del respaldo verificado es el mecanismo de regreso.

## 10. Archivos

| Archivo | Estado |
| --- | --- |
| `BaseDatos/Migraciones/019_Llave_Digital_Vehiculos.sql` | Ya versionado; sin cambios. |
| `BaseDatos/Migraciones/020_Correcciones_Pruebas_Integrales.sql` | Nuevo. Incluye la corrección de `CK_FD_Tipo` y el puesto solo en instalaciones nuevas. |
| `BaseDatos/Migraciones/Precomprobacion_019_020.sql` | Nuevo; solo lectura. |
| `BaseDatos/Migraciones/Verificar_019.sql`, `Verificar_020.sql` | Nuevos; solo lectura. |
| `BaseDatos/Migraciones/README_019.md`, `README_020.md`, este documento | Actualizados o nuevos. |
| `BaseDatos/HotelDB_Instalacion_Completa_v20.sql` | Nuevo. Instalador completo (script y migraciones vigentes concatenados), **solo para servidores sin HotelDB**. Nunca sobre producción. |
| `deploy/VerificarDespliegue/esquema-minimo.txt` | 20. |
| Backend (`Hotel.Api`, `Hotel.LogicaNegocio`, `Hotel.AccesoDatos`) | Cambios de las pruebas integrales. Ver `git status`. |
| `Hotel.Pruebas.Operaciones/Program.cs`, `Hotel.Pruebas.Notificaciones/Program.cs` | Una comprobación cada uno, actualizada a las reglas de la 020. |

Pendiente aparte: las notificaciones push de la app (FCM) irán en una migración **021**, que se prepara después de publicar 019 y 020.
