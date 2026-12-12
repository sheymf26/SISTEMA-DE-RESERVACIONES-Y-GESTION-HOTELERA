# Revisión final y transición segura 013–018

> Estado consolidado posterior: [preparación final](../../deploy/PREPARACION_FINAL_PUBLICACION.md). Correcciones de `f6fd9d6` integradas, sensibles apartados a almacenamiento privado, contrato local 12 y nuevo ensayo trazable de 013–018. Las cifras/afirmaciones históricas que siguen no sustituyen ese estado actual.

> Investigación posterior: [validación de infraestructura e historial](../../deploy/oracle/VALIDACION_INFRA_GIT_013_018.md). Oracle conserva el último despliegue exitoso `f6fd9d6`, mientras GitHub y el HEAD local están en `7391890`, cuyo pipeline falló antes de desplegar. La prueba Docker/Caddy real sigue pendiente por falta de Linux disponible.

> Mantenimiento: [herramientas y procedimiento preparados, todavía sin activar](../../deploy/oracle/MANTENIMIENTO_013_018.md). Esta preparación no equivale a haber controlado los escritores reales ni autoriza una migración automática.

> Preparación posterior: [verificación previa real y pasos manuales de publicación](PREPUBLICACION_AZURE_013_018.md). Azure se reconfirmó en 012 y las migraciones se detuvieron por faltar control de los flujos financieros antiguos. El contrato local continúa en 11. No se activó V2 ni se publicó.

Estado: 11 de diciembre de 2026, Costa Rica. Preparación local; **no autoriza ni acredita una publicación**. Rama `Pruebas`, HEAD `7391890`, sin commit ni push. Se conservaron los cambios locales anteriores, incluidos los últimos archivos preparados.

## Azure y conservación

Azure `hotel-sql-progra-2026.database.windows.net / HotelDB` permanece en **012**, con versiones 001–012 registradas. No se aplicó ninguna migración en Azure durante esta revisión. No se modificaron sus datos, credenciales, permisos, firewall, recursos ni modalidad. Tampoco se modificaron Oracle, Firebase ni `Jafet\SQLEXPRESS`.

La lectura real ya completada comprobó TLS con validación de certificado, motor Azure SQL, 65 tablas, 240 habitaciones, cero violaciones de `DBCC CHECKCONSTRAINTS` y ninguna FK/CHECK deshabilitada o no confiable. La fotografía vigente tiene **568 registros**; los 437 pertenecían a la migración anterior y no representan esta fotografía. Se reutilizó esta evidencia sin repetir la auditoría.

El acceso de revisión es administrativo; no se cambió por ello la cuenta de ejecución de Oracle. El error 40615 inicial correspondió al firewall del equipo de revisión y la conexión funcionó después de que el usuario autorizó su IP. No se atribuye ese error a una pausa de Azure ni se introdujeron consultas para mantenerla activa. No se volvió a verificar independientemente la configuración comercial de la oferta gratuita.

## Respaldo y recuperación verificados

Archivos privados, fuera de Git, en `%LOCALAPPDATA%\HotelDB-Migracion-Azure`:

- `revision-final-lectura-20261211-221803.json`: identidad, versiones y verificación de lectura.
- `HotelDB-Azure-revision-final-20261211-222117-e4717d60.bacpac`: exportación nueva, sin sobrescribir respaldos.
- `respaldo-revision-final-20261211-222117-e4717d60.json`: huellas anteriores/posteriores a la exportación.
- `ensayo-revision-final-20261211-223813.json`: restauración recuperable y ensayo 013–018 completados.

SHA-256 del BACPAC: `F56AE35F3F3E0029AF56E350C0E7EA26CAC460A6C263EFA81BA0ACA90ECD2C27`.

Las huellas de origen antes y después de exportar coincidieron. Se importó el archivo en una instancia LocalDB nueva y se compararon **65 tablas y 568 filas**, con sus columnas originales, identificadores, credenciales protegidas y relaciones. `ROWVERSION` se excluye porque el motor lo regenera; no es una contraseña ni un identificador de negocio. La comparación posterior a las migraciones excluye únicamente el crecimiento esperado de `dbo.VersionEsquema` y las columnas nuevas.

