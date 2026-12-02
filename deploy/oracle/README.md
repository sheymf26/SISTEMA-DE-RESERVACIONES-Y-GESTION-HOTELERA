# Oracle: servidor temporal del hotel

## Estado comprobado

- Instancia indicada por el usuario: hotel-api, VM.Standard.E2.1.Micro, Ubuntu 24.04, Always Free.
- Dirección pública utilizada: 129.213.78.248; usuario SSH ubuntu.
- Ubuntu observado: 24.04.5 LTS; arquitectura x86_64.
- Memoria física: 952 MiB; disponible al terminar aproximadamente 629 MiB.
- Disco: 45 GB, aproximadamente 41 GB libres.
- Docker Engine 29.10.1 y containerd instalados desde el repositorio oficial de Docker.
- Backend .NET 10 iniciado en contenedor hotel-api con imagen hotel-api:oracle-x64.
- GET http://127.0.0.1:8080/health devuelve HTTP 200 y proceso disponible.
- Consumo observado en reposo: unos 44 MiB de RAM. No es una prueba de carga.
- SQL vacío, mantenimiento deshabilitado. No se consultó /health/ready ni se presenta como operativo.
- No se modificó HotelDB, Firebase Hosting, Tetris ni la autenticación del backend.

La ejecución SSH confirma que la máquina está funcionando. No se utilizó la API administrativa de OCI: la elegibilidad Always Free y facturación no se verifican desde Linux; deben seguir revisándose en la consola. No se crearon recursos ni se cambió la unidad.

## SSH y clave local

Se utilizó la clave existente en Windows, sin copiarla al servidor ni al repositorio y sin mostrar su contenido. OpenSSH la rechazó inicialmente por una ACL heredada que permitía lectura a otro grupo. Se deshabilitó la herencia únicamente en ese archivo y se conservaron permisos para su propietario, SYSTEM y Administradores. Se comprobó que el contenido no cambió.

La huella del servidor se registró en un archivo known_hosts local separado del repositorio. Las conexiones posteriores exigieron StrictHostKeyChecking=yes. No se desactivó la comprobación ni se ignoraron cambios de huella.

En el servidor ya estaba deshabilitada la autenticación SSH por contraseña. No se cambió la clave, la cuenta ubuntu ni su acceso sudo. No se añadió ubuntu al grupo docker, que proporciona privilegios equivalentes a root: se utiliza sudo docker.

## Instalación y recursos

Se revisaron paquetes con dpkg --audit y apt-get check antes de instalar. Se comprobó DNS y HTTPS hacia el repositorio oficial. Se instalaron solamente docker-ce, docker-ce-cli y containerd.io, sin SDK .NET, compiladores, Compose ni Docker Desktop.

No se compiló dentro de la VM. Desde Windows se utilizó el soporte de contenedores del SDK .NET para generar una imagen Linux x64 basada en mcr.microsoft.com/dotnet/aspnet:10.0, con usuario 1654. El archivo de unos 113 MB se transfirió por SCP y su SHA-256 coincidió antes de cargarlo.

El Dockerfile anterior es compatible con Linux AMD64 y mantiene la misma familia .NET. En esta VM no se ejecutó ese Dockerfile multi-stage: se empleó PublishContainer para evitar la fase SDK en un servidor de 1 GB. La imagen resultante sí se cargó y ejecutó realmente con Docker.

Hay actualizaciones del sistema pendientes; no se ejecutó una actualización general ni un reinicio. Revisar los parches necesarios antes de abrir servicios públicos.

## Configuración del contenedor

- Reinicio automático: unless-stopped.
- Puerto: exclusivamente 127.0.0.1:8080.
- Límite de memoria y memoria+swap: 384 MiB.
- CPU máxima: 0,5 CPU; límite de 128 procesos.
- Usuario sin privilegios: 1654:1654.
- Sistema de archivos de imagen de solo lectura.
- Capacidades eliminadas y no-new-privileges.
- /tmp temporal, 64 MiB, noexec y nosuid.
- Rotación de logs local: 5 MB, hasta tres archivos.
- Datos persistentes: /var/lib/hotel-api/data, montados en /data.
- Directorios de fotos preparados con propietario 1654, sin cargar fotografías.

