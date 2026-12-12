# 017 — Entrega inmediata y alerta persistente de Cocina

> Continuación preparada: [018 — Estados operativos](README_018.md). La aplicación local incorpora ahora el esquema 18; las instrucciones de publicación 17 de este informe describen la fase anterior.

Preparado localmente el 11 de diciembre de 2026. **No se aplicaron migraciones en Azure ni en `Jafet\SQLEXPRESS`. No hubo commits, push, cambios de rama ni despliegues.** Se conservaron los cambios de las fases anteriores. Oracle, Firebase, credenciales reales, datos reales y recursos de infraestructura permanecen sin cambios.

## Entrega compartida

Se evaluó SignalR y se eligió **Server-Sent Events (SSE) con `fetch`**: la comunicación requerida es del servidor al cliente, y ASP.NET Core y el navegador ya proporcionan las piezas necesarias. No se añadieron paquetes, un broker, un servidor ni conexiones por componente.

- Un único flujo `/api/notificaciones/flujo` por sesión de la aplicación. Campana, centro, contadores y Cocina reutilizan el mismo servicio.
- La autenticación utiliza el JWT en **cabecera**, sin tokens en URL ni cookies de autenticación del flujo. Se reutiliza la URL pública de API ya configurada, conservando HTTPS de producción. Los recursos de API no se guardan en el Service Worker; el flujo además utiliza `ngsw-bypass`, `no-store` y no sigue redirecciones.
- Después de una operación API exitosa se emite una invalidación sin contenido privado. Cada flujo vuelve a consultar **solo el estado autorizado de su usuario**. Las tareas existentes de mantenimiento, simulación fiscal y programación también despiertan el flujo después de confirmar cambios.
- La entrega usa estados completos, no incrementos locales de contadores. Al reconectar se recupera el estado persistente actual, incluidos pedidos que llegaron durante la desconexión. La lista/historial continúa en SQL y se consulta mediante los endpoints propios existentes.
- Los cambios de lectura actualizan el centro pero no la condición operativa de alarma. Una huella de los pedidos activos despierta el tablero aunque la cantidad sin leer no cambie.
- Se agrupan ráfagas durante 80 ms y cada conexión conserva como máximo **una invalidación pendiente**. No hay colas de mensajes crecientes ni una conexión SQL abierta mientras se espera un evento. Se limitan a tres flujos por usuario y 64 en total por proceso; el exceso responde 429.
- Cada entrega revalida el `SecurityStamp`, el usuario/empleado activo y los permisos actuales. No existe un parámetro para suscribirse a otro usuario. Una sesión revocada se cierra y vuelve al inicio de sesión.
- Latido y recuperación cada 15 segundos; rotación del flujo como máximo cada 90 segundos y antes de vencer el JWT. Los cambios de otros procesos que no emitan la invalidación se recuperan con el siguiente latido. La ruta normal de una operación confirmada por esta API despierta el flujo inmediatamente, sin esperar esos 15 segundos.
- Cliente con watchdog de conexión/latidos, parser de tramas acotado, cancelación al salir/cambiar de usuario y espera de reconexión entre 1 y 30 segundos. Si falla el canal, una sola consulta de respaldo `/api/notificaciones/estado` cada 15 segundos recupera el estado autorizado; se cancela al volver el flujo. Se mantiene un aviso visible de canal desconectado.

No se publican textos privados a todos los usuarios: el bus solo transporta una señal interna. Cada estado de entrega incluye su resumen y una huella de Cocina autorizada; el contenido de los avisos se obtiene mediante las consultas propias de 016. Los registros nuevos del servidor contienen solo tipo de excepción y código SQL.

## Sonido persistente

El servicio de audio es único y sus controles aparecen bajo la barra superior para usuarios con permiso de Cocina. Sigue activo al navegar a otros módulos dentro de la aplicación:

