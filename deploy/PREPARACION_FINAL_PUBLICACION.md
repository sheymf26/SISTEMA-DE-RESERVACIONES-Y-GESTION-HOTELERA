# Preparación final de publicación — estado consolidado

> **Estado productivo vigente: [intervención 018 ejecutada](INTERVENCION_018_EJECUTADA.md).** Mantenimiento Oracle instalado, activo y drenado; Azure **018**; 65 tablas / 568 registros originales y 240 habitaciones conservados; recuperación vigente restaurada y comparada; V2 desactivada; contrato y marcador **18**. El propietario puede realizar el commit/push con el listado explícito preparado. No se publicó una nueva API ni Firebase y no se reabrió el sistema. Los apartados históricos siguientes conservan la preparación anterior.

> Actualización, 11 de diciembre de 2026 (Costa Rica): **[matriz Linux completa aprobada](oracle/LABORATORIO_LINUX_LOCAL.md#matriz-de-integración-ejecutada): 14 requisitos / 15 casos.** Se ejecutaron instaladores/herramientas reales, backend ASP.NET, SQL y Hosting sintéticos, drenaje, cierre, cuatro trabajadores, sustitución, recuperación, permisos y reapertura, con reinicios de Docker/Caddy/WSL. Se corrigió un timeout real de readiness y se verificó el ensamblado ejecutado. El laboratorio quedó detenido. No se accedió a Oracle, Azure o Firebase ni se cambiaron marcadores reales/contrato. Azure 012 es la última observación anterior, no una consulta nueva. Las fases productivas 2–4 siguen pendientes; no hacer push todavía.

> Infraestructura actualizada: [inspección administrativa de solo lectura en Oracle](oracle/INSPECCION_ORACLE_SOLO_LECTURA.md). El acceso administrativo y sudo ya funcionan; el marcador Oracle es **12** y coincide con el contrato local. No se creó laboratorio en la VM productiva por falta de margen de recursos/islamiento verificado. El mantenimiento nuevo sigue sin instalar ni activar.

11 de diciembre de 2026, Costa Rica. Preparación e intervención productiva autorizada completadas. No hubo commit, push, merge, rebase, cambio de rama, modificación de credenciales ni publicación directa. Las seis migraciones reales y el mantenimiento se ejecutaron conforme a la autorización posterior; la publicación corresponde al push personal del propietario.

## Resultado de las doce condiciones

| Pregunta | Resultado comprobado |
| --- | --- |
| ¿Divergencia Git–Oracle resuelta? | **Conciliación funcional completada en archivos.** Se recuperaron las correcciones legítimas sin sustituir mejoras. El historial conserva HEAD `7391890` y último backend observado `f6fd9d6`; solo el propietario creará el nuevo commit |
| ¿Qué ocurrió con el BACPAC público? | **Contenido sensible confirmado de forma privada.** Se preservó y apartó del árbol junto con dos temporales. La copia histórica pública no fue retirada ni se considera segura por ese movimiento |
| ¿Mantenimiento realmente validado? | **Sí en Linux aislado: 14 requisitos / 15 casos aprobados**, con Docker/Caddy/backend/SQL reales y datos ficticios. Conserva las pruebas anteriores; no acredita aún drenaje ni escritores productivos |
| ¿Instalado/activado en producción? | **Sí:** mantenimiento activo y drenado; API anterior detenida y conservada. No se amplió la clave de Actions |
| ¿Azure llegó a 018? | **Sí:** 013–018 ejecutadas en orden, registradas una vez y verificadas |
| ¿Datos originales verificados? | **65 tablas / 568 registros originales conservados** por huellas de columnas previas; 240 habitaciones, usuarios/credenciales/roles, empleados, reservaciones y pagos intactos |
| ¿Contrato y marcador coinciden? | Ambos **18**, con Azure 018 comprobado, validador aprobado y copia del marcador 12 anterior |
| ¿Workflow preparado? | **Sí:** contrato válido, marcador 18 y mantenimiento drenado. El detector fuerza ambos componentes y el contenedor nuevo queda en solo sondas hasta reapertura administrativa |
| ¿Qué se modificó? | Integración selectiva de fuentes SQL/documentación/exclusiones, retiro privado de tres archivos, sonda/readiness y procedimiento 018, ensayo/evidencias y este informe |
| ¿Qué verificaciones pasaron? | Recuperación y secuencia actualizadas en LocalDB; cuatro comprobaciones SQL/HTTP de la sonda; integridad sin violaciones, 240 habitaciones, V2 inactiva; parser SQL sin errores, compilación de sonda correcta y comprobaciones de Git/exclusiones |
| ¿Riesgos pendientes? | Mantener suspendidos los escritores hasta verificar la publicación y reapertura. La exposición histórica conserva su tratamiento separado autorizado |
| ¿Commit y push inmediatos? | **Sí, por el propietario:** archivos explícitos revisados, índice vacío y rama local/remota coincidentes; conservar mantenimiento durante Actions |

## Trabajo preservado e integración completada

Antes de editar se preservaron el diff binario de trabajo y **112 archivos nuevos** en una carpeta privada, fuera del repositorio, con ACL para propietario, SYSTEM y Administradores. El índice se mantuvo vacío. Las mejoras existentes no se descartaron.

Se recuperaron selectivamente de `f6fd9d6`:

- Correcciones de intercalación de `012_Ampliacion_Modulos_Hotel.sql` y su reversión.
- `Precomprobacion_012_Azure.sql` y `Pruebas_012_Desarrollo.sql`, antes ausentes.
- README 012 y el contrato/documentación base 12; se conservaron los enlaces nuevos del mantenimiento y se aclaró el estado real de Azure.
- Exclusiones de respaldos, temporales y configuración local. Se añadieron protecciones a nivel raíz para paquetes de datos, archivos físicos SQL, certificados privados y credenciales XML.

Los archivos SQL recuperados se compararon byte a byte con el commit exitoso. No se volvió a ejecutar 012 en ninguna base real. El código de aplicación de ambos commits era idéntico; la integración no restauró una versión vieja de backend o frontend encima de las mejoras.

Se preservaron fuera del árbol:

- `BaseDatos/HotelDB_antes_012.bacpac`.
- `BaseDatos/Pruebas/usuarios_prueba_TEMPORAL.sql`.
- `BaseDatos/Pruebas/Definiciones_4_Procedimientos_Azure.sql`.

Cada traslado conservó el SHA-256 y se verificó su ACL individual, además de la carpeta. Se mantienen los archivos íntegros, no se borraron registros ni bases. Git los muestra como **D sin preparar**, para que el propietario revise personalmente su retiro del próximo árbol. Las reglas de exclusión para esos destinos fueron verificadas. No se ejecutó `git add` ni `git rm --cached`.

El almacenamiento privado está bajo `%LOCALAPPDATA%\HotelDB-Seguridad\Preparacion-20261212-012722-d6150a8f`. Contiene preservación inicial, hashes, archivos apartados, diagnóstico de metadatos y el principal SQL que requiere revisión. No contiene un informe con contraseñas extraídas. No copiar esa carpeta a Git ni adjuntar sus archivos sensibles a incidencias públicas.

## Incidente del BACPAC: confirmado y contenido localmente

Ruta histórica: `BaseDatos/HotelDB_antes_012.bacpac`, incorporada en **7391890829782a5ec4e3fae168708a98ddf784fc**, el 9 de diciembre de 2026. El repositorio fue comprobado como público y esa era la punta remota de `Pruebas`. El archivo no existía en el padre común ni en `f6fd9d6`.

La revisión privada leyó el modelo y metadatos del ZIP. Confirmó archivos BCP no vacíos de autenticación/personas/empleados, campos de hashes y sellos de seguridad y registros de tokens protegidos. También existe una propiedad `Password` no vacía de un usuario SQL. **Es material sensible**, aunque no se hayan mostrado sus valores y aunque algunas cuentas pudieran ser de prueba. La propiedad SQL requiere verificar privadamente si corresponde a una credencial actualmente utilizada; no se atribuye automáticamente a la contraseña administradora de Azure. Los datos personales no se clasificaron como reales o ficticios sin evidencia.

No se imprimieron ni extrajeron filas BCP; no se publicaron valores, hashes de contraseña, tokens, identificaciones ni contactos. El script de usuarios temporal también contiene material de autenticación y DML; se apartó sin mostrar sus literales. El tercer script es una herramienta temporal de definiciones, apartada para conservar la corrección del commit exitoso, sin afirmar que expusiera por sí mismo datos personales.

**El contenido continúa en el historial público y en los objetos Git antiguos.** `.gitignore`, moverlo y un futuro commit de retiro protegen el árbol siguiente, pero no revierten esa exposición.

### Medidas preparadas, pendientes de autorización específica

1. Revisar el principal y cuentas afectados en el informe privado; acordar revocación de sesiones y rotación de las credenciales que correspondan. No se modificaron el Jefe, SQL, JWT, SSH o Firebase automáticamente ni se asume que todos estén afectados.
2. Coordinar colaboradores, preservar el trabajo y preparar una limpieza en **un clon separado**, con `git-filter-repo` y las rutas sensibles verificadas. No ejecutarla sobre el árbol con trabajo pendiente. El BACPAC es un objetivo confirmado; revisar también el temporal de usuarios.
3. Tras aprobar cambios de historial/remoto, validar el resultado, tratar referencias/cachés con GitHub y coordinar clones/forks. No reintroducir ramas antiguas al recuperar el trabajo. Un commit normal de conciliación no sustituye este paso.

GitHub recomienda tratar primero las credenciales afectadas y coordinar la limpieza y copias existentes; la reescritura cambia SHA y puede dejar referencias externas. Seguir el [procedimiento oficial de retirada de datos sensibles](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository), sin publicar valores en soporte. **Nada de esto se ejecutó porque se prohibieron la reescritura/force-push y los cambios de credenciales sin autorización.**

## Incompatibilidad de permisos corregida

Se detectó una dependencia que habría impedido la nueva publicación: la cuenta API no tiene SELECT directo de `dbo.VersionEsquema`, pero la sonda/readiness preparados intentaban consultarlo. Se corrigió antes de publicar:

- La 018 añade `res.sp_VerificarEsquemaAplicacion(@VersionRequerida)`, con SQL fijo y contexto del propietario. Solo devuelve un conteo de versiones, con rango validado; no admite SQL dinámico ni expone registros operativos.
- `rol_api` obtiene únicamente EXECUTE de ese procedimiento. **No se concede SELECT directo, db_owner ni se cambia la cuenta.** Estos cambios existen en el script pendiente y la copia de ensayo; no se aplicaron en Azure.
- La sonda Docker y `/health/ready` usan ese procedimiento. La sonda exige el contrato declarado y la API conserva la comprobación de esquema 018 durante solo sondas. Un requisito 019 frente a copia 018 devuelve fallo/503.
- El script `Verificar_018.sql` incorpora el procedimiento a los objetos esperados.

No crea una dependencia circular: instalar/cerrar con las herramientas Python sigue funcionando sobre la imagen anterior. El procedimiento SQL existirá antes de construir/publicar la nueva imagen, porque la migración precede al push. No se necesita abrir permisos de tabla ni utilizar permanentemente una cuenta administrativa en la API.

## Ensayo actualizado y verificaciones dirigidas

Por el cambio necesario de 018 se restauró el BACPAC privado ya verificado en **otra instancia nueva**: `(localdb)\HotelRevisionPublicacion_20261212C`. No se sobrescribieron las copias anteriores ni se repitieron las pruebas de módulos.

- Recuperación de **65 tablas / 568 registros** coincidente mediante huellas de columnas originales, salvo ROWVERSION regenerado.
- Secuencia actual **013 → 014 → 015 → 016 → 017 → 018** aplicada exclusivamente a esa copia. Datos originales conservados, con crecimiento esperado de VersionEsquema.
- **240 habitaciones**, DBCC sin violaciones, cero restricciones deshabilitadas/no confiables y V2 **Activa=0**.
- Cuenta API restaurada: **sin SELECT directo** de VersionEsquema, ejecución de comprobación 018 correcta y requisito 019 rechazado.
- **Cuatro comprobaciones SQL/HTTP**: salud con el rol restringido, salud HTTP compatible/incompatible, operaciones bloqueadas y conteos conservados.
- Sonda Docker compilada: **0 errores y 0 advertencias**.
- Análisis ScriptDom de los cuatro SQL recuperados y la 018 modificada: **0 errores**, sin ejecutar esos cuatro SQL en producción ni repetir 012.

La evidencia privada completa es `ensayo-revision-final-20261212-013250.json` en `%LOCALAPPDATA%\HotelDB-Migracion-Azure`. Una versión publicable agregada, sin datos/credenciales/rutas privadas, está en [EVIDENCIA_ENSAYO_013_018.json](../BaseDatos/Migraciones/EVIDENCIA_ENSAYO_013_018.json). Incluye los hashes exactos de los seis scripts que se ejecutaron. Se compararon de nuevo con los archivos finales.

`.gitattributes` preserva los bytes de 013–018 sin conversión automática de finales de línea; no se modificó su contenido para normalizarlo después del ensayo. Esto evita que un checkout cambie el hash probado. Cualquier modificación posterior de un script invalida su correspondencia y exige revisar la evidencia afectada.

Se conservan las pruebas anteriores de Python, HTTP, Angular y módulos. No se volvieron a ejecutar cientos de casos. La configuración JSON de producción no contiene conexiones locales, contraseñas SQL ni clave JWT literal; el frontend apunta a la API HTTPS correcta. Docker ya excluye `BaseDatos` y secretos del contexto. Los secretos de ejecución siguen siendo externos al repositorio.

## Matriz Linux cerrada y corrección comprobada

Se completó la matriz en **HotelLaboratorio**, sin reinstalar WSL/Docker/Caddy ni repetir las comprobaciones básicas. El backend real y la sonda se ejecutaron en imágenes de ensayo, con SQL TLS, cuentas, certificados y datos sintéticos. Se mantuvieron API 384 MiB y sonda 192 MiB; SQL local tuvo recursos separados. No se afirma que el laboratorio completo quepa en los 952 MiB de Oracle.

Pasaron instalación/activación reales, 80 combinaciones de rutas/verbos bloqueadas, TLS/redirecciones, drenaje de una solicitud lenta, ausencia de los cuatro trabajos en solo sondas, reinicios de Docker/Caddy/WSL, sustitución cerrada, fallo de publicación y recuperación contenida, permisos reales de la identidad local de CI, reapertura con evidencia y recuperación compatible 018. La imagen 012 no se inició como rollback después de establecer el piso 018 de la fixture.

Se encontró una causa real: al pausar SQL, la cancelación de SqlClient podía prolongar readiness más de 15 s. `EstadoSqlServer` ahora limita la espera HTTP a 3 s y permite una sola consulta pendiente, propietaria de su scope hasta terminar. El caso repetido confirmó 503 antes de 6 s, segunda sonda antes de 2 s y 200 al recuperar SQL. La DLL ejecutada coincide por SHA-256 con el artefacto corregido. No se cambiaron TLS, permisos, esquema ni reintentos.

La evidencia exacta está en [EVIDENCIA_MATRIZ.json](ci/linux/EVIDENCIA_MATRIZ.json), con ejecutor, fixture y observador exclusivos de pruebas junto a ella. El [informe Linux](oracle/LABORATORIO_LINUX_LOCAL.md) detalla los 14 requisitos y los ajustes del laboratorio. Los resultados previos se conservaron al reanudar; solo se repitieron casos afectados y se continuaron los pendientes. El laboratorio terminó detenido y Windows no se reinició.

La intervención productiva sigue requiriendo suspensión controlada, control de todos los escritores, recuperación vigente y verificación real. El ensayo local no reemplaza esas condiciones ni ejecuta GitHub Actions remoto. El tratamiento de la exposición histórica permanece separado.

## Producción y condiciones que impiden aplicar Azure ahora

Azure fue consultado una vez y, tras un 40613 de apertura, un único reintento funcionó: **001–012**, 240 habitaciones, una reserva confirmada, un pago y ninguna restricción inválida. No se escribió ni se aplicó ninguna migración.

El mecanismo no se instaló ni activó. El rechazo administrativo anterior se resolvió con la identidad existente indicada por el propietario, utilizada exclusivamente para autenticar SSH. Se confirmó sudo y se leyó el marcador Oracle **12**. La clave restringida de CI no se amplió ni se usó como vía administrativa. La clave privada no se copió ni se incorporó a informes. Ver la [inspección real de infraestructura](oracle/INSPECCION_ORACLE_SOLO_LECTURA.md).

Tampoco se acreditó la suspensión coordinada de los otros escritores SQL. Que una fotografía mostrara cero conexiones no impediría conexiones futuras de SSMS, otra aplicación o el otro desarrollador. Por tanto, **no se cumplen las condiciones para migrar**. No se dejó el hotel fuera de servicio mientras faltan esas condiciones y la gestión del incidente.

El BACPAC de recuperación ya probado sigue disponible y volvió a restaurarse correctamente. Eso no acredita que incluya cualquier escritura posterior. La recuperación vigente de la ventana real se obtendrá con los escritores controlados, antes de aplicar SQL. No se exportó otra copia de producción innecesariamente durante esta preparación.

## Orden ejecutable para la ventana real

1. Gestionar la exposición histórica según autorización y conservar las mejoras. El ensayo Linux ya está aprobado; disponer de administración Oracle y de todos los responsables de escritores, acordar la ventana y ausencia de pushes/jobs concurrentes. No repetir la matriz sin cambios posteriores que afecten sus resultados.
2. Copiar solo las herramientas administrativas revisadas y baseline Caddy a Oracle; ejecutar el instalador de mantenimiento, que no depende de commit ni del backend nuevo. Validar permisos/configuración. No reinstalar claves/sudoers.
3. Activar y comprobar cierre y detención del backend antiguo. Suspender escritores externos, obtener recuperación vigente y confirmar drenaje con el nonce y evidencia SQL. No avanzar ante procesos/transacciones pendientes.
4. Comprobar scripts contra `EVIDENCIA_ENSAYO_013_018.json`, versión inicial y destino. Aplicar solo las pendientes 013–018, verificando cada una; mantener V2 sin activar.
5. Verificar 018 real, datos originales, 240 habitaciones, integridad, procedimientos y permisos, incluida la ejecución de la nueva sonda con rol_api. Solo entonces cambiar el contrato a **18**, ejecutar su validador y actualizar manualmente el marcador Oracle al 18 comprobado.
6. El propietario revisa los archivos, realiza su commit y push a `Pruebas`. Actions fuerza ambos componentes mientras hay mantenimiento; la imagen nueva permanece en solo sondas. Si el historial se limpió, usar únicamente la referencia limpia vigente, nunca volver a empujar la historia antigua.
7. Verificar backend, frontend, SHA, salud y consumidores actualizados; reabrir mediante administración explícita. No ejecutar `Activar_Politica_014.sql`. Ante fallos conservar cierre y recuperación compatible, sin iniciar la imagen antigua sobre 018.

Los comandos administrativos y del marcador ya están preparados en los informes enlazados. No se falsea ningún estado para adelantar esta secuencia.

## Archivos relevantes de esta intervención

| Área | Cambios |
| --- | --- |
| Integración legítima | SQL 012/reversión, precomprobación y pruebas 012, README 012, `deploy/CI_CD.md`, `.gitignore`, contrato base 12 |
| Seguridad local | Tres archivos trasladados al almacenamiento privado; ACL y hashes verificados; ninguna operación de índice/historial |
| Corrección necesaria de sonda | `018_Estados_Operativos.sql`, `Verificar_018.sql`, `Hotel.Api/Estado/EstadoSqlServer.cs`, `deploy/VerificarDespliegue/Program.cs` |
| Evidencia/ensayo | Modo dirigido de la herramienta de migración, `RetomarRespaldoFinal.cs`, prueba de mantenimiento con rol_api, `EVIDENCIA_ENSAYO_013_018.json`, `.gitattributes` |
| Documentación | Este estado consolidado y enlaces desde los informes anteriores, sin borrar sus resultados históricos |

**Cierre vigente:** las condiciones técnicas productivas se cumplieron en la [intervención autorizada](INTERVENCION_018_EJECUTADA.md). Azure, contrato y marcador están en 18; mantenimiento activo. Corresponde al propietario realizar commit/push, supervisar ambos componentes y coordinar la verificación previa a reabrir. No activar V2 ni reintroducir archivos privados.
