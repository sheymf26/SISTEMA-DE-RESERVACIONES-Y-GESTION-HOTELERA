# 015 — Facturación y datos fiscales

> Revisión final: [transición y publicación coordinada](REVISION_FINAL_TRANSICION.md). La definición de `res.sp_CrearReserva` de 015 conserva la transición preparada en 014. Si encuentra una 014 estricta anterior sin tabla de activación, sigue exigiendo aceptación; no la debilita. Azure permanece en 012; no aplicar esta fase de forma independiente a la actualización coordinada.

La preparación posterior incluye el [centro de notificaciones 016](README_016.md). Los resultados que siguen corresponden a la fase fiscal; al coordinar todas las fases preparadas, la versión requerida será 16. Las regresiones fiscales y financieras también pasaron con 016 instalada en la copia aislada.

Estado al 11 de diciembre de 2026: **implementado y probado localmente**. La migración 015 solo se ejecutó en copias LocalDB aisladas. No se aplicaron 013, 014 ni 015 en Azure durante este trabajo, ni se modificó SQL Server local real. No se hicieron commits, push ni despliegues. Se conservaron los cambios preparados de las fases anteriores.

## Comportamiento implementado

- Recepción elige **factura normal** o **factura electrónica simulada** al crear una reservación y al convertir una cotización.
- La factura normal utiliza los datos del cliente y no requiere campos fiscales electrónicos. Se identifica como `INT-FAC-…` y no entra al procesamiento electrónico.
- La electrónica simulada requiere un perfil fiscal guardado y perteneciente al cliente de la reserva. Se identifica como `SIM-FAC-…`, tanto en pantalla como en la vista de impresión y los XML descargados.
- Los XML tienen espacios de nombres propios `urn:hotel:…`, sin firma digital, certificados ni conexión con Hacienda. Incluyen el aviso **DOCUMENTO DE SIMULACIÓN — SIN VALIDEZ TRIBUTARIA**. `ACEPTADA` y `RECHAZADA` son estados internos, no respuestas oficiales.
- Los comprobantes pueden consultarse e imprimirse o guardarse como PDF mediante el flujo de impresión existente del navegador. Los valores interpolados en HTML se escapan para evitar inyección.
- Los datos fiscales se guardan como revisiones inmutables. Editarlos no cambia las reservas o facturas que utilizan una revisión anterior. La factura conserva emisor, receptor, dirección y pagos de su emisión. También se congelan los nombres territoriales para evitar modificaciones retroactivas ante cambios de catálogo.
- La nota de crédito mantiene el receptor y el emisor del documento anulado. Tras anular, personal con permiso de edición de reservas puede cambiar la preferencia fiscal de una reserva con check-out y refacturar, conservando los documentos previos.
- El backend dispone de endpoints propios para futuros clientes Android. Android no se modificó.

## Datos y validación

El perfil incluye nombre o razón social, nombre comercial opcional, tipo y número de identificación, actividad económica, provincia, cantón, distrito, otras señas opcionales, teléfono con código de país y correo. Se normalizan espacios, correo y presentación de identificación/teléfono sin eliminar letras de identificaciones jurídicas.