- **Activar alertas** al comenzar el turno. El contexto Web Audio se crea/reanuda desde la acción del usuario. Sin pedidos se reproduce una prueba corta de activación.
- Tres tonos breves y controlados; una sola cadencia cada **8 segundos** mientras el contador real de pedidos `PENDIENTE` sea mayor que cero. No hay un reproductor por pedido ni sonidos simultáneos de varias notificaciones.
- Volumen de 0–100 %, silencio temporal de **dos minutos**, reanudación y finalización del turno sonoro. El silencio no cambia pedidos ni marca avisos como leídos.
- Leer un aviso, abrirlo o leer todos **no detiene** la alerta. Aceptar uno de varios pedidos tampoco la detiene. Se detiene cuando no queda ninguno pendiente, o por una acción local de sonido del usuario.
- Tras el silencio temporal vuelve a sonar si todavía quedan pedidos. Un pedido que llega después de haber quedado en cero vuelve a activar la cadencia, sin exigir otra habilitación durante el mismo turno.
- Si se pierde la conexión se conservan y señalan como pendientes de confirmar los últimos datos conocidos; no se presenta un cero ficticio. El estado recuperado por SSE o consulta de respaldo corrige esos pendientes. El estado de lectura no gobierna el audio.
- El contexto y los nodos se detienen al cerrar sesión, cambiar de usuario, perder responsabilidades de Cocina o finalizar turno. Un nuevo usuario no hereda la activación del anterior.
- Si `resume()` falla o el navegador suspende el contexto, se muestra el bloqueo y se exige reactivación manual. No se intenta eludir las restricciones de reproducción automática.

El tablero pasa a presentar el botón **Aceptar pedido** y se actualiza cuando recibe una revisión de Cocina. Conserva una consulta de respaldo cada 30 segundos para los tiempos estimados. Recupera todas las páginas de pedidos, y después de un conflicto de aceptación vuelve a consultar el estado confirmado, sin recargar toda la aplicación.

## Aceptación atómica y migración 017

Se comprobó que el procedimiento anterior podía volver a confirmar una fila ya confirmada y sobrescribir `IdUsuarioCocina`. La 017 corrige esa carrera:

1. Exige el permiso existente de la etapa y empleado activo.
2. Bloquea el pedido con `UPDLOCK,HOLDLOCK` dentro de una transacción.
3. Exige la etapa predecesora exacta. `PENDIENTE → CONFIRMADO` constituye la aceptación.
4. El primer cocinero queda asignado y se registra una única fila en **`coc.AceptacionPedido`**, con usuario y fecha UTC.
5. Otra aceptación incompatible responde **409**, sin reasignar. Repetir la misma aceptación por el ganador es idempotente.
6. Las etapas siguientes mantienen los permisos colaborativos anteriores y conservan al responsable original de Cocina. No se impone un nuevo rol ni se bloquea la colaboración de un empleado ya autorizado.

Se amplía `coc.sp_CambiarEstadoPedido` y se agrega `adm.sp_EstadoEntregaNotificaciones`, que reutiliza el resumen autorizado de 016 y devuelve una huella de los pedidos activos. También se comprobó que el avance automático de pedidos solo de Bar podía sobrescribir al responsable: `coc.sp_AvanzarPedidoBar` conserva ahora el usuario ya asignado mediante `COALESCE`. Mantiene sus etapas y el bloqueo existente a la ejecución directa por `rol_api`. El rol técnico no puede insertar, actualizar ni eliminar directamente la tabla de aceptaciones. No se cambian permisos de roles de empleados.

No se inventa quién aceptó pedidos legados: la tabla nueva empieza vacía. No se reasignan pedidos anteriores ni se cambian sus estados o importes. Se mantienen el flujo de cancelación, los pedidos de Bar y la historia existente. El script requiere 016, es transaccional y reconoce ejecuciones repetidas.

También se corrigió un fallo confirmado de los contratos preparados en 016: los atributos de validación de `SolicitudLectura` y `SolicitudRecordatorio` estaban en propiedades de records posicionales. MVC exige esos metadatos en los parámetros de su constructor. Se probaron los contratos reales con datos válidos e inválidos y el POST autenticado del recordatorio.

## Archivos de esta fase

| Área | Archivos |
| --- | --- |
| SQL | `017_Entrega_Notificaciones_Cocina.sql`, `Verificar_017.sql`, este informe. |
| API | `Hotel.Api/Notificaciones/CambiosNotificaciones.cs`, `EntregaNotificaciones.cs`; endpoint y registro en controlador/`Program.cs`; traducción de 50410. |
| Tareas | Notificación de cambios desde los servicios existentes de programación, mantenimiento de reservas y simulación fiscal. |
| Negocio/datos | Contratos de estado y método del repositorio/servicio de notificaciones; corrección de metadatos MVC. |
| Frontend | `notifications-stream.service.ts`, servicio compartido de notificaciones, `kitchen-alerts.service.ts`, `kitchen-alerts.component.ts`, integración en Shell y actualización de tablero/API de pedidos. |
| Pruebas | `Hotel.Pruebas.Entrega/`; pruebas Angular del transporte, audio y tablero; adaptación de las pruebas anteriores al flujo compartido; rutas nuevas en `Hotel.Pruebas.Nube`. |

