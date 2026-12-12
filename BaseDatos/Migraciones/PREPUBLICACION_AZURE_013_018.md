# Preparación final: intervención detenida antes de modificar Azure

> **Esta detención histórica quedó resuelta:** [013–018 aplicadas y verificadas en Azure](../../deploy/INTERVENCION_018_EJECUTADA.md). Esquema final 018, datos originales conservados, V2 inactiva, marcador/contrato 18 y mantenimiento productivo activo/drenado. No repetir los pasos SQL de este informe; continúa la publicación personal del propietario.

> Estado vigente: [cierre consolidado](../../deploy/PREPARACION_FINAL_PUBLICACION.md). Se integraron las correcciones legítimas y el contrato base ahora es **12**. La evidencia exacta del ensayo actualizado está en `EVIDENCIA_ENSAYO_013_018.json`. Azure no fue actualizado a 018 y el historial público sensible aún requiere tratamiento autorizado.

> Actualización de infraestructura e historial: [resultado y condiciones pendientes](../../deploy/oracle/VALIDACION_INFRA_GIT_013_018.md). Se confirmó un BACPAC dentro de `7391890`. Posteriormente se revisaron sus metadatos de forma privada y se preservó fuera del árbol, con hashes y ACL verificados; su eliminación local pendiente de commit no retira la copia del historial público. Ver el estado consolidado para el tratamiento separado de esa exposición.

> Continuación: [mecanismo de mantenimiento preparado localmente](../../deploy/oracle/MANTENIMIENTO_013_018.md). Incluye cierre HTTP, suspensión del backend anterior, modo solo sondas, control de tareas, drenaje y recuperación. No está instalado ni activado en producción; antes de migrar siguen siendo obligatorios el ensayo Linux y el control de escritores externos.

11 de diciembre de 2026, Costa Rica. Continuación de [REVISION_FINAL_TRANSICION.md](REVISION_FINAL_TRANSICION.md), sin repetir ensayos, compilaciones ni pruebas locales. La autorización para migrar estaba condicionada a comprobar la seguridad de la intervención; **esa condición no se cumple todavía**.

## Estado real comprobado

Una conexión SQL con credencial DPAPI en memoria y TLS con validación de certificado consultó únicamente identidad, versiones, habitaciones, estados agregados y restricciones. No se ejecutaron scripts de migración ni operaciones de escritura.

| Comprobación | Resultado |
| --- | --- |
| Destino | `hotel-sql-progra-2026 / HotelDB`, motor Azure SQL (5) |
| Versiones registradas | 001–012; versión inicial y final de esta intervención: **012** |
| Migraciones pendientes | **013, 014, 015, 016, 017 y 018** |
| Habitaciones actuales | **240** |
| Reservaciones actuales | **1 CONFIRMADA** |
| Registros de pago/cancelación | **1 pago, 0 cancelaciones** |
| Restricciones deshabilitadas/no confiables | **0** |
| Control de activación V2 | No existe aún: 014 no está aplicada. V2 no fue activada |
| Migraciones aplicadas en esta fase | **Ninguna** |

La primera apertura real devolvió SQL **40613**. Un único reintento de conexión funcionó. Ese resultado no permite atribuir inequívocamente el primer error a pausa, capacidad o facturación. No se modificó configuración de Azure para resolverlo ni se añadieron reintentos a la aplicación.

Los agregados anteriores no demuestran ausencia de transacciones concurrentes, ni permiten impedir nuevas solicitudes o tareas automáticas después de la consulta. Tener una reserva confirmada o un pago **no implica por sí mismo una inconsistencia**. El problema es no disponer de control de las operaciones durante toda la transición. No se repitió DBCC ni la comparación de todas las tablas: se conserva su resultado anterior satisfactorio y no se presenta como una nueva auditoría.

## Motivo de detención

La transición de aceptación de 014 protege la creación antigua: mientras esté sin activar, conserva V1 sin inventar aceptación. **No resuelve la compatibilidad del flujo financiero completo**. La cancelación nueva crea una devolución pendiente separada; la versión antigua no ofrece el procesamiento nuevo completo. También cambian las condiciones de check-in y de ausencias.

No se acreditó una ventana de mantenimiento, un bloqueo de solicitudes incompatibles ni la suspensión coordinada de tareas automáticas y de otros consumidores. No se autorizó ni se efectuó una parada de producción. Por ello no se puede instalar 014 y dejar que el backend anterior continúe operando libremente hasta un push posterior de fecha indeterminada.

No se aplicó siquiera una parte de la secuencia para evitar dejar producción en un estado intermedio sin necesidad. No se activó `Activar_Politica_014.sql`, no se alteró su compatibilidad ni se inventaron aceptaciones.

## Respaldo y correspondencia de scripts

