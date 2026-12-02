# Backend preparado para Internet

La aplicación mantiene .NET 10 (SDK local 10.0.403), ASP.NET Core, EF Core, repositorios, procedimientos, JWT y sus cuatro capas. No se migró ni se consultó HotelDB durante estas pruebas. No se ejecutaron scripts SQL, migraciones, despliegues, commits ni cambios de rama.

## Resultado y archivos

**Nuevos**

- Hotel.Api/Dockerfile y .dockerignore: construcción multi-stage Release con imágenes oficiales .NET 10, usuario sin privilegios y exclusión de secretos/datos.
- Hotel.Api/appsettings.Production.json: CORS limitado a Firebase, cookies entre sitios, redirección HTTPS y configuración de proxy cerrada por defecto.
- Hotel.Api/Despliegue/ConfiguracionDespliegue.cs: puerto PORT, orígenes explícitos y proxies/redes de confianza.
- Hotel.Api/Seguridad/OpcionesSesionWeb.cs y ControlOrigenSesion.cs: transporte de cookie y comprobación de origen.
- Hotel.Api/Estado/EstadoSqlServer.cs y RespuestaEstado.cs: estado del proceso separado de SQL.
- Hotel.AccesoDatos/Contexto/ConexionConfiguradaInterceptor.cs: rechazo explícito de operaciones SQL si no hay configuración.
- deploy/backend.env.example: plantilla sin credenciales.
- Hotel.Pruebas.Nube: pruebas locales sin HotelDB.

**Ajustados**

- Program.cs: registro de las capacidades anteriores; Production puede iniciar sin SQL cuando JWT está correctamente configurado.
- ServiciosAccesoDatos.cs: conserva todos los servicios y el interceptor de auditoría, añadiendo la comprobación de conexión configurada.
- AuthController.cs: conserva contratos y tokens; la cookie utiliza opciones del entorno.
- SaludController.cs: conserva /api/salud como alias de dependencias y elimina datos internos de su respuesta.
- ManejadorErroresSql.cs: errores de conexión/configuración se traducen a 503 sin detalles privados.
- MantenimientoReservasService.cs: no intenta ejecutar procedimientos cuando falta la conexión. Con SQL configurado mantiene su funcionamiento.
- Hotel.Pruebas.Habitaciones/Program.cs: sus peticiones HTTP ahora representan un proxy TLS local autorizado.
- .gitignore y README_Desarrollo.md: exclusiones de secretos y referencia a esta guía.

No se reemplazaron repositorios ni servicios del compañero. No se cambiaron entidades, roles, permisos, hashing, algoritmo JWT, rotación de refresh tokens ni procedimientos SQL.

## Variables de configuración

| Variable | Uso |
| --- | --- |
| ASPNETCORE_ENVIRONMENT=Production | Configuración del servidor publicado |
| Jwt__Clave | Secreto aleatorio estable de al menos 32 caracteres, obligatorio incluso mientras SQL está pendiente |
| Jwt__Emisor / Jwt__Audiencia | Conservan Hotel.Api / Hotel.Clientes, salvo una decisión coordinada |
| ConnectionStrings__HotelDB | Conexión futura, almacenada en secretos del proveedor |
| ASPNETCORE_HTTP_PORTS | Puerto HTTP interno; Docker usa 8080 por defecto |
| PORT | Puerto asignado por el proveedor; se utiliza si no hay ASPNETCORE_URLS explícito |
| ASPNETCORE_URLS | Dirección de escucha explícita, con prioridad sobre PORT |
| AllowedHosts | Dominio real de la API, sin esquema; varios separados por punto y coma |
| Proxy__Habilitado | Activar únicamente después de identificar el proxy real |
| Proxy__ProxiesConocidos__0 | IP real de un proxy autorizado; aumentar el índice para otras |
| Proxy__RedesConocidas__0 | CIDR documentado de la infraestructura de confianza |
| Proxy__LimiteReenvios | Número real de saltos, entre 1 y 5; por defecto 1 |
| Cors__OrigenesProduccion__0 | https://sistema-del-hotel.web.app |
| SesionWeb__PermitirCookiesEntreSitios | true en Production; false por defecto en Development |
| Mantenimiento__Habilitado | Mantener false mientras SQL no esté preparado; habilitar al entrar en operación |
| Fotografias__Directorio | Directorio persistente de imágenes de habitaciones |
| FotografiasPerfil__Directorio | Directorio persistente de fotos de perfil |

La plantilla deploy/backend.env.example tiene los secretos vacíos y **no es una configuración operativa**. Copiarla a una ubicación privada fuera del repositorio o introducir las variables directamente en el almacén seguro del proveedor. Nunca incorporar sus valores reales a Git ni compartir capturas de User Secrets.

