# Actualización de HotelDB de Hetzner a 020

> Los tres pendientes previos a la publicación quedaron cerrados en [PUBLICACION_020_LISTA.md](PUBLICACION_020_LISTA.md); el marcador de Oracle ahora es 20. Los datos y resultados siguientes describen la fase de aplicación SQL.

14 de diciembre de 2026, Costa Rica. [Evidencia agregada](ACTUALIZACION_019_020.json).

## Resultado real

Se aplicaron **solamente 019 y 020**, en orden y dentro de una transacción externa única, después de la confirmación de suspensión de escritores manuales. HotelDB permanece ONLINE, con migraciones **001–020**, **83 tablas**, **185 procedimientos** y **240 habitaciones**. La política V2 continúa **desactivada**.

Se compararon por SHA-256 las columnas y los **1.171 registros de las 82 tablas anteriores**, antes de confirmar. Se excluyó ROWVERSION; el único cambio de datos previsto fue `MESERO / SERVICIO_HABITACION / PuedeCrear = 1`, además de las dos nuevas versiones. Se conservaron 2 usuarios, sus hashes de contraseña y relaciones, 11 roles, 2 empleados, 1 reservación, 1 pago y 0 facturas. Los permisos SQL nuevos GRANT/DENY son los definidos por las migraciones; no se alteraron credenciales.

CHECKDB y CHECKCONSTRAINTS aprobaron. No quedaron llaves foráneas ni restricciones CHECK deshabilitadas o no confiables. Se compararon exactamente **40 definiciones SQL** y **113 parámetros anteriores**: el único parámetro agregado a una firma existente es `@DesdeCheckOut BIT = 0`, opcional.

Oracle y Firebase continúan publicados en **0a7f4644cea59ad0b5fc195622b6771c99959a6a**, comprobado al finalizar. No se publicó el backend preparado, no se hicieron commits/push y no se modificaron Azure, Caddy, credenciales, túneles ni marcadores del servidor. El código de los componentes del backend del SHA publicado coincide con el usado para el ensayo de compatibilidad anterior.

## Entrega revisada

El ZIP estaba en `C:\Users\jafet\Documents\ENTREGA_FINAL_HOTEL_019_020.zip`; no se encontró el correspondiente en Descargas.

- SHA-256 ZIP: `820D7E1C4E8BC5AC996753C560A6BF46A932693A2783DF2E6843C2582ACBDE01`.
- CRC de las 55 entradas aprobado; sin rutas de escape ni enlaces simbólicos. Los 54 archivos del manifiesto coinciden en tamaño y SHA-256.
- Bundle Git íntegro y bases presentes; no se importó ni fusionó. El parche del backend se comprobó contra la base local y se revisaron las diferencias con los procedimientos reales de 018.
- Se revisaron manifiesto, scripts, documentación, pruebas y parches. No se ejecutaron el instalador completo ni instrucciones destructivas de los documentos.
- El parche del frontend, el bundle y el instalador quedaron como referencias privadas, fuera del repositorio. No se integró el frontend del ZIP.

Migraciones aprobadas, sin cambios respecto del ZIP:

| Script | SHA-256 |
| --- | --- |
| 019_Llave_Digital_Vehiculos.sql | 90E3319741A479FE0140D48432880BD2669136769FF163A05E43C9DD80329C41 |
| 020_Correcciones_Pruebas_Integrales.sql | 30A1F6FCB8888405B3367F223A1C37296CAF616239164ACD0DAB5F573F757C32 |

## Cambios SQL

019 agrega `hab.VehiculoReserva`, los cinco procedimientos `hab.sp_EmitirLlaveCliente`, `hab.sp_RevocarLlaveCliente`, `hab.sp_RegistrarVehiculoReserva`, `hab.sp_EliminarVehiculoReserva` y `hab.sp_ListarVehiculosReserva`. Ajusta el control de tarjetas y la búsqueda de parqueo. La llave digital almacena su hash, conserva las comprobaciones de propietario y no se confunde con las tarjetas físicas.