El BACPAC anterior sigue disponible fuera de Git:

`%LOCALAPPDATA%\HotelDB-Migracion-Azure\HotelDB-Azure-revision-final-20261211-222117-e4717d60.bacpac`

Se recalculó su SHA-256 y coincide con el manifiesto y el ensayo recuperable:

`F56AE35F3F3E0029AF56E350C0E7EA26CAC460A6C263EFA81BA0ACA90ECD2C27`

La evidencia vigente es `ensayo-revision-final-20261212-013250.json`, generada tras corregir la comprobación del esquema con `rol_api`: restauración de 65 tablas y 568 registros y secuencia definitiva 013–018 comprobadas en una copia nueva de LocalDB. Su manifiesto publicable es [EVIDENCIA_ENSAYO_013_018.json](EVIDENCIA_ENSAYO_013_018.json). Los datos originales se conservaron, siguen presentes 240 habitaciones y V2 quedó desactivada. **No se certifica que ese respaldo incluya escrituras posteriores**; la ventana real requiere una recuperación vigente con los escritores controlados.

El ensayo actualizado registra los hashes exactos de los seis scripts, incluida la corrección del procedimiento acotado de comprobación del esquema en 018. La tabla siguiente corresponde a ese manifiesto; no acredita integración nativa Docker/Caddy ni ejecución en Azure.

| Migración | SHA-256 actual |
| --- | --- |
| 013 | `9C38CE14A9226E6E7DA03A51DF84D1EA0CA997FD1CFFE28F0540F7698FC302ED` |
| 014 | `2F2ADC9D7C2043116728CD5D11E19C9053EAE91510E4510092385FA2977BAA88` |
| 015 | `CA0A769C3D597446A6B95E17E8094353209D727F218EABD8A0311D6E6F6E1664` |
| 016 | `5461E8F362D5B9B4DF962574F2EA131AF47E10FB1660FB5D433B38B85B192F0F` |
| 017 | `A74897E5DCD63E4AE3A797A1BC9719CC81AC8D2CA2DC0338AEE9EBE9E17BAFBC` |
| 018 | `DD9C68234E7CA4D385597872BB0D00F171E92217A10FC5927137E841E73B21B6` |

Antes de ejecutarlos, comprobar su correspondencia con el manifiesto vigente. Una modificación posterior invalida la evidencia del script afectado. Se conserva el ensayo ya acreditado y no se repite durante esta revisión documental.

## Revisión de Git y archivos

- Rama `Pruebas`, HEAD `7391890`; índice vacío. No hubo `git add`, commit, push ni cambio de rama.
- `git diff --check` pasó; solo avisos de normalización LF/CRLF en archivos ya modificados.
- Antes de agregar esta documentación había **98 archivos modificados y 102 nuevos sin seguimiento**, contando los archivos de los directorios que `git status --short` agrupa. No se descartó ninguno.
- Se revisaron esos 200 candidatos por nombre/extensión y patrones de secretos. No se encontraron respaldos, bases físicas, claves privadas, credenciales DPAPI ni archivos `.env` entre ellos. Las tres coincidencias se revisaron: dos son contraseñas ficticias de pruebas HTTP simuladas de Angular y una construye una conexión de prueba con un secreto generado; no son credenciales reales.
- Los informes históricos de `BaseDatos/MigracionAzure` contienen resultados agregados y se distinguen de los archivos privados de recuperación. El CSV territorial es un catálogo público, no datos del hotel.
- El escaneo es una revisión de patrones y de las coincidencias encontradas; no constituye garantía de detección de cualquier secreto posible. Revisar el diff final antes de seleccionar archivos.

Archivos relevantes ya preparados: migraciones 013–018 y sus verificaciones, activación separada 014, lógica/API/datos de los módulos, frontend, pruebas y herramientas aisladas descritas en el informe principal. Los archivos `deploy/oracle/Caddyfile` y `HTTPS_Caddy.md` son cambios anteriores conservados; no se seleccionan automáticamente para esta publicación. Tampoco se debe incorporar un directorio entero sin revisar su contenido.

**Únicos cambios de esta fase:** este informe nuevo y el enlace añadido a `REVISION_FINAL_TRANSICION.md`. No se cambiaron scripts SQL, código funcional, configuración de Android ni workflows.

Los BACPAC, credenciales protegidas, inventarios privados, exportaciones con datos, `.env`, certificados y archivos de SQL Server deben permanecer fuera del commit. No moverlos al repositorio. Se conservaron las exclusiones existentes; no se generaron nuevos archivos de ese tipo dentro de Git.

## Contrato de despliegue

`deploy/VerificarDespliegue/esquema-minimo.txt` está en **12**, coincidente con la versión 012 de Azure y el marcador Oracle comprobados. El backend preparado requiere 018 y el guard de CI rechazará la publicación con el contrato actual. No eliminar ese guard ni elevar el contrato hasta verificar Azure 018.