User Secrets continúa cargándose solo en Development con el mismo UserSecretsId. Production no depende de esos secretos ni de la instancia de esta computadora. No generar una clave JWT nueva en cada reinicio: eso invalida las sesiones existentes.

## Estado del proceso y de SQL

| Endpoint | Sin SQL | Función |
| --- | --- | --- |
| GET /health | 200, estado ok | Confirma únicamente el proceso ASP.NET Core |
| GET /health/ready | 503, sql sin_configurar | Comprueba dependencias |
| GET /api/salud | Igual que /health/ready, por HTTPS | Alias conservado |

Con una conexión configurada pero inaccesible, las sondas de dependencias devuelven 503 y sql no_disponible. Solo informan disponible si EF logra conectarse. La comprobación tiene un límite de cancelación de tres segundos y no ejecuta migraciones ni procedimientos de mantenimiento.

Las respuestas no contienen servidor, base de datos, cadena de conexión, excepción, credenciales ni fecha interna de SQL. Incluyen no-store. Las sondas /health pueden utilizar HTTP en la red interna del contenedor; las operaciones /api conservan redirección a HTTPS.

La ausencia de SQL no habilita operaciones ficticias: el login devuelve 503 y las operaciones protegidas siguen exigiendo JWT. Un JWT firmado también necesita comprobar su sello y permisos reales en SQL; no se omite esa validación. El aprovisionamiento sin SQL se rechaza y no crea cuentas.

Configurar /health como comprobación de proceso del proveedor mientras se prepara SQL. No interpretar un 200 en esa ruta como prueba de que el hotel ya puede operar. /health/ready comprueba conexión, no certifica por sí sola el esquema, los permisos o todos los flujos de negocio.

## HTTPS detrás de un proxy

El proveedor debe terminar TLS con un certificado público válido y reenviar al puerto HTTP privado del contenedor. Activar Proxy únicamente con sus IP o redes documentadas y con AllowedHosts configurado al dominio real asignado.

El middleware procesa X-Forwarded-For y X-Forwarded-Proto antes de redirección y autenticación; no confía en X-Forwarded-Host. El protocolo HTTPS de un proxy desconocido se ignora.

Se rechazan proxies sin lista de confianza, redes /0, AllowedHosts comodín cuando el proxy está habilitado y la activación irrestricta mediante ASPNETCORE_FORWARDEDHEADERS_ENABLED, DOTNET_FORWARDEDHEADERS_ENABLED o ForwardedHeaders_Enabled. No limpiar las restricciones para conseguir que una prueba pase.

Si el proveedor utiliza direcciones dinámicas y no documenta un rango de entrada confiable, resolver esa arquitectura con el proveedor o utilizar un proxy bajo control propio; no adivinar un CIDR ni confiar en toda Internet. Esto sigue pendiente hasta elegir alojamiento.

Production añade HSTS y redirección 308 hacia HTTPS. Sin proxy correctamente configurado, un balanceador que termina TLS puede provocar redirecciones repetidas; no solucionar esto desactivando TLS ni admitiendo encabezados de cualquier cliente.

## Firebase, cookies y JWT

El origen Production preparado es exactamente https://sistema-del-hotel.web.app. Los orígenes HTTP locales originales solo se utilizan en Development, mediante una sección de configuración independiente. Esto evita que la combinación de arrays JSON arrastre localhost a Production.

Se conservan JWT en el encabezado Authorization, validación de SecurityStamp en SQL, expiración, refresh y revocación. El frontend ya envía withCredentials y ngsw-bypass; no se cambió su código.

Para una API en otro sitio, Production emite la cookie de renovación con SameSite=None, Secure, HttpOnly, ruta /api/auth y sin Domain global. Development conserva SameSite=Strict. La eliminación utiliza las mismas opciones.

Como SameSite=None permite enviar cookies entre sitios, las operaciones de sesión comprueban Origin:

- Un origen presente debe pertenecer a la lista autorizada o ser el propio origen de la API.
- Una operación con cookie de renovación necesita un Origin explícito.
- Un origen ajeno se rechaza con 403 antes de ejecutar la acción.
- Los clientes APP que envían su refresh token en JSON sin cookie conservan su contrato.

CORS por sí solo no evita efectos de CSRF; esta comprobación es adicional. No se habilitó CORS con comodín. Las solicitudes normales del navegador incluyen Origin automáticamente. Una herramienta HTTP que utilice cookies debe enviarlo explícitamente.

SameSite=None no obliga a un navegador a permitir cookies de terceros. Safari y otras políticas pueden seguir bloqueándolas. Para una sesión robusta en todos los navegadores, evaluar frontend y API bajo el mismo sitio mediante dominios propios o una arquitectura equivalente autorizada. No se añadieron túneles, Firebase Authentication ni otro sistema JWT.

