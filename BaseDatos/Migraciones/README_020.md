# 020 — Correcciones de las pruebas integrales

Corrige lo encontrado al probar toda la API en local el 13 de diciembre de 2026. Requiere 019. Es transaccional, usa el candado `HotelDB.Actualizaciones` y, si la versión 20 ya existe, no hace nada.

**No modifica reservaciones, pagos, facturas, usuarios ni salarios.** Solo redefine procedimientos y triggers, amplía dos CHECK de tipos de correo, agrega el puesto "Jefe General" solo en instalaciones nuevas (sin ningún usuario JEFE), completa el CHECK de tipos de línea de factura en el esquema heredado y da al mesero `SERVICIO_HABITACION:C`.

## Qué cambia

| # | Objeto | Cambio |
| --- | --- | --- |
| 1 | `res.sp_VerificarEsquemaAplicacion` | Devuelve la versión pedida si está registrada. Antes contaba las versiones de la 1 a la N y una instalación nueva (sin 2–7 ni 11) quedaba siempre "no disponible". En Azure, que tiene la 1 a la 19 seguidas, responde igual que antes. |
| 2 | `res.sp_CrearReserva` | Quita el `IF OBJECT_ID(...)`: `rol_api` no ve la tabla de activación y la política quedaba siempre obligatoria, aunque `/api/politicas-cancelacion/vigente` dijera lo contrario. |
| 10 | `res.sp_CrearReserva` | Un tipo inexistente (50024) o más personas de las que admite el tipo (50025) ya no responden "hotel lleno". Si se pidió un tipo y está agotado, el 50010 lo nombra ("No quedan habitaciones de tipo Suite…") porque puede haber otros tipos libres; "hotel lleno" queda solo cuando no se pidió tipo. |
| 3 | `fac.sp_GenerarFacturaEstadia` | Una estadía en curso solo se factura desde el check-out (parámetro `@DesdeCheckOut`). Antes `POST /api/facturas/estadia` facturaba en pleno CHECKIN y el check-out quedaba bloqueado (50061). Con la estadía en CHECKOUT y el comprobante anulado se puede volver a emitir. |
| 9 | `hab.sp_CheckOut` | **Decisión del usuario: la salida anticipada cobra todas las noches reservadas.** Ya no recorta la estadía al día de salida. |
| 5 | `hab.sp_RegistrarEntradaParqueo` | Con la reservación CONFIRMADA, el vehículo entra a partir del día de llegada (50215). |
| 7 | `hab.sp_AsignarTecnicoMantenimiento` | El técnico debe tener el rol MANTENIMIENTO (50237), igual que la lista de técnicos. |
| 8 | `fac.sp_FacturarPenalizacion` | Envía el correo del comprobante de penalización (cancelación tardía y no-show). |
| 8 | `res.sp_RegistrarNoShow` | Avisa al cliente que la reservación quedó como no presentada (tipo `RESERVA_NO_SHOW`, desactivable). |
| 8 | `adm.sp_ListarPreferenciasNotificacion` / `sp_GuardarPreferenciaNotificacion` | Incluyen `RESERVA_NO_SHOW`. |
| 11 | `coc.sp_CancelarPedido` | Mensaje según la etapa: entregado (50084) o ya cancelado (50085). |
| 12 | `coc.sp_CambiarEstadoPedido` | Si se intenta saltar una etapa responde 50411 ("antes debe pasar a…"); el 50410 queda solo para cuando otro empleado se adelantó. |
| 13 | `coc.sp_MarcarListoBar` | Una bebida se inicia antes de marcarla lista (50255). |
| 14 | `rh.trg_RegistroHoras_Control` | No se registran horas de días futuros (50134). Las horas de empleados MENSUAL se conservan porque la planilla las usa para las horas extra. |
| 15 | `res.sp_SolicitarCancelacionExcepcional` | `THROW` toma el `%` como formato: se escribe `%%` y el mensaje vuelve a mostrar "0 % de penalización". |
| 16 | `fac.sp_GenerarFacturaEstadia`, `fac.sp_AsignarMedioPago` (nuevo) | La factura normal guarda su medio de pago y el correo dice "Factura FAC-…" sin clave; la electrónica conserva su asunto. |
| — | `dbo.fn_Colones` (nueva) y los correos de `res.sp_CrearReserva`, `res.trg_Pago_Procesar`, `res.sp_CancelarReserva`, `res.sp_CambiarHabitacion`, `res.sp_MantenimientoReservas`, `fac.trg_Factura_Control` | Los montos de los correos salen como en la API: `₡92 654,00`. Solo cambia el texto de los correos, no los mensajes de error. |
| — | `fac.sp_RegistrarEstadoHacienda` | Cuando la simulación acepta o rechaza, encola un correo `FACTURA_HACIENDA`; la API le adjunta el XML del comprobante y el de la respuesta. |
| — | `CK_ColaCorreo_Tipo`, `CK_PreferenciaNotificacion_Tipo` | Aceptan `RESERVA_NO_SHOW` y `FACTURA_HACIENDA`. |
| 20 | `res.trg_Reserva_Notificaciones` | **Decisión del usuario (opción A).** Solo avisa a Recepción de la reservación nueva, la cancelada, la expirada, la no presentada y el cambio de fechas. Ya no avisa la confirmación, el check-in ni el check-out (los hace la misma Recepción). |
| 20 | `coc.trg_Pedido_Notificaciones` | **Decisión del usuario (opción B).** Cocina recibe el pedido nuevo, la cancelación y los cambios de notas o lugar; el mesero, el "listo para entrega". Ya no se avisa cada etapa. El bar recibe las líneas nuevas (trigger de detalle, sin cambios) y la cancelación. |
| — | `seg.RolModulo` | **Decisión del usuario.** El rol MESERO recibe `SERVICIO_HABITACION:C`: registra pedidos de comida y bebida (mesa, piscina o habitación) desde su tablero, con `POST /api/servicio-habitacion/pedidos`. No recibe permisos de Cocina (menú, precios). |
| — | `adm.sp_ExigirSinSolicitudPendiente` (nuevo), `coc.sp_SolicitarCambioPrecio`, `hab.sp_SolicitarCambioTarifa`, `rh.sp_SolicitarCambioSalario`, `adm.sp_ActualizarParametro` | **Decisión del usuario.** Mientras haya una solicitud de aprobación pendiente del mismo dato no se acepta otro cambio, ni del Jefe (50269, responde 409). Antes un cambio menor posterior dejaba la solicitud sin poder aprobarse (50267). Cambiar otros datos sin tocar el precio o salario sigue permitido. |
| — | `rh.trg_Empleado_Validar` | **Decisión del usuario.** Al reactivar un empleado se le devuelve el rol de su puesto y su usuario queda activo y sin bloqueo. Antes el usuario seguía inactivo y sin roles. |
| — | `coc.sp_SolicitarCambioPrecio`, `hab.sp_SolicitarCambioTarifa`, `rh.sp_SolicitarCambioSalario`, `res.sp_SolicitarDescuentoExtraordinario`, `res.sp_SolicitarDevolucionExcepcional` | El resumen de la solicitud de aprobación muestra los montos con formato de Costa Rica (`CRC 4 000,00 -> 6 000,00`). Sigue con "CRC" porque `adm.SolicitudAprobacion.Resumen` es VARCHAR y el símbolo ₡ no existe en su página de códigos. |
| 19 | `rh.Puesto` | Agrega "Jefe General" si no existe y la base aún no tiene ningún usuario JEFE (instalación nueva), sin rol: el rol JEFE solo lo da el aprovisionamiento. En producción, que ya tiene Jefe, los puestos quedan igual. |
| 21 | `fac.FacturaDetalle` (`CK_FD_Tipo`) | **Error de producción encontrado al ensayar sobre la estructura heredada.** La 011 conservó el CHECK anterior del esquema legado, que no incluye `CARGO_SERVICIO`: en la base de Hetzner (v18) un check-out con pedidos de servicio a la habitación falla con el error 547 al facturar el cargo por servicio. Si al CHECK le falta ese tipo, se reemplaza por la lista completa; las líneas existentes ya cumplen y no se modifica ningún dato. En una base creada con el script actual ya está y no se toca. |
| — | `rol_api` | `DENY EXECUTE` sobre `fac.sp_AsignarMedioPago` (interno). No cambia otros permisos. |