020 agrega `dbo.fn_Colones`, `fac.sp_AsignarMedioPago` y `adm.sp_ExigirSinSolicitudPendiente`; corrige facturación, notificaciones y aprobaciones. Permite CARGO_SERVICIO en el detalle de factura y amplía tipos de correo con restricciones WITH CHECK. Impide cambios duplicados con aprobación pendiente. Los procedimientos internos tienen DENY EXECUTE para rol_api y la tabla nueva impide escritura directa desde ese rol.

La salida anticipada conserva el cobro de las noches reservadas y la factura de estadía se emite al check-out o después de este. Son reglas incluidas en la entrega; se verificaron en los ensayos, sin ejecutar check-outs ni pagos ficticios en producción. No se eliminaron tablas, registros, usuarios ni habitaciones.

## Pruebas ejecutadas

El respaldo reciente de producción se restauró en el clon Linux `HotelDB_Ensayo019020_5d20020638ca7c`, con archivos físicos propios, sin TRUSTWORTHY, DB_CHAINING, activación de colas ni aplicaciones/trabajos conectados. El clon contiene una copia de datos reales y tiene acceso administrativo restringido; no se conectó a Azure.

- 019 y 020: fallo controlado antes de confirmar, rollback íntegro, aplicación correcta y repetición idempotente de cada migración. Datos originales y permisos comprobados.
- Backend anterior y backend integrado: ejecución local contra el clon 020, con los cuatro trabajos automáticos apagados. Nueve GET aprobados en cada versión, incluyendo readiness, identidad, habitaciones, reportes, Recepción, menú, reservas y facturas.
- Compilación Release de la solución y de la herramienta: sin errores.

| Suite | Comprobaciones aprobadas |
| --- | ---: |
| Reglas | 54 |
| Operaciones | 42 |
| Facturación | 38 |
| Notificaciones | 41 |
| Entrega | 31 |
| Habitaciones | 37 |
| Nube | 117 |
| **Total** | **360** |

Las suites con escrituras utilizaron exclusivamente una copia privada LocalDB. El respaldo nativo Linux no pudo restaurarse en LocalDB Windows (1855/3167/3013/4035); **sí se restauró y pasó CHECKDB en Linux**. No se atribuye corrupción a producción por ese fallo de portabilidad. Para las suites Windows se clonó el laboratorio local previo, se aplicaron 019/020 y se completó únicamente en esa copia la tabla de activación V2 que faltaba en su antigua variante de 014. La instancia original no se modificó y volvió a quedar detenida.

Se ejecutaron los verificadores de solo lectura del ZIP. `Verificar_020.sql` producía tres falsos ANTERIOR porque buscaba comentarios/textos que no existen en esas tres rutinas; se corrigió solamente ese verificador y su repetición aprobó. Las definiciones ya coincidían exactamente con los scripts aplicados.

## Producción comprobada después

- API: https://hotel-api-cr.duckdns.org; HTTPS válido, `/health` y `/health/ready` **200**.
- Nueve GET autenticados: identidad, perfil, habitaciones (240), reportes, Recepción, categorías, productos, reservaciones y facturas: **200**, con CORS correcto para Firebase. Sin token: **401**.
- JWT de prueba efímero en memoria; no se ejecutaron login POST, refresh ni escrituras funcionales. La conservación de las contraseñas se comprobó por comparación de los registros protegidos, no solicitando claves del usuario.
- Firebase: https://sistema-del-hotel.web.app, marcador público SHA 0a7f464 y configuración `https://hotel-api-cr.duckdns.org/api`.
- Docker, Caddy, túnel SQL y protección de red de Oracle: activos. API enlazada solo a localhost, sin reinicios del contenedor.
- Se cerró el túnel temporal de Windows y las dos sondas siguieron en **200**: la conexión persistente Oracle → Hetzner funciona sin el PC.
- Clon Linux OFFLINE, LocalDB de ensayo detenido; archivos y respaldos conservados. No se detuvo producción. Se avisó al propietario que podía reanudar operaciones y levantar la pausa de pushes.

