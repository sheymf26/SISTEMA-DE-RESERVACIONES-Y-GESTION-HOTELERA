# 016 — Centro de notificaciones: preparación local

La continuación [017 — entrega y audio de Cocina](README_017.md) ya está preparada localmente. Sustituye el sondeo normal de esta fase por un flujo compartido, agrega la aceptación atómica y el audio, y corrige los metadatos MVC de lectura/recordatorios. Lo que sigue conserva el resultado histórico de 016; el esquema a coordinar para todas las fases preparadas es ahora **17**. Las comprobaciones físicas del audio y de producción continúan pendientes.

Estado al 11 de diciembre de 2026: centro implementado y probado localmente. **No se aplicó ninguna migración en Azure ni en `Jafet\SQLEXPRESS`.** No se modificaron Oracle, Firebase, Android ni datos reales. Se conservaron todos los cambios preparados de 013–015. Rama `Pruebas`, sin commit, push, cambios de rama o despliegues.

## Funcionalidad implementada

- Centro propio en `/notificaciones`, conservando navegación, identidad visual y permisos existentes.
- Exactamente tres prioridades: **IMPORTANTE**, **MEDIA** y **NO IMPORTANTE**, con colores rojo, amarillo y verde y etiquetas de texto.
- Indicadores filtrables de sin leer, hoy, ayer, importantes y leídas; filtros adicionales de tipo, prioridad, departamento, fecha y avisos futuros. Historial paginado, con orden estable por fecha e identificador.
- Calendario mensual de lunes a domingo, historial, cantidades por día, señal de avisos importantes y recordatorios futuros. Distribución adaptable para escritorio y móvil. Las fechas se presentan en horario de Costa Rica independientemente de la zona del dispositivo.
- Lista con título, descripción, creación, programación, tipo, prioridad, departamento, lectura y enlace al módulo permitido. Las fechas de creación y programación se distinguen expresamente.
- Lectura individual y lectura de todos los avisos disponibles hasta un límite capturado. Los avisos posteriores a ese límite y los recordatorios futuros permanecen sin leer. Leer no resuelve ni cambia una operación del hotel.
- Recordatorios **personales**, persistentes, cancelables y programables hasta dos años. No permiten enviar mensajes a otro usuario. Una clave idempotente evita duplicarlos al reintentar; si la clave corresponde a otros datos, la API responde conflicto sin sobrescribirlos. La cancelación conserva el historial.
- Campana superior con sin leer y contadores operativos en Cocina, Aprobaciones, Limpieza, Mantenimiento, Bar, Servicio a la habitación y Pagos. Estos contadores consultan operaciones pendientes reales y no dependen de leer avisos. En Cocina, `PENDIENTE` corresponde al pedido nuevo y la confirmación lo saca de ese contador.
- Una consulta compartida de resumen cada **15 segundos** por sesión del navegador. No se crea un temporizador por componente ni se solapan peticiones. Las listas se vuelven a consultar cuando cambia el resumen. Se muestra el estado sin sincronizar y se recupera el historial después de reconectar. Al cerrar sesión o cambiar de usuario se cancelan las peticiones y se limpian los contadores.
- No se vincularon avisos ni cambios de datos con `SwUpdate`, recarga de página o aviso PWA de nueva versión. La configuración del Service Worker continúa sin caché de datos de API.

## Persistencia y procesos reales

La migración 016 requiere 015, mantiene una sola transacción y el bloqueo de actualizaciones existente, y reconoce una ejecución repetida. Crea:

| Objeto | Uso |
| --- | --- |
| `adm.Notificacion` | Evento, clave única, prioridad, departamento, módulo, destinatario opcional, creación UTC, programación y cancelación. |
| `adm.NotificacionUsuario` | Una fila por usuario/evento y fecha de lectura UTC. La clave primaria evita duplicación por múltiples roles. |
| `adm.ControlNotificaciones` | Una revisión compartida de programación, como máximo cada 30 segundos. |
| `adm.fn_NotificacionesVisibles` | Aplica destinatario persistido y permisos actuales en todas las consultas y lecturas. |
| `adm.sp_ListarNotificaciones`, `sp_ResumenNotificaciones`, `sp_CalendarioNotificaciones` | Lecturas con filtros, contadores e historial propio. |
| `adm.sp_LeerNotificacion`, `sp_CrearRecordatorio`, `sp_CancelarRecordatorio` | Operaciones propias, lectura acotada e idempotencia. |
| `adm.sp_ProgramarNotificaciones` | Llegadas previstas y pendientes tras la hora de ingreso, detección de pendientes existentes y recuperación de responsabilidades nuevas. |

