-- SOLO LECTURA. Ejecutar con administración de HotelDB, después de suspender TODOS los escritores.
-- Guardar únicamente el objeto JSON resultante, sin encabezados, como drenaje.json privado.
SET NOCOUNT ON;
IF DB_NAME()<>'HotelDB' OR CONVERT(int,SERVERPROPERTY('EngineEdition'))<>5 THROW 51900,N'Destino incorrecto.',1;
IF ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','VIEW DATABASE STATE'),0)<>1 THROW 51901,N'No hay visibilidad suficiente para acreditar drenaje.',1;
DECLARE @Nonce VARCHAR(32)=NULL; -- copiar nonce administrativo de «activar/estado»; NO es una credencial
IF LEN(ISNULL(@Nonce,''))<>32 OR @Nonce COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-f]%' THROW 51902,N'Falta nonce de esta intervención.',1;
SELECT @Nonce nonce,CONVERT(varchar(33),SYSUTCDATETIME(),126)+'Z' fecha_utc,
 CONVERT(varchar(128),SERVERPROPERTY('ServerName')) servidor,DB_NAME() [base],CAST(1 AS bit) visibilidad_completa,
 (SELECT MAX(Version) FROM dbo.VersionEsquema) version_esquema,
 (SELECT COUNT(*) FROM sys.dm_exec_sessions WHERE is_user_process=1 AND session_id<>@@SPID AND database_id=DB_ID()) sesiones_ajenas,
 (SELECT COUNT(*) FROM sys.dm_exec_requests WHERE session_id<>@@SPID AND database_id=DB_ID()) solicitudes_ajenas,
 (SELECT COUNT(DISTINCT dt.transaction_id) FROM sys.dm_tran_database_transactions dt
  LEFT JOIN sys.dm_tran_session_transactions st ON st.transaction_id=dt.transaction_id
  -- Azure puede no exponer el enlace de sesión de la lectura JSON implícita.
  -- Excluir solo el ID propio; conservar cualquier otra transacción sin sesión.
  WHERE dt.database_id=DB_ID() AND dt.database_transaction_type<>3
   AND dt.transaction_id<>CURRENT_TRANSACTION_ID()
   AND (st.session_id IS NULL OR st.session_id<>@@SPID)) transacciones_ajenas
FOR JSON PATH,WITHOUT_ARRAY_WRAPPER;
