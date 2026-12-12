# Laboratorio Linux local: base instalada y comprobada

> **Matriz Linux completada:** los **14 requisitos** quedaron aprobados en **15 casos**, incluida la corrección dirigida de readiness. Evidencia reproducible: [EVIDENCIA_MATRIZ.json](../ci/linux/EVIDENCIA_MATRIZ.json), [ejecutor](../ci/linux/matriz.py) y [fixture](../ci/linux/preparar.py). No se utilizó Oracle, Azure ni Firebase real. El laboratorio quedó detenido al finalizar.

11 de diciembre de 2026, Costa Rica. Preparación autorizada exclusivamente en la PC; no se accedió a Oracle ni Azure, no se ejecutaron migraciones, commit o push y se conservaron los cambios del proyecto.

## Entorno real

- WSL **3.0.5.0**, kernel Linux **6.18.58.1**, distribución dedicada **HotelLaboratorio**, Ubuntu **24.04.5 LTS**, x86-64 y systemd.
- Docker Engine **29.10.2** y Caddy **2.11.9**, instalados desde sus repositorios oficiales. Oracle permanece sin cambios; su Docker observado era 29.10.1, por lo que no se afirma identidad exacta de versiones.
- Archivos de la distribución bajo `%LOCALAPPDATA%\HotelDB-Laboratorio-Linux\Ubuntu24`, fuera de Git y de OneDrive.
- No fue necesario reiniciar Windows. Se reinició únicamente la distribución de laboratorio; al finalizar no había indicadores de reinicio de componentes o Windows Update pendientes.

## Aislamiento aplicado

- Sin montajes automáticos de discos Windows; se comprobó ausencia de montajes drvfs y de `/mnt/c/Users`. `/etc/wsl.conf` solicita además desactivar interoperabilidad y no importar el PATH de Windows. No se usa esa configuración como única barrera de seguridad.
- No se copiaron claves SSH, credenciales, `.env`, respaldos, datos del hotel ni el repositorio completo.
- Docker utiliza el daemon y socket propios de esta distribución; no se expone su API por TCP.
- Firewall nftables dedicado con políticas DROP para entrada, salida y forwarding; solo permite loopback y las subredes sintéticas explícitas. Protege IPv4 e IPv6 y se conserva mediante `hotel-lab-firewall.service`.
- Docker, su socket y Caddy dependen del firewall mediante unidades systemd. Las comprobaciones de salida desde host y contenedor hacia direcciones reservadas TEST-NET resultaron bloqueadas; no se hicieron intentos contra los servicios productivos.
- Se conserva una red Docker interna y un bridge adicional de laboratorio protegido por el firewall. El bridge adicional permite publicar localhost: en este Docker, la solicitud de publicación sobre una red exclusivamente interna quedó registrada, pero no creó el puerto. No se abrió egreso para resolverlo.
- Puertos de la fixture **127.0.0.1:18081**, Caddy **127.0.0.1:18443** y administración Caddy **127.0.0.1:2019**. No se configuraron puertos públicos ni redirecciones externas.
- HTTPS de laboratorio con `tls internal`, sin ACME productivo ni desactivación de la verificación TLS. Las consultas confían explícitamente en la CA de la distribución; no se instaló esa CA en Windows.

## Comprobaciones ejecutadas

1. Contenedor `hello-world` real: salida 0, sin red y con límites de recursos.
2. Fixture Python sintética: HTTP 200 por loopback y HTTPS 200 a través de Caddy, con certificado validado. Su respuesta identifica expresamente que es un laboratorio sin SQL ni datos del hotel.
3. Fixture limitada a **384 MiB**, memoria+swap 384 MiB, CPU 0,5 y 128 procesos; montaje del único archivo sintético de solo lectura.
4. Salida externa bloqueada desde Linux y desde la fixture.
5. Respuesta HTTPS correcta después de reiniciar Docker y Caddy del laboratorio.
6. Reinicio completo de **HotelLaboratorio**, seguido de arranque controlado y comprobación del firewall, servicios, montajes, límites y HTTPS. No se reinició Windows.

La evidencia agregada se conserva en `/var/lib/hotel-lab/verificacion-base.json` dentro de Linux y en `%LOCALAPPDATA%\HotelDB-Laboratorio-Linux\verificacion-base-linux.json`, fuera del repositorio. SHA-256 de la copia Windows: `0A21695E7662725F8785C8AE2B423286A2EA489CAA949F52A753974559DC8702`.

## Matriz de integración ejecutada

Se ejecutó el backend ASP.NET real en contenedores, con un observador exclusivo del laboratorio para registrar los `IHostedService` y admitir una solicitud lenta sintética. El observador no forma parte del Dockerfile productivo y tampoco elude el cierre cuando `SoloSondas=true`. Se usaron SQL Server Developer local con TLS validado, 240 habitaciones ficticias, una solicitud ficticia y Hosting servido por Caddy local. No se restauraron datos del hotel ni se ejecutaron 013–018: la compatibilidad de esas migraciones conserva su ensayo anterior.

Los scripts administrativos, entrada SSH y desplegador se instalaron y ejecutaron realmente; se comprobó su correspondencia con las fuentes. Los únicos ajustes de Caddy para el laboratorio fueron certificados internos, binding loopback y el Hosting ficticio; el matcher de sondas y el bloqueo operativo se conservaron.