El primer intento de importación falló en la nueva instancia `HotelRevisionFinal_20261211`, con `DacServicesException`. Se encontró deshabilitada la autenticación de bases contenidas, necesaria para los usuarios del paquete; no se conservó un mensaje suficientemente detallado para atribuirle inequívocamente toda la causa. Se conservó ese intento y se recuperó el **mismo archivo** en otra instancia nueva, `HotelRevisionFinal_20261211B`, habilitando esa opción solo allí. La segunda importación y las comparaciones terminaron correctamente. No se reexportó ni se sobrescribió la base real.

Un BACPAC es una recuperación lógica verificada, no una restauración física `.bak` ni una garantía de cero pérdida después de su fecha. Para una intervención futura hace falta una recuperación vigente y una ventana coordinada. Las copias de ensayo no sustituyen Azure y contienen fixtures locales posteriores; no importarlas de vuelta a producción.

## Bloqueo 014 y solución preparada

La versión de esquema 014 y la política de cancelación V2 son independientes. La nueva 014 crea `res.ActivacionPoliticaCancelacion` con **Activa=0**:

| Etapa | Contrato sin aceptación (backend anterior) | Contrato nuevo con aceptación V2 |
| --- | --- | --- |
| Preparada, sin activar | Crea bajo política histórica V1; no inventa aceptación | Guarda V2, fecha UTC y evidencia real |
| Activada manualmente | Rechazado por SQL; también por el backend nuevo | Continúa funcionando con aceptación obligatoria |

Una aceptación explícita incompleta nunca se rebaja a V1. La aceptación comunicada por Recepción conserva evidencia distinta de la aceptación por cliente. Los registros y condiciones anteriores no se actualizan al activar.

`res.sp_PoliticaCancelacionActual` informa `AceptacionObligatoria`. El DTO conserva el valor seguro `true` para un resultado antiguo sin ese campo. El servicio nuevo consulta ese estado para el contrato legado y SQL lo vuelve a comprobar dentro de la transacción. La 015, que redefine la creación, conserva el mismo control; ante una 014 estricta anterior sin tabla de transición mantiene la aceptación obligatoria. **No repetir una migración ya registrada para reemplazarla ni desactivar una instalación estricta existente.**

La activación usa el bloqueo de disponibilidad compartido con crear/convertir reservaciones, evidencia de dos SHA completos, confirmación explícita y versiones 013–018 presentes. El operador debe comprobar externamente que los SHA corresponden a publicaciones verificadas; SQL no puede demostrar por sí mismo esa publicación. Se deniega la activación y el DML del control a `rol_api`. Un trigger impide desactivar o reescribir la evidencia confirmada, y otro impide insertar reservas históricas nuevas después de activar. No hay activación automática al instalar, iniciar la API ni leer el número de esquema.

`Activar_Politica_014.sql` es un paso administrativo posterior, **separado** de las migraciones. Sus SHA nulos y confirmación falsa lo hacen fallar de forma segura hasta que un operador complete evidencia real. No se ejecutó en Azure.

### Límite de compatibilidad que impide aplicar Azure ahora

La compatibilidad de creación está probada mediante el contrato SQL utilizado por el backend anterior y mediante el servicio nuevo. **No equivale a haber ejecutado toda la imagen antigua contra 018.** Además, 014 cambia la cancelación: antes se registraba el reembolso interno en `res.Pago` al cancelar; ahora queda en `res.DevolucionCancelacion` como `PENDIENTE` hasta procesarlo explícitamente. El backend/frontend antiguos no ofrecen ese flujo nuevo completo. La 013 también impone pago completo al check-in y la 018 cambia el tratamiento operativo de ausencias.

No se añadió un reembolso automático de compatibilidad ni una aceptación ficticia. Por seguridad quedaron **013, 014, 015, 016, 017 y 018 pendientes en Azure**. Se necesita una intervención coordinada que reserve para la versión nueva las cancelaciones/devoluciones y demás operaciones cambiadas, sin afirmar que todos los flujos del backend antiguo son compatibles. La creación antigua puede continuar durante la etapa sin activar, sujeto a los bloqueos normales de DDL; no se garantiza latencia cero durante una migración.

## Ensayos y comprobaciones

