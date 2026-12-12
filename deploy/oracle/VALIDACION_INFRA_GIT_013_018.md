# Validación pendiente de Linux e investigación Git–Oracle

> **Estado actual: matriz Linux cerrada y aprobada**, 14 requisitos / 15 casos. Ver [ensayo real y corrección de readiness](LABORATORIO_LINUX_LOCAL.md#matriz-de-integración-ejecutada). Este documento conserva la investigación histórica previa a instalar WSL; sus referencias a falta de Linux o casos nativos pendientes quedaron superadas. Continúan pendientes únicamente las condiciones productivas y de publicación indicadas en el informe consolidado.

> Continuación: [estado consolidado y correcciones aplicadas](../PREPARACION_FINAL_PUBLICACION.md). La conciliación funcional recomendada aquí ya se realizó en el árbol de trabajo, y el BACPAC y los dos temporales se conservaron fuera de Git con ACL y hashes verificados. No se alteró el historial público; el ensayo Linux continúa pendiente.

11 de diciembre de 2026, Costa Rica. Continuación de [MANTENIMIENTO_013_018.md](MANTENIMIENTO_013_018.md), [prepublicación](../../BaseDatos/Migraciones/PREPUBLICACION_AZURE_013_018.md) y [transición SQL](../../BaseDatos/Migraciones/REVISION_FINAL_TRANSICION.md).

**Resultado:** diagnóstico de historial completado y secuencia de preparación aclarada. **No está aprobada la intervención de producción:** no se pudo ejecutar el ensayo Linux real y falta resolver la selección de archivos/historial y el control de escritores externos. No se repitió el desarrollo, las pruebas de Angular, las 33 pruebas Python, las 13 HTTP, las tres SQL/HTTP ni los ensayos de migraciones anteriores.

## 1. Entorno disponible y prueba nativa

Se consultaron herramientas disponibles, ubicaciones habituales de Docker/VirtualBox, WSL y metadatos del sistema. El acceso CIM se repitió fuera del entorno restringido después del rechazo inicial; no se cambiaron características de Windows.

| Elemento | Resultado real |
| --- | --- |
| Sistema operativo | Microsoft Windows 11 Home, versión **10.0.26300**, 64 bits |
| WSL | `wsl.exe` existe como entrada de Windows, pero `wsl --list --quiet` devuelve código 1 e informa que **el subsistema no está instalado** |
| Distribución Linux utilizable | Ninguna disponible mediante WSL |
| Docker | CLI ausente del PATH y ejecutable habitual de Docker Desktop no encontrado; no hay un daemon Linux disponible mediante las herramientas de este entorno |
| Caddy | Ejecutable no disponible |
| VM alternativa | No se encontró el ejecutable habitual de VirtualBox; no se acreditó otra VM Linux accesible para ensayos |
| Virtualización del firmware/hipervisor | No se obtuvo una confirmación concluyente; no se declara habilitada ni deshabilitada |

**La prueba de integración real con Docker y Caddy no se ejecutó. Cero casos nativos aprobados.** No se usó Oracle de producción como sustituto ni otra instancia Cloud. No se instalaron WSL, una distribución, Docker o Caddy; tampoco se reinició el equipo. Habilitar la plataforma Linux puede requerir instalación administrativa y reinicio, por lo que debe coordinarse por separado.

Para ejecutar el ensayo faltan, concretamente:

1. Un Linux aislado accesible: preferiblemente Ubuntu 24.04 x86-64, en WSL2/VM local o equipo dedicado de pruebas, separado de Oracle.
2. Docker Engine y Caddy reales, junto con una forma de reiniciar sus servicios dentro del laboratorio y conservar evidencias.
3. Una copia de los archivos definitivos de mantenimiento y de la aplicación, **sin `.git`, respaldos del hotel, secretos ni datos de producción**. El contrato de esquema de una fixture aislada puede representar 018; eso no autoriza modificar el contrato del repositorio principal antes de Azure 018.
4. Dependencias SQL y datos sintéticos de laboratorio, más un contador/auditoría de escrituras y solicitudes lentas que permita comprobar drenaje. El consumo de SQL debe separarse del presupuesto del backend para no falsear la condición de Oracle de 1 GB. Conservar los límites de API 384 MiB y sonda 192 MiB, sin compilar en el servidor de 1 GB.
5. Aislamiento de red que impida contactar Oracle, Azure y Firebase reales. Las herramientas tienen destinos fijos: resolver esos nombres hacia servicios del laboratorio y **bloquear además el egreso a producción**, comprobándolo antes de arrancar procesos. Un cambio de hosts de la VM no basta por sí solo para el DNS de contenedores.
6. HTTPS de laboratorio con una CA privada confiable únicamente allí, por ejemplo con TLS interno de Caddy. Usar validación de certificados (`--cacert` o almacén de confianza del laboratorio), sin `curl -k`, sin desactivar TLS y sin pedir certificados ACME para el dominio de producción. El SQL de prueba también debe tener una cadena y nombre de certificado válidos.
7. Una fixture de Hosting para los marcadores esperados por la reapertura. No publicar en Firebase ni usar el marcador real como si correspondiera al backend de laboratorio.

El script de drenaje conserva su restricción a Azure SQL real y su destino concreto. **No retirar sus validaciones para hacerlo pasar contra SQL Server de desarrollo.** Su análisis sintáctico anterior sigue siendo válido; la acreditación positiva de sesiones y transacciones del destino Azure continúa siendo una condición de la intervención, no una prueba nativa ejecutada aquí. El ensayo debe distinguir las evidencias sintéticas del laboratorio de las comprobaciones exigidas en el destino real.

### Matriz de integración nativa pendiente

Todos los casos siguientes están **pendientes, no ejecutados**:

| Caso | Evidencia necesaria en Linux aislado |
| --- | --- |
| Activación | Estado root persistente, Caddy cerrado y transición a detención pendiente de drenaje |
| Rutas operativas | Respuestas 503 reales de Caddy para reservas, pagos, cancelaciones, devoluciones, entradas/salidas, autenticación y GET operativos |
| HTTPS y sondas | TLS validado y respuestas de la API real; sin 200 sintetizado cuando la API/SQL no estén disponibles |
| Solicitud en curso | Solicitud lenta admitida antes del cierre termina o se cancela de forma controlada; verificar resultado y ausencia de operación restante antes de migrar |
| Backend anterior | SIGTERM/espera reales, contenedor detenido, `restart=no`, confirmación del cierre de conexiones |
| Backend nuevo | Sustitución real de imagen, `SoloSondas=true` y puerto solo loopback |
| Cuatro trabajos | Ningún servicio de hotel registrado/ejecutando y ningún contador de escritura que avance durante cierre |
| Reinicio de contenedor y Docker | El nuevo continúa cerrado; el anterior no arranca ni procesa operaciones |
| Reinicio de Caddy | Conserva el cierre y HTTPS desde el archivo persistente |
| Sustitución de imagen | Mantiene cierre, contratos, recursos y datos de laboratorio |
| Reapertura inválida | Rechazo por falta de root, drenaje, esquema, SHA, frontend o salud |
| Despliegue fallido | Recuperación contenida, sin iniciar la imagen antigua, sin borrar datos |
| Reapertura autorizada | Solo después de verificaciones; imagen compatible y recuperación 018 preparada |
| Ausencia de escrituras | Comparación de datos/contador de laboratorio durante todo el intervalo de mantenimiento |

Las pruebas unitarias y HTTP anteriores respaldan el diseño, pero **no sustituyen esta matriz**. La inspección estática tampoco prueba un reinicio real del daemon o la interacción de Caddy con conexiones persistentes.

## 2. Estado de Git, GitHub y Oracle

| Referencia | SHA |
| --- | --- |
| Rama local | `Pruebas` |
| HEAD local y referencia local `origin/Pruebas` | `7391890829782a5ec4e3fae168708a98ddf784fc` |
| Rama `Pruebas` consultada en la API pública de GitHub | `7391890829782a5ec4e3fae168708a98ddf784fc` |
| Contenedor reportado ahora por Oracle | `f6fd9d6545522c2ea2d6c9d5267c13224ccee012` |
| Último workflow exitoso y backend publicado | `f6fd9d6545522c2ea2d6c9d5267c13224ccee012` |
| Padre común de ambos commits | `05df657c3de2713875d58c305b18f519785b8314` |

La consulta SSH utilizó únicamente el comando restringido `status`, con clave existente y comprobación estricta de host. Oracle respondió `running=true`, `interrumpido=false`. No se leyó `docker inspect` completo ni se modificó el servidor.

Los commits son **hermanos**, con el mismo padre y el mismo título, «Aplicar migracion 012 en Azure y exigir esquema 12». Ninguno es ancestro del otro. Hay un commit exclusivo por lado, pero **no hay una divergencia actual entre la rama local y la rama remota**: ambas apuntan a 7391890. La diferencia es entre esa rama y la versión publicada. No hay evidencia suficiente para atribuirla a una persona, a un amend o a un procedimiento concreto de cambio de referencia.

```text
05df657
  ├─ f6fd9d6  última publicación exitosa; Oracle
  └─ 7391890  Pruebas local/remota; workflow posterior fallido
                 + cambios locales preparados, sin commit
```

### Evidencia de Actions

- [Ejecución 48373360232](https://github.com/sheymf26/SISTEMA-DE-RESERVACIONES-Y-GESTION-HOTELERA/actions/runs/48373360232): `f6fd9d6`, **success**. Los jobs cambios, backend y frontend y sus pasos de publicación terminaron correctamente el 9 de diciembre de 2026.
- [Ejecución 48377987673](https://github.com/sheymf26/SISTEMA-DE-RESERVACIONES-Y-GESTION-HOTELERA/actions/runs/48377987673): `7391890`, **failure**. Falló «Compilar y ejecutar pruebas sin bases reales»; construcción de imagen y despliegue fueron omitidos, al igual que frontend.

Esto explica que Oracle siga en f6fd9d6: la ejecución posterior **no llegó a sustituir el contenedor**. No es evidencia de una publicación parcial de 7391890.

Los logs completos no estuvieron disponibles mediante la lectura pública (HTTP 403); no se extrajeron credenciales para conseguirlos ni se reproduce un error de log no leído. La revisión del código de 7391890 muestra un bloqueo determinista: contiene migración 012 pero declara mínimo **11**, y su guard exige mínimo mayor o igual a la migración más alta. Esa condición impediría avanzar aunque las pruebas anteriores del paso pasaran; no se afirma que fuera el único error de aquel log.

## 3. Diferencias concretas entre los dos commits

Se compararon **los árboles comprometidos**, sin confundirlos con los cambios locales de mejoras. Hay once archivos diferentes. Los árboles de `Hotel.Api`, `Hotel.AccesoDatos`, `Hotel.LogicaNegocio`, `Hotel.Dominio`, `frontend/hotel-admin`, workflows y desplegador son idénticos entre esos dos commits. Las mejoras sin commit preparadas después no se han publicado.

| Archivo/grupo | 7391890 local/remoto | f6fd9d6 publicado |
| --- | --- | --- |
| `esquema-minimo.txt` | **11**, inconsistente con la migración 012 presente | **12** |
| `012_Ampliacion_Modulos_Hotel.sql` | Versión anterior de declaraciones de texto | Correcciones explícitas `COLLATE Modern_Spanish_CI_AS` para Azure, incluidos tablas/variables/STRING_SPLIT/códigos calculados |
| `Reversion_012_Ampliacion_Modulos.sql` | Variable tabla sin esa intercalación explícita | Conserva la intercalación al definir la variable |
| `Precomprobacion_012_Azure.sql` | Ausente | Presente, comprobaciones de lectura |
| `Pruebas_012_Desarrollo.sql` | Ausente | Pruebas sintéticas de desarrollo con guardas; no se ejecutaron aquí |
| README 012 y `deploy/CI_CD.md` | Documentación anterior | Notas de SSMS SQLCMD, intercalación y contrato 12 |
| `.gitignore` | No incluye las exclusiones añadidas en f6fd9d6 | Excluye respaldos, archivos temporales y configuración local adicional |
| `BaseDatos/HotelDB_antes_012.bacpac` | **Versionado, 128.309 bytes** | Ausente |
| `usuarios_prueba_TEMPORAL.sql` | Versionado | Ausente |
| `Definiciones_4_Procedimientos_Azure.sql` | Presente | Ausente/excluido como herramienta temporal |

No se abrió el BACPAC ni se mostraron los valores del script de usuarios temporal. Se usaron nombres, tamaños y metadatos de Git. No se ejecutó ninguno de esos scripts. Las diferencias SQL son correcciones que hay que conservar en las fuentes; **no justifican repetir 012 en Azure**, donde ya está aplicada.

### Respaldo ya incluido en una rama pública

La API de GitHub confirmó que el repositorio es **público** y que su rama actual apunta a 7391890. El árbol de ese commit contiene el BACPAC; el padre común y f6fd9d6 no lo contienen. No es solo un archivo sin seguimiento que se pueda dejar fuera del próximo `git add`.

Las revisiones anteriores de secretos examinaban los archivos candidatos nuevos/modificados, no todos los objetos comprometidos del historial. No se deben interpretar como certificación de que el repositorio completo carece de respaldos.

Se necesita gestionar este hallazgo antes de considerar segura la publicación. No se inspeccionaron sus datos, por lo que no se afirma qué secretos contiene. **Borrarlo en un commit futuro o añadir `.gitignore` no elimina la copia de su historial público.** Su tratamiento y cualquier limpieza de historial requieren una intervención expresamente autorizada, fuera de las restricciones actuales. No se eliminó, movió ni reescribió nada; no se cambiaron credenciales.

## 4. Recomendación para integrar sin perder trabajo

No hacer pull/merge/rebase/reset/checkout automáticos ni un push forzado. No volver a publicar 7391890 sin incorporar las correcciones que sí tenía la versión exitosa. Tampoco copiar todo el árbol de f6fd9d6 encima del trabajo local, porque se perderían las mejoras preparadas.

Procedimiento recomendado para el propietario, con autorización posterior para las modificaciones necesarias:

1. Conservar una copia privada verificable de todo el trabajo local, incluidos archivos nuevos. Resolver primero el tratamiento del respaldo público y revisar los dos scripts temporales, sin publicar sus contenidos ni descartarlos accidentalmente.
2. Comparar e integrar **selectivamente** los cambios legítimos de f6fd9d6: intercalaciones de 012/reversión, precomprobación, pruebas de desarrollo y exclusiones. Conservar íntegros los cambios nuevos 013–018 y del mantenimiento. Revisar especialmente `deploy/CI_CD.md`, que tiene documentación nueva local además de la diferencia histórica.
3. No es necesario reescribir historial para la conciliación funcional: puede prepararse un nuevo commit descendiente de la punta remota 7391890, cuando el propietario lo autorice. Eso permite un push normal si la rama no cambió entretanto. **Esto no resuelve por sí solo la exposición histórica del BACPAC**, que es un asunto separado.
4. El contrato final será 18 únicamente después de comprobar Azure 018. Mientras tanto no modificarlo para saltar CI. La versión exitosa demuestra que el contrato base correcto era 12, no 11.
5. Antes del push comprobar de nuevo la punta de `Pruebas` y coordinar a ambos desarrolladores. Si cambió, detenerse y revisar; no forzar la rama. La comprobación de HEAD más reciente y el detector de despliegues deben conservarse.

No se aplicó esta integración: la rama y los archivos locales siguen conservados. El siguiente commit deberá contener una conciliación revisada y la preparación actual, no una reversión ciega de los once archivos.

## 5. Instalación previa y ausencia de dependencia circular

La instalación de mantenimiento **no depende de publicar el backend nuevo ni de crear antes un commit**:

- Los scripts Python y shell, la configuración Caddy y su baseline pueden copiarse desde los archivos locales revisados a una carpeta administrativa privada de Oracle, con huellas verificadas.
- `instalar-mantenimiento.sh` utiliza Python del host, Docker/Caddy existentes y archivos locales. Guarda una copia del desplegador, instala las herramientas root y valida Caddy. No arranca una imagen nueva, no ejecuta .NET, no modifica SQL ni necesita un SHA todavía no creado. Se niega a sobrescribir un Caddy que difiera del baseline aprobado.
- La activación inicial controla la imagen **antigua** mediante Caddy, Docker y la política de reinicio. No presupone que esa imagen conozca `SoloSondas`.
- La función de aceptar nuevas imágenes cerradas solo se utilizará **después** de migrar, cuando el push autorizado ya haya generado la imagen con protocolo 1. El nuevo detector admite el contenedor antiguo detenido si el host confirma mantenimiento drenado.

Por tanto, el orden es: herramientas administrativas → cierre/drenaje → SQL → marcadores → commit/push → nueva imagen cerrada y frontend → reapertura. No se requiere un despliegue intermedio de la aplicación antigua ni adelantar falsamente el número de esquema. **Esta conclusión es de revisión de dependencias; la instalación real y su ensayo Linux siguen pendientes.**

## 6. Secuencia definitiva, condicionada — no ejecutada

1. Completar la conciliación de fuentes, la gestión del respaldo público y el ensayo Linux con la misma versión definitiva de herramientas. Acordar ventana, responsables, suspensión de escritores directos y ausencia de jobs/pushes concurrentes.
2. Con autorización específica de instalación, copiar `deploy/oracle/Caddyfile` y `deploy/oracle/cd/` revisados a Oracle conservando la estructura. Desde `cd/`, ejecutar `sudo sh instalar-mantenimiento.sh`. No utilizar el instalador inicial de claves/sudoers. Todavía no requiere commit ni backend nuevo.
3. Activar `sudo /usr/local/sbin/hotel-api-mantenimiento activar`; consultar `estado`. Comprobar cierre real, detención del backend antiguo y `restart=no`. No avanzar si solo está cerrado HTTP pero hay procesos/conexiones anteriores activos.
4. Suspender escritores externos; comprobar respaldo vigente y recuperable. Cerrar conexiones de herramientas de respaldo y obtener el JSON de drenaje con el nonce. Instalarlo como root/600 y ejecutar `confirmar-drenaje --escritores-externos-controlados` dentro de su validez. Mantener esa suspensión durante toda la ventana.
5. Reconfirmar Azure 012 y scripts definitivos. Aplicar **solo las ausentes, 013 → 014 → 015 → 016 → 017 → 018**, abortando ante errores. No ejecutar `Activar_Politica_014.sql`.
6. Verificar Azure 018, versiones, integridad y conservación de datos, 240 habitaciones, procedimientos y permisos de API. Confirmar `Activa=0` para V2.
7. Solo entonces cambiar el contrato local a 18 y comprobar su guard. Actualizar manualmente el marcador Oracle a 18 siguiendo el procedimiento protegido de prepublicación. Los marcadores no se actualizan al instalar el mantenimiento.
8. El propietario revisa los archivos, crea su commit y hace un push normal a `Pruebas`, con la rama remota coordinada. El workflow publicará ambos componentes; mantener la API en modo solo sondas y el cierre activo.
9. Verificar éxito de backend/frontend, SHA reales, sondas, configuración de Hosting y consumidores compatibles. El marcador de Firebase no acredita que una PWA abierta se haya actualizado. Android u otros consumidores incompatibles deben seguir suspendidos.
10. Solo con las verificaciones requeridas, ejecutar la reapertura administrativa con el SHA completo y `--publicaciones-verificadas`. Comprobar servicio operativo y recuperación compatible preparada. Las comprobaciones de negocio se harán de forma controlada; no se crean registros reales para probar.
11. V2 permanece desactivada. Su activación es un procedimiento posterior autorizado.

La instrucción exacta de cada herramienta y del marcador está en los informes enlazados. No hay motivo para instalar, detener producción, migrar o hacer push mientras el ensayo Linux y las condiciones externas sigan pendientes.

## 7. Riesgos y recuperación

| Riesgo | Control preparado y límite pendiente |
| --- | --- |
| Reinicio de Docker/Caddy | Estado en disco, Caddy cerrado, backend antiguo sin reinicio y nuevo en solo sondas; **comportamiento nativo aún sin ensayar** |
| Reapertura por Actions | Comando administrativo root fuera del SSH forzado/sudoers de Actions; el despliegue no elimina mantenimiento |
| Sondas que oculten incompatibilidad | Lectura real del historial requerido y salud SQL; no declarar servicio listo por un 200 generado por proxy |
| Rollback a f6fd9d6/7391890 con Azure 018 | No se consideran compatibles por haber funcionado con 012. Durante cierre, recuperación contenida; después, piso 018/protocolo 1 y contenedor de recuperación nuevo |
| PWA antigua/Android | Mismo cierre de servidor para todos los clientes API; no pueden saltárselo ocultando botones o cambiando la versión del frontend. Un consumidor SQL directo está fuera de ese bloqueo |
| Conexiones SQL directas | Condición externa obligatoria: inventario, suspensión, visibilidad SQL y drenaje. Una fotografía de cero conexiones no impide una conexión futura |
| Archivos de una versión ausentes en otra | Conciliar las once diferencias; no falsear contrato ni sobreescribir correcciones Azure al aplicar el trabajo local |
| BACPAC público | Resolver separadamente su presencia en el historial con autorización; no se abrió ni se modificó aquí |

**La instalación por sí sola no proporciona un rollback seguro de SQL.** Tras 018 no iniciar la imagen antigua para recuperar disponibilidad. Conservar mantenimiento y usar una imagen compatible o corregir hacia adelante, según el procedimiento ya preparado.

## 8. Cambios de esta continuación

Únicamente este informe nuevo y enlaces/advertencias puntuales desde los tres informes principales. No se cambió código del mecanismo, el workflow, los módulos del hotel, la migración 012 ni las migraciones 013–018. No se repitieron pruebas previas ni se sobrescribieron archivos con versiones de otros commits.

Se consultaron sistema local, metadatos Git, API pública de GitHub y el comando SSH de estado. No hubo commit, push, fetch, merge, rebase, reset, checkout, cambio de rama, instalación de herramientas, despliegue, mantenimiento activo, detención de contenedores productivos, acceso a contenidos del respaldo, cambios SQL/credenciales, marcadores, V2 o APK.

**Preparación para producción: NO.** El diagnóstico de la divergencia está explicado y el orden no es circular, pero siguen pendientes el ensayo nativo, la conciliación/gestión de artefactos públicos y el control efectivo de escritores externos.
