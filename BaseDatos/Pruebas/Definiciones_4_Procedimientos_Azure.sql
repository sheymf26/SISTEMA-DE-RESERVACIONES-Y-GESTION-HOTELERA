-- Solo lectura: muestra el texto actual de los 4 procedimientos que reemplaza la 012.
-- No modifica nada. Ejecutar sobre HotelDB con "Results to File" (Ctrl+Shift+F) y guardar el .rpt.
SET NOCOUNT ON;
SELECT '===== ' + v.Objeto + ' =====' + CHAR(13) + CHAR(10)
       + ISNULL(OBJECT_DEFINITION(OBJECT_ID(v.Objeto)), '(no existe)')
       + CHAR(13) + CHAR(10) + '===== FIN ' + v.Objeto + ' =====' AS Definicion
FROM (VALUES ('coc.sp_CrearPedido'), ('res.sp_CancelarReserva'),
             ('res.sp_RegistrarPago'), ('hab.sp_CambiarEstadoHabitacion')) v(Objeto);
