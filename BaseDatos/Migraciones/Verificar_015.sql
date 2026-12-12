-- Solo lectura: utilizable antes o después de aplicar 015. No incluye fixtures ni modifica datos.
SET NOCOUNT ON;
SELECT Version,Nombre FROM dbo.VersionEsquema WHERE Version BETWEEN 12 AND 15 ORDER BY Version;
SELECT x.Nombre,IIF(OBJECT_ID(x.Nombre) IS NULL,'FALTA','OK') AS Resultado
FROM (VALUES('fac.ProvinciaFiscal'),('fac.CantonFiscal'),('fac.DistritoFiscal'),('fac.PerfilFiscalVersion'),
    ('fac.PerfilFiscalCliente'),('fac.PreferenciaFacturaReserva'),('fac.DatosComprobante'),('fac.vPerfilFiscal'),
    ('fac.sp_GuardarPerfilFiscal'),('fac.sp_GuardarPreferenciaReserva'),('fac.sp_DatosComprobante'),
    ('fac.sp_ListarSimulacionesPendientes'),('fac.sp_ModalidadesFacturas')) x(Nombre);
SELECT COUNT_BIG(*) AS Habitaciones FROM hab.Habitacion;
SELECT TYPE_NAME(user_type_id) AS TipoNombreReceptor,max_length AS LongitudBytes
FROM sys.columns WHERE object_id=OBJECT_ID('fac.Factura') AND name='ReceptorNombre';
SELECT name,filter_definition FROM sys.indexes WHERE object_id=OBJECT_ID('fac.Factura')
    AND name IN('UX_Factura_ReservaVigente','UX_Factura_NC');
IF OBJECT_ID('fac.PerfilFiscalVersion','U') IS NOT NULL
EXEC sys.sp_executesql N'
    SELECT (SELECT COUNT(*) FROM fac.ProvinciaFiscal) AS Provincias,
           (SELECT COUNT(*) FROM fac.CantonFiscal) AS Cantones,(SELECT COUNT(*) FROM fac.DistritoFiscal) AS Distritos;
    SELECT COUNT(*) AS PerfilesActualesInconsistentes FROM fac.PerfilFiscalCliente a
    JOIN fac.PerfilFiscalVersion v ON v.IdPerfilFiscal=a.IdPerfilFiscal WHERE v.IdCliente<>a.IdCliente;
    SELECT COUNT(*) AS PreferenciasInconsistentes FROM fac.PreferenciaFacturaReserva p
    JOIN res.Reserva r ON r.IdReserva=p.IdReserva JOIN fac.PerfilFiscalVersion v ON v.IdPerfilFiscal=p.IdPerfilFiscal
    WHERE v.IdCliente<>r.IdCliente;
    SELECT COUNT(*) AS ReceptoresInconsistentes FROM fac.DatosComprobante d JOIN fac.Factura f ON f.IdFactura=d.IdFactura
    JOIN fac.PerfilFiscalVersion v ON v.IdPerfilFiscal=d.IdPerfilFiscal WHERE v.IdCliente<>f.IdCliente;
    SELECT name AS RestriccionNoValidada FROM sys.foreign_keys
    WHERE parent_object_id IN(OBJECT_ID(''fac.PerfilFiscalVersion''),OBJECT_ID(''fac.PerfilFiscalCliente''),
        OBJECT_ID(''fac.PreferenciaFacturaReserva''),OBJECT_ID(''fac.DatosComprobante'')) AND (is_disabled=1 OR is_not_trusted=1);';
