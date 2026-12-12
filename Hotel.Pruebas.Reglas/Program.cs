using System.Data;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// Destino fijo: no admite credenciales ni un servidor externo. Los fixtures solo existen en esta copia.
const string connection = @"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelPruebasReglas";
await using var sql = new SqlConnection(connection);
await sql.OpenAsync();
if (await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')") != 1 ||
    !sql.DataSource.Equals(@"(localdb)\HotelFiscalCodex", StringComparison.OrdinalIgnoreCase))
    throw new Exception("Las pruebas requieren la copia LocalDB aislada.");
var root = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../"));
var checks = 0;
var originalColumns = new Dictionary<string, string>();
foreach (var table in await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.name<>'VersionEsquema' ORDER BY s.name,t.name"))
    originalColumns[table] = string.Join(",", await sql.QueryAsync<string>(
        "SELECT 't.'+QUOTENAME(name) FROM sys.columns WHERE object_id=OBJECT_ID(@table) ORDER BY column_id", new { table }));
void Check(bool valid, string name) { if (!valid) throw new Exception(name); checks++; Console.WriteLine("OK: " + name); }
async Task<int> Error(Func<Task> action, params int[] expected)
{
    try { await action(); }
    catch (SqlException e) when (expected.Contains(e.Number)) { return e.Number; }
    throw new Exception("Se esperaba un rechazo SQL: " + string.Join(",", expected));
}
async Task<string> Fingerprint()
{
    var builder = new StringBuilder();
    foreach (var (table, columns) in originalColumns)
    {
        var rows = (await sql.QueryAsync<string>($"SELECT (SELECT {columns} FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES) FROM {table} t"))
            .OrderBy(r => r, StringComparer.Ordinal);
        builder.Append(table).Append(string.Join("\n", rows));
    }
    return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(builder.ToString())));
}
if (args.Contains("--migrar-copia"))
{
    var before = await Fingerprint();
    const string legacyQuery = "SELECT c.IdReserva,c.HorasAntelacion,c.IdPolitica,c.PorcentajePenalizacion,c.EsFrecuente,c.PorcentajeAplicado,c.MontoPagado,c.MontoRetenido,c.MontoReembolso FROM res.Reserva r CROSS APPLY res.fn_CalculoCancelacion(r.IdReserva,'20261211 12:00:00') c FOR JSON PATH";
    // Se compara explícitamente la salida anterior con la política histórica congelada.
    var legacy = await sql.ExecuteScalarAsync<string>(legacyQuery);
    foreach (var file in new[] { "013_CheckIn_Pago_Completo.sql", "014_Cancelaciones_Devoluciones.sql", "015_Facturacion_Datos_Fiscales.sql" })
    {
        var script = await File.ReadAllTextAsync(Path.Combine(root, "BaseDatos/Migraciones", file));
        var version = int.Parse(file[..3]);
        if (!await sql.ExecuteScalarAsync<bool>("SELECT CAST(IIF(EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=@version),1,0) AS BIT)", new { version }))
        {
            var failedScript = script.Replace("INSERT dbo.VersionEsquema(",
                "THROW 51499, N'Fallo deliberado de prueba antes de confirmar', 1;\nINSERT dbo.VersionEsquema(");
            await Error(async () => {
                foreach (var batch in Regex.Split(failedScript, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
                    if (!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch, commandTimeout: 60);
            }, 51499);
            await sql.ExecuteAsync("IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION; SET NOEXEC OFF;");
            Check(before == await Fingerprint() && await sql.ExecuteScalarAsync<int>(
                "SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=@version", new { version }) == 0,
                file + " revierte una ejecución fallida antes del commit");
        }
        foreach (var batch in Regex.Split(script, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch, commandTimeout: 60);
        Check(before == await Fingerprint(), file + " conserva todos los registros anteriores");
        // Una segunda ejecución no cambia datos ni repite la versión.
        foreach (var batch in Regex.Split(script, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch, commandTimeout: 60);
        Check(before == await Fingerprint(), file + " es repetible sin modificar registros");
        // La 014 agrega catálogos, por lo que el siguiente control toma ese estado como origen.
        before = await Fingerprint();
    }
    Check(legacy == await sql.ExecuteScalarAsync<string>(legacyQuery),
        "Las reservas existentes conservan los porcentajes e importes anteriores");
}
if (args.Contains("--actualizar-procedimientos-copia"))
{
    foreach (var file in new[] { "014_Cancelaciones_Devoluciones.sql", "015_Facturacion_Datos_Fiscales.sql" })
    {
        var script = await File.ReadAllTextAsync(Path.Combine(root, "BaseDatos/Migraciones", file));
        foreach (var batch in Regex.Split(script, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (batch.TrimStart().StartsWith("CREATE OR ALTER", StringComparison.OrdinalIgnoreCase))
                await sql.ExecuteAsync(batch, commandTimeout: 60);
    }
}
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version IN(13,14,15)") == 3, "La copia contiene las reglas 013/014 y su integración fiscal 015");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion") == 240, "Se conservan 240 habitaciones en la copia");
var now = new DateTime(2026, 12, 11, 12, 0, 0);
var boundaries = new (string Name, DateTime Created, DateTime Cancelled, DateTime Arrival, decimal Pct)[]
{
    ("30 minutos", now, now.AddMinutes(30), now.AddDays(40), 0),
    ("una hora exacta", now, now.AddHours(1), now.AddDays(40), 0),
    ("una hora y un segundo", now, now.AddHours(1).AddSeconds(1), now.AddDays(40), 5),
    ("24 horas exactas", now, now.AddHours(24), now.AddDays(40), 5),
    ("24 horas y un segundo", now, now.AddHours(24).AddSeconds(1), now.AddDays(40), 10),
    ("30 días exactos", now.AddDays(-2), now, now.AddDays(30), 40),
    ("más de 30 días", now.AddDays(-2), now, now.AddDays(30).AddSeconds(1), 10),
    ("15 días exactos", now.AddDays(-2), now, now.AddDays(15), 40),
    ("menos de 15 días", now.AddDays(-2), now, now.AddDays(15).AddSeconds(-1), 60),
    ("8 días exactos", now.AddDays(-2), now, now.AddDays(8), 60),
    ("menos de 8 días", now.AddDays(-2), now, now.AddDays(8).AddSeconds(-1), 90),
    ("48 horas exactas", now.AddDays(-2), now, now.AddHours(48), 100),
    ("48 horas y un segundo", now.AddDays(-2), now, now.AddHours(48).AddSeconds(1), 90),
    ("menos de 48 horas", now.AddDays(-2), now, now.AddHours(47), 100),
    ("mismo día en gracia", now, now.AddMinutes(20), now.AddHours(6), 0),
    ("mismo día sin gracia", now, now.AddHours(2), now.AddHours(6), 100),
    ("proximidad prevalece sobre 5 %", now.AddHours(-2), now, now.AddDays(20), 40),
};
foreach (var t in boundaries)
    Check(await sql.ExecuteScalarAsync<decimal>("SELECT res.fn_PorcentajeCancelacionV2(@Created,@Cancelled,@Arrival)", new { t.Created, t.Cancelled, t.Arrival }) == t.Pct,
        "Política: " + t.Name);

await using var db = new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
var repo = new RepositorioReservas(db, new EjecutorSp(db));
if (string.IsNullOrWhiteSpace(await sql.ExecuteScalarAsync<string>("SELECT TOP(1) NombreHotel FROM adm.InformacionHotel")))
    await new RepositorioConfiguracion(new EjecutorSp(db)).GuardarHotelAsync(new("Hotel de pruebas financieras aisladas"), 12, default);
// Actor financiero sin facultades de Jefe; solo se crea en la copia aislada.
var suffix = Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
var payroll = new RepositorioPlanilla(db, new EjecutorSp(db));
var position = await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdPuesto FROM rh.Puesto WHERE Activo=1 ORDER BY IdPuesto");
var accountant = await payroll.RegistrarEmpleadoAsync(new(
    new("PASAPORTE", "T" + suffix, "Prueba", "Contabilidad", suffix + "@example.invalid"),
    new(position, "MENSUAL", 100000, DateOnly.FromDateTime(DateTime.Today))), 12, default);
var user = new DynamicParameters(new { IdPersona = accountant, NombreUsuario = "t_" + suffix,
    PasswordHash = new Hotel.Api.Seguridad.HasherPasswordIdentity().Hashear(Guid.NewGuid().ToString("N")),
    CodigoRol = "CONTADOR", IdUsuarioAdmin = 12 });
user.Add("IdUsuario", dbType: DbType.Int32, direction: ParameterDirection.Output);
await sql.ExecuteAsync("seg.sp_CrearUsuario", user, commandType: CommandType.StoredProcedure);
async Task<int> Create(DateTime? arrival = null, bool accepted = true)
{
    var code = "T" + Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
    var client = new DynamicParameters(new { TipoIdentificacion = "PASAPORTE", Identificacion = code,
        Nombre = "Prueba", Apellidos = "Financiera", Correo = code + "@example.invalid" });
    client.Add("IdCliente", dbType: DbType.Int32, direction: ParameterDirection.Output);
    await sql.ExecuteAsync("res.sp_RegistrarCliente", client, commandType: CommandType.StoredProcedure);
    var entry = DateOnly.FromDateTime(arrival ?? DateTime.Today.AddDays(40));
    var room = await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdHabitacion FROM hab.Habitacion WHERE Activa=1 AND Estado='DISPONIBLE' AND res.fn_HabitacionDisponible(IdHabitacion,@entry,@exit,NULL)=1 ORDER BY IdHabitacion",
        new { entry = entry.ToDateTime(TimeOnly.MinValue), exit = entry.AddDays(1).ToDateTime(TimeOnly.MinValue) });
    return await repo.CrearAsync(client.Get<int>("IdCliente"), entry, entry.AddDays(1), "RECEPCION",
        $"[{{\"IdHabitacion\":{room},\"IdTipoHabitacion\":null,\"Adultos\":1,\"Ninos\":0}}]", null,
        "PRUEBA AISLADA DE REGLAS", 12, 2, accepted, default);
}
Task Pay(int id, decimal value, string type = "ANTICIPO") => repo.RegistrarPagoAsync(id, new(type, "EFECTIVO", value), 12, default);
Task Cancel(int id) => repo.CancelarAsync(id, "PRUEBA AISLADA", "TRANSFERENCIA", 12, null, default);
Task<DevolucionCancelacionDto> Refund(int id, decimal? value = null, string state = "PROCESADA", int actor = 12) =>
    repo.ProcesarDevolucionAsync(id, new("PRUEBA AISLADA: registro interno sin transferencia", value, state), actor, default);
await Error(async () => { await Create(accepted: false); }, 50310); Check(true, "La BD rechaza reserva sin comunicación/aceptación");
var id = await Create();
Check((await repo.CondicionesPoliticaAsync(id, default)) is { Version: 2, Evidencia: "EMPLEADO_CONFIRMA_COMUNICACION_VERBAL" },
    "La reserva conserva versión, empleado, cliente y evidencia de comunicación");
await Pay(id, 60000);
await Pay(id, 10000, "REEMBOLSO");
await sql.ExecuteAsync("UPDATE res.Reserva SET FechaCreacionPoliticaUtc=DATEADD(DAY,-2,SYSUTCDATETIME()), FechaCheckInPoliticaUtc=DATEADD(DAY,40,SYSUTCDATETIME()) WHERE IdReserva=@id", new { id });
var quote = await repo.SimularCancelacionAsync(id, default);
Check(quote is { PorcentajeAplicado: 10, TotalRecibido: 60000, DevolucionesAnteriores: 10000, MontoPagado: 50000, MontoRetenido: 5000, MontoReembolso: 45000 },
    "La penalización usa dinero recibido menos devoluciones anteriores, no el precio total");
await Cancel(id);
Check((await repo.ObtenerDevolucionAsync(id, default)) is { Estado: "PENDIENTE", MaximoReembolsable: 45000 } &&
    await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.Pago WHERE IdReserva=@id AND TipoMovimiento='REEMBOLSO'", new { id }) == 1,
    "Cancelar conserva el dinero y deja una devolución pendiente sin simular una transferencia");
Check((await repo.ObtenerDetalleAsync(id, default))!.SaldoTotal == 0, "La cancelación no presenta deuda artificial por el saldo no pagado");
await Error(() => Cancel(id), 50032); Check(true, "No se cancela dos veces");
await Error(() => Refund(id, 45000.01m), 50305); Check(true, "Rechaza montos superiores al máximo reembolsable");
await Error(() => Refund(id, -1), 50304); Check(true, "Rechaza devoluciones negativas");
await Error(() => Refund(id, 44000, actor: accountant), 50306); Check(true, "Un contador no reduce el máximo sin facultades del Jefe");
await Error(() => Refund(id, state: "RECHAZADA", actor: accountant), 50306); Check(true, "Un contador no rechaza una devolución");
await Error(() => Pay(id, 1, "REEMBOLSO"), 50309); Check(true, "El endpoint general de pagos no evade la devolución pendiente");
await Error(() => Refund(id, actor: 0), 50100, 50101); Check(true, "El procedimiento exige autorización financiera");
Check((await Refund(id, state: "FALLIDA")).Estado == "FALLIDA", "El fallo se registra sin descontar dinero");
Check((await Refund(id)).MontoProcesado == 45000, "Procesa el máximo pendiente como registro financiero interno");
await Error(() => Refund(id), 50303); Check(true, "No se duplica una devolución procesada");

var full = await Create(); await Pay(full, 60000);
await sql.ExecuteAsync("UPDATE res.Reserva SET FechaCreacionPoliticaUtc=DATEADD(DAY,-2,SYSUTCDATETIME()), FechaCheckInPoliticaUtc=DATEADD(HOUR,12,SYSUTCDATETIME()) WHERE IdReserva=@full", new { full });
await Cancel(full);
Check(await repo.ObtenerDevolucionAsync(full, default) is null &&
    await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.Pago WHERE IdReserva=@full AND TipoMovimiento='REEMBOLSO'", new { full }) == 0,
    "Penalización 100 % cancela sin insertar reembolso de cero");

var cents = await Create(); await Pay(cents, 60000.01m); await Pay(cents, 10000.02m, "REEMBOLSO");
await sql.ExecuteAsync("UPDATE res.Reserva SET FechaCreacionPoliticaUtc=DATEADD(DAY,-2,SYSUTCDATETIME()), FechaCheckInPoliticaUtc=DATEADD(DAY,40,SYSUTCDATETIME()) WHERE IdReserva=@cents", new { cents });
Check((await repo.SimularCancelacionAsync(cents, default)) is { MontoPagado: 49999.99m, MontoRetenido: 5000m, MontoReembolso: 44999.99m },
    "El cálculo conserva centavos al restar sumas SQL y redondea la retención una sola vez");
await Cancel(cents);
Check((await Refund(cents)).MontoProcesado == 44999.99m, "La devolución conserva exactamente los centavos calculados");

var exception = await Create(); await Pay(exception, 60000);
await sql.ExecuteAsync("UPDATE res.Reserva SET FechaCreacionPoliticaUtc=DATEADD(DAY,-2,SYSUTCDATETIME()), FechaCheckInPoliticaUtc=DATEADD(DAY,40,SYSUTCDATETIME()) WHERE IdReserva=@id", new { id = exception });
await sql.ExecuteAsync("res.sp_SolicitarCancelacionExcepcional", new { IdReserva = exception,
    PorcentajePenalizacion = 5m, Motivo = "PRUEBA AISLADA: excepción aprobada por el Jefe", IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
Check((await repo.ObtenerDevolucionAsync(exception, default)) is { MaximoReembolsable: 57000, Estado: "PENDIENTE" },
    "La cancelación excepcional aprobada conserva la devolución pendiente y la penalización autorizada");
await Error(() => sql.ExecuteAsync("res.sp_SolicitarDevolucionExcepcional", new { IdReserva = exception, Monto = 58000m,
    Metodo = "EFECTIVO", Motivo = "PRUEBA AISLADA", IdUsuario = 12 }, commandType: CommandType.StoredProcedure), 50309);
Check(true, "Una devolución excepcional no aumenta el máximo de una cancelación");

var race = await Create(); await Pay(race, 60000); await Cancel(race);
async Task<int> RaceRefund()
{
    await using var c = new SqlConnection(connection); await c.OpenAsync();
    try { await c.ExecuteAsync("res.sp_ProcesarDevolucionCancelacion", new { IdReserva = race, IdUsuario = 12, Motivo = "PRUEBA CONCURRENCIA" }, commandType: CommandType.StoredProcedure); return 0; }
    catch (SqlException e) { return e.Number; }
}
var result = await Task.WhenAll(RaceRefund(), RaceRefund());
Check(result.Count(n => n == 0) == 1 && result.Count(n => n == 50303) == 1 &&
    await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.Pago WHERE IdReserva=@race AND TipoMovimiento='REEMBOLSO'", new { race }) == 1,
    "Dos solicitudes simultáneas producen exactamente una devolución");

var reduced = await Create(); await Pay(reduced, 60000); await Cancel(reduced);
Check((await Refund(reduced, 59000)).MontoProcesado == 59000, "El Jefe reduce una devolución con justificación auditable");
var rejected = await Create(); await Pay(rejected, 60000); await Cancel(rejected);
await Refund(rejected, state: "RECHAZADA");
await Error(() => Refund(rejected), 50303); Check(true, "La devolución rechazada no puede procesarse después");
var noPayment = await Create(); await Cancel(noPayment);
Check(await repo.ObtenerDevolucionAsync(noPayment, default) is null, "Una reserva sin pagos se cancela sin devolución ficticia");

var today = await sql.ExecuteScalarAsync<DateTime>("SELECT CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Central America Standard Time' AS DATE)");
var checkin = await Create(today); var detail = (await repo.ObtenerDetalleAsync(checkin, default))!;
await Pay(checkin, detail.AnticipoRequerido);
await Error(() => sql.ExecuteAsync("hab.sp_CheckIn", new { IdReserva = checkin, IdUsuario = 12 }, commandType: CommandType.StoredProcedure), 50043);
Check(true, "013 rechaza check-in con anticipo y saldo pendiente");
await Pay(checkin, detail.Total - detail.AnticipoRequerido, "PAGO_FINAL");
await sql.ExecuteAsync("hab.sp_CheckIn", new { IdReserva = checkin, IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
Check((await repo.ObtenerDetalleAsync(checkin, default))!.Estado == "CHECKIN", "013 permite check-in completamente pagado");
await Error(() => Cancel(checkin), 50031); Check(true, "No aplica cancelación previa al huésped hospedado");

var discounted = await Create(today);
await sql.ExecuteAsync("res.sp_SolicitarDescuentoExtraordinario", new { IdReserva = discounted, Tipo = "PORCENTAJE", Valor = 10m,
    Motivo = "PRUEBA AISLADA DE DESCUENTO AUTORIZADO", IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
var discountedDetail = (await repo.ObtenerDetalleAsync(discounted, default))!;
Check(discountedDetail.MontoDescuento > 0, "La prueba utiliza un descuento realmente aprobado por el Jefe");
await Pay(discounted, discountedDetail.Total);
await sql.ExecuteAsync("hab.sp_CheckIn", new { IdReserva = discounted, IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
Check((await repo.ObtenerDetalleAsync(discounted, default))!.Estado == "CHECKIN", "Check-in considera el total con descuento aprobado");

var concurrent = await Create(today); var concurrentDetail = (await repo.ObtenerDetalleAsync(concurrent, default))!;
await Pay(concurrent, concurrentDetail.AnticipoRequerido);
async Task<int> PayOrCheckIn(bool pay)
{
    await using var c = new SqlConnection(connection); await c.OpenAsync();
    try {
        if (pay) await c.ExecuteAsync("res.sp_RegistrarPago", new { IdReserva = concurrent, TipoMovimiento = "PAGO_FINAL",
            Metodo = "EFECTIVO", Monto = concurrentDetail.Total - concurrentDetail.AnticipoRequerido, IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
        else await c.ExecuteAsync("hab.sp_CheckIn", new { IdReserva = concurrent, IdUsuario = 12 }, commandType: CommandType.StoredProcedure);
        return 0;
    } catch (SqlException e) { return e.Number; }
}
var concurrentResults = await Task.WhenAll(PayOrCheckIn(true), PayOrCheckIn(false));
Check(concurrentResults[0] == 0 && concurrentResults[1] is 0 or 50043,
    "Pago y check-in simultáneos se serializan sin aceptar un saldo pendiente");
Check((await repo.ObtenerDetalleAsync(concurrent, default))!.SaldoTotal == 0, "El pago concurrente conserva el saldo correcto");

var apiRefund = await Create(); await Pay(apiRefund, 60000); await Cancel(apiRefund);
await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle';");
try
{
    Check((await repo.PoliticaVigenteAsync(default)).Version == 2 && await repo.ObtenerDevolucionAsync(id, default) is not null,
        "rol_api consulta la política y la devolución mediante procedimientos");
    Check(await sql.ExecuteScalarAsync<int>("SELECT HAS_PERMS_BY_NAME('res.DevolucionCancelacion','OBJECT','INSERT')") == 0,
        "rol_api no inserta devoluciones directamente");
    Check((await Refund(apiRefund, actor: accountant)).Estado == "PROCESADA",
        "rol_api procesa la devolución con el permiso financiero existente del contador");
}
finally { await sql.ExecuteAsync("REVERT;"); }
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion") == 240, "Las pruebas no eliminan habitaciones");
Console.WriteLine($"{checks} comprobaciones aprobadas. Solo se utilizó la copia LocalDB HotelFiscalCodex.");