Códigos nuevos: 50024, 50025, 50084, 50085, 50134, 50215, 50237, 50255, 50269 y 50411. Responden 400 (regla de negocio), salvo 50269 que se agregó a los 409 en `ManejadorErroresSql`.

El punto 6 de las pruebas (bloqueo sobre una reserva) no era un error: `hab.trg_Bloqueo_Validar` ya lo impide y la prueba había usado fechas que no se cruzaban.

## Cambios que acompañan a 020 (no son de BD)

- **API:** los correos de facturas (`FACTURA_EMITIDA` y `FACTURA_HACIENDA`) llevan el comprobante en PDF, generado con QuestPDF (paquete nuevo en Hotel.Api, licencia Community: uso educativo o empresas con ingresos menores a US$1 M). Una cuenta desactivada con la contraseña correcta responde "Su usuario está desactivado" y no suma intentos fallidos. Nuevo `POST /api/servicio-habitacion/pedidos` para el mesero. `SolicitudParametro` acepta hasta 12 dígitos (la cédula jurídica del emisor tiene 10; antes respondía "El valor no puede ser negativo"). `refreshExpiraEn` sale en UTC. El remitente de los correos usa el nombre del hotel configurado y los correos `FACTURA_HACIENDA` llevan los XML adjuntos.
- **hotel-admin:** el formulario de parámetros acepta el mismo rango que la API. El tablero de Servicio a la habitación tiene "+ Nuevo pedido" (menú público, estadías activas, destino y mesa o lugar) para quien tenga `SERVICIO_HABITACION:C`; al registrarlo avisa que cocina y bar ya lo ven.
- **hotel-cliente:** traducciones de los mensajes nuevos que puede ver el huésped (50024, 50025, 50084, 50085 y el 50010 con el tipo agotado). En Inicio, la tarjeta "Estás hospedado" ya no queda tapada por el buscador. `npm run i18n:revisar` queda sin faltantes.