| Requisito | Resultado real |
| --- | --- |
| 1. Activar con herramientas reales | Aprobado: instalador y comando root; estado persistente 600 y contenedor anterior detenido con salida 0 y `restart=no` |
| 2. Bloquear operaciones | Aprobado: 80 combinaciones de rutas/verbos, incluidas autenticación, notificaciones, pagos, cancelaciones, devoluciones, check-in/out y rutas no admitidas de sondas; 503, `no-store`, `Retry-After` |
| 3. HTTPS y redirecciones | Aprobado: certificados validados, HTTP 308 al destino HTTPS exacto; sin ACME productivo ni TLS deshabilitado |
| 4. Sondas | Aprobado: ambas 200 con SQL sintético disponible; readiness 503 al pausar SQL; liveness sigue 200. Sin backend, Caddy devuelve 502, sin simular salud |
| 5. Drenaje | Aprobado: solicitud SQL lenta admitida antes del cierre finalizó; cierre de 8,36 s, cero solicitudes pendientes. Evidencia real agregada de la fixture, nonce y confirmación explícita; informes inválidos rechazados |
| 6. Cuatro trabajos | Aprobado: cuatro registrados en modo operativo y ninguno registrado en solo sondas; contador de solicitudes sin cambios durante 31 s |
| 7. Solo sondas | Aprobado: cierre también desde localhost, env de cuatro trabajos false, API 384 MiB y sonda 192 MiB; no basta con evitar Caddy |
| 8. Reiniciar Docker | Aprobado: mismo cierre/nonce, nuevo backend cerrado y anterior detenido |
| 9. Reiniciar Caddy | Aprobado: configuración cerrada persistente y TLS/sondas correctos |
| 10. Reiniciar WSL | Aprobado tras corregir persistencia de alias de la fixture: mismo contenedor/nonce, cierre, SQL recuperado y egreso de host/bridge bloqueado |
| 11. Sustitución | Aprobado: transferencia Docker, preflight EF real y sustitución de imagen sin abrir operaciones |
| 12. Actions no puede reabrir | Aprobado con usuario Linux `hotel-deploy`, forced command y sudoers reales: acceso administrativo/estado privado/secreto y Docker denegados. El rollback permitido conserva el cierre y no inicia la imagen antigua |
| 13. Publicación fallida/recuperación | Aprobado: fallo de readiness inyectado después de sustituir; recuperación contenida deja la anterior detenida. También se probó recuperación operativa 018 y rechazo del rollback 012 |
| 14. Reapertura autorizada | Aprobado: confirmación, SHA, Hosting y esquema inválidos rechazados sin sustituir el contenedor; reapertura root con evidencia válida, autenticación 401 sin sesión, recuperación compatible detenida e idempotencia |

## Problema real corregido y repetición dirigida

Con SQL pausado, SqlClient podía esperar la confirmación de cancelación más allá del límite previsto: el HTTP de readiness superó los 15 s del ensayo. Se corrigió `EstadoSqlServer` con una espera HTTP limitada a 3 s y una única consulta pendiente que conserva su scope hasta terminar; las sondas siguientes fallan cerradas sin acumular conexiones. No se cambiaron contraseñas, permisos SQL, esquema, TLS o política de reintentos.

Se recompiló únicamente el artefacto afectado, se sustituyó cerrado en el laboratorio y se repitió el caso: 503 antes de 6 s, segunda sonda antes de 2 s y recuperación a 200 después de reanudar SQL. La huella del ensamblado ejecutado coincide con el publicado localmente. Los casos ya aprobados se conservaron; los restantes se ejecutaron después.

También se corrigieron elementos exclusivos de la fixture: propietario 10001 del archivo SQL TLS manteniendo modo 600, INSERT con columnas explícitas sin ROWVERSION, dependencia del observador en el subdirectorio de la sonda, excepciones internas limitadas de Docker 29 para SQL/DNS y `generateHosts=false` en WSL. No se retiró el firewall ni se abrieron destinos externos para conseguir aprobaciones.

## Evidencia, reproducción y límites

Resultado Linux original: `/opt/hotel-lab/integracion/matriz-resultados.json`. Copia consolidada fuera de Git: `%LOCALAPPDATA%\HotelDB-Laboratorio-Linux\integracion\matriz-final-linux.json`. La evidencia publicable enlazada registra casos, tiempos, eventos estructurados y huellas de fuentes/ensamblado; no contiene conexiones, contraseñas, tokens ni claves privadas.

Los artefactos portables se obtuvieron de las fuentes locales; las imágenes públicas se descargaron desde Windows y se importaron por entrada binaria, sin abrir el egreso de WSL. Las credenciales y CA privadas de prueba se generaron dentro del laboratorio y permanecen fuera de Git. El SQL sintético dispone de recursos separados: no se afirma que SQL y todo el laboratorio puedan ejecutarse en los 952 MiB de Oracle. Se conservaron los límites productivos de API/sonda; Docker local 29.10.2 difiere de la versión 29.10.1 observada en Oracle.

El ejecutor tiene dos fases: `python3 /opt/hotel-lab/integracion/matriz.py antes-reinicio` y, después de reiniciar solo la distribución, `python3 /opt/hotel-lab/integracion/matriz.py despues-reinicio`. Guarda resultados tras cada caso y conserva los aprobados al retomar. No ejecutar `preparar.py` nuevamente sobre la fixture ya inicializada; su guard lo rechaza. No montar discos Windows ni cargar credenciales productivas.

**Pendientes productivos, fuera de este ensayo:** ventana autorizada, control de todos los escritores reales, instalación/activación en Oracle, drenaje Azure real, recuperación vigente, migraciones verificadas y publicación coordinada. GitHub Actions remoto y Firebase real no se ejecutaron. El ensayo de permisos reproduce localmente su identidad y contrato de acceso.

La fase Linux ya no es un bloqueo. Azure no fue consultado ni modificado; su última versión comprobada sigue siendo 012. El contrato del repositorio continúa en 12 y el marcador Oracle no se tocó. Mantener V2 inactiva y no hacer push antes de la intervención coordinada.
