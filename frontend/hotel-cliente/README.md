# App de huéspedes (hotel-cliente)

App móvil del lado del cliente: Angular 22 + Ionic 9 + Capacitor 9, con las mismas versiones y la misma forma de conectarse a la API que el panel `hotel-admin`. Es un proyecto aparte, con identificador propio `com.programacionv.hotel.cliente`.

## Qué incluye (fases 1 a 3)

| Pestaña / pantalla | Endpoints que usa |
| --- | --- |
| Inicio: búsqueda y catálogo (sin sesión) | `GET /api/catalogo/tipos-habitacion`, `GET /api/disponibilidad` |
| Reservar: habitaciones, adultos/niños, código promocional, comprobante, política | `GET /api/politicas-cancelacion/vigente`, `GET /api/mis-datos-fiscales`, `POST /api/mis-reservas` |
| Pagar (pasarela **simulada**) | `POST /api/mis-reservas/{id}/pagos` |
| Mis reservas y detalle: pagos, plan de abonos, código promocional, cancelación | `GET /api/mis-reservas`, `GET /api/mis-reservas/{id}`, `POST …/descuento`, `GET/POST …/cancelacion` |
| Pedidos: menú, carrito, destino habitación/piscina/mesa, seguimiento y cancelación | `GET /api/mis-pedidos/habitaciones`, `GET /api/menu`, `GET/POST /api/mis-pedidos`, `POST …/cancelacion` |
| Cuenta: registro, login, recuperar contraseña, perfil y foto | `/api/auth/*` (origen `APP`), `/api/perfil` |
| Facturas y datos fiscales | `GET /api/mis-facturas`, `GET …/{id}/xml`, `GET/PUT /api/mis-datos-fiscales`, `GET /api/territorio-fiscal` |
| Llave digital (solo el titular, después del check-in) | `GET /api/mis-reservas/{id}/llaves`, `POST …/llaves/{idLinea}`, `POST …/llaves/tarjetas/{idTarjeta}/revocacion` |
| Vehículo para el parqueo (uno por habitación) | `GET/POST /api/mis-reservas/{id}/vehiculos`, `DELETE …/vehiculos/{idVehiculo}` |

La llave y el vehículo requieren la migración 019 ([README_019](../../BaseDatos/Migraciones/README_019.md)). Falta: notificaciones push (migración 020).

## Llave digital

El QR contiene un token aleatorio que la API entrega una sola vez; la BD guarda su SHA-256 en `hab.TarjetaHabitacion` con código `APP-…`, y la cerradura lo valida con el mismo `POST /api/accesos/validar` de las tarjetas físicas. La app guarda el token en el teléfono y lo borra al cerrar sesión. Activarla en otro teléfono revoca la anterior; Recepción la ve en la lista de tarjetas y puede revocarla.

## Cómo llegar al hotel

Navegación dentro de la app (con la app abierta) hasta un destino fijo:

- Destino: `public/assets/ubicacion-hotel.json` (nombre, dirección, `lat`, `lng`). Hoy apunta a Calle Seis, Suerre de Jiménez (Pococí, Limón).
- Ruta e indicaciones: servidor público de OSRM (OpenStreetMap), sin clave. Se recalcula si el usuario se aleja más de 60 m de la ruta, como mucho cada 20 s.
- GPS: `@capacitor/geolocation` (en el navegador usa la geolocalización del navegador). Se apaga al salir de la pantalla o al llegar.
- Mapa: Leaflet con teselas de OpenStreetMap, sin clave ni cuenta de facturación (la atribución de OSM debe quedar visible).
- Respaldo: botones para abrir la ruta en Waze o Google Maps.
- Android: el `AndroidManifest.xml` necesita `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION` y `uses-feature android.hardware.location.gps`, y luego `npx cap sync`.

## Idiomas (español / inglés)

- El huésped cambia el idioma en **Cuenta → Idioma · Language** o con el botón ES/EN de Inicio. Se recuerda en el teléfono; la primera vez se usa el idioma del teléfono.
- `src/app/core/i18n/idioma.ts`: señal del idioma y función `t()`. En plantillas: `{{ 'Mis reservas' | t }}` o `{{ 'Habitación {n}' | t: { n } }}`.
- La clave es el texto en español: si falta una traducción se muestra en español (y en desarrollo aparece un aviso en la consola).
- `en.ts`: textos de la app. `en-servidor.ts`: mensajes de la API traducidos por su texto exacto (el mismo código 50xxx se usa con mensajes distintos en la BD), y patrones para los que traen datos variables. El backend no cambia.
- Montos y fechas siguen el idioma (es-CR / en-US); los datos de la BD (nombres de habitaciones, menú) se muestran como están.
- `npm run i18n:revisar` lista los textos que todavía no tienen inglés.

## Pago simulado

No hay cobro real. La API valida la tarjeta (Luhn, marca, vencimiento, CVV) y registra el pago con `res.sp_RegistrarPago`. En `res.Pago` solo queda la referencia `SIM VISA *4242 AUT-XXXXXX`: nunca el número completo ni el CVV.

- `4242 4242 4242 4242` (Visa) o `5555 5555 5555 4444` (Mastercard): aprobada.
- `4000 0000 0000 0002`: el banco la rechaza.
- Mientras falte anticipo, el pago debe cubrirlo completo (`ANTICIPO`); con eso el trigger confirma la reserva. Después se puede pagar todo (`PAGO_FINAL`) o un abono (`ABONO`, con el mínimo de `PCT_ABONO_MINIMO`).

## Ejecutar en el navegador

```powershell
npm ci
npm start
```

Abre `http://localhost:8100`. `/api` pasa por `proxy.conf.json` a la API local (`https://localhost:7246`), así que no hace falta CORS en desarrollo.

## Android

Capacitor CLI 9 necesita **Node 24** (en esta PC está Node 22, que sí alcanza para compilar y probar la web). Con Node 24:

```powershell
npx cap add android
npm run android:sync
```

Antes de instalarla en un teléfono:

- `public/assets/configuracion-publica.json` debe apuntar a la API pública HTTPS (ya apunta a la de Oracle).
- En la API, `Cors:OrigenesProduccion` debe incluir el origen del WebView de Capacitor, `https://localhost`. Hoy solo incluye el panel web.
- Opcional: `Recuperacion:UrlRestablecerApp` con la dirección donde se publique esta app como web. Si falta, el correo usa la pantalla web del panel, que también restablece la contraseña de un cliente.

## Pruebas

```powershell
npm test
npm run build
```
