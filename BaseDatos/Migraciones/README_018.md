# 018 — Reservaciones, llegadas y movimientos reales de estadía

> Ajuste final necesario: `res.sp_VerificarEsquemaAplicacion` permite a la sonda comprobar el historial sin SELECT directo de `rol_api` sobre `dbo.VersionEsquema`. Solo concede EXECUTE al procedimiento acotado. La 018 actualizada se volvió a ensayar en otra copia aislada y sus bytes están registrados en [EVIDENCIA_ENSAYO_013_018.json](EVIDENCIA_ENSAYO_013_018.json). Azure sigue en 012; ver [informe vigente](../../deploy/PREPARACION_FINAL_PUBLICACION.md).

> La [revisión final y el plan de transición](REVISION_FINAL_TRANSICION.md) actualizan las verificaciones y sustituyen el orden de publicación genérico del final de este informe. La vulnerabilidad histórica de Cryptography se corrigió con 10.0.16; la revisión visual local ya se realizó parcialmente. Azure continúa en 012 y los marcadores de despliegue no se actualizaron.

Preparado localmente el 11 de diciembre de 2026. **Sin migraciones en Azure, escrituras en bases reales, commits, push ni despliegues.** Se conservaron los cambios anteriores 013–017. La aplicación preparada requiere ahora el esquema **18**; no publicarla contra la base actual sin una actualización coordinada y autorizada.

## Comportamiento

- Se mantienen los estados persistidos de reserva y se añade una lectura separada de situación operativa, pago, saldo por cobrar y saldo a favor. Confirmar con el anticipo del 30 % y pagar completamente una llegada futura no equivale a estar hospedado.
- La fecha del hotel y los horarios configurados de entrada/salida se interpretan en Costa Rica. Los movimientos nuevos guardan la hora UTC real, usuario y reserva. No se inventan fechas para estadías o ausencias legadas.
- El panel de hoy incluye llegadas anteriores aún pendientes. Solo `CHECKIN` aparece como hospedaje; una llegada vencida no ocupa habitaciones. El panel de otra fecha selecciona llegadas por ese día, pero **no reconstruye un censo histórico de huéspedes**. Las estadías en curso reflejan el estado actual.
- Una llegada queda atrasada al superar su hora prevista. La alerta de Recepción se programa un segundo después de esa hora y usa la entrega compartida de 017. También se detectan llegadas anteriores sin resolver con un único aviso importante, fechado al detectarlas. Se corrigen horarios de avisos aún futuros; no se reescribe el historial de avisos ya entregados.
- Check-in exige reserva confirmada, pago completo, fechas válidas y una habitación activa/lista para ese día. Registra el ingreso real y ocupa la habitación dentro de la misma transacción.
- Salida pendiente/atrasada se calcula solo para quien sigue con check-in. No se hace check-out por reloj. El check-out conserva el bloqueo por pedidos sin entregar, cálculo de estadía, documento fiscal configurado, vencimiento de tarjetas y paso a limpieza. Repetir una salida nueva devuelve el mismo comprobante sin duplicar movimientos ni estadísticas del cliente. Se mantiene la posibilidad existente de cerrar con cargos adicionales por cobrar, que se muestran separados.

## Ausencia confirmada y dinero

**La ausencia deja de asignarse automáticamente por el mantenimiento.** El procedimiento anterior podía marcar reservas confirmadas del día previo y facturar penalizaciones al consultar disponibilidad. Ahora Recepción debe comprobar y confirmar la ausencia, desde el día siguiente a la llegada según Costa Rica. La expiración de bloqueos pendientes y los vencimientos de abonos siguen automáticos. No se convierten reservas históricas indiscriminadamente.

La acción exige los permisos existentes `RECEPCION:E` y `RESERVAS:A`, empleado activo y motivo de 10–500 caracteres. Muestra el importe neto recibido y el porcentaje configurado antes de confirmar; envía esos valores revisados y SQL los compara nuevamente bajo bloqueo. Si cambiaron, responde 409, mantiene abierta la confirmación y permite actualizar el resumen sin perder el motivo. No se inventan roles nuevos.