No se tocaron las credenciales del Jefe, las credenciales SQL, workflows, Caddy, marcadores de esquema de despliegue ni la configuración PWA. Los eventos del hotel no activan el aviso de nueva versión de Angular.

## Validación realizada

- Migración sobre la copia LocalDB 016: fallo deliberado antes del commit, comprobación de reversión de tabla y procedimiento y huellas SHA-256 iguales de todos los registros anteriores, incluidas credenciales protegidas; aplicación y repetición sin cambios de datos. Las definiciones finales se verificaron en la misma copia.
- **31 comprobaciones finales de entrega HTTP/SQL** aprobadas: conexiones reales de dos cocineros, pedido recibido antes de cinco segundos sin esperar el latido, privacidad, lectura sin aceptación, ganador único y 409 simultáneo, idempotencia, conservación del responsable (incluido el avance automático de Bar), cancelación, recuperación tras desconexión, sello revocado, consulta de respaldo, empleado inactivo, `rol_api`, agrupación de ráfagas y límites de conexiones. También se valida MVC para ambos contratos.
- **113 pruebas Angular, en 22 archivos**: incluye la cadencia controlada, varios pedidos, lectura, aceptación parcial, cero pendientes, silencio temporal, volumen cero, bloqueo/suspensión del navegador simulados, cambio de sesión, seguridad del transporte, reconexión, watchdog, consulta de respaldo y refresco del tablero después de 409. Se conservaron las pruebas previas y PWA.
- **55 comprobaciones locales de API** aprobadas, incluidas autenticación obligatoria en las nuevas rutas y las protecciones existentes de HTTPS, CORS y sesión.
- Las **240 habitaciones** se conservaron en la copia. Ninguna prueba consultó o modificó Azure ni el SQL Server real.
- Backend compilado al ejecutar la integración. Compilación final de producción de Angular correcta, con advertencia de tamaño inicial **530,13 kB** frente a 500 kB. Persiste la advertencia previa NU1903 de `Microsoft.Bcl.Cryptography` 10.0.2; no se actualizaron dependencias fuera de esta fase.

Los ejecutables están restringidos en código a `(localdb)\HotelFiscalCodex` y comprueban `IsLocalDB`. La API de integración se inicia solo en loopback con esa conexión fija, JWT efímero en memoria y tareas de negocio deshabilitadas. Usa cuentas/pedidos/productos de prueba y correos `example.invalid`. Los fixtures quedan en la copia privada, nunca en producción. No se imprimen tokens ni claves, no se guardan credenciales en scripts y los procesos temporales se cierran.

## No probado y publicación pendiente

**No se afirma haber escuchado el sonido en un navegador/dispositivo real.** Se probó la lógica con un contexto de audio simulado y dos conexiones HTTP locales reales. Falta revisar el sonido físico, el volumen elegido, la política de audio y la suspensión/segundo plano de Brave/Chrome/PWA en los dispositivos de Cocina. Un navegador cerrado, un sistema suspendido o un equipo sin salida audible no puede garantizar una alarma Web Audio. Al recargar la aplicación habrá que activar nuevamente el turno sonoro.

Tampoco se probaron estos flujos a través de Firebase/Caddy/Oracle publicados ni contra Azure. Su verificación requerirá autorización posterior. No se declara esta fase desplegada ni comprobada en producción.

La versión a coordinar será **17**, aplicando primero las migraciones realmente pendientes **013 → 014 → 015 → 016 → 017**, después de comprobar el historial real y la recuperación vigente. El último esquema de Azure previamente documentado es 012; no se volvió a consultar en esta fase. No publicar el backend preparado contra una base sin estos objetos. Conservar tabla/historia de aceptaciones al restaurar una versión de aplicación; no volver al procedimiento que permite reasignar por doble aceptación.

Comandos del laboratorio, sin posibilidad de seleccionar otro servidor:

```powershell
dotnet run --project Hotel.Pruebas.Entrega -c Release -- --migrar-copia
dotnet run --project Hotel.Pruebas.Entrega -c Release --no-restore
dotnet run --project Hotel.Pruebas.Entrega -c Release --no-restore -- --validar-contratos
dotnet run --project Hotel.Pruebas.Nube -c Release --no-restore
```

Para revisar sin escribir existe `Verificar_017.sql`. No usar fixtures ni ejecutar estas pruebas sobre bases reales.
