/* 015 — Perfiles fiscales versionados y factura normal/electrónica simulada.
   PREPARADA LOCALMENTE. No aplicar en Azure hasta coordinar la publicación.
   Requiere 014; sqlcmd -b -I -f 65001, una sola conexión y recuperación verificada.
   No cambia registros originales. El catálogo público se incluye sin dependencias de red. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME() <> N'HotelDB' THROW 51500, N'Base no reconocida.', 1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51501, N'Falta el historial de versiones.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version=15)
BEGIN
    PRINT N'015 ya aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version=14) THROW 51502, N'Aplique primero 014.', 1;
BEGIN TRANSACTION;
DECLARE @Bloqueo INT;
EXEC @Bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones', @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=10000;
IF @Bloqueo<0 THROW 51503, N'Otra actualización está en curso.', 1;
SELECT (SELECT COUNT_BIG(*) FROM fac.Factura) Facturas, (SELECT COUNT_BIG(*) FROM res.Reserva) Reservas,
       (SELECT COUNT_BIG(*) FROM res.Pago) Pagos, (SELECT COUNT_BIG(*) FROM hab.Habitacion) Habitaciones INTO #Control015;
CREATE TABLE fac.ProvinciaFiscal(Codigo CHAR(1) NOT NULL CONSTRAINT PK_ProvinciaFiscal PRIMARY KEY, Nombre NVARCHAR(80) NOT NULL);
CREATE TABLE fac.CantonFiscal(Codigo CHAR(3) NOT NULL CONSTRAINT PK_CantonFiscal PRIMARY KEY, Provincia CHAR(1) NOT NULL
    CONSTRAINT FK_CantonFiscal_Provincia REFERENCES fac.ProvinciaFiscal(Codigo), Nombre NVARCHAR(80) NOT NULL,
    CONSTRAINT CK_CantonFiscal_Codigo CHECK(LEFT(Codigo,1)=Provincia));
CREATE TABLE fac.DistritoFiscal(Codigo CHAR(5) NOT NULL CONSTRAINT PK_DistritoFiscal PRIMARY KEY, Canton CHAR(3) NOT NULL
    CONSTRAINT FK_DistritoFiscal_Canton REFERENCES fac.CantonFiscal(Codigo), Nombre NVARCHAR(80) NOT NULL,
    CONSTRAINT CK_DistritoFiscal_Codigo CHECK(LEFT(Codigo,3)=Canton));
INSERT fac.ProvinciaFiscal(Codigo,Nombre) VALUES
(N'1',N'San José'),
(N'2',N'Alajuela'),
(N'3',N'Cartago'),
(N'4',N'Heredia'),
(N'5',N'Guanacaste'),
(N'6',N'Puntarenas'),
(N'7',N'Limón');
INSERT fac.CantonFiscal(Codigo,Provincia,Nombre) VALUES
(N'101',N'1',N'San José'),
(N'102',N'1',N'Escazú'),
(N'103',N'1',N'Desamparados'),
(N'104',N'1',N'Puriscal'),
(N'105',N'1',N'Tarrazú'),
(N'106',N'1',N'Aserrí'),
(N'107',N'1',N'Mora'),
(N'108',N'1',N'Goicoechea'),
(N'109',N'1',N'Santa Ana'),
(N'110',N'1',N'Alajuelita'),
(N'111',N'1',N'Vázquez de Coronado'),
(N'112',N'1',N'Acosta'),
(N'113',N'1',N'Tibás'),
(N'114',N'1',N'Moravia'),
(N'115',N'1',N'Montes de Oca'),
(N'116',N'1',N'Turrubares'),
(N'117',N'1',N'Dota'),
(N'118',N'1',N'Curridabat'),
(N'119',N'1',N'Pérez Zeledón'),
(N'120',N'1',N'León Cortés Castro'),
(N'201',N'2',N'Alajuela'),
(N'202',N'2',N'San Ramón'),
(N'203',N'2',N'Grecia'),
(N'204',N'2',N'San Mateo'),
(N'205',N'2',N'Atenas'),
(N'206',N'2',N'Naranjo'),
(N'207',N'2',N'Palmares'),
(N'208',N'2',N'Poás'),
(N'209',N'2',N'Orotina'),
(N'210',N'2',N'San Carlos'),
(N'211',N'2',N'Zarcero'),
(N'212',N'2',N'Sarchí'),
(N'213',N'2',N'Upala'),
(N'214',N'2',N'Los Chiles'),
(N'215',N'2',N'Guatuso'),
(N'216',N'2',N'Río Cuarto'),
(N'301',N'3',N'Cartago'),
(N'302',N'3',N'Paraíso'),
(N'303',N'3',N'La Unión'),
(N'304',N'3',N'Jiménez'),
(N'305',N'3',N'Turrialba'),
(N'306',N'3',N'Alvarado'),
(N'307',N'3',N'Oreamuno'),
(N'308',N'3',N'El Guarco'),
(N'401',N'4',N'Heredia'),
(N'402',N'4',N'Barva'),
(N'403',N'4',N'Santo Domingo'),
(N'404',N'4',N'Santa Bárbara'),
(N'405',N'4',N'San Rafael'),
(N'406',N'4',N'San Isidro'),
(N'407',N'4',N'Belén'),
(N'408',N'4',N'Flores'),
(N'409',N'4',N'San Pablo'),
(N'410',N'4',N'Sarapiquí'),
(N'501',N'5',N'Liberia'),
(N'502',N'5',N'Nicoya'),
(N'503',N'5',N'Santa Cruz'),
(N'504',N'5',N'Bagaces'),
(N'505',N'5',N'Carrillo'),
(N'506',N'5',N'Cañas'),
(N'507',N'5',N'Abangares'),
(N'508',N'5',N'Tilarán'),
(N'509',N'5',N'Nandayure'),
(N'510',N'5',N'La Cruz'),
(N'511',N'5',N'Hojancha'),
(N'601',N'6',N'Puntarenas'),
(N'602',N'6',N'Esparza'),
(N'603',N'6',N'Buenos Aires'),
(N'604',N'6',N'Montes de Oro'),
(N'605',N'6',N'Osa'),
(N'606',N'6',N'Quepos'),
(N'607',N'6',N'Golfito'),
(N'608',N'6',N'Coto Brus'),
(N'609',N'6',N'Parrita'),
(N'610',N'6',N'Corredores'),
(N'611',N'6',N'Garabito'),
(N'612',N'6',N'Monteverde'),
(N'613',N'6',N'Puerto Jiménez'),
(N'701',N'7',N'Limón'),
(N'702',N'7',N'Pococí'),
(N'703',N'7',N'Siquirres'),
(N'704',N'7',N'Talamanca'),
(N'705',N'7',N'Matina'),
(N'706',N'7',N'Guácimo');
INSERT fac.DistritoFiscal(Codigo,Canton,Nombre) VALUES
(N'10101',N'101',N'Carmen'),
(N'10102',N'101',N'Merced'),
(N'10103',N'101',N'Hospital'),
(N'10104',N'101',N'Catedral'),
(N'10105',N'101',N'Zapote'),
(N'10106',N'101',N'San Francisco de Dos Ríos'),
(N'10107',N'101',N'Uruca'),
(N'10108',N'101',N'Mata Redonda'),
(N'10109',N'101',N'Pavas'),
(N'10110',N'101',N'Hatillo'),
(N'10111',N'101',N'San Sebastián'),
(N'10201',N'102',N'Escazú'),
(N'10202',N'102',N'San Antonio'),
(N'10203',N'102',N'San Rafael'),
(N'10301',N'103',N'Desamparados'),
(N'10302',N'103',N'San Miguel'),
(N'10303',N'103',N'San Juan de Dios'),
(N'10304',N'103',N'San Rafael Arriba'),
(N'10305',N'103',N'San Antonio'),
(N'10306',N'103',N'Frailes'),
(N'10307',N'103',N'Patarrá'),
(N'10308',N'103',N'San Cristobal'),
(N'10309',N'103',N'Rosario'),
(N'10310',N'103',N'Damas'),
(N'10311',N'103',N'San Rafael Abajo'),
(N'10312',N'103',N'Gravilias'),
(N'10313',N'103',N'Los Guido'),
(N'10401',N'104',N'Santiago'),
(N'10402',N'104',N'Mercedes Sur'),
(N'10403',N'104',N'Barbacoas'),
(N'10404',N'104',N'Grifo Alto'),
(N'10405',N'104',N'San Rafael'),
(N'10406',N'104',N'Candelarita'),
(N'10407',N'104',N'Desamparaditos'),
(N'10408',N'104',N'San Antonio'),
(N'10409',N'104',N'Chires'),
(N'10501',N'105',N'San Marcos'),
(N'10502',N'105',N'San Lorenzo'),
(N'10503',N'105',N'San Carlos'),
(N'10601',N'106',N'Aserrí'),
(N'10602',N'106',N'Tarbaca'),
(N'10603',N'106',N'Vuelta de Jorco'),
(N'10604',N'106',N'San Gabriel'),
(N'10605',N'106',N'Legua'),
(N'10606',N'106',N'Monterrey'),
(N'10607',N'106',N'Salitrillos'),
(N'10701',N'107',N'Colón'),
(N'10702',N'107',N'Guayabo'),
(N'10703',N'107',N'Tabarcia'),
(N'10704',N'107',N'Piedras Negras'),
(N'10705',N'107',N'Picagres'),
(N'10706',N'107',N'Jaris'),
(N'10707',N'107',N'Quitirrisí'),
(N'10801',N'108',N'Guadalupe'),
(N'10802',N'108',N'San Francisco'),
(N'10803',N'108',N'Calle Blancos'),
(N'10804',N'108',N'Mata de Plátano'),
(N'10805',N'108',N'Ipís'),
(N'10806',N'108',N'Rancho Redondo'),
(N'10807',N'108',N'Purral'),
(N'10901',N'109',N'Santa Ana'),
(N'10902',N'109',N'Salitral'),
(N'10903',N'109',N'Pozos'),
(N'10904',N'109',N'Uruca'),
(N'10905',N'109',N'Piedades'),
(N'10906',N'109',N'Brasil'),
(N'11001',N'110',N'Alajuelita'),
(N'11002',N'110',N'San Josecito'),
(N'11003',N'110',N'San Antonio'),
(N'11004',N'110',N'Concepción'),
(N'11005',N'110',N'San Felipe'),
(N'11101',N'111',N'San Isidro'),
(N'11102',N'111',N'San Rafael'),
(N'11103',N'111',N'Dulce Nombre de Jesús'),
(N'11104',N'111',N'Patalillo'),
(N'11105',N'111',N'Cascajal'),
(N'11201',N'112',N'San Ignacio'),
(N'11202',N'112',N'Guaitil'),
(N'11203',N'112',N'Palmichal'),
(N'11204',N'112',N'Cangrejal'),
(N'11205',N'112',N'Sabanillas'),
(N'11301',N'113',N'San Juan'),
(N'11302',N'113',N'Cinco Esquinas'),
(N'11303',N'113',N'Anselmo Llorente'),
(N'11304',N'113',N'León XIII'),
(N'11305',N'113',N'Colima'),
(N'11401',N'114',N'San Vicente'),
(N'11402',N'114',N'San Jerónimo'),
(N'11403',N'114',N'La Trinidad'),
(N'11501',N'115',N'San Pedro'),
(N'11502',N'115',N'Sabanilla'),
(N'11503',N'115',N'Mercedes'),
(N'11504',N'115',N'San Rafael'),
(N'11601',N'116',N'San Pablo'),
(N'11602',N'116',N'San Pedro'),
(N'11603',N'116',N'San Juan de Mata'),
(N'11604',N'116',N'San Luis'),
(N'11605',N'116',N'Carara'),
(N'11701',N'117',N'Santa María'),
(N'11702',N'117',N'Jardín'),
(N'11703',N'117',N'Copey'),
(N'11801',N'118',N'Curridabat'),
(N'11802',N'118',N'Granadilla'),
(N'11803',N'118',N'Sánchez'),
(N'11804',N'118',N'Tirrases'),
(N'11901',N'119',N'San Isidro de El General'),
(N'11902',N'119',N'El General'),
(N'11903',N'119',N'Daniel Flores'),
(N'11904',N'119',N'Rivas'),
(N'11905',N'119',N'San Pedro'),
(N'11906',N'119',N'Platanares'),
(N'11907',N'119',N'Pejivalle'),
(N'11908',N'119',N'Cajón'),
(N'11909',N'119',N'Barú'),
(N'11910',N'119',N'Río Nuevo'),
(N'11911',N'119',N'Páramo'),
(N'11912',N'119',N'La Amistad'),
(N'12001',N'120',N'San Pablo'),
(N'12002',N'120',N'San Andrés'),
(N'12003',N'120',N'Llano Bonito'),
(N'12004',N'120',N'San Isidro'),
(N'12005',N'120',N'Santa Cruz'),
(N'12006',N'120',N'San Antonio'),
(N'20101',N'201',N'Alajuela'),
(N'20102',N'201',N'San José'),
(N'20103',N'201',N'Carrizal'),
(N'20104',N'201',N'San Antonio'),
(N'20105',N'201',N'Guácima'),
(N'20106',N'201',N'San Isidro'),
(N'20107',N'201',N'Sabanilla'),
(N'20108',N'201',N'San Rafael'),
(N'20109',N'201',N'Río Segundo'),
(N'20110',N'201',N'Desamparados'),
(N'20111',N'201',N'Turrúcares'),
(N'20112',N'201',N'Tambor'),
(N'20113',N'201',N'Garita'),
(N'20114',N'201',N'Sarapiquí'),
(N'20201',N'202',N'San Ramón'),
(N'20202',N'202',N'Santiago'),
(N'20203',N'202',N'San Juan'),
(N'20204',N'202',N'Piedades Norte'),
(N'20205',N'202',N'Piedades Sur'),
(N'20206',N'202',N'San Rafael'),
(N'20207',N'202',N'San Isidro'),
(N'20208',N'202',N'Ángeles'),
(N'20209',N'202',N'Alfaro'),
(N'20210',N'202',N'Volio'),
(N'20211',N'202',N'Concepción'),
(N'20212',N'202',N'Zapotal'),
(N'20213',N'202',N'Peñas Blancas'),
(N'20214',N'202',N'San Lorenzo'),
(N'20301',N'203',N'Grecia'),
(N'20302',N'203',N'San Isidro'),
(N'20303',N'203',N'San José'),
(N'20304',N'203',N'San Roque'),
(N'20305',N'203',N'Tacares'),
(N'20307',N'203',N'Puente de Piedra'),
(N'20308',N'203',N'Bolivar'),
(N'20401',N'204',N'San Mateo'),
(N'20402',N'204',N'Desmonte'),
(N'20403',N'204',N'Jesús María'),
(N'20404',N'204',N'Labrador'),
(N'20501',N'205',N'Atenas'),
(N'20502',N'205',N'Jesús'),
(N'20503',N'205',N'Mercedes'),
(N'20504',N'205',N'San Isidro'),
(N'20505',N'205',N'Concepción'),
(N'20506',N'205',N'San José'),
(N'20507',N'205',N'Santa Eulalia'),
(N'20508',N'205',N'Escobal'),
(N'20601',N'206',N'Naranjo'),
(N'20602',N'206',N'San Miguel'),
(N'20603',N'206',N'San José'),
(N'20604',N'206',N'Cirrí Sur'),
(N'20605',N'206',N'San Jerónimo'),
(N'20606',N'206',N'San Juan'),
(N'20607',N'206',N'El Rosario'),
(N'20608',N'206',N'Palmitos'),
(N'20701',N'207',N'Palmares'),
(N'20702',N'207',N'Zaragoza'),
(N'20703',N'207',N'Buenos Aires'),
(N'20704',N'207',N'Santiago'),
(N'20705',N'207',N'Candelaria'),
(N'20706',N'207',N'Esquipulas'),
(N'20707',N'207',N'La Granja'),
(N'20801',N'208',N'San Pedro'),
(N'20802',N'208',N'San Juan'),
(N'20803',N'208',N'San Rafael'),
(N'20804',N'208',N'Carrillos'),
(N'20805',N'208',N'Sabana Redonda'),
(N'20901',N'209',N'Orotina'),
(N'20902',N'209',N'El Mastate'),
(N'20903',N'209',N'Hacienda Vieja'),
(N'20904',N'209',N'Coyolar'),
(N'20905',N'209',N'La Ceiba'),
(N'21001',N'210',N'Quesada'),
(N'21002',N'210',N'Florencia'),
(N'21003',N'210',N'Buenavista'),
(N'21004',N'210',N'Aguas Zarcas'),
(N'21005',N'210',N'Venecia'),
(N'21006',N'210',N'Pital'),
(N'21007',N'210',N'La Fortuna'),
(N'21008',N'210',N'La Tigra'),
(N'21009',N'210',N'La Palmera'),
(N'21010',N'210',N'Venado'),
(N'21011',N'210',N'Cutris'),
(N'21012',N'210',N'Monterrey'),
(N'21013',N'210',N'Pocosol'),
(N'21101',N'211',N'Zarcero'),
(N'21102',N'211',N'Laguna'),
(N'21103',N'211',N'Tapesco'),
(N'21104',N'211',N'Guadalupe'),
(N'21105',N'211',N'Palmira'),
(N'21106',N'211',N'Zapote'),
(N'21107',N'211',N'Brisas'),
(N'21201',N'212',N'Sarchí Norte'),
(N'21202',N'212',N'Sarchí Sur'),
(N'21203',N'212',N'Toro Amarillo'),
(N'21204',N'212',N'San Pedro'),
(N'21205',N'212',N'Rodríguez'),
(N'21301',N'213',N'Upala'),
(N'21302',N'213',N'Aguas Claras'),
(N'21303',N'213',N'San José O Pizote'),
(N'21304',N'213',N'Bijagua'),
(N'21305',N'213',N'Delicias'),
(N'21306',N'213',N'Dos Ríos'),
(N'21307',N'213',N'Yolillal'),
(N'21308',N'213',N'Canalete'),
(N'21401',N'214',N'Los Chiles'),
(N'21402',N'214',N'Caño Negro'),
(N'21403',N'214',N'El Amparo'),
(N'21404',N'214',N'San Jorge'),
(N'21501',N'215',N'San Rafael'),
(N'21502',N'215',N'Buenavista'),
(N'21503',N'215',N'Cote'),
(N'21504',N'215',N'Katira'),
(N'21601',N'216',N'Río Cuarto'),
(N'21602',N'216',N'Santa Rita'),
(N'21603',N'216',N'Santa Isabel'),
(N'30101',N'301',N'Oriental'),
(N'30102',N'301',N'Occidental'),
(N'30103',N'301',N'Carmen'),
(N'30104',N'301',N'San Nicolás'),
(N'30105',N'301',N'Aguacaliente o San Francisco'),
(N'30106',N'301',N'Guadalupe o Arenilla'),
(N'30107',N'301',N'Corralillo'),
(N'30108',N'301',N'Tierra Blanca'),
(N'30109',N'301',N'Dulce Nombre'),
(N'30110',N'301',N'Llano Grande'),
(N'30111',N'301',N'Quebradilla'),
(N'30201',N'302',N'Paraíso'),
(N'30202',N'302',N'Santiago'),
(N'30203',N'302',N'Orosi'),
(N'30204',N'302',N'Cachí'),
(N'30205',N'302',N'Llanos de Santa Lucía'),
(N'30206',N'302',N'Birrisito'),
(N'30301',N'303',N'Tres Ríos'),
(N'30302',N'303',N'San Diego'),
(N'30303',N'303',N'San Juan'),
(N'30304',N'303',N'San Rafael'),
(N'30305',N'303',N'Concepción'),
(N'30306',N'303',N'Dulce Nombre'),
(N'30307',N'303',N'San Ramón'),
(N'30308',N'303',N'Río Azul'),
(N'30401',N'304',N'Juan Viñas'),
(N'30402',N'304',N'Tucurrique'),
(N'30403',N'304',N'Pejibaye'),
(N'30404',N'304',N'La Victoria'),
(N'30501',N'305',N'Turrialba'),
(N'30502',N'305',N'La Suiza'),
(N'30503',N'305',N'Peralta'),
(N'30504',N'305',N'Santa Cruz'),
(N'30505',N'305',N'Santa Teresita'),
(N'30506',N'305',N'Pavones'),
(N'30507',N'305',N'Tuis'),
(N'30508',N'305',N'Tayutic'),
(N'30509',N'305',N'Santa Rosa'),
(N'30510',N'305',N'Tres Equis'),
(N'30511',N'305',N'La Isabel'),
(N'30512',N'305',N'Chirripó'),
(N'30601',N'306',N'Pacayas'),
(N'30602',N'306',N'Cervantes'),
(N'30603',N'306',N'Capellades'),
(N'30701',N'307',N'San Rafael'),
(N'30702',N'307',N'Cot'),
(N'30703',N'307',N'Potrero Cerrado'),
(N'30704',N'307',N'Cipreses'),
(N'30705',N'307',N'Santa Rosa'),
(N'30801',N'308',N'El Tejar'),
(N'30802',N'308',N'San Isidro'),
(N'30803',N'308',N'Tobosi'),
(N'30804',N'308',N'Patio de Agua'),
(N'40101',N'401',N'Heredia'),
(N'40102',N'401',N'Mercedes'),
(N'40103',N'401',N'San Francisco'),
(N'40104',N'401',N'Ulloa'),
(N'40105',N'401',N'Varablanca'),
(N'40201',N'402',N'Barva'),
(N'40202',N'402',N'San Pedro'),
(N'40203',N'402',N'San Pablo'),
(N'40204',N'402',N'San Roque'),
(N'40205',N'402',N'Santa Lucía'),
(N'40206',N'402',N'San José de la Montaña'),
(N'40207',N'402',N'Puente Salas'),
(N'40301',N'403',N'Santo Domingo'),
(N'40302',N'403',N'San Vicente'),
(N'40303',N'403',N'San Miguel'),
(N'40304',N'403',N'Paracito'),
(N'40305',N'403',N'Santo Tomás'),
(N'40306',N'403',N'Santa Rosa'),
(N'40307',N'403',N'Tures'),
(N'40308',N'403',N'Pará'),
(N'40401',N'404',N'Santa Bárbara'),
(N'40402',N'404',N'San Pedro'),
(N'40403',N'404',N'San Juan'),
(N'40404',N'404',N'Jesús'),
(N'40405',N'404',N'Santo Domingo'),
(N'40406',N'404',N'Purabá'),
(N'40501',N'405',N'San Rafael'),
(N'40502',N'405',N'San Josecito'),
(N'40503',N'405',N'Santiago'),
(N'40504',N'405',N'Ángeles'),
(N'40505',N'405',N'Concepción'),
(N'40601',N'406',N'San Isidro'),
(N'40602',N'406',N'San José'),
(N'40603',N'406',N'Concepción'),
(N'40604',N'406',N'San Francisco'),
(N'40701',N'407',N'San Antonio'),
(N'40702',N'407',N'La Ribera'),
(N'40703',N'407',N'La Asunción'),
(N'40801',N'408',N'San Joaquín'),
(N'40802',N'408',N'Barrantes'),
(N'40803',N'408',N'Llorente'),
(N'40901',N'409',N'San Pablo'),
(N'40902',N'409',N'Rincón de Sabanilla'),
(N'41001',N'410',N'Puerto Viejo'),
(N'41002',N'410',N'La Virgen'),
(N'41003',N'410',N'Las Horquetas'),
(N'41004',N'410',N'Llanuras del Gaspar'),
(N'41005',N'410',N'Cureña'),
(N'50101',N'501',N'Liberia'),
(N'50102',N'501',N'Cañas Dulces'),
(N'50103',N'501',N'Mayorga'),
(N'50104',N'501',N'Nacascolo'),
(N'50105',N'501',N'Curubandé'),
(N'50201',N'502',N'Nicoya'),
(N'50202',N'502',N'Mansión'),
(N'50203',N'502',N'San Antonio'),
(N'50204',N'502',N'Quebrada Honda'),
(N'50205',N'502',N'Sámara'),
(N'50206',N'502',N'Nosara'),
(N'50207',N'502',N'Belén de Nosarita'),
(N'50301',N'503',N'Santa Cruz'),
(N'50302',N'503',N'Bolsón'),
(N'50303',N'503',N'Veintisiete de Abril'),
(N'50304',N'503',N'Tempate'),
(N'50305',N'503',N'Cartagena'),
(N'50306',N'503',N'Cuajiniquil'),
(N'50307',N'503',N'Diriá'),
(N'50308',N'503',N'Cabo Velas'),
(N'50309',N'503',N'Tamarindo'),
(N'50401',N'504',N'Bagaces'),
(N'50402',N'504',N'La Fortuna'),
(N'50403',N'504',N'Mogote'),
(N'50404',N'504',N'Río Naranjo'),
(N'50405',N'504',N'Pijije'),
(N'50501',N'505',N'Filadelfia'),
(N'50502',N'505',N'Palmira'),
(N'50503',N'505',N'Sardinal'),
(N'50504',N'505',N'Belén'),
(N'50601',N'506',N'Cañas'),
(N'50602',N'506',N'Palmira'),
(N'50603',N'506',N'San Miguel'),
(N'50604',N'506',N'Bebedero'),
(N'50605',N'506',N'Porozal'),
(N'50701',N'507',N'Las Juntas'),
(N'50702',N'507',N'Sierra'),
(N'50703',N'507',N'San Juan'),
(N'50704',N'507',N'Colorado'),
(N'50801',N'508',N'Tilarán'),
(N'50802',N'508',N'Quebrada Grande'),
(N'50803',N'508',N'Tronadora'),
(N'50804',N'508',N'Santa Rosa'),
(N'50805',N'508',N'Líbano'),
(N'50806',N'508',N'Tierras Morenas'),
(N'50807',N'508',N'Arenal'),
(N'50808',N'508',N'Cabeceras'),
(N'50901',N'509',N'Carmona'),
(N'50902',N'509',N'Santa Rita'),
(N'50903',N'509',N'Zapotal'),
(N'50904',N'509',N'San Pablo'),
(N'50905',N'509',N'Porvenir'),
(N'50906',N'509',N'Bejuco'),
(N'51001',N'510',N'La Cruz'),
(N'51002',N'510',N'Santa Cecilia'),
(N'51003',N'510',N'La Garita'),
(N'51004',N'510',N'Santa Elena'),
(N'51101',N'511',N'Hojancha'),
(N'51102',N'511',N'Monte Romo'),
(N'51103',N'511',N'Puerto Carrillo'),
(N'51104',N'511',N'Huacas'),
(N'51105',N'511',N'Matambú'),
(N'60101',N'601',N'Puntarenas'),
(N'60102',N'601',N'Pitahaya'),
(N'60103',N'601',N'Chomes'),
(N'60104',N'601',N'Lepanto'),
(N'60105',N'601',N'Paquera'),
(N'60106',N'601',N'Manzanillo'),
(N'60107',N'601',N'Guacimal'),
(N'60108',N'601',N'Barranca'),
(N'60110',N'601',N'Isla del Coco'),
(N'60111',N'601',N'Cóbano'),
(N'60112',N'601',N'Chacarita'),
(N'60113',N'601',N'Chira'),
(N'60114',N'601',N'Acapulco'),
(N'60115',N'601',N'El Roble'),
(N'60116',N'601',N'Arancibia'),
(N'60201',N'602',N'Espíritu Santo'),
(N'60202',N'602',N'San Juan Grande'),
(N'60203',N'602',N'Macacona'),
(N'60204',N'602',N'San Rafael'),
(N'60205',N'602',N'San Jerónimo'),
(N'60206',N'602',N'Caldera'),
(N'60301',N'603',N'Buenos Aires'),
(N'60302',N'603',N'Volcán'),
(N'60303',N'603',N'Potrero Grande'),
(N'60304',N'603',N'Boruca'),
(N'60305',N'603',N'Pilas'),
(N'60306',N'603',N'Colinas'),
(N'60307',N'603',N'Chánguena'),
(N'60308',N'603',N'Biolley'),
(N'60309',N'603',N'Brunka'),
(N'60310',N'603',N'Cabagra'),
(N'60401',N'604',N'Miramar'),
(N'60402',N'604',N'La Unión'),
(N'60403',N'604',N'San Isidro'),
(N'60501',N'605',N'Puerto Cortés'),
(N'60502',N'605',N'Palmar'),
(N'60503',N'605',N'Sierpe'),
(N'60504',N'605',N'Bahía Ballena'),
(N'60505',N'605',N'Piedras Blancas'),
(N'60506',N'605',N'Bahía Drake'),
(N'60601',N'606',N'Quepos'),
(N'60602',N'606',N'Savegre'),
(N'60603',N'606',N'Naranjito'),
(N'60701',N'607',N'Golfito'),
(N'60703',N'607',N'Guaycará'),
(N'60704',N'607',N'Pavón'),
(N'60801',N'608',N'San Vito'),
(N'60802',N'608',N'Sabalito'),
(N'60803',N'608',N'Aguabuena'),
(N'60804',N'608',N'Limoncito'),
(N'60805',N'608',N'Pittier'),
(N'60806',N'608',N'Gutiérrez Braun'),
(N'60901',N'609',N'Parrita'),
(N'61001',N'610',N'Corredor'),
(N'61002',N'610',N'La Cuesta'),
(N'61003',N'610',N'Canoas'),
(N'61004',N'610',N'Laurel'),
(N'61101',N'611',N'Jacó'),
(N'61102',N'611',N'Tárcoles'),
(N'61103',N'611',N'Lagunillas'),
(N'61201',N'612',N'Monteverde'),
(N'61301',N'613',N'Puerto Jiménez'),
(N'70101',N'701',N'Limón'),
(N'70102',N'701',N'Valle La Estrella'),
(N'70103',N'701',N'Río Blanco'),
(N'70104',N'701',N'Matama'),
(N'70201',N'702',N'Guápiles'),
(N'70202',N'702',N'Jiménez'),
(N'70203',N'702',N'Rita'),
(N'70204',N'702',N'Roxana'),
(N'70205',N'702',N'Cariari'),
(N'70206',N'702',N'Colorado'),
(N'70207',N'702',N'La Colonia'),
(N'70301',N'703',N'Siquirres'),
(N'70302',N'703',N'Pacuarito'),
(N'70303',N'703',N'Florida'),
(N'70304',N'703',N'Germania'),
(N'70305',N'703',N'El Cairo'),
(N'70306',N'703',N'Alegría'),
(N'70307',N'703',N'Reventazón'),
(N'70401',N'704',N'Bratsi'),
(N'70402',N'704',N'Sixaola'),
(N'70403',N'704',N'Cahuita'),
(N'70404',N'704',N'Telire'),
(N'70501',N'705',N'Matina'),
(N'70502',N'705',N'Batán'),
(N'70503',N'705',N'Carrandí'),
(N'70601',N'706',N'Guácimo'),
(N'70602',N'706',N'Mercedes'),
(N'70603',N'706',N'Pocora'),
(N'70604',N'706',N'Río Jiménez'),
(N'70605',N'706',N'Duacarí');

CREATE TABLE fac.PerfilFiscalVersion(
    IdPerfilFiscal INT IDENTITY(1,1) CONSTRAINT PK_PerfilFiscalVersion PRIMARY KEY,
    IdCliente INT NOT NULL CONSTRAINT FK_PerfilFiscal_Cliente REFERENCES res.Cliente(IdCliente),
    NombreRazonSocial NVARCHAR(160) NOT NULL, NombreComercial NVARCHAR(100) NULL,
    TipoIdentificacion VARCHAR(15) NOT NULL, Identificacion VARCHAR(10) NOT NULL, CodigoActividad CHAR(6) NOT NULL,
    Provincia CHAR(1) NOT NULL, ProvinciaNombre NVARCHAR(80) NOT NULL,
    Canton CHAR(3) NOT NULL, CantonNombre NVARCHAR(80) NOT NULL,
    Distrito CHAR(5) NOT NULL CONSTRAINT FK_PerfilFiscal_Distrito REFERENCES fac.DistritoFiscal(Codigo),
    DistritoNombre NVARCHAR(80) NOT NULL,
    OtrasSenas NVARCHAR(300) NULL, CodigoPaisTelefono VARCHAR(3) NOT NULL, Telefono VARCHAR(20) NOT NULL,
    Correo VARCHAR(150) NOT NULL, FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    RegistradoPor INT NOT NULL CONSTRAINT FK_PerfilFiscal_Usuario REFERENCES seg.Usuario(IdUsuario),
    CONSTRAINT CK_PerfilFiscal_Tipo CHECK(TipoIdentificacion IN ('CEDULA','JURIDICA')),
    CONSTRAINT CK_PerfilFiscal_Ubicacion CHECK(LEFT(Canton,1)=Provincia AND LEFT(Distrito,3)=Canton)
);
-- Ampliación sin pérdida: conserva nombres extranjeros Unicode al copiarlos al encabezado histórico.
ALTER TABLE fac.Factura ALTER COLUMN ReceptorNombre NVARCHAR(160) NOT NULL;
-- El índice legado también incluía notas de crédito. Se conserva la unicidad de la factura vigente, excluyendo NC.
IF NOT EXISTS (SELECT 1 FROM sys.indexes i WHERE i.object_id=OBJECT_ID('fac.Factura') AND i.name='UX_Factura_ReservaVigente'
    AND i.is_unique=1 AND i.is_unique_constraint=0 AND i.is_primary_key=0
    AND (SELECT COUNT(*) FROM sys.index_columns c WHERE c.object_id=i.object_id AND c.index_id=i.index_id AND c.key_ordinal>0)=1
    AND EXISTS(SELECT 1 FROM sys.index_columns c JOIN sys.columns col ON col.object_id=c.object_id AND col.column_id=c.column_id
               WHERE c.object_id=i.object_id AND c.index_id=i.index_id AND c.key_ordinal=1 AND col.name='IdReserva'))
    THROW 51506,N'El índice de factura vigente no coincide con el esperado: revise sus dependencias antes de continuar.',1;
CREATE UNIQUE INDEX UX_Factura_ReservaVigente ON fac.Factura(IdReserva)
    WHERE Estado<>'ANULADA' AND TipoDocumento<>'NC' WITH (DROP_EXISTING=ON);
CREATE INDEX IX_PerfilFiscal_Cliente ON fac.PerfilFiscalVersion(IdCliente, IdPerfilFiscal);
CREATE TABLE fac.PerfilFiscalCliente(
    IdCliente INT NOT NULL CONSTRAINT PK_PerfilFiscalCliente PRIMARY KEY CONSTRAINT FK_PerfilFiscalActual_Cliente REFERENCES res.Cliente(IdCliente),
    IdPerfilFiscal INT NOT NULL CONSTRAINT FK_PerfilFiscalActual_Version REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal)
);
CREATE TABLE fac.PreferenciaFacturaReserva(
    IdReserva INT NOT NULL CONSTRAINT PK_PreferenciaFacturaReserva PRIMARY KEY CONSTRAINT FK_PreferenciaFactura_Reserva REFERENCES res.Reserva(IdReserva),
    Modalidad VARCHAR(24) NOT NULL CONSTRAINT CK_PreferenciaFactura_Modalidad CHECK(Modalidad IN ('NORMAL','ELECTRONICA_SIMULADA')),
    IdPerfilFiscal INT NULL CONSTRAINT FK_PreferenciaFactura_Perfil REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal),
    ModificadoPor INT NOT NULL CONSTRAINT FK_PreferenciaFactura_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT CK_PreferenciaFactura_Electronica CHECK(Modalidad<>'ELECTRONICA_SIMULADA' OR IdPerfilFiscal IS NOT NULL)
);
CREATE TABLE fac.DatosComprobante(
    IdFactura INT NOT NULL CONSTRAINT PK_DatosComprobante PRIMARY KEY CONSTRAINT FK_DatosComprobante_Factura REFERENCES fac.Factura(IdFactura),
    Modalidad VARCHAR(24) NOT NULL CONSTRAINT CK_DatosComprobante_Modalidad CHECK(Modalidad IN ('NORMAL','ELECTRONICA_SIMULADA')),
    IdPerfilFiscal INT NULL CONSTRAINT FK_DatosComprobante_Perfil REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal),
    EmisorJson NVARCHAR(MAX) NOT NULL CONSTRAINT CK_DatosComprobante_Emisor CHECK(ISJSON(EmisorJson)=1),
    PagosJson NVARCHAR(MAX) NOT NULL CONSTRAINT CK_DatosComprobante_Pagos CHECK(ISJSON(PagosJson)=1),
    FechaEmisionUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER VIEW fac.vPerfilFiscal
AS
SELECT f.IdPerfilFiscal, f.IdCliente, f.NombreRazonSocial, f.NombreComercial, f.TipoIdentificacion, f.Identificacion,
       f.CodigoActividad, f.Provincia, f.ProvinciaNombre, f.Canton, f.CantonNombre,
       f.Distrito, f.DistritoNombre, f.OtrasSenas, f.CodigoPaisTelefono, f.Telefono, f.Correo, f.FechaRegistroUtc
FROM fac.PerfilFiscalVersion f;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_TerritorioFiscal @Provincia CHAR(1)=NULL, @Canton CHAR(3)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Provincia IS NULL AND @Canton IS NULL SELECT Codigo,Nombre FROM fac.ProvinciaFiscal ORDER BY Codigo;
    ELSE IF @Canton IS NULL SELECT Codigo,Nombre FROM fac.CantonFiscal WHERE Provincia=@Provincia ORDER BY Nombre;
    ELSE SELECT d.Codigo,d.Nombre FROM fac.DistritoFiscal d JOIN fac.CantonFiscal c ON c.Codigo=d.Canton
         WHERE d.Canton=@Canton AND c.Provincia=@Provincia ORDER BY d.Nombre;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ObtenerPerfilFiscal @IdCliente INT, @IdUsuario INT, @Propio BIT=0, @Version INT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Propio=1 AND @IdCliente<>@IdUsuario THROW 50101, N'No autorizado.', 1;
    IF @Propio=0 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','V';
    SELECT v.* FROM fac.vPerfilFiscal v
    WHERE v.IdCliente=@IdCliente AND v.IdPerfilFiscal=COALESCE(@Version,(SELECT IdPerfilFiscal FROM fac.PerfilFiscalCliente WHERE IdCliente=@IdCliente));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_GuardarPerfilFiscal
    @IdCliente INT, @IdUsuario INT, @Propio BIT=0, @NombreRazonSocial NVARCHAR(160), @TipoIdentificacion VARCHAR(15),
    @Identificacion VARCHAR(20), @CodigoActividad VARCHAR(6), @Provincia CHAR(1), @Canton CHAR(3), @Distrito CHAR(5),
    @CodigoPaisTelefono VARCHAR(4), @Telefono VARCHAR(30), @Correo VARCHAR(150), @NombreComercial NVARCHAR(100)=NULL,
    @OtrasSenas NVARCHAR(300)=NULL, @VersionEsperada INT=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Propio=1 AND @IdCliente<>@IdUsuario THROW 50101, N'No autorizado.', 1;
    IF @Propio=0 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','E';
    SET @NombreRazonSocial=LTRIM(RTRIM(@NombreRazonSocial)); SET @NombreComercial=NULLIF(LTRIM(RTRIM(@NombreComercial)),'');
    SET @Identificacion=UPPER(REPLACE(REPLACE(LTRIM(RTRIM(@Identificacion)),'-',''),' ',''));
    SET @Correo=LOWER(LTRIM(RTRIM(@Correo)));
    IF LEN(ISNULL(@NombreRazonSocial,''))<2 THROW 50320, N'Indique el nombre o razón social del receptor.', 1;
    IF @TipoIdentificacion IS NULL OR @TipoIdentificacion NOT IN ('CEDULA','JURIDICA') THROW 50320, N'Tipo de identificación fiscal inválido.', 1;
    IF (@TipoIdentificacion='CEDULA' AND (LEN(@Identificacion)<>9 OR @Identificacion COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%' OR LEFT(@Identificacion,1)='0'))
       OR (@TipoIdentificacion='JURIDICA' AND (LEN(@Identificacion)<>10 OR LEFT(@Identificacion,4) COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%'
          OR LEFT(@Identificacion,1)='0' OR RIGHT(@Identificacion,6) COLLATE Latin1_General_100_BIN2 LIKE '%[^A-Z0-9]%'))
        THROW 50320, N'La identificación no corresponde al formato físico o jurídico elegido.', 1;
    IF @TipoIdentificacion='CEDULA' AND @NombreRazonSocial LIKE '%[0-9]%' THROW 50320, N'El nombre de una persona física no admite números.', 1;
    IF LEN(ISNULL(@CodigoActividad,''))<>6 OR @CodigoActividad LIKE '%[^0-9]%' OR @CodigoActividad='000000'
        THROW 50320, N'La actividad económica debe tener seis dígitos y no ser cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM fac.DistritoFiscal d JOIN fac.CantonFiscal c ON c.Codigo=d.Canton
                   WHERE d.Codigo=@Distrito AND c.Codigo=@Canton AND c.Provincia=@Provincia)
        THROW 50321, N'La provincia, el cantón y el distrito no forman una dirección válida.', 1;
    IF LEN(ISNULL(@Telefono,'')) NOT BETWEEN 8 AND 20 OR @Telefono LIKE '%[^0-9]%'
       OR LEN(ISNULL(@CodigoPaisTelefono,'')) NOT BETWEEN 1 AND 3 OR @CodigoPaisTelefono LIKE '%[^0-9]%' OR LEFT(@CodigoPaisTelefono,1)='0'
        THROW 50320, N'El teléfono o su código de país no son válidos.', 1;
    IF ISNULL(@Correo,'') NOT LIKE '%_@_%._%' OR @Correo LIKE '% %' THROW 50320, N'El correo de facturación no es válido.', 1;
    DECLARE @Cliente INT, @Actual INT, @Nuevo INT;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Cliente=IdCliente FROM res.Cliente WITH(UPDLOCK,HOLDLOCK) WHERE IdCliente=@IdCliente;
        IF @Cliente IS NULL THROW 50030, N'El cliente no existe.', 1;
        SELECT @Actual=IdPerfilFiscal FROM fac.PerfilFiscalCliente WITH(UPDLOCK,HOLDLOCK) WHERE IdCliente=@IdCliente;
        -- Idempotencia: guardar otra vez exactamente los mismos datos reutiliza la revisión.
        IF EXISTS (SELECT 1 FROM fac.PerfilFiscalVersion WHERE IdPerfilFiscal=@Actual
            AND NombreRazonSocial COLLATE Latin1_General_100_BIN2=@NombreRazonSocial COLLATE Latin1_General_100_BIN2
            AND ISNULL(NombreComercial,'') COLLATE Latin1_General_100_BIN2=ISNULL(@NombreComercial,'') COLLATE Latin1_General_100_BIN2
            AND TipoIdentificacion=@TipoIdentificacion AND Identificacion=@Identificacion AND CodigoActividad=@CodigoActividad
            AND Provincia=@Provincia AND Canton=@Canton AND Distrito=@Distrito
            AND ISNULL(OtrasSenas,'') COLLATE Latin1_General_100_BIN2=ISNULL(@OtrasSenas,'') COLLATE Latin1_General_100_BIN2
            AND CodigoPaisTelefono=@CodigoPaisTelefono AND Telefono=@Telefono AND Correo=@Correo)
            SET @Nuevo=@Actual;
        ELSE
        BEGIN
            IF ISNULL(@Actual,0)<>ISNULL(@VersionEsperada,0) THROW 50322, N'Los datos fiscales cambiaron. Vuelva a consultarlos antes de guardar.', 1;
            INSERT fac.PerfilFiscalVersion(IdCliente,NombreRazonSocial,NombreComercial,TipoIdentificacion,Identificacion,CodigoActividad,
                Provincia,ProvinciaNombre,Canton,CantonNombre,Distrito,DistritoNombre,OtrasSenas,CodigoPaisTelefono,Telefono,Correo,RegistradoPor)
            VALUES(@IdCliente,@NombreRazonSocial,@NombreComercial,@TipoIdentificacion,@Identificacion,@CodigoActividad,
                @Provincia,(SELECT Nombre FROM fac.ProvinciaFiscal WHERE Codigo=@Provincia),
                @Canton,(SELECT Nombre FROM fac.CantonFiscal WHERE Codigo=@Canton),
                @Distrito,(SELECT Nombre FROM fac.DistritoFiscal WHERE Codigo=@Distrito),@OtrasSenas,@CodigoPaisTelefono,@Telefono,@Correo,@IdUsuario);
            SET @Nuevo=SCOPE_IDENTITY();
            UPDATE fac.PerfilFiscalCliente SET IdPerfilFiscal=@Nuevo WHERE IdCliente=@IdCliente;
            IF @@ROWCOUNT=0 INSERT fac.PerfilFiscalCliente VALUES(@IdCliente,@Nuevo);
            INSERT aud.Bitacora(Tabla,Operacion,IdRegistro,DatosNuevos,IdUsuario)
            VALUES('fac.PerfilFiscalVersion','INSERT',@Nuevo,
                (SELECT @IdCliente AS IdCliente,@Actual AS RevisionAnterior,@Nuevo AS RevisionNueva FOR JSON PATH,WITHOUT_ARRAY_WRAPPER),@IdUsuario);
        END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT * FROM fac.vPerfilFiscal WHERE IdPerfilFiscal=@Nuevo;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_GuardarPreferenciaReserva
    @IdReserva INT, @Modalidad VARCHAR(24), @IdPerfilFiscal INT=NULL, @IdUsuario INT, @Propio BIT=0, @Crear BIT=0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT,@Estado VARCHAR(12),@Creador INT;
    IF @Modalidad IS NULL OR @Modalidad NOT IN ('NORMAL','ELECTRONICA_SIMULADA') THROW 50323,N'Elija factura normal o electrónica simulada.',1;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Cliente=IdCliente,@Estado=Estado,@Creador=CreadoPor FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
        IF @Cliente IS NULL THROW 50030,N'La reservación no existe.',1;
        IF @Propio=1 AND @Cliente<>@IdUsuario THROW 50101,N'No autorizado.',1;
        IF @Propio=0
        BEGIN
            IF @Crear=1 AND @Creador=@IdUsuario AND NOT EXISTS(SELECT 1 FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva)
                EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','C';
            ELSE EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','E';
        END;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT') THROW 50324,N'La reservación está cerrada: no se cambian sus datos de facturación.',1;
        IF @Propio=1 AND @Estado='CHECKOUT' THROW 50324,N'La corrección de una factura posterior a la salida debe gestionarse con el hotel.',1;
        IF EXISTS(SELECT 1 FROM fac.Factura WHERE IdReserva=@IdReserva AND Estado<>'ANULADA' AND TipoDocumento<>'NC')
            THROW 50324,N'Ya existe un comprobante vigente: sus datos históricos no se modifican.',1;
        IF @Modalidad='ELECTRONICA_SIMULADA' AND @IdPerfilFiscal IS NULL THROW 50325,N'Complete y guarde los datos fiscales para la factura electrónica simulada.',1;
        IF @IdPerfilFiscal IS NOT NULL AND NOT EXISTS(SELECT 1 FROM fac.PerfilFiscalVersion WHERE IdPerfilFiscal=@IdPerfilFiscal AND IdCliente=@Cliente)
            THROW 50325,N'El perfil fiscal no pertenece al cliente de esta reservación.',1;
        UPDATE fac.PreferenciaFacturaReserva SET Modalidad=@Modalidad,IdPerfilFiscal=@IdPerfilFiscal,ModificadoPor=@IdUsuario,FechaUtc=SYSUTCDATETIME()
        WHERE IdReserva=@IdReserva;
        IF @@ROWCOUNT=0 INSERT fac.PreferenciaFacturaReserva(IdReserva,Modalidad,IdPerfilFiscal,ModificadoPor)
            VALUES(@IdReserva,@Modalidad,@IdPerfilFiscal,@IdUsuario);
        INSERT aud.Bitacora(Tabla,Operacion,IdRegistro,DatosNuevos,IdUsuario)
        VALUES('fac.PreferenciaFacturaReserva','UPDATE',@IdReserva,
            (SELECT @Modalidad AS Modalidad,@IdPerfilFiscal AS IdPerfilFiscal FOR JSON PATH,WITHOUT_ARRAY_WRAPPER),@IdUsuario);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT Modalidad,IdPerfilFiscal FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_PreferenciaReserva @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ISNULL(p.Modalidad,'NORMAL') AS Modalidad,p.IdPerfilFiscal
    FROM res.Reserva r LEFT JOIN fac.PreferenciaFacturaReserva p ON p.IdReserva=r.IdReserva WHERE r.IdReserva=@IdReserva;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_EmisorConfigurado
AS
BEGIN
    SET NOCOUNT ON;
    SELECT i.NombreHotel,CASE WHEN p.Valor>0 THEN CONVERT(VARCHAR(12),CAST(p.Valor AS BIGINT)) END AS Identificacion,
           i.Telefono,i.Correo,i.Direccion
    FROM adm.InformacionHotel i LEFT JOIN dbo.Parametro p ON p.Clave='FE_IDENTIFICACION_EMISOR';
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_DatosComprobante @IdFactura INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA') AS Modalidad,
           CONCAT(IIF(d.Modalidad='NORMAL','INT-','SIM-'),f.NumeroFactura) AS IdentificadorPublico,
           (SELECT v.* FROM fac.vPerfilFiscal v WHERE v.IdPerfilFiscal=d.IdPerfilFiscal FOR JSON PATH,WITHOUT_ARRAY_WRAPPER) AS PerfilFiscalJson,
           d.EmisorJson,d.PagosJson,d.FechaEmisionUtc
    FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura WHERE f.IdFactura=@IdFactura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ListarSimulacionesPendientes @Maximo INT=10
AS
BEGIN
    SET NOCOUNT ON;
    IF @Maximo<1 OR @Maximo>50 SET @Maximo=10;
    SELECT TOP(@Maximo) f.IdFactura FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
    WHERE f.EstadoHacienda IN ('PENDIENTE','ENVIADA') AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL'
    ORDER BY IIF(f.EstadoHacienda='ENVIADA',0,1),f.IdFactura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ModalidadesFacturas @IdsJson NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(ISJSON(@IdsJson),0)<>1 THROW 50320,N'La lista de comprobantes no es válida.',1;
    SELECT f.IdFactura,ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA') AS Modalidad,
           CONCAT(IIF(d.Modalidad='NORMAL','INT-','SIM-'),f.NumeroFactura) AS IdentificadorPublico
    FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
    WHERE f.IdFactura IN (SELECT TRY_CAST(value AS INT) FROM OPENJSON(@IdsJson));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER fac.trg_PerfilFiscal_Inmutable ON fac.PerfilFiscalVersion INSTEAD OF UPDATE,DELETE
AS THROW 50326,N'El perfil fiscal histórico es inmutable: guarde una nueva versión.',1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER fac.trg_DatosComprobante_Inmutable ON fac.DatosComprobante INSTEAD OF UPDATE,DELETE
AS THROW 50326,N'Los datos históricos de un comprobante son inmutables.',1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT=1;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        -- La 015 conserva la transición de la nueva 014. Una 014 antigua sin control sigue estricta.
        IF OBJECT_ID('res.ActivacionPoliticaCancelacion','U') IS NOT NULL
         SELECT @Activada=Activa FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
        IF @AceptaPolitica=1 AND @VersionPoliticaAceptada=2 SET @VersionNueva=2;
        ELSE IF @Activada=0 AND @VersionPoliticaAceptada IS NULL AND ISNULL(@AceptaPolitica,0)=0 SET @VersionNueva=1;
        ELSE THROW 50310,N'Debe aceptar o comunicar la política de cancelaciones vigente (versión 2).',1;
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        SET @CreacionUtc = SYSUTCDATETIME();
        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor, VersionPoliticaCancelacion, FechaCreacionPoliticaUtc, FechaCheckInPoliticaUtc)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario, @VersionNueva,
                IIF(@VersionNueva=2,@CreacionUtc,NULL),IIF(@VersionNueva=2,@CheckInUtc,NULL));
        SET @IdReserva = SCOPE_IDENTITY();
        DECLARE @PerfilPropio BIT = IIF(@Canal='RECEPCION',0,1);
        EXEC fac.sp_GuardarPreferenciaReserva @IdReserva=@IdReserva, @Modalidad=@ModalidadComprobante,
            @IdPerfilFiscal=@IdPerfilFiscal, @IdUsuario=@IdUsuario, @Propio=@PerfilPropio, @Crear=1;
        IF @VersionNueva=2 INSERT res.AceptacionPoliticaCancelacion(IdReserva, Version, IdCliente, IdUsuario, Canal, Evidencia, FechaUtc)
        VALUES (@IdReserva, 2, @IdCliente, @IdUsuario, @Canal,
            IIF(@Canal = 'RECEPCION', 'EMPLEADO_CONFIRMA_COMUNICACION_VERBAL', 'CLIENTE_ACEPTA_EXPRESAMENTE'), @CreacionUtc);

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', FORMAT(r.Total, 'N2'), N'. Anticipo requerido: ', FORMAT(r.AnticipoRequerido, 'N2'),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT, @VersionPoliticaAceptada = @VersionPoliticaAceptada, @AceptaPolitica = @AceptaPolitica, @ModalidadComprobante=@ModalidadComprobante, @IdPerfilFiscal=@IdPerfilFiscal;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE fac.sp_EmitirComprobante
    @IdReserva INT, @TipoFactura VARCHAR(12), @Lineas fac.tp_LineaFactura READONLY, @IdUsuario INT,
    @IdFacturaReferencia INT, @RazonReferencia VARCHAR(180), @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @TipoDoc VARCHAR(2), @Cons CHAR(20), @Clave CHAR(50), @TipoIdRec VARCHAR(15);
    IF @@TRANCOUNT = 0 THROW 50175, N'La emisión de comprobantes debe hacerse dentro de una transacción.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Lineas) THROW 50172, N'Un comprobante necesita al menos una línea.', 1;
    DECLARE @Modalidad VARCHAR(24)='NORMAL', @Perfil INT, @Cliente INT, @Emisor NVARCHAR(MAX), @Pagos NVARCHAR(MAX);
    SELECT @Cliente=IdCliente FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
    IF @Cliente IS NULL THROW 50030,N'La reservación no existe.',1;
    IF @IdFacturaReferencia IS NULL
        SELECT @Modalidad=Modalidad,@Perfil=IdPerfilFiscal FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva;
    ELSE
    BEGIN
        SET @Modalidad='ELECTRONICA_SIMULADA';
        SELECT @Modalidad=Modalidad,@Perfil=IdPerfilFiscal,@Emisor=EmisorJson,@Pagos=PagosJson
        FROM fac.DatosComprobante WHERE IdFactura=@IdFacturaReferencia;
    END;
    IF @Modalidad='ELECTRONICA_SIMULADA' AND @Perfil IS NULL AND @IdFacturaReferencia IS NULL
        THROW 50325,N'Complete los datos fiscales antes de emitir la factura electrónica simulada.',1;
    IF @Emisor IS NULL
        SET @Emisor=(SELECT i.NombreHotel,CASE WHEN p.Valor>0 THEN CONVERT(VARCHAR(12),CAST(p.Valor AS BIGINT)) END AS Identificacion,
            i.Telefono,i.Correo,i.Direccion FROM adm.InformacionHotel i LEFT JOIN dbo.Parametro p ON p.Clave='FE_IDENTIFICACION_EMISOR'
            FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES);
    IF ISNULL(ISJSON(@Emisor),0)<>1 SET @Emisor=N'{}';
    IF NULLIF(JSON_VALUE(@Emisor,'$.NombreHotel'),'') IS NULL THROW 50328,N'Configure el nombre real del hotel antes de emitir un comprobante.',1;
    IF @Modalidad='ELECTRONICA_SIMULADA' AND @IdFacturaReferencia IS NULL AND NULLIF(JSON_VALUE(@Emisor,'$.Identificacion'),'') IS NULL
        THROW 50328,N'Configure la identificación del emisor antes de emitir una factura electrónica simulada.',1;
    IF @Pagos IS NULL
        SET @Pagos=(SELECT TipoMovimiento,Metodo,Monto,Fecha FROM res.Pago WHERE IdReserva=@IdReserva AND Anulado=0 ORDER BY IdPago FOR JSON PATH);
    SELECT @TipoIdRec = COALESCE(pf.TipoIdentificacion COLLATE DATABASE_DEFAULT,pe.TipoIdentificacion COLLATE DATABASE_DEFAULT)
    FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente LEFT JOIN fac.PerfilFiscalVersion pf ON pf.IdPerfilFiscal=@Perfil WHERE r.IdReserva = @IdReserva;
    SET @TipoDoc = CASE WHEN @IdFacturaReferencia IS NOT NULL THEN 'NC'
                        WHEN @Modalidad='NORMAL' THEN 'TE' WHEN @TipoIdRec IN ('CEDULA','JURIDICA','DIMEX') THEN 'FE' ELSE 'TE' END;
    EXEC fac.sp_ReservarNumeracion @TipoDoc, @Ahora, @Cons OUTPUT, @Clave OUTPUT;

    INSERT fac.Factura(TipoDocumento, Consecutivo, Clave, CodigoActividad, IdReserva, IdCliente,
                       ReceptorNombre, ReceptorTipoId, ReceptorIdentificacion, ReceptorCorreo, TipoFactura,
                       IdFacturaReferencia, CodigoReferencia, RazonReferencia, FechaEmision,
                       Subtotal, Descuento, Impuesto, Total, EmitidaPor)
    SELECT @TipoDoc, @Cons, @Clave, RIGHT(CONCAT('000000', CAST(dbo.fn_Param('FE_CODIGO_ACTIVIDAD') AS INT)), 6),
           r.IdReserva, r.IdCliente,
           -- la nota de crédito conserva el receptor del comprobante que anula
           COALESCE(o.ReceptorNombre COLLATE DATABASE_DEFAULT, pf.NombreRazonSocial COLLATE DATABASE_DEFAULT,
               CONCAT(pe.Nombre, ' ', pe.Apellidos) COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorTipoId COLLATE DATABASE_DEFAULT, pf.TipoIdentificacion COLLATE DATABASE_DEFAULT, pe.TipoIdentificacion COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorIdentificacion COLLATE DATABASE_DEFAULT, pf.Identificacion COLLATE DATABASE_DEFAULT, pe.Identificacion COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorCorreo COLLATE DATABASE_DEFAULT, pf.Correo COLLATE DATABASE_DEFAULT, pe.Correo COLLATE DATABASE_DEFAULT), @TipoFactura,
           @IdFacturaReferencia, IIF(@IdFacturaReferencia IS NULL, NULL, '01'), @RazonReferencia, @Ahora,
           t.Sub, t.Des, t.Imp, t.Sub - t.Des + t.Imp, @IdUsuario
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    LEFT JOIN fac.PerfilFiscalVersion pf ON pf.IdPerfilFiscal=@Perfil
    LEFT JOIN fac.Factura o ON o.IdFactura = @IdFacturaReferencia
    CROSS JOIN (SELECT CAST(SUM(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) AS DECIMAL(18,2)) AS Sub,
                       CAST(SUM(MontoDescuento) AS DECIMAL(18,2)) AS Des,
                       CAST(SUM(CAST(ROUND((CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento) * PorcentajeImpuesto / 100, 2)
                                AS DECIMAL(12,2))) AS DECIMAL(18,2)) AS Imp
                FROM @Lineas) t
    WHERE r.IdReserva = @IdReserva;
    SET @IdFactura = SCOPE_IDENTITY();
    INSERT fac.DatosComprobante(IdFactura,Modalidad,IdPerfilFiscal,EmisorJson,PagosJson)
    VALUES(@IdFactura,@Modalidad,@Perfil,@Emisor,ISNULL(@Pagos,N'[]'));

    INSERT fac.FacturaDetalle(IdFactura, NumeroLinea, TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
                              IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto,
                              IdReservaHabitacion, IdPedido)
    SELECT @IdFactura, ROW_NUMBER() OVER (ORDER BY Orden), TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
           IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto, IdReservaHabitacion, IdPedido
    FROM @Lineas;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE fac.sp_RegistrarEstadoHacienda
    @IdFactura INT, @EstadoHacienda VARCHAR(10), @XmlComprobante VARBINARY(MAX) = NULL, @XmlRespuesta VARBINARY(MAX) = NULL,
    @Mensaje VARCHAR(500) = NULL, @MedioPago CHAR(2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS(SELECT 1 FROM fac.DatosComprobante WHERE IdFactura=@IdFactura AND Modalidad='NORMAL')
        THROW 50329,N'Una factura normal no utiliza el procesamiento electrónico simulado.',1;
    UPDATE fac.Factura
    SET EstadoHacienda         = @EstadoHacienda,
        XmlComprobante         = ISNULL(@XmlComprobante, XmlComprobante),
        MedioPago              = ISNULL(@MedioPago, MedioPago),
        XmlRespuesta           = ISNULL(@XmlRespuesta, XmlRespuesta),
        MensajeHacienda        = ISNULL(@Mensaje, MensajeHacienda),
        FechaEnvioHacienda     = IIF(@EstadoHacienda = 'ENVIADA', SYSDATETIME(), FechaEnvioHacienda),
        FechaRespuestaHacienda = IIF(@EstadoHacienda IN ('ACEPTADA','RECHAZADA'), SYSDATETIME(), FechaRespuestaHacienda)
    WHERE IdFactura = @IdFactura;
    IF @@ROWCOUNT = 0 THROW 50177, N'El comprobante no existe.', 1;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO


CREATE OR ALTER PROCEDURE rep.sp_ResumenDia @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'REPORTES', 'V';
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE), @Mes DATE = DATEFROMPARTS(YEAR(SYSDATETIME()), MONTH(SYSDATETIME()), 1);
    SELECT @Hoy AS Fecha,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1) AS Habitaciones,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'OCUPADA') AS Ocupadas,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'LIMPIEZA') AS EnLimpieza,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado IN ('PENDIENTE','CONFIRMADA') AND FechaEntrada = @Hoy) AS LlegadasPendientes,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado = 'CHECKIN' AND FechaSalida <= @Hoy) AS SalidasPendientes,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado = 'PENDIENTE') AS ReservasSinAnticipo,
           (SELECT COUNT(*) FROM coc.Pedido WHERE Estado NOT IN ('ENTREGADO','CANCELADO')) AS PedidosEnCurso,
           (SELECT ISNULL(SUM(IIF(TipoDocumento = 'NC', -Total, Total)), 0) FROM fac.Factura WHERE FechaEmision >= @Mes) AS FacturadoMes,
           (SELECT COUNT(*) FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
            WHERE f.EstadoHacienda IN ('PENDIENTE','ENVIADA') AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL') AS ComprobantesSinRespuesta,
           (SELECT COUNT(*) FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
            WHERE f.EstadoHacienda='RECHAZADA' AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL') AS ComprobantesRechazados;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF EXISTS(SELECT 1 FROM #Control015 WHERE Facturas<>(SELECT COUNT_BIG(*) FROM fac.Factura)
    OR Reservas<>(SELECT COUNT_BIG(*) FROM res.Reserva) OR Pagos<>(SELECT COUNT_BIG(*) FROM res.Pago)
    OR Habitaciones<>(SELECT COUNT_BIG(*) FROM hab.Habitacion)) THROW 51504,N'Cambió un conteo que debía conservarse.',1;
IF (SELECT COUNT(*) FROM fac.ProvinciaFiscal)<>7 OR (SELECT COUNT(*) FROM fac.CantonFiscal)<>84
    OR (SELECT COUNT(*) FROM fac.DistritoFiscal)<>494 THROW 51505,N'Catálogo territorial incompleto.',1;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(15,N'Datos fiscales versionados y facturación normal/electrónica simulada');
COMMIT TRANSACTION;
PRINT N'015 aplicada.';
GO
SET NOEXEC OFF;
GO