La cédula física admite nueve dígitos sin cero inicial, incluido el prefijo 8. Los nombres personales admiten Unicode y no números; las razones sociales pueden contener números. La cédula jurídica conserva el formato de cuatro dígitos y seis caracteres alfanuméricos descrito en el [Reglamento del Registro de Personas Jurídicas, artículo 137](https://registronacional.go.cr/personas_juridicas/documentos/REGLAMENTO%20DEL%20REGISTRO%20DE%20PERSONAS%20JURIDICAS%202025_03_17.pdf). Se valida formato, no asignación ni inscripción real en padrones.

La actividad económica se valida como un código de seis dígitos distinto de cero; no se consulta un padrón de contribuyentes. El catálogo territorial tiene 7 provincias, 84 cantones y 494 distritos, con listas dependientes y validación de combinaciones en SQL. Fuentes y comprobaciones en [`../Catalogos/README.md`](../Catalogos/README.md).

No se inventa información del hotel. Si no está configurado su nombre, la emisión falla y el check-out se revierte. Esta condición también afecta a las cancelaciones con retención, cuyo flujo existente emite una factura de penalización en la misma transacción. Para emitir la electrónica simulada también se exige identificación del emisor. La copia del respaldo usada para las pruebas no tenía estos datos configurados; los fixtures se añadieron únicamente en `HotelFiscalCodex`. Antes de publicar debe comprobarse la configuración real mediante el módulo existente, sin copiar esos fixtures. Los comprobantes legados sin instantánea ampliada no se rellenan retroactivamente; al generar un XML legado se identifica expresamente si se utilizó la configuración actual del emisor.

## Base de datos y compatibilidad

La 015 requiere 014. Usar una conexión única con `sqlcmd -b -I -f 65001` y una recuperación vigente verificada. El script es transaccional y reconoce ejecuciones repetidas.

Tablas nuevas:

- `fac.ProvinciaFiscal`, `fac.CantonFiscal`, `fac.DistritoFiscal`.
- `fac.PerfilFiscalVersion` y `fac.PerfilFiscalCliente` (revisión vigente por cliente).
- `fac.PreferenciaFacturaReserva` y `fac.DatosComprobante` (instantánea de emisión).

Se amplía `fac.Factura.ReceptorNombre` de `VARCHAR(160)` a `NVARCHAR(160)` para conservar nombres extranjeros sin pérdida. EF Core refleja ese tipo. El índice legado `UX_Factura_ReservaVigente` incluía notas de crédito y bloqueaba su emisión: se reconstruye con un filtro que las excluye. Se mantienen una factura vigente por reserva y una nota de crédito por comprobante. No se borran facturas ni se desactivan restricciones.

Procedimientos existentes ampliados: `res.sp_CrearReserva`, `res.sp_ConvertirCotizacion`, `fac.sp_EmitirComprobante` y `fac.sp_RegistrarEstadoHacienda`. `rep.sp_ResumenDia` excluye las facturas normales del contador de respuesta electrónica pendiente para no generar avisos ficticios. Los parámetros nuevos de reserva/cotización son opcionales y su modalidad predeterminada es normal. Los procedimientos fiscales nuevos realizan lectura de catálogo, consulta y guardado de perfiles, preferencias, instantáneas y selección de simulaciones pendientes. No requieren permisos nuevos de `rol_api`.

Se valida propiedad del perfil y de la reserva en el backend y SQL. Los empleados utilizan los permisos existentes de reservas; los clientes solo acceden a sus propios datos. Se serializan actualizaciones de perfil y preferencias, se exige revisión esperada para cambios concurrentes y se reutiliza la revisión cuando los datos guardados son iguales. Los triggers impiden modificar perfiles históricos o instantáneas de factura.

La factura y sus líneas siguen generándose desde las operaciones reales por los procedimientos existentes. Se acotan sumas monetarias antes de operar para conservar centavos. La unicidad y la transacción impiden comprobantes duplicados incluso con dos solicitudes simultáneas.

## Archivos de esta fase

| Área | Archivos principales |
| --- | --- |
| SQL y catálogo | `015_Facturacion_Datos_Fiscales.sql`, `Verificar_015.sql`, `../Catalogos/Territorio_Fiscal_CR_2026.csv` y documentación. |
| Contratos y negocio | `Hotel.LogicaNegocio/Facturacion/DatosFiscales.cs`, `AbstraccionesFacturacion.cs`, `ContratosFacturacion.cs`, `ServicioFacturacion.cs`, `ServicioHacienda.cs`. |
| Integración | Contratos y servicio de reservas; contrato de conversión de cotizaciones; repositorios de reservas, cotizaciones y facturación; `RepositorioFacturacion.Fiscal.cs`; mapeo de receptor Unicode en `HotelDbContext.cs`. |
| API | `Hotel.Api/Controllers/DatosFiscalesController.cs` y traducción de errores en `ManejadorErroresSql.cs`. |
| Frontend | `features/billing/fiscal-api.service.ts`, `fiscal-details.component.ts/html`, `invoice-print.ts`, pruebas y componentes/API de facturación; integración en creación/detalle de reserva y conversión de cotización. |
| Pruebas .NET | `Hotel.Pruebas.Facturacion/` y validaciones MVC/HTTP nuevas en `Hotel.Pruebas.Nube/Program.cs`. |

Los archivos preexistentes sin seguimiento y las mejoras anteriores se conservaron. No se modificaron workflows ni marcadores del esquema.

## Validación ejecutada y límites

- La 015 se ejecutó sobre una copia limpia 014 del respaldo de desarrollo. Se provocó un fallo antes del commit, comprobando reversión de datos y procedimiento, y se repitió la ejecución. Las huellas de todos los registros originales coincidieron, incluidos usuarios y credenciales protegidas. Se conservaron 240 habitaciones.
- Se probaron factura normal, electrónica simulada, receptor jurídico Unicode, direcciones inválidas, perfil faltante/ajeno, revisión desactualizada, conservación de receptor/emisor/pagos, notas de crédito, refacturación, doble emisión concurrente, acceso propio del cliente y lectura mediante `rol_api`.
- Los tests Angular cubren validación/normalización, dependencia geográfica, cambios sin guardar, cambio de cliente, identificación de simulación y escape de HTML en impresión.
- La validación inicial sobre una copia limpia 014 completó 36 comprobaciones, incluidas reversión deliberada, conservación de registros, repetición e identificación de emisor faltante. Tras completar los casos adicionales, la ejecución funcional final de `Hotel.Pruebas.Facturacion` completó 38 comprobaciones. Incluye igualdad exacta del catálogo CSV/SQL, conservación histórica de nombres territoriales y exclusión de facturas normales del contador electrónico del dashboard.
- `Hotel.Pruebas.Reglas` completó 54 comprobaciones contra `HotelFiscalCodex` con esquema 015: cancelaciones, devoluciones, autorizaciones, concurrencia y check-in. Sus fixtures y su configuración de emisor solo existen en la copia aislada.
- `Hotel.Pruebas.Nube` completó 50 comprobaciones, incluidas validaciones MVC y autorización HTTP fiscal. Angular completó 77 pruebas en 17 archivos; incluye la protección frente a respuestas de guardado que llegan después de cambiar de cliente.
- Compilan backend y frontend. La compilación final de producción de Angular terminó correctamente. `Verificar_015.sql` confirmó objetos, filtros del índice, 240 habitaciones, catálogo 7/84/494, relaciones confiables y cero inconsistencias de perfiles, preferencias y receptores en la copia.
- Continúan las advertencias conocidas del paquete inicial Angular (527,65 kB frente a 500 kB) y NU1903 de la dependencia transitiva `Microsoft.Bcl.Cryptography` 10.0.2. No se modificaron dependencias dentro de esta fase.

No se comprobó la impresión real ni la interacción de estos formularios en un navegador autenticado contra Azure. La vista imprimible tiene pruebas de contenido, historial y escape de datos. No se acreditó cumplimiento fiscal oficial ni se implementó integración tributaria.

## Publicación pendiente

Las versiones de esquema preparadas son 013, 014 y 015. La única ejecución de 015 fue en copias de prueba. El último esquema de Azure verificado en el trabajo anterior es 012. Antes de publicar, comprobar el historial real, respaldo/recuperación vigente, aplicar y verificar las versiones pendientes en orden y coordinar backend/frontend compatibles.

No se cambiaron `deploy/VerificarDespliegue/esquema-minimo.txt` ni el marcador de Oracle. Si se aplican y verifican estas tres migraciones, la versión a coordinar será **15**. La API preparada consulta objetos 015 y no debe publicarse contra una base que aún tenga 012. No revertir procedimientos sin revisar las preferencias y facturas nuevas; las instantáneas y los movimientos financieros deben conservarse.
