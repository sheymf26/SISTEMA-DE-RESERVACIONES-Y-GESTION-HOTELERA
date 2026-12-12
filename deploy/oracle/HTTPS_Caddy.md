# HTTPS público del backend hotelero

**URL pública:** <https://hotel-api-cr.duckdns.org>

**Salud:** <https://hotel-api-cr.duckdns.org/health>

Configuración verificada el 3 de diciembre de 2026, hora de Costa Rica, en `hotel-api`, Ubuntu 24.04.5 x86-64, IP `129.213.78.248`. No se modificó Ampere.

## Resultado comprobado

- DNS A: `hotel-api-cr.duckdns.org` → `129.213.78.248`; sin registro AAAA.
- Caddy **2.11.9**, instalado desde el repositorio oficial estable de Caddy en Cloudsmith.
- Servicio `caddy` activo y habilitado al iniciar el servidor.
- Certificado público válido de **Let's Encrypt**, SAN del dominio correcto, negociación TLS 1.3 y HTTP/2 verificadas. Renovación automática gestionada por Caddy; almacenamiento persistente en `/var/lib/caddy/.local/share/caddy` y claves TLS con permisos restringidos.
- Desde Windows, fuera de la VM: `GET /health` devolvió **HTTP 200**, JSON de salud del proceso, IP remota `129.213.78.248` y `TLS_VERIFY=0`, sin deshabilitar la validación del certificado.
- HTTP devuelve **308** hacia el mismo dominio por HTTPS, conservando la ruta.
- `GET /api/habitaciones` anónimo devuelve **401**, conservando la protección de la API.
- Docker y `hotel-api` siguen activos. El identificador y la fecha de inicio del contenedor coincidieron antes y después: no se reinició, eliminó ni recreó.
- Puerto **8080 exclusivamente en `127.0.0.1`**; prueba externa de conexión a 8080 sin acceso.
- Una conexión SSH nueva funcionó después de aplicar las reglas del firewall.

La comprobación `/health` corresponde al proceso. Esta publicación no conecta SQL ni demuestra disponibilidad de la base de datos.

## Proxy

El archivo instalado es `/etc/caddy/Caddyfile`, con copia de referencia en este directorio:

```caddyfile
{
    servers {
        protocols h1 h2
    }
}

hotel-api-cr.duckdns.org {
    reverse_proxy 127.0.0.1:8080 {
        header_up Host 127.0.0.1
    }
}
```

El contenedor existente rechazaba el dominio público con HTTP 400 porque su configuración AllowedHosts solo admitía hosts internos y la IP. Se resolvió en Caddy usando el host interno admitido. Caddy valida el dominio público y mantiene los encabezados de proxy de forma predeterminada; ASP.NET conserva sus proxies de confianza existentes. No se modificaron AllowedHosts, variables privadas, JWT, contraseñas ni la imagen del backend.

Se habilitaron HTTP/1.1 y HTTP/2; no se abrió UDP 443 para HTTP/3. La administración de Caddy permanece en `127.0.0.1:2019`.

## Firewall persistente

Se utilizó el firewall nativo de Ubuntu/Oracle (`iptables`, sin instalar UFW):

- IPv4: se agregó únicamente la aceptación TCP 80/443 antes del rechazo final. Se conservaron SSH TCP 22, loopback, ICMP y tráfico establecido.
- IPv6: se permiten SSH TCP 22, HTTP TCP 80, HTTPS TCP 443, loopback, ICMPv6 y tráfico establecido; se rechaza el resto de entradas.
- Persistencia en `/etc/iptables/rules.v4` y `rules.v6`, ambos validados con `iptables-restore --test` o `ip6tables-restore --test`. `netfilter-persistent` continúa habilitado.
- No se vaciaron reglas, no se reinició el firewall ni se modificaron las cadenas de Docker o las reglas especiales InstanceServices de Oracle.
- Las reglas de entrada de OCI 80/443 ya habían sido configuradas por el propietario. No se modificó OCI Console ni se crearon recursos cloud.

Se guardaron las reglas anteriores, la configuración anterior de Caddy y el estado del contenedor en el directorio restringido:

`/var/lib/hotel-api/https-respaldo-20261204T055232Z-9273edac`

## Operación

```sh
sudo systemctl status caddy --no-pager
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy
curl --fail https://hotel-api-cr.duckdns.org/health
sudo ss -lntup
```

Conservar el dominio apuntando a la VM, el almacenamiento de Caddy y los puertos de validación accesibles para permitir renovaciones. No copiar claves privadas al repositorio ni imprimir las variables privadas del contenedor.

Se instalaron Caddy y sus dependencias; no se realizó una actualización general de Ubuntu ni se reinició Docker o la VM. No se modificó SQL Server, Firebase, Ampere, el frontend ni credenciales. No se contrataron servicios de pago y no hubo commits ni push.

Fuentes: [instalación oficial](https://caddyserver.com/docs/install#debian-ubuntu-raspbian), [HTTPS automático y renovación](https://caddyserver.com/docs/automatic-https), [encabezados del proxy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#headers).