La configuración privada está en /etc/hotel-api/backend.env, propiedad de root y modo 600; el directorio es 700. La clave JWT se generó en el servidor y no se imprimió ni se incorporó a la imagen. No se copió la clave JWT del equipo local.

Se utiliza Production, conexión SQL vacía y Mantenimiento__Habilitado=false. Los proxies se limitan a la dirección real del gateway Docker de esta máquina, no a toda una red ni a Internet. AllowedHosts contiene la IP real y los nombres de loopback para las comprobaciones internas.

No mostrar docker inspect completo: puede incluir variables privadas. Consultar campos concretos de estado o recursos.

## Firewall y puertos

Se conservaron las reglas INPUT de la imagen Oracle: conexiones establecidas, loopback, ICMP y SSH; el rechazo del resto y las reglas especiales InstanceServices no se eliminaron. Se guardó una copia inicial en /var/lib/hotel-api/iptables-antes-docker.rules.

Docker agregó sus propias cadenas de red. El puerto del contenedor no se publicó en 0.0.0.0. No se instaló ni deshabilitó UFW. Se comprobó que las reglas importantes de Oracle permanecen.

rpcbind no tenía montajes NFS ni servicios de aplicación dependientes. Se detuvo y deshabilitó su servicio y socket, retirando el listener innecesario 111. Al terminar, los listeners TCP eran SSH 22, DNS de loopback y el backend en 127.0.0.1:8080. No había IPv6 global configurada.

No se abrieron 80, 443, 8080, 1433 ni los puertos TCP de administración de Docker.

## HTTPS: preparado, todavía no activado

No hay dominio comunicado ni certificado instalado. La API **no está publicada por HTTPS** y no debe configurarse aún como URL pública del frontend.

Se dejó /etc/hotel-api/nginx-https.conf.example, una plantilla NO activada que solo expone /health después de sustituir sus marcadores por host y certificado reales. No se instaló Nginx ni se habilitó una página HTTP por defecto.

Opciones para la siguiente etapa:

1. Usar un dominio/subdominio que apunte a la IP de la instancia elegida y obtener su certificado.
2. Evaluar un certificado para la IP pública. Let's Encrypt permite certificados de IP de corta duración (aproximadamente seis días), con cliente compatible y renovación automatizada. No se solicitó ninguno ni se aceptaron términos en tu nombre. Para esta VM temporal conviene decidirlo después de confirmar la instancia que se conservará.

No utilizar certificados autofirmados como sustituto de HTTPS público confiable ni desactivar validaciones del frontend.

## Reglas exactas futuras de OCI

En la Security List o NSG que se aplique a la VNIC/subred, con reglas de entrada stateful:

| Uso | Protocolo y puerto de destino | Origen |
| --- | --- | --- |
| SSH administrativo | TCP 22 | Tu IP pública actual /32; conservar acceso antes de restringir |
| HTTPS, cuando exista certificado y proxy configurado | TCP 443 | 0.0.0.0/0 si la API será pública |
| ACME HTTP-01 y redirección, únicamente si se utiliza ese método | TCP 80 | 0.0.0.0/0, sirviendo solo el desafío y redirección |

No añadir reglas de entrada para 8080, 1433, 2375, 2376 ni 111. No cambiar reglas especiales de Oracle ni cortar SSH. Si cambia tu IP de conexión, actualizar la regla 22 mediante la consola antes de perder acceso.

Las reglas de OCI y las del sistema operativo son capas diferentes: cuando se habilite HTTPS también habrá que permitir los puertos necesarios en el firewall del host, sin vaciar sus reglas. No se efectuaron cambios en OCI Console durante este trabajo.