Los nuevos triggers agregan avisos **dentro de la transacción de la operación**; si esta se revierte, también se revierten sus avisos. No alteran los procedimientos de negocio existentes ni sus importes:

| Fuente | Avisos |
| --- | --- |
| `res.Reserva` | Nueva reserva y cambios de estado/fechas para Recepción; invalida recordatorios cuando corresponde. |
| `adm.SolicitudAprobacion` | Pendientes para el Jefe y cambios de estado privados para quien solicitó. |
| `coc.Pedido` | Pedido nuevo importante, cambios relevantes para Cocina, listo para Servicio y cambios de pedidos con bebidas para Bar. |
| `coc.PedidoDetalle`, `coc.PreparacionBar` | Líneas de bebidas y preparación; cambios de líneas de Cocina sin repetir cada línea inicial del pedido como un alta nueva. |
| `hab.Habitacion`, `hab.Limpieza` | Habitación pendiente y estado de tarea asignada; esta última dirigida al empleado responsable. |
| `hab.SolicitudMantenimiento` | Alta, estado, prioridad y responsable; prioridad alta/urgente genera aviso importante. |
| `hab.IncidenteParqueo`, `hab.EstanciaParqueo` | Incidencias e ingresos/salidas registrados. |
| `fac.Factura`, `res.DevolucionCancelacion` | Rechazo interno de comprobante simulado y estado de devolución; no se presenta una transferencia bancaria ni una respuesta tributaria oficial. |

Las llegadas se programan para las reservas pendientes/confirmadas de hoy a los próximos 30 días. El aviso de atraso se programa una hora después de `HORA_CHECKIN`; **no realiza check-in ni cambia la reserva a hospedada**. Cancelar, reprogramar o atender la reserva invalida sus avisos de llegada anteriores. Al activar el centro, los pendientes detectados se identifican como tales, sin inventar una fecha histórica de notificación. Un empleado que recibe una nueva responsabilidad puede recuperar avisos de operaciones todavía pendientes, sin recibir todo el historial privado anterior.

## Seguridad y alcance

El backend obtiene la identidad exclusivamente del JWT validado. Los endpoints no aceptan un usuario destinatario ni roles del frontend. La política del centro requiere acceso al sistema y haber completado el cambio de contraseña pendiente. SQL exige usuario y empleado activos y roles activos de ámbito sistema; vuelve a evaluar los permisos al leer. El Jefe recibe aprobaciones según la regla de autoridad existente. Retirar un permiso revoca también el acceso a los avisos históricos de ese módulo.

No se agregaron roles ni privilegios administrativos. `rol_api` conserva acceso por procedimientos del esquema `adm`, con el bloqueo de acceso directo a tablas existente. Se limitan páginas, tamaños y longitudes; los enlaces se restringen al catálogo de rutas autorizado y los textos se interpolan escapados. La API envía `Cache-Control: no-store`. El programador registra solo tipo de excepción y número SQL, sin mensajes SQL, cuerpos ni datos personales.

Las preferencias existentes en Configuración controlan **correos**, no la persistencia del centro. No se modificó SMTP ni se enviaron mensajes externos durante las pruebas.

## Archivos preparados

- SQL: `016_Centro_Notificaciones.sql`, `Verificar_016.sql` y este informe.
- Negocio: `Hotel.LogicaNegocio/Notificaciones/Notificaciones.cs` y registro de servicio.
- Datos: `Hotel.AccesoDatos/Repositorios/RepositorioNotificaciones.cs` y registro de repositorio.
- API: `NotificacionesController.cs`, `ProgramacionNotificacionesService.cs`, registro en `Program.cs`, política en `ServiciosSeguridad.cs` y traducción de errores 50401/50402.
- Frontend: `features/notifications/` (servicio, centro, HTML, estilos y dos archivos de pruebas), ruta y prueba de navegación; campana de Header y contadores de Sidebar.
- Pruebas: `Hotel.Pruebas.Notificaciones/`, rutas HTTP nuevas en `Hotel.Pruebas.Nube/Program.cs`; comprobación de presencia del esquema requerido en los ejecutables financieros/fiscales para admitir también 016.