Cuando exista la URL HTTPS real de la API, colocar su dirección terminada en /api en frontend/hotel-admin/public/assets/configuracion-publica.json. No se creó una URL de backend ficticia y no se publicó el frontend.

## Docker y publicación portable

Construir desde la raíz del repositorio, cuando Docker esté instalado:

```powershell
docker build -f Hotel.Api/Dockerfile -t sistema-hotel-api:local .
```

La imagen usa sdk:10.0 para restaurar y publicar y aspnet:10.0 para ejecutar, sin cambiar la familia .NET. El contenedor corre como el usuario app, escucha en 8080 salvo configuración y utiliza /data/habitaciones y /data/perfiles.

Para probar localmente con una configuración privada preparada, sin SQL:

```powershell
docker volume create hotel-fotos
docker run --rm --name hotel-api -p 127.0.0.1:8080:8080 --env-file RUTA_PRIVADA/backend.env --mount source=hotel-fotos,target=/data sistema-hotel-api:local
```

El archivo privado debe tener una clave JWT válida y dejar SQL vacío si todavía no está alojado. No montar User Secrets de la computadora en un contenedor público. Los directorios de datos deben ser escribibles por el UID de app (1654 en estas imágenes). No se incluyen fotografías existentes en la imagen.

No se añadió una base de datos Docker ni un servicio SQL de pago. Las fotos requieren volumen o almacenamiento persistente; el sistema de archivos efímero de un servicio gratuito no basta para conservarlas.

También se puede publicar sin Docker:

```powershell
dotnet publish Hotel.Api/Hotel.Api.csproj -c Release -o artifacts/api /p:UseAppHost=false
```

Ejecutar Hotel.Api.dll **desde el directorio publicado**, con .NET 10 instalado y las variables seguras del proveedor. Así se cargan appsettings y appsettings.Production.json del artefacto.

## Prueba local de Production sin utilizar HotelDB

En una terminal nueva, generar una clave solo para esta comprobación local; una instalación real utilizará su secreto estable administrado:

```powershell
dotnet publish Hotel.Api/Hotel.Api.csproj -c Release -o artifacts/api /p:UseAppHost=false
$env:ASPNETCORE_ENVIRONMENT = 'Production'
$env:DOTNET_ENVIRONMENT = 'Production'
$env:Jwt__Clave = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(48))
$env:ConnectionStrings__HotelDB = ''
$env:Mantenimiento__Habilitado = 'false'
$env:ASPNETCORE_URLS = 'http://127.0.0.1:8080'
Push-Location artifacts/api
dotnet Hotel.Api.dll
Pop-Location
```

En otra terminal:

```powershell
Invoke-RestMethod http://127.0.0.1:8080/health
Invoke-WebRequest http://127.0.0.1:8080/health/ready
```

La segunda llamada devuelve 503 de forma intencionada. Estas direcciones son únicamente sondas locales de prueba, no una URL pública definitiva.

## Alojamiento gratuito evaluado

Condiciones consultadas en fuentes oficiales durante esta preparación; pueden cambiar. Ninguna opción se activó.

| Opción | Tipo de gratuidad y tarjeta | Compatibilidad y límites |
| --- | --- | --- |
| Render Free | Cuota recurrente, no prueba temporal; anuncia inicio sin tarjeta | Docker y TLS. 750 horas de instancia por workspace/mes. Duerme tras 15 minutos sin tráfico y tarda aproximadamente un minuto en despertar. Archivos efímeros; no hay disco persistente en Free. |
| Railway Free | 1 USD de consumo mensual sin tarjeta; separado de la promoción inicial de 5 USD por 30 días | Docker y dominio del servicio. CPU, RAM, red y almacenamiento consumen la cuota; al agotarse se detiene hasta el siguiente ciclo. Volumen de 0,5 GB dentro de los límites del plan. No equivale a una API siempre activa gratuita. |
| Koyeb Free | Una instancia gratuita con límites; el registro exige tarjeta y preautorización | Docker. 512 MB RAM, 0,1 vCPU y 2 GB SSD; regiones limitadas. No cumple la preferencia de evitar tarjeta. |