## Consultar el proceso ahora

Desde una conexión SSH autorizada:

```sh
sudo docker ps --filter name=hotel-api
sudo docker stats --no-stream hotel-api
curl --fail http://127.0.0.1:8080/health
```

Para consultarlo desde Windows sin abrir puertos públicos, se puede crear un túnel SSH, usando la clave y known_hosts locales:

```powershell
ssh -i RUTA_CLAVE -o StrictHostKeyChecking=yes -o UserKnownHostsFile=RUTA_KNOWN_HOSTS -N -L 127.0.0.1:18080:127.0.0.1:8080 ubuntu@129.213.78.248
```

En otra terminal: Invoke-RestMethod http://127.0.0.1:18080/health. El transporte externo del túnel está cifrado por SSH; no constituye una publicación HTTPS.

El script remoto /usr/local/sbin/hotel-api-iniciar-prueba fue validado con sh -n. Reconoce el contenedor existente sin sustituirlo ni reiniciarlo. Exige configuración de pruebas sin SQL y memoria suficiente; no es un script para activar la base de datos.

## Trasladar a Ampere ARM64

Desde la raíz del repositorio, en Windows con .NET 10:

```powershell
./deploy/oracle/crear-imagen.ps1 -Arquitectura arm64
```

Para esta VM: -Arquitectura x64. El publicador utiliza imágenes oficiales multiarquitectura y genera archivos locales; no necesita Docker instalado en Windows ni publica en Docker Hub.

No cargar la imagen x64 en Ampere. Crear una imagen linux-arm64, revisar los recursos y transferirla por SSH a la nueva instancia. El script de arranque compara la arquitectura y se niega a utilizar una imagen incompatible.

Antes de arrancar allí:

- Preparar Docker y sus reglas de red, sin compilar el SDK en la VM.
- Preparar de forma segura /etc/hotel-api/backend.env y /var/lib/hotel-api/data con sus propietarios/permisos. No imprimir ni versionar el secreto.
- Actualizar AllowedHosts al host real y el proxy de confianza al gateway real de la nueva máquina.
- Transferir datos y secretos solo mediante un procedimiento cifrado autorizado si se decide conservarlos. No copiar la clave privada SSH a ninguna VM.
- Cargar la imagen ARM y ejecutar sudo hotel-api-iniciar-prueba hotel-api:oracle-arm64 después de instalar el script.
- Volver a comprobar /health, memoria y puertos. Esta preparación no prueba ARM64 ni capacidad para todos los alumnos.

El script no sustituye contenedores existentes ni realiza migraciones. Su modo de pruebas requiere SQL vacío; conectar la base centralizada será una tarea posterior.

## SQL y pendientes

SQL Server no se instaló en esta VM, no se expuso su puerto y no se conectó HotelDB. Tampoco se ejecutó aprovisionamiento ni se crearon cuentas del hotel. /health/ready no se considera funcional hasta conectar y verificar la base centralizada.

Pendientes: decidir instancia definitiva, revisar actualizaciones de Ubuntu, activar HTTPS con certificado/proxy y reglas OCI, conectar SQL de nube mediante secretos, verificar los flujos JWT reales y planificar las fotos persistentes. El almacenamiento de la VM sobrevive a un reinicio normal, pero no sustituye un respaldo ni se conserva automáticamente si se elimina el volumen.

No se crearon recursos de pago, no se modificó Firebase, no hubo commits ni push.

## Fuentes técnicas

- [Docker en Ubuntu y arquitecturas compatibles](https://docs.docker.com/engine/install/ubuntu/)
- [Publicar contenedores .NET en un archivo local](https://learn.microsoft.com/dotnet/core/containers/sdk-publish)
- [Certificados IP de corta duración](https://letsencrypt.org/2026/03/11/shorter-certs-certbot)