La retención utiliza `PCT_PENALIZACION_NO_SHOW` sobre el dinero neto recibido, como la política existente. La transacción conserva una fotografía inmutable de porcentaje, dinero recibido, retención, remanente y comprobante cuando procede. Con retención cero no genera un comprobante de cero. Libera las líneas activas y anula las cuotas pendientes/vencidas; no elimina registros. El saldo restante del alojamiento no se presenta como una deuda ficticia de una reserva ausente.

El reembolso utiliza el registro interno de pagos existente, con permiso financiero. El límite considera la retención original y los reembolsos ya asentados. Una protección SQL impide que un reembolso o la anulación de un pago deje el neto por debajo de la retención registrada. **No hay transferencia bancaria automática.** Las ausencias legadas requieren revisión financiera, sin inventar una retención histórica.

Check-in, check-out y ausencia comparten el bloqueo de disponibilidad y bloquean la reserva en transacción. Dos decisiones concurrentes incompatibles no pueden ganar. La ausencia repetida por el mismo usuario y con el mismo motivo es idempotente; un motivo diferente no sobrescribe el original.

## Implementación y conservación

`018_Estados_Operativos.sql` requiere 017, valida los parámetros existentes, es transaccional y reconoce una versión ya registrada. Añade:

- `res.OperacionEstadia`, sus relaciones, unicidad por reserva/tipo y protección contra edición/eliminación.
- `res.fn_EstadosOperativosReserva` y `res.vEstadosOperativosReserva` para consultar la situación sin modificarla.
- `res.sp_RegistrarNoShow` y `res.trg_Pago_AusenciaRetencion`.

Actualiza `hab.sp_CheckIn`, `hab.sp_CheckOut`, `res.sp_MantenimientoReservas` y los procedimientos de programación/resumen/entrega de notificaciones. `rol_api` recibe lectura de la vista y ejecución de ausencia, con DML directo al historial denegado. No se cambian los permisos de roles de empleados ni credenciales.

La aplicación incorpora la proyección EF Core en listados, detalle y panel; el endpoint protegido `POST /api/recepcion/reservas/{id}/no-show`; validación MVC del resumen revisado; y presentación compartida de estados. Recepción toma el día por defecto del reloj SQL y rechaza respuestas de consultas anteriores que lleguen tarde al cliente.

Los módulos reutilizan una revisión de reservas en el flujo de notificaciones; no crean otra conexión SSE ni SQL persistente. Conservan refresco de respaldo cada 30 segundos. Mientras hay un formulario/confirmación abierto se difiere el refresco para no perder datos. Al cerrar se recupera el estado pendiente. Los eventos operativos no se conectan a `SwUpdate` ni recargan toda la aplicación.

Archivos principales de la fase:

| Área | Ubicación |
| --- | --- |
| SQL/documentación | `018_Estados_Operativos.sql`, `Verificar_018.sql`, este informe y enlace desde README 017. |
| Negocio/API | `Hotel.LogicaNegocio/Recepcion/EstadosOperativos.cs`; contratos/servicio de Recepción, contratos de Reservas, controlador de Recepción, errores SQL y comentario de mantenimiento. |
| Datos | Repositorios de Recepción/Reservas y mapeo en `HotelDbContext.Fotografias.cs`; estado de entrega en contratos/repositorio de notificaciones. |
| Interfaz | `operational-status.component.ts`, `operational-refresh.ts`; Recepción, Check-in/out, acciones de estadía, listado/detalle de reservas; revisión de Recepción en el servicio de notificaciones y día CR en `shared/format.ts`. |
| Pruebas | `Hotel.Pruebas.Operaciones/`, contratos/ruta en `Hotel.Pruebas.Nube`, pruebas de estado, panel y confirmación de ausencia; ajuste del día por defecto en `modulos-carga.spec.ts`. |

## Verificación local

Todas las pruebas SQL se limitaron en código a **`(localdb)\HotelFiscalCodex`**, base `HotelDB`, con autenticación integrada y verificación `IsLocalDB`. No admiten un servidor real por argumentos. Los nuevos fixtures están identificados como pruebas y usan correos `example.invalid`; permanecen en esa copia privada. Los cambios temporales de porcentaje en el laboratorio se restauraron mediante `finally`.

