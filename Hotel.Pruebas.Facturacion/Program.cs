using System.Data;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Facturacion;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// Copia fija y aislada: no admite servidor externo ni credenciales. Todos los fixtures están identificados como pruebas.
const string connection = @"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelPruebasFacturacion";
await using var sql = new SqlConnection(connection); await sql.OpenAsync();
if (await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')") != 1 || sql.DataSource != @"(localdb)\HotelFiscalCodex")
    throw new Exception("Solo se permite la copia fiscal LocalDB aislada.");
var root = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../"));
var script = await File.ReadAllTextAsync(Path.Combine(root, "BaseDatos/Migraciones/015_Facturacion_Datos_Fiscales.sql"));
var checks = 0;
void Check(bool yes, string message) { if (!yes) throw new Exception(message); checks++; Console.WriteLine("OK: " + message); }
async Task SqlError(Func<Task> f, params int[] numbers)
{
    try { await f(); } catch (SqlException e) when (numbers.Contains(e.Number)) { return; }
    throw new Exception("Faltó un rechazo SQL esperado: " + string.Join(',', numbers));
}
async Task ExecuteScript(string text)
{
    foreach (var batch in Regex.Split(text, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        if (!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch, commandTimeout: 60);
}
if (args.Contains("--migrar-copia"))
{
    var shapes = new Dictionary<string, string>();
    foreach (var table in await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.name<>'VersionEsquema' ORDER BY s.name,t.name"))
        shapes[table] = string.Join(',', await sql.QueryAsync<string>("SELECT 't.'+QUOTENAME(name) FROM sys.columns WHERE object_id=OBJECT_ID(@table) ORDER BY column_id", new { table }));
    async Task<string> Hash()
    {
        var b = new StringBuilder();
        foreach (var (table, columns) in shapes)
            b.Append(table).Append(string.Join('\n', (await sql.QueryAsync<string>($"SELECT (SELECT {columns} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {table} t")).OrderBy(x => x, StringComparer.Ordinal)));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(b.ToString())));
    }
    var before = await Hash();
    if (!await sql.ExecuteScalarAsync<bool>("SELECT CAST(IIF(EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=15),1,0) AS BIT)"))
    {
        var oldProc = await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('fac.sp_EmitirComprobante'))");
        await SqlError(() => ExecuteScript(script.Replace("INSERT dbo.VersionEsquema(", "THROW 51599,N'Fallo deliberado de prueba',1;\nINSERT dbo.VersionEsquema(")), 51599);
        await sql.ExecuteAsync("IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; SET NOEXEC OFF;");
        Check(before == await Hash() && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=15") == 0 &&
            oldProc == await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('fac.sp_EmitirComprobante'))"), "015 revierte datos y procedimiento ante un fallo antes del commit");
    }
    await ExecuteScript(script);
    Check(before == await Hash(), "015 conserva todos los registros originales, usuarios y credenciales protegidas");
    await ExecuteScript(script);
    Check(before == await Hash(), "015 reconoce una ejecución repetida y no duplica datos");
}
if (args.Contains("--actualizar-procedimientos-copia"))
    foreach (var batch in Regex.Split(script, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        if (batch.TrimStart().StartsWith("CREATE OR ALTER", StringComparison.OrdinalIgnoreCase)) await sql.ExecuteAsync(batch, commandTimeout: 60);

Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=15") == 1, "La copia fiscal contiene esquema 015");
await using var db = new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
var sp = new EjecutorSp(db); var invoices = new RepositorioFacturacion(db, sp); var reservations = new RepositorioReservas(db, sp);
var reception = new RepositorioRecepcion(db, sp); var simulation = new ServicioHacienda(invoices);
Check((await invoices.TerritorioAsync(null, null, default)).Count == 7 &&
    await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.CantonFiscal") == 84 &&
    await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.DistritoFiscal") == 494, "Catálogo oficial con 7 provincias, 84 cantones y 494 distritos");
Check((await invoices.TerritorioAsync("7", "706", default)).Any(x => x.Codigo == "70605" && x.Nombre == "Duacarí"), "Incluye Duacarí, verificado en la fuente oficial complementaria");
Check((await invoices.TerritorioAsync("1", "706", default)).Count == 0, "No combina una provincia con el cantón de otra");
var expectedTerritory = File.ReadAllLines(Path.Combine(root, "BaseDatos/Catalogos/Territorio_Fiscal_CR_2026.csv"), Encoding.UTF8)
    .Skip(1).Select(line => string.Join('|', line.Split(','))).ToArray();
var storedTerritory = (await sql.QueryAsync<string>("SELECT CONCAT(p.Codigo,'|',p.Nombre,'|',c.Codigo,'|',c.Nombre,'|',d.Codigo,'|',d.Nombre) FROM fac.DistritoFiscal d JOIN fac.CantonFiscal c ON c.Codigo=d.Canton JOIN fac.ProvinciaFiscal p ON p.Codigo=c.Provincia ORDER BY d.Codigo")).ToArray();
Check(expectedTerritory.SequenceEqual(storedTerritory), "Todos los códigos y nombres cargados coinciden con el catálogo versionado");
async Task<int> Client()
{
    var suffix = Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
    var p = new DynamicParameters(new { TipoIdentificacion = "PASAPORTE", Identificacion = "T" + suffix,
        Nombre = "Prueba", Apellidos = "Facturacion", Correo = suffix + "@example.invalid" });
    p.Add("IdCliente", dbType: DbType.Int32, direction: ParameterDirection.Output);
    await sql.ExecuteAsync("res.sp_RegistrarCliente", p, commandType: CommandType.StoredProcedure); return p.Get<int>("IdCliente");
}
var client = await Client(); var other = await Client();
var fiscal = new DatosPerfilFiscal("Compañía 24 東京", "JURIDICA", "3101123456", "551001", "1", "101", "10101", "506", "22223333", "fiscal@example.invalid", "Hotel de pruebas", "Dirección de prueba aislada");
await SqlError(() => invoices.GuardarPerfilFiscalAsync(client, fiscal with { Canton = "201" }, 12, false, default), 50321);
Check(true, "SQL rechaza una dirección fiscal inexistente o incompatible");
await SqlError(() => invoices.GuardarPerfilFiscalAsync(client, fiscal with { Identificacion = "123" }, 12, false, default), 50320);
Check(true, "SQL rechaza una identificación fiscal incompleta");
await SqlError(() => invoices.GuardarPerfilFiscalAsync(client, fiscal, 0, false, default), 50100, 50101);
Check(true, "Guardar datos fiscales requiere permiso de edición de reservas");
var profile = await invoices.GuardarPerfilFiscalAsync(client, fiscal, 12, false, default);
Check(profile.NombreRazonSocial == fiscal.NombreRazonSocial, "El perfil conserva nombres comerciales con números y caracteres Unicode");
Check((await invoices.GuardarPerfilFiscalAsync(client, fiscal, 12, false, default)).IdPerfilFiscal == profile.IdPerfilFiscal, "Guardar los mismos datos no duplica el perfil");
await SqlError(() => invoices.GuardarPerfilFiscalAsync(client, fiscal with { NombreComercial = "Cambio sin versión" }, 12, false, default), 50322);
Check(true, "Una edición desactualizada no sobrescribe el perfil fiscal");

var today = DateOnly.FromDateTime(await sql.ExecuteScalarAsync<DateTime>("SELECT CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Central America Standard Time' AS DATE)"));
async Task<int> Reserve(int customer, SolicitudPreferenciaFactura? preference = null)
{
    // Elegir una habitación lista evita depender de las tareas de limpieza dejadas por una ejecución anterior.
    var room = await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdHabitacion FROM hab.Habitacion WHERE Activa=1 AND Estado='DISPONIBLE' AND res.fn_HabitacionDisponible(IdHabitacion,@entry,@exit,NULL)=1 ORDER BY IdHabitacion",
        new { entry = today.ToDateTime(TimeOnly.MinValue), exit = today.AddDays(1).ToDateTime(TimeOnly.MinValue) });
    return await reservations.CrearAsync(customer, today, today.AddDays(1), "RECEPCION",
        $"[{{\"IdHabitacion\":{room},\"IdTipoHabitacion\":null,\"Adultos\":1,\"Ninos\":0}}]", null, "PRUEBA FISCAL AISLADA", 12, 2, true, default, preference);
}
var countBefore = await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.Reserva");
await SqlError(() => Reserve(client, new("ELECTRONICA_SIMULADA")), 50325);
await SqlError(() => Reserve(other, new("ELECTRONICA_SIMULADA", profile.IdPerfilFiscal)), 50325);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.Reserva") == countBefore, "Datos fiscales ausentes o de otro cliente revierten la creación completa");
var normal = await Reserve(other, new("NORMAL"));
var electronic = await Reserve(client, new("ELECTRONICA_SIMULADA", profile.IdPerfilFiscal));
async Task CheckIn(int id)
{
    var r = (await reservations.ObtenerDetalleAsync(id, default))!;
    await reservations.RegistrarPagoAsync(id, new("ANTICIPO", "EFECTIVO", r.Total), 12, default);
    await reception.CheckInAsync(id, 12, default);
}
await CheckIn(normal);
// La copia no contiene emisor configurado: no se permite inventarlo al facturar.
if (await invoices.ObtenerEmisorActualAsync(default) is null)
{
    await SqlError(async () => { await reception.CheckOutAsync(normal, 12, default); }, 50328);
    Check((await reservations.ObtenerDetalleAsync(normal, default))!.Estado == "CHECKIN", "Sin emisor real configurado no se finge facturación ni check-out exitoso");
}
// Datos sintéticos solo en HotelFiscalCodex. Nunca se copian a la base real.
await new RepositorioConfiguracion(sp).GuardarHotelAsync(new("Hotel de pruebas aisladas", "22223333", "hotel@example.invalid", "Dirección de pruebas aisladas"), 12, default);
await sql.ExecuteAsync("IF EXISTS(SELECT 1 FROM dbo.Parametro WHERE Clave='FE_IDENTIFICACION_EMISOR') UPDATE dbo.Parametro SET Valor=3101123456 WHERE Clave='FE_IDENTIFICACION_EMISOR'; ELSE INSERT dbo.Parametro(Clave,Valor,Descripcion) VALUES('FE_IDENTIFICACION_EMISOR',3101123456,'Identificación SINTÉTICA solo en copia de pruebas');");
var reports = new RepositorioReportes(sp);
var pendingBeforeNormal = (await reports.ResumenDiaAsync(12, default)).ComprobantesSinRespuesta;
var normalResult = (await reception.CheckOutAsync(normal, 12, default))!;
var normalMeta = (await invoices.ObtenerDatosComprobanteAsync(normalResult.IdFactura, default))!;
Check(normalMeta.Modalidad == "NORMAL" && normalMeta.IdentificadorPublico.StartsWith("INT-") && normalMeta.PerfilFiscal is null,
    "Emite factura normal sin exigir perfil fiscal electrónico");
Check(!(await invoices.ListarPorEnviarAsync(50, default)).Contains(normalResult.IdFactura), "La factura normal no entra en la cola de simulación");
Check((await reports.ResumenDiaAsync(12, default)).ComprobantesSinRespuesta == pendingBeforeNormal,
    "La factura normal no genera un aviso ficticio de respuesta electrónica pendiente en el dashboard");
try { await simulation.ProcesarAsync(normalResult.IdFactura, default); throw new Exception("Debió rechazar una factura normal"); }
catch (ExcepcionNegocio e) when (e.Tipo == TipoError.Conflicto) { Check(true, "La API de simulación no procesa una factura normal"); }
var normalCredit = (await invoices.AnularAsync(normalResult.IdFactura, "PRUEBA AISLADA: anulación de factura normal", 12, default))!;
Check((await invoices.ObtenerDatosComprobanteAsync(normalCredit.IdNotaCredito, default)) is { Modalidad: "NORMAL" } &&
    !(await invoices.ListarPorEnviarAsync(50, default)).Contains(normalCredit.IdNotaCredito),
    "La nota de crédito de una factura normal también permanece fuera de la simulación");

// La edición genera otra revisión; la reserva existente continúa asociada a la anterior.
var revised = await invoices.GuardarPerfilFiscalAsync(client, fiscal with { NombreRazonSocial = "Nueva razón social 99", VersionEsperada = profile.IdPerfilFiscal }, 12, false, default);
Check(revised.IdPerfilFiscal != profile.IdPerfilFiscal && (await reservations.PreferenciaFacturacionAsync(electronic, default))!.IdPerfilFiscal == profile.IdPerfilFiscal,
    "Editar datos fiscales conserva la revisión elegida al reservar");
Check((await invoices.ObtenerPerfilFiscalAsync(client, 12, false, default, profile.IdPerfilFiscal))?.NombreRazonSocial == fiscal.NombreRazonSocial,
    "La API de perfiles permite consultar la revisión histórica asociada a una reserva");
await CheckIn(electronic);
var result = (await reception.CheckOutAsync(electronic, 12, default))!;
var invoice = (await invoices.ObtenerAsync(result.IdFactura, default))!;
var meta = (await invoices.ObtenerDatosComprobanteAsync(result.IdFactura, default))!;
Check(invoice.ReceptorNombre == fiscal.NombreRazonSocial && invoice.ReceptorTipoId == "JURIDICA" && meta.PerfilFiscal?.IdPerfilFiscal == profile.IdPerfilFiscal,
    "La factura copia el receptor histórico y conserva Unicode sin usar el perfil editado");
Check(meta.Modalidad == "ELECTRONICA_SIMULADA" && meta.IdentificadorPublico.StartsWith("SIM-") && meta.Pagos.Count > 0 && meta.Emisor?.NombreHotel == "Hotel de pruebas aisladas",
    "Conserva identificación de simulación, emisor y pagos registrados al emitir");
await SqlError(() => invoices.GuardarPreferenciaAsync(electronic, new("NORMAL"), 12, false, default), 50324);
Check(true, "No modifica los datos de facturación de un comprobante vigente");
var processed = await simulation.ProcesarAsync(result.IdFactura, default);
var xml = (await invoices.ObtenerXmlAsync(result.IdFactura, false, default))!;
var document = XDocument.Parse(Encoding.UTF8.GetString(xml.Contenido));
Check(processed.EstadoHacienda == "ACEPTADA" && document.Root!.Name.NamespaceName == "urn:hotel:comprobante-simulado:v1" &&
    document.ToString().Contains("DOCUMENTO DE SIMULACIÓN — SIN VALIDEZ TRIBUTARIA.") && document.ToString().Contains(fiscal.NombreRazonSocial),
    "Genera XML interno explícitamente simulado, con receptor jurídico histórico");
Check(document.Descendants().Any(x => x.Name.LocalName == "Distrito" && x.Value == "01") &&
    document.Descendants().Any(x => x.Name.LocalName == "CodigoActividad" && x.Value == "551001"), "El XML incluye dirección, teléfono y actividad del receptor");
await new RepositorioConfiguracion(sp).GuardarHotelAsync(new("Hotel modificado en pruebas", "22223333", "nuevo@example.invalid", "Dirección modificada"), 12, default);
Check((await invoices.ObtenerDatosComprobanteAsync(result.IdFactura, default))!.Emisor?.NombreHotel == "Hotel de pruebas aisladas",
    "Cambiar la configuración del hotel no altera la instantánea del emisor");
await SqlError(() => sql.ExecuteAsync("UPDATE fac.PerfilFiscalVersion SET Correo='cambio@example.invalid' WHERE IdPerfilFiscal=@id", new { id = profile.IdPerfilFiscal }), 50326);
await SqlError(() => sql.ExecuteAsync("DELETE fac.DatosComprobante WHERE IdFactura=@id", new { id = result.IdFactura }), 50326);
Check(true, "SQL impide alterar el receptor versionado y los datos históricos del comprobante");
var credit = (await invoices.AnularAsync(result.IdFactura, "PRUEBA AISLADA: nota de crédito", 12, default))!;
var creditMeta = (await invoices.ObtenerDatosComprobanteAsync(credit.IdNotaCredito, default))!;
Check(creditMeta.PerfilFiscal?.IdPerfilFiscal == profile.IdPerfilFiscal && creditMeta.Emisor?.NombreHotel == "Hotel de pruebas aisladas",
    "La nota de crédito conserva el receptor y emisor del documento anulado");
await SqlError(async () => { await invoices.AnularAsync(result.IdFactura, "PRUEBA DUPLICADA", 12, default); }, 50062);
Check(true, "No se emite una segunda nota de crédito del mismo comprobante");
await invoices.GuardarPreferenciaAsync(electronic, new("ELECTRONICA_SIMULADA", revised.IdPerfilFiscal), 12, false, default);
Check((await invoices.ObtenerDatosComprobanteAsync(result.IdFactura, default))!.PerfilFiscal?.IdPerfilFiscal == profile.IdPerfilFiscal,
    "Corregir el receptor para refacturar después de la nota de crédito no altera el comprobante anterior");
async Task<int> RaceIssue()
{
    await using var c = new SqlConnection(connection); await c.OpenAsync();
    var p = new DynamicParameters(new { IdReserva = electronic, IdUsuario = 12 }); p.Add("IdFactura", dbType: DbType.Int32, direction: ParameterDirection.Output);
    try { await c.ExecuteAsync("fac.sp_GenerarFacturaEstadia", p, commandType: CommandType.StoredProcedure); return 0; } catch (SqlException e) { return e.Number; }
}
var race = await Task.WhenAll(RaceIssue(), RaceIssue());
Check(race.Count(x => x == 0) == 1 && race.Count(x => x is 50061 or 2627 or 2601) == 1, "Dos emisiones simultáneas producen una sola factura vigente");
Check((await invoices.ListarAsync(new() { IdReserva = electronic }, default)).Items.All(x => x.IdentificadorPublico.StartsWith("SIM-")),
    "El listado distingue todos los comprobantes simulados con identificador público");
Check((await invoices.ListarAsync(new() { IdReserva = electronic, Texto = "東京" }, default)).Total >= 2,
    "EF Core permite buscar nombres históricos con caracteres Unicode");
await using (var tx = await sql.BeginTransactionAsync())
{
    await sql.ExecuteAsync("UPDATE fac.DistritoFiscal SET Nombre=N'Nombre modificado solo en prueba' WHERE Codigo='10101'", transaction: tx);
    Check(await sql.ExecuteScalarAsync<string>("SELECT DistritoNombre FROM fac.vPerfilFiscal WHERE IdPerfilFiscal=@id",
        new { id = profile.IdPerfilFiscal }, tx) == profile.DistritoNombre,
        "Una actualización futura del catálogo no cambia la dirección histórica del receptor");
    await tx.RollbackAsync();
}

// Propiedad de datos para futuros clientes Android, sin modificar Android.
var user = new DynamicParameters(new { IdPersona = client, NombreUsuario = "f_" + Guid.NewGuid().ToString("N")[..12],
    PasswordHash = new Hotel.Api.Seguridad.HasherPasswordIdentity().Hashear(Guid.NewGuid().ToString("N")), CodigoRol = "CLIENTE", IdUsuarioAdmin = 12 });
user.Add("IdUsuario", dbType: DbType.Int32, direction: ParameterDirection.Output);
await sql.ExecuteAsync("seg.sp_CrearUsuario", user, commandType: CommandType.StoredProcedure);
Check((await invoices.ObtenerPerfilFiscalAsync(client, client, true, default))?.IdPerfilFiscal == revised.IdPerfilFiscal,
    "El cliente puede consultar sus datos fiscales vigentes");
await SqlError(() => invoices.ObtenerPerfilFiscalAsync(other, client, true, default), 50101);
await SqlError(() => invoices.GuardarPerfilFiscalAsync(other, fiscal, client, true, default), 50101);
Check(true, "Un cliente no consulta ni modifica datos fiscales ajenos");
await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle';");
try {
    Check((await invoices.ObtenerDatosComprobanteAsync(result.IdFactura, default))?.PerfilFiscal?.IdPerfilFiscal == profile.IdPerfilFiscal,
        "rol_api consulta las instantáneas sin permisos adicionales");
    Check(await sql.ExecuteScalarAsync<int>("SELECT HAS_PERMS_BY_NAME('fac.PerfilFiscalVersion','OBJECT','UPDATE')") == 0,
        "rol_api no modifica perfiles históricos directamente");
} finally { await sql.ExecuteAsync("REVERT;"); }
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion") == 240, "Se conservan las 240 habitaciones de la copia");
Console.WriteLine($"{checks} comprobaciones fiscales aprobadas. Solo se utilizó HotelFiscalCodex.");
