# Oracle: inspección administrativa de solo lectura

11 de diciembre de 2026, Costa Rica. Se utilizó la identidad administrativa existente facilitada por el propietario para autenticar SSH como `ubuntu`, con `IdentitiesOnly`, `BatchMode`, comprobación estricta de host y sin actualizar las claves de host. **La clave privada no se leyó para informes, no se copió al servidor/repositorio y no se reproduce aquí su ruta ni contenido.** Sudo administrativo fue confirmado.

Se ejecutaron únicamente consultas de estado, metadatos filtrados, hashes, traducción de la configuración vigente de Caddy y GET de sondas. No se desplegó, instaló, detuvo, reinició o activó nada. No hubo consultas SQL administrativas ni migraciones; las sondas existentes pueden realizar su lectura normal de disponibilidad SQL.

## Estado real observado

| Componente | Evidencia |
| --- | --- |
| SO/arquitectura | Ubuntu **24.04.5 LTS**, x86_64 |
| SSH/sudo | Acceso administrativo correcto; `sudo -n id -u` devuelve 0 |
| Docker | **29.10.1**, servicio activo y habilitado al inicio |
| Caddy | **2.11.9**, servicio activo y habilitado al inicio |
| Backend | `hotel-api` ejecutándose desde hace aproximadamente dos días, SHA **f6fd9d6545522c2ea2d6c9d5267c13224ccee012** |
| Publicación interna | Exclusivamente **127.0.0.1:8080**; binding Docker verificado |
| Recursos API | Límite **384 MiB**, memoria+swap **384 MiB**, CPU **0,5**, reinicio `unless-stopped` |
| Memoria API observada | Aproximadamente **147 MiB**; cero eventos `oom`/`oom_kill` en su cgroup actual |
| Recuperaciones | Tres contenedores anteriores conservados y detenidos, todos con política `unless-stopped`; no se probaron reinicios |
| Última recuperación registrada | Imagen anterior `78fc5a9…`, imagen publicada `f6fd9d6…`; no existe `active.json` de despliegue interrumpido |
| Etiqueta de esquema de la imagen | **12** |
| Marcador Oracle | **12**, leído realmente; archivo root:root, modo **600** |
| Contrato local | **12**; coincide con el marcador y con la última versión de Azure comprobada anteriormente, **012** |
| Mantenimiento nuevo | Script administrativo, configuraciones preparadas, estado de mantenimiento y piso de recuperación nuevos **ausentes** |

La última consulta del desplegador confirmó nuevamente `running=true`, mismo SHA y `interrumpido=false`. Los hashes del desplegador instalado y del SSH forzado coinciden exactamente con los archivos del commit `f6fd9d6`; **todavía no están instaladas las herramientas locales nuevas**.

## Caddy, HTTPS y límites de acceso

- La configuración vigente se tradujo con `caddy adapt`, sin activar otra configuración. Expone el dominio previsto y un único upstream `127.0.0.1:8080`; HTTPS automático no está deshabilitado.
- El SHA-256 del texto normalizado de `/etc/caddy/Caddyfile` coincide con `deploy/oracle/Caddyfile`: `27FB6870127147C4212F3E0725ED99C96702180D0A2C613E4462DFACE98F4714`. La precondición de baseline del instalador está satisfecha para esta configuración observada.
- HTTP `/health` devuelve **308** hacia la URL HTTPS correcta.
- Las comprobaciones HTTPS, con validación de certificado, terminaron en **200** para `/health` y `/health/ready`.
- La primera lectura local de readiness había devuelto **503**; la lectura HTTPS posterior devolvió **200**. Se registran ambas observaciones; no se atribuye una causa concreta ni se afirma estabilidad continua por esas muestras.
- Se observaron listeners 22, 80, 443 y 8080; 8080 está limitado a loopback. En los puertos consultados **no hay listeners 1433, 2375 o 2376**.
- La administración de Caddy escucha solo en **127.0.0.1:2019**.

No se modificaron Caddy, certificados, firewall, Docker, contenedores ni sus políticas. No se hizo `reload`, `restart`, `stop`, `start`, `update` o `docker run`. El `adapt` del archivo activo es una inspección, no una validación del mecanismo de mantenimiento cerrado.

## Permisos y tareas realmente comprobados

- `/var/lib/hotel-api/cd`: root:root **700**.
- Marcador y `/etc/hotel-api/backend.env`: root:root **600**. Del entorno solo se emitieron valores de los interruptores de tareas; nunca cadenas de conexión, contraseñas o tokens.
- Desplegador y entrada SSH: root:root **755**; Caddyfile activo root:root **644**.
- `hotel-deploy` no pertenece al grupo `docker`. La regla sudo coincide con la entrada limitada al desplegador y pasó `visudo -cf`.
- La clave pública dedicada tiene forced command y restricciones. La entrada admite status/rollback/deploy; no contiene un acceso al nuevo comando administrativo de mantenimiento. No se cambió la clave ni sudoers.
- La imagen publicada registra tres tareas del hotel: mantenimiento de reservas, Hacienda y correo. Sus tres interruptores de entorno están en **false**. El programador nuevo de notificaciones no forma parte de ese código publicado; su interruptor no está explicitado en el contenedor actual.
- No aparecieron servicios de host adicionales bajo el patrón `hotel*`. Esto no acredita ausencia de escritores SQL externos.

