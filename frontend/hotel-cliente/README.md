# App de huéspedes (hotel-cliente)

App móvil del lado del cliente: Angular 22 + Ionic 9 + Capacitor 9, con las mismas versiones y la misma forma de conectarse a la API que el panel `hotel-admin`. Es un proyecto aparte, con identificador propio `com.programacionv.hotel.cliente`.

## Qué incluye (fases 1 y 2)

| Pestaña / pantalla | Endpoints que usa |
| --- | --- |
| Inicio: búsqueda y catálogo (sin sesión) | `GET /api/catalogo/tipos-habitacion`, `GET /api/disponibilidad` |
| Reservar: habitaciones, adultos/niños, código promocional, comprobante, política | `GET /api/politicas-cancelacion/vigente`, `GET /api/mis-datos-fiscales`, `POST /api/mis-reservas` |
| Pagar (pasarela **simulada**) | `POST /api/mis-reservas/{id}/pagos` |
| Mis reservas y detalle: pagos, plan de abonos, código promocional, cancelación | `GET /api/mis-reservas`, `GET /api/mis-reservas/{id}`, `POST …/descuento`, `GET/POST …/cancelacion` |
| Pedidos: menú, carrito, destino habitación/piscina/mesa, seguimiento y cancelación | `GET /api/mis-pedidos/habitaciones`, `GET /api/menu`, `GET/POST /api/mis-pedidos`, `POST …/cancelacion` |
| Cuenta: registro, login, recuperar contraseña, perfil y foto | `/api/auth/*` (origen `APP`), `/api/perfil` |
| Facturas y datos fiscales | `GET /api/mis-facturas`, `GET …/{id}/xml`, `GET/PUT /api/mis-datos-fiscales`, `GET /api/territorio-fiscal` |

Fuera de esta entrega: la llave digital y el pre-registro del vehículo (migración 019) y las notificaciones push (migración 020).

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
