# 019 — Llave digital del titular y vehículo pre-registrado

Para la app de huéspedes (`frontend/hotel-cliente`). Requiere 018. Es transaccional, usa el mismo candado `HotelDB.Actualizaciones` que 018 y, si la versión 19 ya existe, no hace nada.

## Qué cambia

| Objeto | Cambio |
| --- | --- |
| `hab.VehiculoReserva` | **Nueva.** Placa (normalizada como en el parqueo), tipo, descripción opcional, quién y cuándo. Única por reservación y placa. |
| `hab.trg_Tarjeta_Validar` | Las tarjetas con código `APP-…` no cuentan en el límite de una tarjeta física por huésped; a lo sumo **una** llave de app activa por habitación (THROW 50440). El resto del trigger queda igual. |
| `hab.sp_EmitirLlaveCliente` | **Nuevo.** Solo el titular (`IdCliente = @IdUsuario`), con check-in y para una habitación de su estadía de hoy (hora de Costa Rica). Revoca la llave de app anterior de esa habitación y emite otra. Igual que `sp_EmitirTarjeta`: recibe solo el SHA-256 del token. |
| `hab.sp_RevocarLlaveCliente` | **Nuevo.** El titular desactiva su llave. Recepción sigue usando `sp_RevocarTarjeta`, que también sirve para estas. |
| `hab.sp_RegistrarVehiculoReserva` / `sp_EliminarVehiculoReserva` / `sp_ListarVehiculosReserva` | **Nuevos.** Uno por habitación activa; solo con la reservación PENDIENTE, CONFIRMADA o CHECKIN; no se quita mientras el vehículo está dentro. |
| `hab.sp_BuscarReservasParqueo` | Agrega la columna `VehiculosAnunciados` y busca también por esa placa. |
| `rol_api` | EXECUTE en los cinco procedimientos nuevos; DENY INSERT/UPDATE/DELETE sobre `hab.VehiculoReserva`. No cambia permisos de roles de empleados. |

Códigos nuevos: 50440–50449 (mapeados en `ManejadorErroresSql`). Se reutilizan 50020, 50030, 50204, 50205 y 50209.

No modifica datos existentes. Antes de empezar verifica que no haya tarjetas con prefijo `APP-` (THROW 51905).

## Publicación

`deploy/VerificarDespliegue/esquema-minimo.txt` está en **20** (019 y 020 se publican juntas): la imagen nueva de la API no arranca contra una base en 18. La base activa es la de Hetzner (SQL Server 2025 Express); Azure ya no se usa. Orden, precomprobación y recuperación: [INTEGRACION_019_020.md](INTEGRACION_019_020.md).

## Verificación hecha (LocalDB `HotelClienteApp`, copia de pruebas)

- Aplicación y segunda ejecución sin cambios.
- Llave: abre su habitación y no otra; al activarla en otro teléfono la anterior queda revocada y deja de abrir; Recepción la revoca y la app la retira.
- Con la llave activa, Recepción emite las 2 tarjetas físicas de una habitación doble y la tercera se rechaza (50046).
- Otro usuario no puede emitir la llave (50020); sin check-in (50442); código sin prefijo `APP-` (50441); no se revoca una física con el SP del cliente (50445).
- Vehículo: placa normalizada, límite por habitación (50449), dueño (50205), no se quita estando dentro (50204), búsqueda del parqueo por placa.
- `rol_api` ejecuta los procedimientos y no puede insertar en `hab.VehiculoReserva` ni actualizar `hab.TarjetaHabitacion` directamente.

```sql
SELECT Version, Nombre FROM dbo.VersionEsquema WHERE Version = 19;
SELECT name FROM sys.procedures WHERE name IN ('sp_EmitirLlaveCliente','sp_RevocarLlaveCliente',
  'sp_RegistrarVehiculoReserva','sp_EliminarVehiculoReserva','sp_ListarVehiculosReserva');
```