| Comprobación | Resultado y alcance |
| --- | --- |
| Recuperación y secuencia 013 → 014 → 015 → 016 → 017 → 018 | Aprobada exclusivamente en `HotelRevisionFinal_20261211B`; comparación de columnas originales conservada |
| Ajuste final de 015 | Se probaron sus dos procedimientos corregidos en la copia ya migrada; no se repitió una migración registrada |
| Transición 014 | **14 comprobaciones**: contratos viejo/nuevo antes y después, evidencia, rechazo de aceptación incompleta, confirmación, permisos, activación idempotente, prohibición de desactivar y conservación histórica |
| Integridad final de esa copia tras fixtures | Esquema 018, **240 habitaciones**, DBCC sin violaciones y cero restricciones inválidas |
| Permisos efectivos de la cuenta API restaurada | Puede ejecutar consulta de política, creación y procesamiento de devolución; no activar ni alterar el control |
| HTTP/validaciones actuales | **112 comprobaciones aprobadas**, sin conexión a HotelDB real; compilación de sus proyectos completada |
| Presentación UTC | **2 pruebas nuevas aprobadas** y hora corregida comprobada en navegador |
| Dependencias del backend | `Microsoft.Bcl.Cryptography` fijada a **10.0.16** en AccesoDatos; inventario transitivo de Hotel.Api sin vulnerabilidades reportadas |

El primer intento de la última validación HTTP quedó impedido por DLL ocupadas por nuestra API visual. Se cerró ese laboratorio y la ejecución posterior terminó con 112 aprobadas; no es un fallo funcional del backend.

Se conservan, sin repetirlas, las pruebas previas de reversión ante errores, idempotencia y conservación descritas en los README de cada fase, las 54 regresiones financieras, las 42 operativas y las de notificaciones/entrega. La carrera exacta de la **primera activación** con una creación concurrente no se ejecutó como prueba independiente: comparten el bloqueo transaccional, pero no debe presentarse como una carrera observada. No se declara probado el comportamiento publicado por pruebas locales.

## Revisión visual real, solo laboratorio

Angular en `localhost:4300`, API HTTPS `localhost:7246`, datos exclusivamente de `(localdb)\HotelFiscalCodex / HotelDB` en 018. Cuentas de prueba generadas en memoria, autenticación habitual y certificado de desarrollo existente, sin modificar su confianza. No se enviaron mensajes, transferencias ni documentos a servicios reales.

| Flujo | Observación |
| --- | --- |
| Inicio de sesión y Dashboard | Login autenticado y Dashboard con 240 habitaciones |
| 503 local de login | Reproducido con la API HTTPS ausente: el proxy usa 7246 y el perfil anterior solo escuchaba HTTP 5170. No se cambió la URL pública ni se apuntó a la base real |
| Clientes y formularios | Rechazo de nombre con números; alta local; teléfono normalizado; error real 409 de correo duplicado sin cerrar ni perder el formulario |
| Reservación | Alta local con disponibilidad, aceptación verbal V2, anticipo y estados de llegada/pago separados de hospedaje |
| Recepción/check-in | La reserva pagada solo al 30 % no figura hospedada y no permite check-in; habitación no lista identificada |
| Cancelación y devolución | Gracia 0 % aun dentro de las últimas 48 horas; rechazo de superar máximo; devolución pendiente y posterior registro interno por el máximo, saldo exigible cero |
| Notificaciones | Calendario y cambio de mes, Hoy/Ayer/Importantes/Sin leer/Leídas/Todas, campanita, lectura individual y recordatorio que incrementó el contador sin recargar |
| Cocina | Activación de sonido, volumen 35 %, silencio temporal y aceptación de un pedido: pendientes 6 → 5; leer un aviso previamente no aceptó el pedido |
| Facturación | Listado y detalle simulado con leyenda sin validez tributaria; formulario físico/jurídico; rechazo de identificación inválida y carga Provincia → Cantón → Distrito |
| Hora de aceptación | Detectado y corregido el desfase de seis horas al interpretar DATETIME2 UTC sin sufijo. Ahora muestra el instante original con UTC explícito |

La reproducción segura del laboratorio queda en `Hotel.Pruebas.Entrega --servir-interfaz`. No ejecutar la API nueva con los User Secrets que apuntan a la base real 012. Para el uso habitual, el proxy local necesita el perfil HTTPS acordado; el perfil HTTP solo no satisface 7246. No cambiar la configuración de producción para reparar un perfil local.

Pendientes visuales: escritorio (el navegador integrado mantuvo aproximadamente 346 px pese al intento de tamaño; no se insistió), impresión/PDF, ciclo completo visual de check-in/check-out y revisión visual de salario/IBAN. No se acredita audición física, dos cocineros concurrentes en navegador ni transición PWA real entre publicaciones; se conservan las pruebas automatizadas anteriores. La revisión fiscal visual no guardó un perfil nuevo completo. El laboratorio visual y sus servidores auxiliares se cerraron al terminar; se conservan las copias de datos.