- Tres comprobaciones de migración: fallo deliberado antes del commit con reversión de datos/tabla/procedimientos; aplicación conservando las huellas SHA-256 de todos los registros previos, incluidas credenciales protegidas; repetición sin alterar esos datos. Las definiciones finales también se comprobaron en el mismo laboratorio.
- **42 comprobaciones operativas**: límites de fecha/hora CR, 30 % frente a pago completo, futuro sin hospedaje, ingreso real, habitaciones, salida anticipada y concurrente, un solo comprobante/contador, tarjetas/limpieza, pedidos pendientes, permiso/motivo/fecha de ausencia, resumen desactualizado, retenciones 0/50/100, reembolso limitado, historial inmutable, conservación de expiración, carrera check-in/ausencia, consultas EF y `rol_api`, alertas y revisión de Recepción. **240 habitaciones** conservadas en la copia.
- **54 pruebas de regresión** de cancelaciones, devoluciones y reglas de check-in aprobadas.
- **60 comprobaciones locales de API** aprobadas: validación MVC de la ausencia y sus importes revisados, autenticación obligatoria de la ruta nueva y protecciones de sesión, CORS, HTTPS y errores existentes. Esta suite no se conectó a HotelDB.
- Angular: **124 pruebas anteriores y tres adicionales** de confirmación revisada aprobadas. Se eliminó una importación entre archivos de pruebas que ejecutaba siete casos duplicados; las tres pruebas adicionales pasaron nuevamente de forma aislada. Se comprueba además el aplazamiento del refresco durante una confirmación y la fecha suministrada por el servidor.
- La compilación de producción Angular pasó; persiste la advertencia de tamaño inicial **530,13 kB** frente al presupuesto de 500 kB. Backend compilado durante las pruebas locales; continúa documentada la advertencia previa NU1903 de `Microsoft.Bcl.Cryptography` 10.0.2, sin actualizar dependencias ajenas a esta etapa.

`Verificar_018.sql` solo consulta versiones, objetos, habitaciones, duplicados, relaciones/restricciones del historial, fotografías de ausencia, orden de movimientos y coherencia de la proyección. No registra movimientos ni programa avisos.

La ejecución final de esa verificación en la copia confirmó versiones 013–018 y los doce objetos esperados, 240 habitaciones, cero movimientos duplicados, cero ausencias con fotografía inválida, cero salidas anteriores al ingreso, cero restricciones deshabilitadas/no confiables del historial, cero reservas sin proyección, cero hospedajes inferidos sin check-in y cero fechas inventadas en el historial legado. El índice de Git permaneció vacío y HEAD siguió en `7391890`, rama `Pruebas`; `git diff --check` pasó, con avisos de normalización LF/CRLF.

Comandos del laboratorio:

```powershell
dotnet run --project Hotel.Pruebas.Operaciones -c Release -- --migrar-copia
dotnet run --project Hotel.Pruebas.Operaciones -c Release --no-restore
dotnet run --project Hotel.Pruebas.Reglas -c Release --no-restore
dotnet run --project Hotel.Pruebas.Nube -c Release --no-restore
sqlcmd -S '(localdb)\HotelFiscalCodex' -d HotelDB -E -I -b -f 65001 -i BaseDatos/Migraciones/Verificar_018.sql
```

No ejecutar fixtures en bases reales. La copia contiene datos adicionales y estados operativos alterados por los casos de prueba; sus cantidades de reservas/pagos no representan producción. El número de habitaciones sí se mantuvo en 240.

## Pendiente antes de publicar

Faltan la revisión autenticada en navegador real y las comprobaciones de estos flujos en la infraestructura publicada. No se declara probada una transición PWA ni el sonido físico por estas pruebas de componentes. No se consultó nuevamente Azure: su último esquema documentado era 012.

Para una publicación posterior autorizada, verificar primero versiones reales y recuperación y aplicar únicamente las pendientes en orden **013 → 014 → 015 → 016 → 017 → 018**, antes del backend preparado. No basta con el frontend: este necesita los contratos y objetos nuevos. No revertir la base eliminando el historial ni reactivar el mantenimiento anterior que asignaba ausencias automáticamente. La decisión de publicación y las migraciones reales siguen pendientes de autorización.