[Render: Docker gratuito](https://render.com/hosting/docker), [límites Free](https://render.com/docs/free), [Railway: Free frente a Trial](https://docs.railway.com/pricing/free-plan), [Railway: precios](https://railway.com/pricing), [Koyeb: condiciones y tarjeta](https://www.koyeb.com/docs/faqs/pricing).

**Recomendación:** Render Free para una primera demostración del proceso API con este Dockerfile, por su cuota recurrente y ausencia de tarjeta anunciada. No lo considero almacenamiento permanente para fotografías ni una garantía de disponibilidad continua. Railway Free es una alternativa para una demostración de uso corto y almacenamiento limitado, midiendo el consumo del crédito mensual. Koyeb no se recomienda si la tarjeta es una restricción.

No se promete alojamiento gratuito permanente e ilimitado del sistema completo. SQL Server futuro, las fotos persistentes, el consumo y los proxies de confianza requieren una decisión adicional. Los servicios de base de datos PostgreSQL que ofrecen estas plataformas no sustituyen HotelDB.

El worker de Reservas tampoco debe tratarse como un programador siempre activo en un servicio que duerme: sus temporizadores se suspenden con el proceso. No se contrató un worker ni un disco de pago para evitar esa limitación.

## Pasos para desplegar después de autorizarlo

1. Elegir proveedor y comprobar las condiciones vigentes de Free. No seleccionar planes con cobro ni introducir una tarjeta sin autorización.
2. Preparar el acceso al repositorio o una imagen privada/publicable autorizada. Actualmente no hay commits ni push nuevos.
3. Para un servicio Docker, usar contexto raíz y Hotel.Api/Dockerfile. Desactivar despliegues automáticos por commit y realizar únicamente el despliegue manual autorizado.
4. Introducir Jwt__Clave en los secretos del proveedor. No copiar el secreto de desarrollo en logs o archivos compartidos.
5. Mantener ConnectionStrings__HotelDB vacío y Mantenimiento__Habilitado=false mientras SQL esté pendiente.
6. Configurar la comprobación de proceso en /health. Documentar que /health/ready seguirá en 503.
7. Una vez asignado el dominio real, configurar AllowedHosts y los datos documentados del proxy. Verificar HTTPS y que encabezados falsificados no se acepten.
8. Confirmar CORS para sistema-del-hotel.web.app, cookies seguras y sus restricciones de navegador. Solo después configurar la URL real del backend en el frontend.
9. Preparar almacenamiento persistente para las dos clases de fotografías antes de confiar en su conservación.
10. Cuando SQL esté listo, introducir su cadena segura, verificar /health/ready y los flujos autenticados reales, y habilitar mantenimiento según corresponda.

Estos son pasos futuros: no se creó una cuenta de hosting, imagen remota, servicio público, URL, recurso de pago ni proyecto Firebase nuevo.

## SQL pendiente

- Alojar HotelDB y conservar sus datos mediante un procedimiento separado con respaldo.
- Asegurar conectividad desde el proveedor, reglas de red y un certificado SQL válido.
- Utilizar identidad de ejecución con permisos mínimos existentes; no db_owner para la API.
- Configurar autenticación compatible con Linux. Integrated Security de la computadora no se traslada automáticamente al contenedor.
- Usar cifrado y validar el certificado; no trasladar TrustServerCertificate=True de desarrollo a producción.
- Verificar esquema, procedimientos y permisos contra la copia futura. Esta preparación no aplicó ninguna migración.
- Coordinar zonas horarias de aplicación y SQL: el código existente utiliza fechas locales en algunos flujos. No se cambió esa lógica.
- Trasladar y respaldar también las fotos del backend si se necesitan sus referencias actuales.

## Pruebas y límites

- Release compila sin errores ni advertencias.
- dotnet publish genera la salida portable e incluye appsettings.Production.json.
- 28 comprobaciones nuevas sin HotelDB: proceso sin SQL, disponibilidad 503, confidencialidad de respuestas, JWT/hashing, cookies, CORS exacto, CSRF, HTTPS, proxies desconocidos, PORT, Development y rechazo de configuraciones inseguras.
- 37 comprobaciones existentes de Habitaciones/HTTP aprobadas sin ejecutar su modo de integración SQL.
- Docker no está instalado/disponible en este entorno: no se construyó ni se ejecutó la imagen. La compatibilidad real del contenedor Linux y su conexión SQL deben probarse cuando exista Docker y la base de nube.
- No se probó un login real contra HotelDB durante este trabajo, por la restricción de no modificar SQL. Se probaron criptografía JWT, rechazo de tokens y la obligación de consultar SQL antes de autorizar.
- La política SameSite y la respuesta CORS se verificaron por HTTP y opciones serializadas; no hubo una prueba completa entre dos dominios públicos en navegador.
- No hubo despliegue público, pago ni activación de Blaze.

## Referencias técnicas

[Imágenes y contenedores .NET](https://learn.microsoft.com/dotnet/core/docker/build-container),
[proxies ASP.NET Core](https://learn.microsoft.com/aspnet/core/host-and-deploy/proxy-load-balancer?view=aspnetcore-10.0),
[cookies entre sitios](https://learn.microsoft.com/aspnet/core/security/samesite?view=aspnetcore-10.0).
