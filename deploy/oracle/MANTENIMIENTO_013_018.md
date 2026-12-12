# Mantenimiento para la transición 013–018

> **Producción actualizada:** [intervención real completada](../INTERVENCION_018_EJECUTADA.md). Herramientas instaladas y mantenimiento activo/drenado en Oracle; Azure, contrato local y marcador en **18**. Se conserva la imagen anterior detenida. Pendiente únicamente publicación por push del propietario y verificación antes de reabrir. Los apartados de preparación inferiores son históricos; no ejecutar otra activación ni repetir migraciones.

> **Actualización vigente:** [matriz Linux completa aprobada](LABORATORIO_LINUX_LOCAL.md#matriz-de-integración-ejecutada), 14 requisitos / 15 casos con Docker, Caddy, backend y SQL sintético reales. Se corrigió la espera de readiness y se verificó nuevamente el caso afectado. Herramientas probadas exclusivamente en WSL; siguen sin instalar/activar en Oracle. Los párrafos anteriores al ensayo se conservan como evidencia histórica.

> Inspección real posterior: [Oracle, recursos y viabilidad del laboratorio](INSPECCION_ORACLE_SOLO_LECTURA.md). SSH administrativo/sudo y marcador 12 comprobados, Caddy coincide con el baseline preparado. No se instaló/activó mantenimiento. La VM de 952 MiB, compartida con producción y sin swap, no ofrece margen acreditado para el ensayo completo aislado.

> Estado vigente: [preparación consolidada](../PREPARACION_FINAL_PUBLICACION.md). Se conserva la lectura acotada de esquema para `rol_api` preparada en 018. Contrato local actual: **12**. El ensayo Docker/Caddy real está aprobado; no se instaló ni activó este mecanismo en producción.

> Investigación histórica: [Git–Oracle y orden definitivo](VALIDACION_INFRA_GIT_013_018.md). La ausencia de Linux descrita allí quedó resuelta y su matriz fue ejecutada posteriormente. Las diferencias legítimas se integraron en archivos y la exposición histórica del respaldo mantiene su tratamiento separado. No aplicar migraciones ni publicar sin la ventana y garantías productivas.

Preparado localmente el 11 de diciembre de 2026, Costa Rica. **No instalado, no activado ni ensayado sobre producción.** Se conservaron los cambios anteriores y no se hicieron commit, push, migraciones reales, despliegues, cambios de credenciales ni actualizaciones de marcadores.

## Mecanismo elegido

Se utiliza una **suspensión controlada**, con cierre en Caddy y contenedores de comprobación que no aceptan operaciones. No se intenta mantener operativo el backend antiguo sobre un esquema financiero incompatible.

1. La herramienta administrativa guarda un estado persistente, cierra Caddy y detiene `hotel-api` con hasta 120 segundos de espera. Antes de detenerlo cambia su política a `restart=no`, para que el backend antiguo no vuelva a escribir al reiniciar Docker o la VM. Se conserva el contenedor y su información.
2. Caddy mantiene HTTPS y permite únicamente **GET exactos a `/health` y `/health/ready`**, reenviados a la API real. Todas las demás rutas, incluidos GET y login, responden 503 con `no-store` y `Retry-After`. No se devuelven sondas 200 artificiales. Mientras la API esté detenida, es normal que sus sondas no estén disponibles.
3. El contenedor nuevo se publica en el puerto de siempre, exclusivamente `127.0.0.1:8080`, con `Despliegue__SoloSondas=true`. La API rechaza operaciones también desde localhost y no registra los cuatro servicios automáticos del hotel. No basta con saltarse Caddy para escribir por HTTP.
4. El modo cerrado es configuración inmutable de ese proceso, conservada por Docker al reiniciar. Ni el despliegue, ni Firebase ni un reinicio eliminan el estado persistente o reabren Caddy.
5. La reapertura es un comando **root local explícito**, tras comprobar el SHA del backend, el marcador y URL de Firebase, las sondas, el esquema y el entorno privado. Recrea la misma imagen en modo operativo, conservando el contenedor cerrado para recuperación. Solo al terminar correctamente abre Caddy.

No hay otro servidor, puerto público o arquitectura nuevos. Se conservan recursos y límites del contenedor, TLS, validación de certificados, autenticación, SSH restringido y secretos del host. El modo abierto mantiene la autenticación; el cierre no concede acceso a controladores.

## Qué queda bloqueado

Todas las rutas operativas: crear/modificar reservas, cancelar, devolver, pagar, registrar entradas/salidas, ausencias, facturación, solicitudes, login/refresh y consultas que pudieran tener efectos secundarios. La lista es deliberadamente más estricta que bloquear solo POST, porque algunos GET generan entregas de notificaciones u otras escrituras.

Las sondas son lecturas. `/health` informa el proceso; `/health/ready` comprueba conexión e historial de versiones, sin divulgar configuración. La imagen incorpora el contrato `esquema-minimo.txt`. En modo de transición requiere además `HOTEL_ESQUEMA_REQUERIDO`, con mínimo 018, suministrado por el desplegador. Una conexión correcta con historial insuficiente devuelve 503.

La sonda previa de Docker también consulta el historial real exigido por la imagen. **El marcador administrativo no sustituye esa lectura.** No se desactivó el guard de esquema de CI. El contrato local está en **12**, coincidente con Azure 012 y el marcador Oracle comprobados. Solo podrá elevarse a **18** después de verificar Azure 018.

## Trabajos y otros consumidores

| Escritor | Control previsto |
| --- | --- |
| API antigua, solicitudes en curso y tareas internas | Caddy cierra nuevas solicitudes; detención controlada del contenedor y `restart=no`; verificar después cierre de conexiones y transacciones SQL |
| `MantenimientoReservasService` | No registrado en modo solo sondas; override Docker `Mantenimiento__Habilitado=false` |
| `EnvioHaciendaService` | No registrado; `Hacienda__Habilitado=false` |
| `EnvioCorreosService` | No registrado; `Correo__Habilitado=false` |
| `ProgramacionNotificacionesService` | No registrado; `Notificaciones__Habilitado=false` |
| Angular/Capacitor del repositorio | Acceso por API, cerrado en servidor; la revisión puntual no encontró un conector SQL directo en sus fuentes |
| Herramientas de migración, aplicaciones locales y SSMS | El responsable debe suspenderlas, cerrar sus conexiones y coordinar ambos desarrolladores; solo el operador autorizado ejecutará respaldo/verificaciones/migraciones |
| Otra app Android, procesos externos, Elastic Jobs u otros accesos SQL no presentes en estas fuentes | Inventario y suspensión explícita por sus responsables; **no se acredita su ausencia revisando este repositorio** |

`Mantenimiento__Habilitado` era el nombre de una tarea del hotel, no un bloqueo general del sistema. No confundirlo con `Despliegue__SoloSondas`.

El control de la VM **no es un cerrojo distribuido de Azure SQL**. No impide que otro administrador o programa con credenciales abra una conexión directa después de la fotografía. Sin coordinación y suspensión de todos esos escritores, no aplicar las migraciones. No se cambian permisos, contraseñas ni firewall de Azure para suplir ese control.

## Drenaje antes de SQL

`activar` deja inicialmente la fase `detenido_pendiente_sql`, incluso con salida limpia del contenedor. Una salida 137 o una espera agotada no se interpreta como trabajo terminado. Las solicitudes previas pueden finalizar, cancelarse o requerir rollback del motor; no se migra hasta comprobar su finalización. No se matan sesiones SQL automáticamente.

Detener el proceso no deshace una operación que SQL ya confirmó. Si una solicitud quedó sin respuesta clara, comprobar su resultado antes de repetirla, especialmente pagos y devoluciones; la herramienta no introduce reintentos de negocio.

`BaseDatos/Migraciones/Verificar_Drenaje_Mantenimiento.sql` es exclusivamente de lectura. Exige `HotelDB`, motor Azure SQL y visibilidad `VIEW DATABASE STATE`; si falta permiso o alguna DMV falla, no puede acreditar drenaje. Solicita el `nonce` de esta intervención y produce únicamente un JSON con fecha UTC, versión y cantidades de sesiones, solicitudes y transacciones ajenas. No contiene credenciales, consultas de usuarios ni registros del hotel.

`confirmar-drenaje` requiere:

- Contenedor detenido.
- JSON privado en `/var/lib/hotel-api/cd/drenaje.json`, root y modo 600, sin enlace simbólico.
- Destino correcto, nonce coincidente, antigüedad máxima de **120 segundos** y visibilidad declarada completa.
- **Cero** sesiones, solicitudes y transacciones ajenas; esquema inicial 012.
- Confirmación administrativa explícita de que los escritores externos seguirán suspendidos.

El nonce evita aceptar una evidencia de otra intervención; **no firma el resultado SQL**. El administrador root es responsable de obtenerlo mediante su conexión TLS protegida y trasladarlo sin alterarlo. La fotografía no vigila continuamente Azure. Hay que mantener el control externo hasta terminar la transición. Para un estado parcial distinto de 012, detenerse y revisar las pendientes; el comando no lo certifica automáticamente.

## Herramientas administrativas

La herramienta nueva es `/usr/local/sbin/hotel-api-mantenimiento`. Solo admite estos comandos mediante administración local root:

```bash
sudo /usr/local/sbin/hotel-api-mantenimiento activar
sudo /usr/local/sbin/hotel-api-mantenimiento estado
sudo /usr/local/sbin/hotel-api-mantenimiento confirmar-drenaje --escritores-externos-controlados
sudo /usr/local/sbin/hotel-api-mantenimiento desactivar SHA_COMPLETO --publicaciones-verificadas
```

`activar` conserva el nonce si se repite y no reabre. `estado` no modifica contenedores. `desactivar` sobre un servicio ya abierto no vuelve a sustituirlo. La reapertura requiere los 40 caracteres hexadecimales del SHA realmente publicado en ambos componentes, no `SHA_COMPLETO` literal.

Para cancelar la intervención **solo antes de migrar**, existe:

```bash
sudo /usr/local/sbin/hotel-api-mantenimiento cancelar-antes-de-migrar --confirmo-esquema-012
```

Exige otro informe SQL fresco del mismo nonce, todavía en 012, sin operaciones ajenas, y el contenedor original detenido. Si el esquema avanzó, no permite volver a la imagen antigua. No usarlo para revertir migraciones.

Los comandos comparten el bloqueo exclusivo del desplegador. No pueden ejecutarse durante un despliegue activo. `ssh-entry.py` y sudoers no se ampliaron: **Actions no puede activar, confirmar drenaje ni desactivar el mantenimiento**. El acceso SSH administrativo no depende de Caddy.

## CI/CD y recuperación

El workflow existente conserva su estructura y sus secretos. Los únicos cambios del YAML son la etiqueta de imagen `hotel.mantenimiento.protocolo=1` y la ejecución de la prueba HTTP dirigida `--mantenimiento`.

El detector acepta el backend detenido únicamente si la herramienta acredita mantenimiento drenado. Durante esa fase fuerza **backend y frontend**, incluso ante una selección manual parcial o un diff vacío. El desplegador rechaza imágenes sin protocolo de cierre, sin el esquema objetivo o sin drenaje confirmado.

Tras publicar la API, el host verifica que el contenedor conserve `SoloSondas=true`; el workflow puede comprobar las dos sondas reales y publicar Firebase. Sigue siendo imposible operar el hotel por HTTP. Las verificaciones técnicas de publicación pueden realizarse sin abrir negocio: SHA, configuración pública, historial SQL, lectura EF de habitaciones y salud. No se afirma que esto pruebe todos los flujos autenticados de negocio.

Si falla un despliegue durante la transición, la recuperación conserva la imagen anterior **detenida** y el cierre activo; no se presenta esa recuperación contenida como servicio restaurado. Si falla una reapertura, se intenta recuperar la imagen nueva cerrada. Una interrupción abrupta en fase `reabriendo` exige revisión administrativa; no hay reapertura automática. No borrar el archivo de estado ni improvisar `docker start` sobre la imagen antigua.

Al reabrir correctamente se crea además un contenedor de recuperación compatible 018, sin iniciar, sin modo solo sondas y con `restart=no`. No consume memoria de una segunda API en ejecución. Se establece un piso de recuperación 018/protocolo 1: el rollback posterior no puede arrancar una imagen histórica 012 ni presentar un contenedor cerrado como recuperación operativa. Las imágenes y contenedores anteriores se conservan; no hay `rm`, `rmi` ni `prune`.

## Verificación realizada y límites

- **33 pruebas Python aprobadas**: las 12 existentes de despliegue y 21 de mantenimiento, con Docker, Caddy y red simulados. Cubren cierre, persistencia del estado, drenaje pendiente, informes inválidos/caducados/con operaciones, restricción root/SSH, protocolo de imagen, publicación cerrada, selección de ambos componentes, fallos, reapertura y rollback compatible. No son despliegues reales.
- **13 comprobaciones HTTP** contra procesos ASP.NET reales aislados: rechazo de las operaciones indicadas y GET operativos, sondas sin SQL, cierre después de reiniciar y autenticación conservada al reabrir. Sin conexión a HotelDB real.
- **3 comprobaciones adicionales SQL/HTTP** usando solo la copia fija `(localdb)\HotelRevisionFinal_20261211B`: readiness 200 con requisito 018, 503 con 019, operaciones bloqueadas y conteos de habitaciones/reservas/pagos conservados. Sin migraciones ni escrituras.
- La sonda `deploy/VerificarDespliegue` compiló con **0 errores y 0 advertencias**. No se ejecutó contra Azure.
- El script de lectura de drenaje pasó el análisis de sintaxis ScriptDom: **0 errores**, sin ejecutarlo sobre ningún motor SQL.
- No se repitieron Angular, los ensayos 013–018 ni las auditorías de tablas. No se contactó Azure directamente en esta fase ni se modificó SQL real.

**Ensayo nativo completado posteriormente:** se ejecutaron activación/instalación, SIGTERM y drenaje de una solicitud SQL lenta, cierre Caddy/API, ausencia de los cuatro trabajadores, sondas TLS/SQL, sustitución, fallos/recuperación, permisos de Actions y reapertura. Se reiniciaron Docker, Caddy y WSL con estado cerrado persistente. Evidencia y límites: [LABORATORIO_LINUX_LOCAL.md](LABORATORIO_LINUX_LOCAL.md). No se reinició ni intervino Oracle; los resultados de SQL son de una fixture sintética, no certifican escritores o drenaje productivos.

Se hizo únicamente una inspección remota de estado: Oracle confirmó SHA `f6fd9d6545522c2ea2d6c9d5267c13224ccee012`, contenedor ejecutándose y sin despliegue interrumpido. `/health` devolvió 200. La primera lectura de readiness informó SQL no disponible; un único reintento posterior devolvió **200 / estado ok**. No se diagnosticó su causa ni se cambió producción. No se ensayó mantenimiento allí ni se inspeccionaron secretos o `docker inspect` completos.

El HEAD local sigue en `7391890`. El historial de ese HEAD y del SHA desplegado diverge **un commit por lado**, según los objetos locales disponibles. Antes del push, coordinar la integración con el estado actual de `Pruebas`, conservando el trabajo de ambos desarrolladores. No se hizo fetch, merge, rebase, reset ni cambio de rama para resolverlo, ni se debe forzar el push.

## Archivos de esta preparación

| Área | Archivos |
| --- | --- |
| Cierre/API y readiness | `Hotel.Api/Despliegue/CierreOperativo.cs`, `Hotel.Api/Program.cs`, `Hotel.Api/Estado/EstadoSqlServer.cs`, `Hotel.Api/Hotel.Api.csproj` |
| Prueba HTTP/SQL aislada | `Hotel.Pruebas.Nube/PruebasMantenimiento.cs`, despacho dirigido en `Program.cs` |
| Host y recuperación | `deploy/oracle/cd/hotel-api-cd.py`, `hotel-api-mantenimiento.py`, `Caddyfile.mantenimiento`, `instalar-mantenimiento.sh` |
| CI y sonda | `.github/workflows/publicar-pruebas.yml`, `deploy/ci/cambios.py`, `deploy/ci/tests/test_mantenimiento.py`, `deploy/VerificarDespliegue/Program.cs` |
| Drenaje/documentación | `BaseDatos/Migraciones/Verificar_Drenaje_Mantenimiento.sql`, este informe y enlaces desde los dos informes anteriores y `deploy/CI_CD.md` |

No se editaron migraciones 013–018, el marcador local, Android, frontend, secretos, SSH forzado ni reglas de Azure. Los cambios anteriores de esos módulos permanecen. No se preparó el índice de Git.

## Procedimiento futuro, en orden — no ejecutado

1. **Antes de producción**, completar el ensayo Linux aislado, revisar la divergencia de historial y fijar los archivos definitivos con sus huellas. Ambos desarrolladores acuerdan una ventana sin pushes ni jobs de publicación en curso, identifican todos los consumidores SQL y suspenden los escritores externos. Confirmar quién ejecutará cada paso y cómo conservará la ventana si falla Actions. No iniciar si algún escritor queda sin control.
2. Tras autorización específica, copiar a una carpeta privada de Oracle `deploy/oracle/Caddyfile` y el directorio `deploy/oracle/cd/` conservando esa estructura. Revisar el contenido y sus huellas. Desde `cd/`, ejecutar `sudo sh instalar-mantenimiento.sh`. El instalador no activa mantenimiento, no reinicia Caddy ni contenedores y no toca claves/sudoers. Guarda copia única del desplegador, instala herramientas root y conserva el Caddy abierto. Si la configuración vigente difiere del baseline, **se detiene sin sobrescribirla**; revisar y adaptar los archivos de mantenimiento antes de continuar. No reinstalar `instalar.sh` para este paso.
3. Activar con `sudo /usr/local/sbin/hotel-api-mantenimiento activar`. Consultar `estado`; esperar `running=false` y `detenido_pendiente_sql`. Verificar externamente que las rutas operativas devuelven mantenimiento y que SSH sigue disponible. No interpretar un 502 de las sondas con la API detenida como permiso para avanzar. Si falló el cierre o la detención, resolverlo primero.
4. Con los demás escritores suspendidos, verificar un respaldo vigente y recuperable de Azure. Cerrar las conexiones del respaldo/SSMS/herramientas al terminar. Ejecutar el SQL de drenaje con el nonce, usando la conexión protegida habitual; guardar solo su objeto JSON, sin encabezados. Trasladarlo a Oracle en un archivo temporal privado y usar `sudo install -o root -g root -m 600 /ruta/privada/drenaje.json /var/lib/hotel-api/cd/drenaje.json`. La ruta temporal debe ser propia, sin secretos ni datos del hotel. No usar el usuario restringido de Actions para esta transferencia administrativa.
5. Antes de que pasen 120 segundos, ejecutar `sudo /usr/local/sbin/hotel-api-mantenimiento confirmar-drenaje --escritores-externos-controlados`; debe quedar `fase=drenado`. Si hay sesiones o transacciones, no aprobar manualmente el JSON: esperar/investigar su origen y generar otra evidencia. La migración usará solo la conexión del operador; los demás escritores siguen suspendidos.
6. Reconfirmar 012 y la correspondencia de los scripts con el ensayo definitivo. Aplicar únicamente las pendientes **013 → 014 → 015 → 016 → 017 → 018**, con aborto ante error y verificaciones tras cada una. Conservar el cierre ante cualquier fallo. No ejecutar `Activar_Politica_014.sql` ni crear operaciones reales de prueba. Se requiere una conexión protegida, sin contraseñas en argumentos/historial.
7. Verificar Azure 018, versiones completas, registros originales, 240 habitaciones, procedimientos, integridad, permisos efectivos de la API y `res.ActivacionPoliticaCancelacion.Activa=0`. Solo entonces escribir `18` en `deploy/VerificarDespliegue/esquema-minimo.txt` y ejecutar el guard local. Actualizar **manualmente** `/var/lib/hotel-api/cd/esquema-verificado.txt` siguiendo los comandos protegidos del informe de prepublicación; no lo hace esta herramienta.
8. El propietario revisa/selecciona archivos, realiza el commit y push a `Pruebas`. Supervisar el workflow existente: debe publicar ambos componentes, mantener el backend en solo sondas y no levantar el cierre. El estado del host debe conservar `backend_verificado` igual al SHA publicado. Verificar `/health`, `/health/ready`, marcador de Firebase, URL de API y resultados de Actions. Si falla algún job, mantener la ventana y diagnosticar; no arrancar la imagen antigua después de migrar.
9. Confirmar que los clientes gestionados usarán el frontend compatible: el marcador de Firebase no prueba que una PWA ya abierta se haya actualizado. Actualizar/cerrar versiones antiguas y mantener suspendido cualquier Android u otro consumidor incompatible. **No se modificó Android en esta tarea.** Antes de abrir todavía no se pueden realizar operaciones de negocio por la API, ni siquiera desde localhost; las verificaciones cerradas son las sondas y lecturas descritas. No presentar esos controles como una prueba visual completa.
10. Cuando ambos componentes y consumidores estén verificados, ejecutar manualmente `sudo /usr/local/sbin/hotel-api-mantenimiento desactivar SHA_COMPLETO --publicaciones-verificadas`. Confirmar `mantenimiento=false`, `solo_sondas=false`, salud y SHA correctos. El comando vuelve a comprobar publicaciones y SQL antes de la apertura. Luego comprobar los módulos y reanudar únicamente los consumidores compatibles. Las opciones originales de tareas se conservan; no activar Hacienda/Correo/mantenimiento de reservas si ya estaban deshabilitados. El programador de notificaciones retoma su configuración original únicamente en la nueva imagen operativa.
11. Mantener **V2 sin activar** durante esta fase. Su activación definitiva y sus comprobaciones son una intervención posterior. Conservar las copias de recuperación y no borrar historial/contendores para aparentar una restauración.

**Estado final:** mecanismo implementado y probado parcialmente en aislamiento, sin activación real. Resuelve técnicamente el cierre de la API y sus tareas conocidas; el permiso para migrar sigue condicionado al ensayo Linux y al control comprobado de todos los escritores externos. Azure no fue modificado y su última versión verificada continúa siendo 012.