Sigue documentada la advertencia previa de presupuesto Angular: **530,13 kB frente a 500 kB**. No se elevó el límite ni se eliminaron prestaciones para ocultarla. No se realizó otra compilación completa solo para repetir ese resultado.

## Archivos preparados en esta revisión

Se preservó el conjunto de cambios anterior, que abarca más de seis archivos; no se sustituyó por una selección de seis ni se preparó el índice de Git.

- `014_Cancelaciones_Devoluciones.sql`, `015_Facturacion_Datos_Fiscales.sql`, `Activar_Politica_014.sql`: transición y activación separada.
- Contrato `PoliticaCancelacionVigente` y `ServicioReservas`: lectura del estado y aceptación condicional durante la transición.
- `BaseDatos/MigracionAzure/Herramienta/`: modos independientes de lectura, respaldo, recuperación del mismo BACPAC y ensayo de transición; despacho desde `Program.cs`. Ningún modo nuevo migra Azure.
- `Hotel.Pruebas.Entrega/RevisionInterfaz.cs` y su despacho: laboratorio visual aislado.
- `Hotel.AccesoDatos/Hotel.AccesoDatos.csproj`: parche Cryptography 10.0.16.
- `shared/format.ts`, `shared/format.spec.ts` y detalle de reservación Angular: presentación UTC, sin alterar datos ni fechas operativas.
- Este informe y avisos desde README 013/014, 015 y 018, conservando los resultados históricos.

Los BACPAC, credenciales DPAPI e informes privados no forman parte de los archivos para publicar. El helper visual genera contraseñas de fixtures en memoria, no incorpora contraseñas reales en código o informes.

## Orden pendiente para el responsable de publicación

1. **Antes del commit/push:** revisar y conservar el diff, completar/aceptar expresamente las limitaciones visuales y acordar la intervención coordinada. No publicar todo el backend nuevo contra Azure 012. Mantener la política sin activar hasta verificar todos sus consumidores, incluida una PWA antigua o Android si se utiliza.
2. En la ventana autorizada, disponer de recuperación vigente y controlar las operaciones cambiadas, especialmente cancelaciones/devoluciones. Aplicar manualmente solo las migraciones ausentes, en orden **013 → 014 → 015 → 016 → 017 → 018**. Conservar Activa=0. Cada script exige conexión única y ejecución que aborte ante error (`sqlcmd -b -I -f 65001`); no continuar después de un fallo ni introducir credenciales en argumentos o historial. Ejecutar las verificaciones de lectura de cada fase y comprobar habitaciones, integridad y cuenta API. No es un paso que Actions ejecute.
3. Solo después de comprobar Azure 018, actualizar **manualmente** el marcador del esquema en Oracle al valor verificado y el contrato del repositorio `deploy/VerificarDespliegue/esquema-minimo.txt` a `18`. Actualmente este archivo sigue en `11`. No se actualizó ningún marcador. El guard existente de CI rechaza migraciones nuevas si ese contrato sigue atrasado; no eliminarlo ni falsear el esquema para pasar CI.
4. Tras esa coordinación, el usuario puede preparar su commit y push a `Pruebas`. El workflow existente publicará backend y después frontend, con sus comprobaciones y restauración de contenedor. Verificar SHA reales, `/health`, `/health/ready`, consultas autenticadas y formulario V2. Si falla la publicación del backend, no avanzar ni activar. Si falla el frontend, mantener transición y controlar las operaciones nuevas hasta corregirlo.
5. Con ambos publicados y comprobados, verificar clientes actualizados, guardar sus SHA completos y ejecutar manualmente `Activar_Politica_014.sql` con confirmación verdadera. Verificar estado activo, creación con aceptación y rechazo de una solicitud sin aceptación, sin crear reservas reales para probar. La activación en producción debe contar con una forma autorizada de verificación no persistente.
6. Después de activar no existe una desactivación automática ni un retroceso seguro al contrato viejo. Una restauración del contenedor no revierte SQL. Conservar una imagen compatible con el esquema y la política activos para recuperación, o corregir hacia adelante. No eliminar historial ni restaurar un BACPAC antiguo sobre datos que siguieron recibiendo operaciones sin un plan específico de recuperación.

**Resultado:** respaldo recuperable y transición local preparados; Azure sigue en 012 y el backend publicado no sufrió cambios por este trabajo. Las migraciones y la publicación coordinada permanecen pendientes. No se declara desplegada la versión nueva ni terminado el proceso de producción.
