-- ACCIÓN MANUAL POSTERIOR A PUBLICAR Y VERIFICAR API Y FRONTEND COMPATIBLES.
-- No ejecuta migraciones. Los SHA son públicos; nunca introducir credenciales aquí.
-- El estado de transición debe existir desde la nueva 014 y el esquema debe ser >=018.
SET NOCOUNT ON; SET XACT_ABORT ON;
IF DB_NAME()<>N'HotelDB' THROW 50311,N'Base incorrecta.',1;
DECLARE @ShaBackend VARCHAR(40)=NULL,@ShaFrontend VARCHAR(40)=NULL,@ConfirmoPublicacionVerificada BIT=0;
-- Completar los SHA realmente publicados y confirmar solo después de revisar el plan de transición.
EXEC res.sp_ActivarPoliticaCancelacion @ShaBackend,@ShaFrontend,@ConfirmoPublicacionVerificada;
SELECT Activa,FechaActivacionUtc,ShaBackend,ShaFrontend FROM res.ActivacionPoliticaCancelacion WHERE Id=1;