## Validación realizada

- Prueba inicial de migración desde la copia 015: fallo deliberado antes del commit, reversión completa, comparación SHA-256 de todos los registros anteriores (incluidas credenciales protegidas) y ejecución repetida sin cambios. Después se probaron las definiciones finales de procedimientos/triggers en esa misma copia.
- **41 comprobaciones de notificaciones**: privacidad, permisos, idempotencia y creación simultánea, conflictos de clave, tres prioridades, lectura, recordatorios futuros, recuperación de avisos vencidos, calendario, paginación, corte de lectura, pedidos, aprobaciones, programación y cancelación de llegadas, revocación de responsabilidades, empleados inactivos y bloqueo de lectura/escritura directa para `rol_api`.
- **93 pruebas Angular**, en 19 archivos: incluyen calendario/zona horaria, sincronización única, falta de conexión, reconexión, cierre de sesión, respuestas tardías, filtros, contenido escapado y rutas autorizadas. Se conservaron las pruebas anteriores, incluida PWA.
- **53 comprobaciones locales de API**, incluyendo autenticación obligatoria en las tres rutas de consulta del centro.
- Con 016 instalada en la copia, se repitieron por integración las **54 comprobaciones financieras y 38 fiscales**; todas pasaron. Las 240 habitaciones permanecen en la copia.
- Backend compila; compilación final de producción de Angular correcta, con advertencia de paquete inicial de **530,30 kB** frente al presupuesto de 500 kB. Continúa la advertencia previa NU1903 de `Microsoft.Bcl.Cryptography` 10.0.2; no se cambiaron dependencias.
- `Verificar_016.sql` confirmó todos los objetos, cero prioridades inválidas, cero claves o destinatarios duplicados, relaciones confiables y triggers habilitados en LocalDB. La revisión de los 14 archivos propios de notificaciones no encontró indicadores de claves privadas ni credenciales; `git diff --check` pasó y no hay cambios staged.

Todos los fixtures se crearon únicamente en `(localdb)\HotelFiscalCodex`, con nombres de prueba y correos `example.invalid`. El ejecutable no admite un servidor externo ni credenciales y comprueba `IsLocalDB`. Los fixtures funcionales quedan en la copia privada; no están en Azure ni en la base real. Se usan transacciones reales de los procedimientos; los casos de rechazo con `XACT_ABORT` no se esconden dentro de una transacción exterior de pruebas.

## Pendiente, sin declarar terminado

- **Fase 6 del documento:** entrega inmediata mediante una conexión compartida y alertas sonoras persistentes de Cocina, activación de audio, volumen, silencio temporal y coordinación de aceptaciones simultáneas. La consulta de 15 segundos de esta fase es sincronización periódica, no acredita entrega instantánea ni sonido. No se modificó todavía la lógica funcional del tablero de Cocina.
- Interacción y responsividad en un navegador real autenticado, dos dispositivos conectados y pruebas contra la instalación publicada. La interfaz sí tiene pruebas de componentes y compila; no se declara comprobada en producción.
- Flujos que no tienen una operación fuente en el sistema actual (por ejemplo, una nueva solicitud de atención independiente) requieren su integración cuando se implementen; no se inventaron registros ni contadores.
- No hay instalación de nuevas herramientas, migración aplicada en Azure ni cambios de infraestructura. No se afirma que el esquema actual de Azure sea 016: no se consultó durante esta fase; el último estado previamente documentado es 012.

## Antes de publicar, con autorización posterior

Coordinar las migraciones preparadas **013 → 014 → 015 → 016**, previa comprobación del historial real y respaldo/recuperación vigente. La versión a coordinar para todas estas fases será **16**. Los marcadores de despliegue y el CI/CD no se cambiaron, y este backend no debe publicarse contra una base sin los objetos requeridos. No eliminar los avisos ni su historial para revertir una aplicación.

Comandos de laboratorio (destino fijo y protegido en el código):

```powershell
dotnet run --project Hotel.Pruebas.Notificaciones -c Release -- --migrar-copia
dotnet run --project Hotel.Pruebas.Notificaciones -c Release --no-restore
dotnet run --project Hotel.Pruebas.Nube -c Release --no-restore
```

`--migrar-copia` **solo** sirve para el laboratorio con esquema 015. No utilizar los ejecutables de pruebas con datos de producción. Para la comprobación sin escrituras existe `Verificar_016.sql`.
