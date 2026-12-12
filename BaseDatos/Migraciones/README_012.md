# Migración 012: ampliación de módulos

> Estado vigente: Azure se reconfirmó en **012** mediante conexión protegida. Se incorporaron las correcciones de `f6fd9d6` sin volver a ejecutar esta migración. El resto del documento conserva las instrucciones y resultados históricos de su preparación. Ver [cierre de preparación](../../deploy/PREPARACION_FINAL_PUBLICACION.md).

Parqueo, Limpieza, Mantenimiento, Coctelería, Aprobaciones, Configuración general y Cotizaciones.

**Estado:** preparada y probada en una copia local de desarrollo (`HotelDB_Dev012`). **No se ha aplicado en Azure SQL.**

## Archivos

| Archivo | Para qué |
| --- | --- |
| `012_Ampliacion_Modulos_Hotel.sql` | La migración. Una sola transacción; si ya está la versión 12 no hace nada. |
| `Verificar_012.sql` | Solo lectura: dice OK o FALTA por cada objeto y muestra los conteos de datos. Correrlo antes y después. |
| `Reversion_012_Ampliacion_Modulos.sql` | Vuelve a las definiciones anteriores de los 4 procedimientos ampliados y quita los 2 triggers nuevos. No borra tablas ni datos. |
| `../Pruebas/Pruebas_012_Desarrollo.sql` | 116 pruebas funcionales. Se niega a correr fuera de una copia `HotelDB_Dev*` local (crea datos sintéticos). |

## Qué cambia en la base

- **Esquema nuevo `adm`:** `SolicitudAprobacion`, `InformacionHotel`, `HorarioServicio`, `PreferenciaNotificacion`.
- **Tablas nuevas en `hab`:** `EspacioParqueo`, `EstanciaParqueo`, `IncidenteParqueo`, `Limpieza`, `SolicitudMantenimiento`, `NotaMantenimiento`.
- **Tabla nueva en `coc`:** `PreparacionBar`.
- **Tablas nuevas en `res`:** `Cotizacion`, `CotizacionHabitacion`, `CotizacionServicio`.
- **Columnas nuevas con valor por defecto:**
  - `dbo.Parametro`: `Categoria`, `Sensible`, `ValorMinimo`, `ValorMaximo`.
  - `coc.CategoriaMenu`: `Area`; "Bebidas" queda como `BAR`.
  - `coc.Pedido`: `Destino` y `Ubicacion`.
- **`CK_ColaCorreo_Estado`** acepta además `OMITIDO`.
- **Procedimientos existentes ampliados:** `coc.sp_CrearPedido`, `res.sp_CancelarReserva`, `res.sp_RegistrarPago` y `hab.sp_CambiarEstadoHabitacion`. Solo reciben parámetros nuevos opcionales al final o un bloque marcado `012`, y las llamadas actuales funcionan igual.
- **Triggers nuevos:**
  - `rh.trg_Empleado_Salario`: un salario solo cambia si lo hace el Jefe General o si viene de una solicitud aprobada.
  - `dbo.trg_ColaCorreo_Preferencias`: los tipos de correo desactivados quedan `OMITIDO`.
  - `adm.trg_SolicitudAprobacion_Control`: el historial de solicitudes no se puede alterar.
- **Datos de catálogo:**
  - 7 módulos y 4 roles nuevos: PARQUEO, CAMARISTA, MANTENIMIENTO y BARTENDER.
  - Sus filas en `seg.RolModulo`.
  - Los puestos Camarista y Mantenimiento reciben su rol.
  - Se agregan los puestos "Encargado de parqueo" y "Bartender".
  - Parámetros nuevos: `PCT_CAMBIO_TARIFA_APROBACION = 15` y `DIAS_VIGENCIA_COTIZACION = 7`.
- **Permisos de `rol_api`:** `GRANT EXECUTE` sobre `adm` y `DENY SELECT/INSERT/UPDATE/DELETE` sobre `adm`. También `DENY EXECUTE` sobre los 3 procedimientos internos. No se toca ningún permiso existente.