**El conjunto completo aún no está listo para hacer push a `Pruebas`.** Ese push activaría una publicación antes de completar las precondiciones. No se contactó Oracle ni se ejecutó GitHub Actions.

## Orden manual pendiente

1. Acordar una ventana y quién controla todos los escritores: solicitudes del backend anterior, trabajos automáticos y otros consumidores. Mantener detenidas o bloqueadas las operaciones incompatibles hasta verificar el backend y frontend nuevos. Si no hay un control selectivo comprobado, hace falta una ventana de mantenimiento con suspensión de escritores autorizada; no improvisar cambios de permisos SQL para suplirla. El responsable debe comprobar que las solicitudes ya iniciadas terminaron antes de migrar. No se ejecutó esa suspensión aquí.
2. Durante esa ventana, reconfirmar esquema, recuperación vigente y archivos definitivos. Ejecutar únicamente las pendientes **013 → 014 → 015 → 016 → 017 → 018**, deteniéndose ante cualquier fallo. Usar el método de conexión protegida acordado, conexión única por script y aborto ante errores. No poner contraseñas en comandos. No ejecutar `Activar_Politica_014.sql`.
3. Verificar registro de cada versión e integridad. Antes de avanzar a publicación, confirmar 018, 240 habitaciones, conservación de registros originales, procedimientos, permisos efectivos de la API, restricciones confiables y `res.ActivacionPoliticaCancelacion.Activa=0`. No crear operaciones reales para probar.
4. **Solo después de Azure 018 verificado**, cambiar el archivo local `deploy/VerificarDespliegue/esquema-minimo.txt` para que contenga `18` y un salto de línea. Comprobar el contrato con `python deploy/ci/validar-contrato.py`, sin ejecutar SQL ni Actions. Revisar el diff y los archivos elegidos; este informe no prepara automáticamente el índice.
5. Actualizar manualmente el marcador de Oracle con una sesión administrativa habitual, según el bloque siguiente. No usar la cuenta restringida `hotel-deploy` como shell administrativo. Este paso no publica una imagen ni verifica Azure por sí mismo.
6. El propietario realiza el commit revisado y el push a `Pruebas`. Eso inicia el workflow existente; no es necesario dispararlo manualmente. Mantener el control de operaciones hasta que backend y frontend terminen correctamente. Verificar SHA, `/health`, `/health/ready`, consultas autenticadas y compatibilidad de los consumidores. Si falla un job, conservar ese control y usar el diagnóstico/recuperación prevista. Restaurar una imagen no revierte SQL ni garantiza que la imagen antigua pueda operar con 018.
7. Reabrir las operaciones únicamente con versiones compatibles verificadas. **V2 permanece sin activar en esta fase**; cualquier activación futura es otra intervención, posterior a comprobar todos los clientes. No ejecutar su script como parte de estos pasos.

### Marcador de Oracle: comandos futuros, no ejecutar ahora

Prerrequisitos: Azure realmente en 018, verificaciones terminadas, ventana controlada y copia de recuperación vigente. Desde la sesión SSH administrativa ya configurada en `hotel-api`, ejecutar:

```bash
sudo bash <<'SH'
set -euo pipefail
marker=/var/lib/hotel-api/cd/esquema-verificado.txt
test -f "$marker"
test ! -L "$marker"
previous=$(cat -- "$marker")
if [[ ! "$previous" =~ ^[0-9]+$ ]] || (( 10#$previous > 18 )); then
  echo 'Marcador inesperado; detener y revisar.' >&2
  exit 1
fi
backup=$(mktemp "${marker}.antes-018.XXXXXX")
cp -p -- "$marker" "$backup"
temporary=$(mktemp "${marker}.nuevo.XXXXXX")
printf '18\n' > "$temporary"
chown root:root "$temporary"
chmod 600 "$temporary"
mv -- "$temporary" "$marker"
test "$(cat -- "$marker")" = 18
stat -c '%U:%G %a %n' "$marker"
printf 'Marcador: 18\nRespaldo anterior: %s\n' "$backup"
SH
```

El archivo debe quedar `root:root`, modo `600`, valor `18`. El respaldo tiene nombre único y conserva el contenido anterior. El reemplazo es atómico dentro del mismo directorio. **No se ejecutó este bloque.** No restaura credenciales ni modifica contenedores, Caddy o Azure. No volver a un número menor sin revisar el esquema y las imágenes realmente compatibles.

Resultado final: preparación documentada y datos sin modificaciones. La intervención queda detenida de forma deliberada antes de la primera migración; falta coordinar y comprobar el control de operaciones durante todo el cambio.
