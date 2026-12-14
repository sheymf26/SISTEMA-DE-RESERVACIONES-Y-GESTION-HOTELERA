# Publicación 020: verificaciones pendientes completadas

14 de diciembre de 2026, Costa Rica. Continúa [ACTUALIZACION_019_020.md](ACTUALIZACION_019_020.md). Evidencia agregada: [PUBLICACION_020_LISTA.json](PUBLICACION_020_LISTA.json).

**El conjunto exacto de archivos enlazado abajo está preparado para commit y push a Pruebas.** Ese push publicará automáticamente el backend; no hacerlo si todavía no se desea autorizar su publicación. No se ejecutaron commit, push, despliegues ni migraciones durante esta fase.

## PDF real en Linux

- Se utilizó HotelLaboratorio existente, Docker real y la imagen ASP.NET 10 x64 `sha256:d072dcf8cc1615757605a887616f591a1ae9428383f993eaed913198145adaef`, correspondiente al runtime del Dockerfile. No se reinstalaron herramientas ni se modificó el Dockerfile.
- Se publicó la prueba con RID linux-x64 para transportar las bibliotecas nativas de QuestPDF desde Windows. No se agregaron manualmente bibliotecas al contenedor. GitHub publica la API desde Linux con su Dockerfile existente.
- Contenedor sin red, usuario 1654, filesystem de solo lectura, sin capacidades, no-new-privileges, 128 procesos, CPU 0,5 y memoria/swap de 384 MiB. Solo artefactos públicos y datos ficticios; sin credenciales, SQL ni SMTP.
- Se generaron factura normal, factura electrónica simulada de 60 líneas y nota de crédito: **215.131, 223.191 y 218.764 bytes**. Texto extraíble, logo, acentos y ₡ correctos; ancho de 80 mm y PDF estructuralmente válido. Los tres documentos tienen una página de longitud continua.
- **14 comprobaciones dirigidas** aprobadas, incluidas recuperación APP/WEB/fallback. Pico del proceso **107.667.456 bytes (~103 MiB)**, código 0 y OOMKilled=false. No se confunde esa medida con el consumo total de la API bajo carga.
- Los PDF y registros técnicos quedaron fuera del repositorio, en la carpeta privada de evidencia de esta intervención. HotelLaboratorio quedó detenido para liberar memoria.

Prueba reproducible: `Hotel.Pruebas.Nube/PruebasPublicacion020.cs`. Ejecutar su artefacto Linux con `--publicacion-020 --exigir-linux --configuracion /app --salida /resultados`, dentro del contenedor aislado descrito. No forma parte del proceso de la API ni accede a bases de datos.

## Recuperación APP

Se agregó únicamente la sobrescritura productiva `Recuperacion:UrlRestablecerApp` en `Hotel.Api/appsettings.Production.json`:

`https://sistema-del-hotel.web.app/restablecer-password`

La configuración base conserva localhost para desarrollo. Production ahora usa Firebase para WEB y APP; Oracle no tiene variables que sobrescriban esos enlaces. La ruta Angular es pública, recibe el token y llama al endpoint de restablecimiento también para clientes. La pantalla publicada respondió **200 con HTTPS validado**.

La prueba invoca el controlador y el servicio reales con un repositorio ficticio que solo intercepta la entrega del enlace. Verifica origen APP, WEB y fallback sin URL APP: 202, URL HTTPS correcta y token cuyo SHA-256 coincide. No se solicitaron enlaces reales, no se enviaron correos ni se cambió ninguna contraseña. Esto verifica generación/enrutamiento del enlace, no la entrega SMTP ni un flujo real de cambio de contraseña; Correo/Hacienda siguen sin habilitarse por esta tarea.

## Marcador de Oracle conciliado

`/var/lib/hotel-api/cd/esquema-verificado.txt` pasó de **18 a 20**, con autorización del propietario, después de ejecutar desde Oracle la sonda real de solo lectura contra Hetzner. Aprobó esquema requerido 20 y materialización EF/contador de **240 habitaciones**. La evidencia previa ya confirmó definiciones y firmas SQL, 360 comprobaciones y ambos backends contra un clon 020; no se repitió esa auditoría.