**No cambia:**
- Valores de parámetros.
- Precios.
- Salarios.
- Pagos ni facturas.
- Usuarios ni contraseñas.
- Las 240 habitaciones.

Al final, el script compara conteos y huellas de esos datos y no confirma si alguno cambió.

**No se pusieron triggers en `hab.TipoHabitacion` ni `coc.ProductoMenu`.** El backend los guarda con EF `SaveChanges`, que usa `OUTPUT`, y SQL Server lo rechaza en tablas con triggers. La regla del 15 % la aplican el backend y `hab.sp_SolicitarCambioTarifa` / `coc.sp_SolicitarCambioPrecio`.

## Orden seguro de publicación

1. Revisar el diff y los archivos nuevos. **No hacer push todavía.**
2. Respaldo de Azure: anotar la hora exacta antes de empezar, porque la restauración a un punto en el tiempo es la recuperación total. Opcional: exportar un `.bacpac`.
3. Con una identidad administrativa (no `hotel_api_oracle`), ejecutar `Verificar_012.sql` y guardar el resultado.
4. Ejecutar la migración:

   ```powershell
   sqlcmd -S hotel-sql-progra-2026.database.windows.net -d HotelDB -G -b -I -f 65001 -i BaseDatos/Migraciones/012_Ampliacion_Modulos_Hotel.sql
   ```

   `-G` es para autenticación de Microsoft Entra; usar la que corresponda. `-b` detiene el script en el primer error.

   Sin `sqlcmd`, en SSMS: activar **Query > SQLCMD Mode** y agregar `:on error exit` como primera línea antes de pulsar F5. Así SSMS se detiene en el primer error como `-b`; sin ese modo seguiría con los lotes siguientes.

   **Intercalación:** Azure usa `SQL_Latin1_General_CP1_CI_AS` como intercalación de la base y `Modern_Spanish_CI_AS` en todas las columnas. Por eso 012 declara `COLLATE Modern_Spanish_CI_AS` en cada columna de texto nueva. Se probó sobre una copia exacta de Azure (`.bacpac` importado): 012 completa, `Verificar_012.sql` en OK, 111 pruebas de `Pruebas_012_Desarrollo.sql` sin fallos, y el backend publicado y el nuevo sin errores 500.
5. Ejecutar `Verificar_012.sql` de nuevo: todo en OK y los mismos conteos del paso 3.
6. Probar el sistema publicado. **El backend actual sigue funcionando con 012** (comprobado: 18 de 18 pruebas). Mientras no se publique el backend nuevo, hay dos diferencias intencionales:
   - Cambiar un salario sin ser el Jefe General responde 400 con el mensaje de la base.
   - Una devolución mayor al saldo a favor del cliente (o en una reservación cancelada o no presentada) responde 400.
7. Cambiar `deploy/VerificarDespliegue/esquema-minimo.txt` de 11 a 12. **Solo después del paso 5:** mientras diga 11, el CI bloquea el despliegue porque detecta la migración 012.
8. Commit y push a `Pruebas`: GitHub Actions publica el backend nuevo.
9. Comprobar los endpoints nuevos (lista en el informe de entrega) y que `/health` responda.

En el servidor, el despliegue compara la etiqueta de esquema con `/var/lib/hotel-api/cd/esquema-verificado.txt`. Ese archivo también debe actualizarse a 12 de forma administrativa, como indica `deploy/CI_CD.md`.

## Recuperación

- **Si la migración falla:** la transacción se revierte completa y la versión 12 no queda registrada. Corregir y volver a ejecutar.
- **Si el backend nuevo falla después de publicarse:** `sudo /usr/local/sbin/hotel-api-cd rollback` devuelve la versión anterior de la API, que funciona con 012.
- **Si hay que quitar el comportamiento de 012 de la base:** ejecutar `Reversion_012_Ampliacion_Modulos.sql`. Restaura los 4 procedimientos y quita los triggers, pero conserva tablas y datos nuevos, que el backend anterior ignora.
- **Deshacer todo, datos incluidos:** restaurar Azure SQL al punto en el tiempo anotado en el paso 2, como base nueva, y cambiar la conexión. Esto pierde lo registrado después de esa hora.