## Publicación

`deploy/VerificarDespliegue/esquema-minimo.txt` pasa a **20**. La base activa es la de Hetzner (en 18): se aplican 019 y después 020, y solo entonces se hace push (el CI publica la API). La API nueva no arranca contra una base en 19; la API publicada (`135d2f7`) sí funciona contra la base en 20, así que migrar primero no corta el servicio. Pasos completos, precomprobación y recuperación: [INTEGRACION_019_020.md](INTEGRACION_019_020.md).

## Verificación hecha

- **Ensayo sobre la estructura real de producción** (reconstruida 001–009 → 011 → 012–018: 82 tablas y 178 procedimientos, igual que Hetzner): ver [INTEGRACION_019_020.md](INTEGRACION_019_020.md). Ahí se encontró el punto 21.

- **Ensayo sobre una copia de la HotelDB local** (`HotelDB_Ensayo020`, restaurada de un respaldo en v19):
  - Con un fallo provocado antes del COMMIT, la versión, las definiciones y las huellas de todas las tablas quedaron iguales.
  - Al aplicarla, solo cambiaron `dbo.VersionEsquema`, `rh.Puesto` y `seg.RolModulo` (el permiso del mesero).
  - Una segunda ejecución no hizo nada.
- **Base de pruebas `HotelDB_Pruebas`:** aplicada y repetida. `Verificar_020.sql` da OK en los 31 objetos y la sonda devuelve 20.
- **Notificaciones:** un flujo de reservación, check-in, dos pedidos (uno entregado y otro cancelado), check-out y una cancelación generó 7 avisos; antes eran unos 14. Los tableros de Cocina y Recepción no dependen de estos avisos: se refrescan con la huella de pedidos y reservaciones (`adm.sp_EstadoEntregaNotificaciones`).
- **Pruebas por la API** de cada punto corregido: ver el resumen del chat de pruebas del 2026-12-13.

```sql
SELECT Version, Nombre FROM dbo.VersionEsquema WHERE Version = 20;
EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida = 20;   -- debe devolver 20
```