- Se tomó el mismo lock exclusivo del desplegador; sin mantenimiento ni journal de publicación activo.
- Se conservó `/var/lib/hotel-api/cd/esquema-verificado.antes-020-20261214T122911Z.txt` con el contenido anterior.
- Escritura atómica y fsync; propietario **root**, permisos **0600** antes y después. GitHub Actions no recibió permiso para cambiarlo.
- Se mantuvieron imagen **0a7f4644cea59ad0b5fc195622b6771c99959a6a**, configuración privada y credenciales. `/health` y `/health/ready` aprobaron **200** antes y después.
- Contrato local de la imagen **20**, marcador administrativo **20**, HotelDB verificada **20**. No se reaplicaron 019/020 ni se modificó el mecanismo de rollback, cuyo backend anterior ya fue probado con 020.

## Revisión y alcance exacto del commit

El backend del paquete sigue coincidiendo en 33 archivos. Las dos diferencias deliberadas son la URL APP productiva y la entrada de la prueba dirigida en Nube; se agregó el archivo de esa prueba. Las migraciones conservan sus SHA-256 aprobados. Se revisaron los cambios de acceso a datos, contratos, rutas y seguridad; no se agregó otra funcionalidad en esta fase.

**Incluir exactamente los 50 archivos de [ARCHIVOS_COMMIT_020.txt](ARCHIVOS_COMMIT_020.txt).** La lista incluye código y logo público, contratos/pruebas, migraciones ya aplicadas y verificadores de lectura, la herramienta manual de la intervención y documentación. La herramienta manual conserva sus guardas y no es invocada por el workflow. No se deben ejecutar otra vez las migraciones.

No incluir ZIP, bundle, instalador completo, frontend del ZIP, BAK/BACPAC, MDF/LDF, carpetas de evidencia privada, credenciales DPAPI, claves SSH, PDF generados, bin/obj o artefactos del laboratorio. Ninguno figura en la lista. La revisión final compara también contraseñas conocidas en memoria y patrones de claves/tokens sin imprimir sus valores; su resultado se registra en la evidencia agregada.

Desde la raíz del repositorio, el propietario puede preparar únicamente esa lista:

```powershell
git add --pathspec-from-file=deploy/hetzner/ARCHIVOS_COMMIT_020.txt
git diff --cached --stat
git diff --cached --check
```

Revisar también que no hubiera archivos ajenos ya preparados en el índice. No se modificó el índice desde esta tarea. Si se agregan más cambios después de esta revisión, deben revisarse antes de publicar.

## Efecto esperado del push

Se reutiliza `.github/workflows/publicar-pruebas.yml`, sin modificarlo. El detector compara contra los SHA realmente publicados: para este conjunto de archivos indica **backend=true, frontend=false**. El push a Pruebas ejecutará compilación/pruebas, construcción linux/amd64, transferencia, sonda SQL 020 antes de sustituir y restauración automática ante fallo. No ejecuta migraciones SQL.

Firebase deberá permanecer en **0a7f464**, porque este commit no contiene cambios del frontend ni del workflow. No es un error que su SHA difiera del nuevo backend en este despliegue. La configuración publicada continúa apuntando a `https://hotel-api-cr.duckdns.org/api`.

Después del push, supervisar Actions y verificar: SHA nuevo de la API, `/health` y `/health/ready` 200, lecturas autenticadas de los módulos y 240 habitaciones, y continuidad de Firebase. Si una comprobación falla, conservar los registros cerrados del desplegador y su recuperación prevista; no repetir migraciones ni activar V2. El resultado de ese despliegue futuro todavía no está probado.

No se repitieron las 360 comprobaciones anteriores ni se reabrieron los laboratorios SQL. Azure y los datos del hotel permanecieron sin cambios. No se publicaron backend ni Firebase durante estas verificaciones.