**No se certificó drenaje ni suspensión de todos los escritores.** Producción continúa admitiendo solicitudes. El cierre de cuatro tareas de la imagen futura sigue siendo parte del mecanismo nuevo, no una condición activada ahora.

## Decisión sobre laboratorio dentro de esta VM

Instantánea observada:

- RAM total: **952 MiB**.
- Disponible estimada: **485 MiB**.
- Swap: **0**.
- Disco libre: aproximadamente **39.226 MiB**.
- `/dev/kvm` existe, pero no se creó ninguna VM ni se modificaron permisos del dispositivo.
- Docker tiene las redes habituales `bridge`, `host`, `none`; no se creó una red de laboratorio.

**No se puede acreditar un laboratorio completo, equivalente y sin riesgo de interferencia en esta VM con producción activa. No se ejecutaron las pruebas nativas.**

La API productiva puede crecer desde los 147 MiB observados hasta su límite de 384 MiB: unos 237 MiB adicionales. Descontando ese crecimiento del disponible observado quedan aproximadamente **248 MiB**, sin reserva garantizada para otros procesos o el kernel. Una réplica que conserve los límites de API **384 MiB** y sonda **192 MiB** permite un pico de **576 MiB**, antes de Caddy, dependencias y eventual VM/daemon adicional. El espacio libre de disco y la presencia de KVM no proporcionan memoria reservada.

Además, el control preparado usa nombres de contenedor, rutas privilegiadas, entorno SQL y administración Caddy fijos. Ejecutarlo directamente en este host como si fuera un laboratorio podría operar producción. Una red Docker `--internal` no aísla por sí sola el daemon, las rutas, los montajes o los servicios; tampoco debe exponerse el socket Docker de producción al laboratorio, aunque su montaje se marque de solo lectura.

No se redujeron los límites para presentar una prueba no equivalente como aprobada. No se instalaron paquetes, descargaron imágenes, montaron datos/secretos productivos, crearon cuentas/volúmenes/VM o modificaron swap/cgroups/redes. **Cero pruebas de mantenimiento realizadas sobre producción.**

La alternativa sigue siendo un Linux aislado fuera de esta VM productiva, con recursos propios, TLS confiable de laboratorio, datos sintéticos y egreso a producción bloqueado. La matriz y los requisitos de aislamiento están descritos en [VALIDACION_INFRA_GIT_013_018.md](VALIDACION_INFRA_GIT_013_018.md). No utilizar la instancia Ampere ni contratar recursos sin autorización específica.

## Instalación antes de migrar: revisión del orden

El procedimiento sigue sin una dependencia circular:

1. Completar el ensayo independiente y acordar ventana/control de escritores, junto con los pendientes de seguridad ya documentados.
2. Con autorización de instalación, transferir **solo** herramientas administrativas revisadas, baseline Caddy y hashes desde los archivos locales. No transferir claves ni el entorno SQL. No requiere que exista un commit nuevo ni que el backend esté publicado.
3. Ejecutar `instalar-mantenimiento.sh` desde su carpeta prevista. Python **3.12.3**, Docker, Caddy, rutas base y sudo están disponibles; no hay estado activo o configuraciones preparadas que interfieran. El instalador preserva el desplegador anterior y no activa ni reinicia la API/Caddy. Esta revisión de precondiciones **no sustituye ejecutar y verificar la instalación**, que no se hizo aquí.
4. Solo en la ventana autorizada, activar mantenimiento: cerrar HTTP, controlar la detención de la imagen antigua y confirmar drenaje/otros escritores. Tener una recuperación vigente antes de SQL. Las tareas/desconexiones y los resultados ambiguos de solicitudes deben verificarse, no inferirse solo de un flag.
5. Aplicar y verificar 013–018 conservando V2 sin activar. Solo con 018 real, actualizar contrato y marcador al valor comprobado.
6. El propietario realiza commit/push a `Pruebas`; Actions publica ambos componentes manteniendo solo sondas. Verificar SHA, salud, Hosting y consumidores antes de la reapertura administrativa.

**No migrar usando solamente el desplegador instalado actual:** su recuperación registrada es anterior y no tiene todavía los controles locales nuevos de mantenimiento/recuperación 018. Las herramientas nuevas deben instalarse y comprobarse antes de la transición SQL; una imagen antigua que funcionaba en 012 no queda validada para 018.

## Resultado para la intervención coordinada

Quedó resuelto el acceso administrativo y comprobada la base de infraestructura, permisos, HTTPS, baseline y marcador. **Todavía no está aprobada la ejecución de la ventana de migración/publicación**: faltan el ensayo nativo independiente, la instalación/activación real del mantenimiento y el control efectivo de escritores; permanecen los pendientes de exposición histórica del informe consolidado.

Esta etapa modificó únicamente documentación local. No hubo commit/push, cambio de rama, despliegues, cambios de esquema/marcadores, activación de V2, pruebas destructivas o cambios de configuración productiva. La clave privada solo se usó para autenticar SSH y no forma parte de los archivos preparados.