## Respaldos y recuperación

Ambos respaldos son completos **COPY_ONLY, CHECKSUM**, con **RESTORE VERIFYONLY WITH CHECKSUM** aprobado. Hay copias en Hetzner y en Windows con SHA-256 coincidente. Ninguno sobrescribió respaldos anteriores.

| Punto | Archivo | Tamaño | SHA-256 |
| --- | --- | ---: | --- |
| Antes, 018 | HotelDB_018_pre019020_78bfe402d2634e83a1a99816743e77cf.bak | 14.838.272 | 9EE56E96988C964E66EEA76C1EBBC53AC589D3DEA9BC8C797A59D3E591AB7040 |
| Después, 020 | HotelDB_020_validada_115bb5669bfe4169869ea10c530a610c.bak | 14.903.808 | B156581C64871748A3DD641E93701CE52B12801A72B48837DD462C7E11D582C5 |

Originales SQL en `/var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/`. Copias Windows y evidencia detallada en `%LOCALAPPDATA%\HotelDB-Entrega019020\Revision-20261214`, con acceso restringido. No agregar BAK, datos privados ni credenciales a Git.

Para una recuperación futura: detener coordinadamente los escritores, preservar primero el estado vigente, verificar SHA-256 y VERIFYONLY del respaldo elegido, restaurar **primero a una base aislada y archivos nuevos**, ejecutar CHECKDB/CHECKCONSTRAINTS y validar versiones y lecturas. Sustituir producción requeriría una intervención y autorización específicas; restaurar 018 después de la reapertura perdería las escrituras posteriores. No ejecutar estos pasos automáticamente ni repetir las migraciones sobre producción.

## Preparado localmente y publicación pendiente

Se integró el parche necesario del backend por comparación: estadía del cliente, llave/vehículos, pago móvil simulado, destino de pedidos, correo con adjuntos PDF/XML, seguridad y contratos asociados. No se copió el archivo de ejemplos HTTP. Se conservaron los cambios de infraestructura existentes. El logo es un recurso embebido público.

QuestPDF 2026.9.2 fue restaurado y compilado. La [licencia Community](https://www.questpdf.com/license/community.html) debe seguir correspondiendo al uso académico del proyecto. El renderizado PDF nativo en Linux, el envío real de correos y Hacienda no se probaron sobre producción y requieren validación aislada antes de publicar esas funciones. SMTP/Hacienda no se habilitaron.

Antes de publicar el backend preparado:

1. Revisar el diff y autorizar expresamente su publicación. No hay autorización de despliegue de backend en esta intervención.
2. Validar el PDF en Linux y definir el enlace productivo de restablecimiento APP; el valor local de desarrollo no debe asumirse como URL pública. Revisar CORS de Capacitor según los clientes que realmente se publiquen. El pago móvil sigue siendo una simulación.
3. Verificar esquema 020 e integridad ya aplicados. **El marcador administrativo de Oracle sigue en 18**, mientras el contrato local preparado exige **20**. Coordinar su actualización segura a 20 con la publicación autorizada, antes del push que dispare CI/CD. No omitir ni rebajar la comprobación del desplegador.
4. El propietario podrá realizar commit/push limitado a Pruebas cuando corresponda; supervisar GitHub Actions, restauración prevista, SHA, sondas y lecturas. No volver a ejecutar 019/020.
5. La política V2 permanece desactivada; su activación requiere un procedimiento y autorización separados. El frontend del ZIP requiere revisión/integración independiente si se quieren publicar sus cambios.

El límite histórico de los datos recuperados desde Azure permanece documentado en [RECUPERACION_AZURE_018.md](RECUPERACION_AZURE_018.md). Esta actualización conserva íntegramente el contenido actual de Hetzner; no recupera cambios de Azure posteriores al respaldo que originó esa recuperación.