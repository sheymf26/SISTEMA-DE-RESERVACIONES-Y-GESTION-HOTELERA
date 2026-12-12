using System.Data;
using System.Diagnostics;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.Dac;

// Operación manual autorizada. No se invoca desde CI ni desde el arranque de la API.
internal static class IntervencionProductiva
{
    private sealed record Shape(string Name, string[] Columns);
    private sealed record Fingerprint(string Name, long Count, string Hash);
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true, PropertyNameCaseInsensitive = true };
    private static string Q(string value) => "[" + value.Replace("]", "]]") + "]";
    private static string HashFile(string path) => Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(path)));
    private static async Task<List<Dictionary<string, object?>>> Read(SqlConnection sql, string text)
    {
        await using var cmd = new SqlCommand(text, sql) { CommandTimeout = 120 };
        await using var reader = await cmd.ExecuteReaderAsync();
        var rows = new List<Dictionary<string, object?>>();
        do
        {
            while (await reader.ReadAsync())
            {
                var row = new Dictionary<string, object?>();
                for (var i = 0; i < reader.FieldCount; i++) row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                rows.Add(row);
            }
        } while (await reader.NextResultAsync());
        return rows;
    }
    private static async Task Execute(SqlConnection sql, string text)
    { await using var cmd = new SqlCommand(text, sql) { CommandTimeout = 180 }; await cmd.ExecuteNonQueryAsync(); }
    private static async Task<int> Scalar(SqlConnection sql, string text)
    { await using var cmd = new SqlCommand(text, sql) { CommandTimeout = 120 }; return Convert.ToInt32(await cmd.ExecuteScalarAsync()); }
    private static async Task<List<Shape>> Shapes(SqlConnection sql)
    {
        var columns = await Read(sql, "SELECT s.name Esquema,t.name Tabla,c.name Columna FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id WHERE t.is_ms_shipped=0 AND c.system_type_id<>189 ORDER BY s.name,t.name,c.column_id");
        return columns.GroupBy(r => Q((string)r["Esquema"]!) + "." + Q((string)r["Tabla"]!))
            .Select(g => new Shape(g.Key, g.Select(r => (string)r["Columna"]!).ToArray())).ToList();
    }
    private static async Task<List<Fingerprint>> Hash(SqlConnection sql, List<Shape> shapes, bool originalVersions = false)
    {
        var output = new List<Fingerprint>();
        await using var transaction = (SqlTransaction)await sql.BeginTransactionAsync(IsolationLevel.Snapshot);
        foreach (var shape in shapes)
        {
            var where = originalVersions && shape.Name == "[dbo].[VersionEsquema]" ? " WHERE t.Version<=12" : "";
            var text = $"SELECT (SELECT {string.Join(',', shape.Columns.Select(c => "t." + Q(c)))} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {shape.Name} t{where}";
            var hashes = new List<string>();
            await using (var cmd = new SqlCommand(text, sql, transaction) { CommandTimeout = 120 })
            await using (var reader = await cmd.ExecuteReaderAsync())
                while (await reader.ReadAsync()) hashes.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(reader.GetString(0)))));
            hashes.Sort(StringComparer.Ordinal);
            output.Add(new(shape.Name, hashes.Count, Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('\n', hashes))))));
        }
        await transaction.CommitAsync();
        return output.OrderBy(x => x.Name, StringComparer.Ordinal).ToList();
    }
    private static async Task AssertIdentity(SqlConnection sql)
    {
        var rows = await Read(sql, "SELECT CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) Servidor,DB_NAME() Base,CONVERT(int,SERVERPROPERTY('EngineEdition')) Motor");
        if ((string)rows[0]["Servidor"]! != "hotel-sql-progra-2026" || (string)rows[0]["Base"]! != "HotelDB" || Convert.ToInt32(rows[0]["Motor"]) != 5)
            throw new InvalidOperationException("Destino incorrecto");
    }
    private static async Task AssertVersions(SqlConnection sql, int max)
    {
        var rows = await Read(sql, "SELECT Version FROM dbo.VersionEsquema ORDER BY Version");
        if (!rows.Select(r => Convert.ToInt32(r["Version"])).SequenceEqual(Enumerable.Range(1, max)))
            throw new InvalidOperationException("Historial no consecutivo o versión inesperada");
    }
    private static async Task AssertConstraints(SqlConnection sql, bool complete)
    {
        if (await Scalar(sql, "SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)+(SELECT COUNT(*) FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)") != 0)
            throw new InvalidOperationException("Restricciones inválidas");
        if (complete && (await Read(sql, "DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS")).Count != 0)
            throw new InvalidOperationException("Violaciones de integridad");
        if (await Scalar(sql, "SELECT COUNT(*) FROM hab.Habitacion") != 240) throw new InvalidOperationException("Inventario inesperado");
    }
    private static void LocalDb(string command, string name)
    {
        if (!Regex.IsMatch(name, "^HotelIntervencion_[0-9]{14}_[a-f0-9]{8}$")) throw new InvalidOperationException("Instancia aislada incorrecta");
        var start = new ProcessStartInfo("SqlLocalDB.exe") { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true };
        start.ArgumentList.Add(command); start.ArgumentList.Add(name); if (command == "create") start.ArgumentList.Add("-s");
        using var process = Process.Start(start)!; process.StandardOutput.ReadToEnd(); process.StandardError.ReadToEnd(); process.WaitForExit();
        if (process.ExitCode != 0) throw new InvalidOperationException("Operación LocalDB rechazada");
    }

    public static async Task EjecutarAsync(string privateRoot, Func<(string User, SecureString Password)> credential, string[] args)
    {
        var stage = "argumentos"; var watch = Stopwatch.StartNew(); string? local = null;
        var result = new Dictionary<string, object?> { ["AzureModificado"] = false, ["MigracionesAplicadas"] = new List<int>() };
        string? output = null;
        try
        {
            if (args.Length != 2 || !Regex.IsMatch(args[1], "^Intervencion-[0-9]{8}-[0-9]{6}-[a-f0-9]{8}$") || args[0] is not ("respaldo" or "migrar"))
                throw new InvalidOperationException("Acción manual inválida");
            var op = Path.Combine(privateRoot, args[1]);
            if (!Directory.Exists(op)) throw new InvalidOperationException("Falta carpeta privada autorizada");
            output = Path.Combine(op, args[0] + "-resultado.json");
            var sourceRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../Migraciones"));
            using var approved = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(sourceRoot, "EVIDENCIA_ENSAYO_013_018.json")));
            foreach (var item in approved.RootElement.GetProperty("Migraciones").EnumerateArray())
                if (HashFile(Path.Combine(sourceRoot, item.GetProperty("Archivo").GetString()!)) != item.GetProperty("Sha256").GetString())
                    throw new InvalidOperationException("Migración diferente al ensayo");
            using var maintenance = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(op, "mantenimiento-oracle.json")));
            if (!maintenance.RootElement.GetProperty("mantenimiento").GetBoolean() || maintenance.RootElement.GetProperty("running").GetBoolean())
                throw new InvalidOperationException("Mantenimiento no confirmado");
            var cred = credential(); using var password = cred.Password;
            var builder = new SqlConnectionStringBuilder { DataSource = "tcp:hotel-sql-progra-2026.database.windows.net,1433", InitialCatalog = "HotelDB", Encrypt = SqlConnectionEncryptOption.Mandatory, TrustServerCertificate = false, ConnectTimeout = 45, ApplicationName = "HotelIntervencionAutorizada" };
            await using var sql = new SqlConnection(builder.ConnectionString, new SqlCredential(cred.User, password));
            stage = "conexion-tls"; await sql.OpenAsync(); await AssertIdentity(sql);
            if (args[0] == "respaldo")
            {
                stage = "estado-inicial"; await AssertVersions(sql, 12); await AssertConstraints(sql, true);
                var shapes = await Shapes(sql); var before = await Hash(sql, shapes);
                result["ColumnasOrigen"] = shapes; result["Antes"] = before;
                result["ObjetosAntes"] = await Read(sql, "SELECT SCHEMA_NAME(schema_id) Esquema,name Nombre,type Tipo FROM sys.objects WHERE is_ms_shipped=0 AND type IN('U','P','V','FN','IF','TF','TR') ORDER BY Esquema,Nombre");
                var file = Path.Combine(op, "HotelDB-antes-013-" + Guid.NewGuid().ToString("N") + ".bacpac");
                stage = "exportacion"; Console.WriteLine("Respaldo vigente: exportando a almacenamiento privado.");
                builder.UserID = cred.User; builder.Password = new System.Net.NetworkCredential("", password).Password;
                try { new DacServices(builder.ConnectionString).ExportBacpac(file, "HotelDB", new DacExportOptions { VerifyExtraction = true, TempDirectoryForTableData = op, CommandTimeout = 120, LongRunningCommandTimeout = 0 }, null); }
                finally { builder.Clear(); }
                if (!before.SequenceEqual(await Hash(sql, shapes))) throw new InvalidOperationException("Actividad durante respaldo");
                result["Archivo"] = file; result["Sha256"] = HashFile(file);
                local = "HotelIntervencion_" + DateTime.UtcNow.ToString("yyyyMMddHHmmss") + "_" + Guid.NewGuid().ToString("N")[..8];
                stage = "instancia-nueva"; LocalDb("create", local);
                var masterString = $@"Server=(localdb)\{local};Database=master;Integrated Security=True;Encrypt=False";
                await using (var master = new SqlConnection(masterString))
                {
                    await master.OpenAsync();
                    if (await Scalar(master, "SELECT CONVERT(int,SERVERPROPERTY('IsLocalDB'))") != 1 || await Scalar(master, "SELECT ISNULL(DB_ID('HotelDB'),0)") != 0)
                        throw new InvalidOperationException("Copia aislada no vacía");
                    await Execute(master, "EXEC sp_configure 'contained database authentication',1; RECONFIGURE;");
                }
                stage = "restauracion"; Console.WriteLine("Respaldo vigente: restaurando exclusivamente en LocalDB nueva.");
                using (var package = BacPackage.Load(file)) new DacServices(masterString).ImportBacpac(package, "HotelDB", new DacImportOptions { PreserveIdentityLastValues = true, CommandTimeout = 120, LongRunningCommandTimeout = 0 });
                await using (var recovered = new SqlConnection(masterString.Replace("Database=master", "Database=HotelDB")))
                {
                    await recovered.OpenAsync();
                    if (!before.SequenceEqual(await Hash(recovered, shapes))) throw new InvalidOperationException("Recuperación diferente al origen");
                }
                result["RecuperableVerificado"] = true; result["DestinoAislado"] = local;
                result["TablasOriginales"] = before.Count; result["RegistrosOriginales"] = before.Sum(r => r.Count); result["Habitaciones"] = 240;
            }
            else
            {
                stage = "garantias";
                using var backup = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(op, "respaldo-resultado.json")));
                using var gate = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(op, "autorizacion-migraciones.json")));
                if (!backup.RootElement.GetProperty("RecuperableVerificado").GetBoolean() ||
                    HashFile(backup.RootElement.GetProperty("Archivo").GetString()!) != backup.RootElement.GetProperty("Sha256").GetString() ||
                    !gate.RootElement.GetProperty("EscritoresExternosControlados").GetBoolean() ||
                    !gate.RootElement.GetProperty("MantenimientoDrenado").GetBoolean() ||
                    gate.RootElement.GetProperty("Nonce").GetString() != maintenance.RootElement.GetProperty("nonce").GetString())
                    throw new InvalidOperationException("Falta garantía de recuperación/drenaje");
                if (await Scalar(sql, "SELECT ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','VIEW DATABASE STATE'),0)") != 1)
                    throw new InvalidOperationException("Visibilidad insuficiente");
                var remaining = await Scalar(sql, "SELECT (SELECT COUNT(*) FROM sys.dm_exec_sessions WHERE is_user_process=1 AND session_id<>@@SPID AND database_id=DB_ID())+(SELECT COUNT(*) FROM sys.dm_exec_requests WHERE session_id<>@@SPID AND database_id=DB_ID())+(SELECT COUNT(DISTINCT dt.transaction_id) FROM sys.dm_tran_database_transactions dt LEFT JOIN sys.dm_tran_session_transactions st ON st.transaction_id=dt.transaction_id WHERE dt.database_id=DB_ID() AND dt.database_transaction_type<>3 AND dt.transaction_id<>CURRENT_TRANSACTION_ID() AND (st.session_id IS NULL OR st.session_id<>@@SPID))");
                if (remaining != 0) throw new InvalidOperationException("Conexiones ajenas activas");
                var shapes = JsonSerializer.Deserialize<List<Shape>>(backup.RootElement.GetProperty("ColumnasOrigen").GetRawText(), Json)!;
                var before = JsonSerializer.Deserialize<List<Fingerprint>>(backup.RootElement.GetProperty("Antes").GetRawText(), Json)!;
                await AssertVersions(sql, 12);
                foreach (var item in approved.RootElement.GetProperty("Migraciones").EnumerateArray())
                {
                    var version = item.GetProperty("Version").GetInt32(); stage = "migracion-" + version;
                    if (await Scalar(sql, "SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=" + version) != 0)
                        throw new InvalidOperationException("No repetir una migración registrada");
                    result["AzureModificado"] = true;
                    var text = await File.ReadAllTextAsync(Path.Combine(sourceRoot, item.GetProperty("Archivo").GetString()!));
                    foreach (var batch in Regex.Split(text, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
                        if (!string.IsNullOrWhiteSpace(batch)) await Execute(sql, batch);
                    if (await Scalar(sql, "SELECT @@TRANCOUNT") != 0) throw new InvalidOperationException("Migración no confirmó su transacción");
                    await AssertVersions(sql, version); await AssertConstraints(sql, false);
                    if (version >= 14)
                    {
                        var verify = version == 14 ? "Verificar_013_014.sql" : "Verificar_" + version.ToString("D3") + ".sql";
                        var results = await Read(sql, await File.ReadAllTextAsync(Path.Combine(sourceRoot, verify)));
                        if (results.Any(row => row.TryGetValue("Resultado", out var value) && Equals(value, "FALTA"))) throw new InvalidOperationException("Objeto esperado ausente");
                        foreach (var row in results)
                        foreach (var pair in row)
                            if ((pair.Key.Contains("Inconsisten") || pair.Key.Contains("Invalid") || pair.Key.Contains("Duplicad") || pair.Key is "ReservasNuevasSinAceptacion" or "AusenciasSinResumenValido" or "SalidasAnterioresAlIngreso" or "ReservasSinEstadoOperativo" or "HospedajesInferidosSinCheckIn" or "FechasInventadasEnHistorialLegado") && Convert.ToInt64(pair.Value) != 0)
                                throw new InvalidOperationException("Validación de módulo rechazada");
                        if (results.Any(row => row.ContainsKey("RestriccionNoValidada") || row.ContainsKey("RestriccionNoConfiable") || row.ContainsKey("TriggerDeshabilitado"))) throw new InvalidOperationException("Restricción o trigger inválido");
                    }
                    ((List<int>)result["MigracionesAplicadas"]!).Add(version);
                    await File.WriteAllTextAsync(output, JsonSerializer.Serialize(result, Json));
                    Console.WriteLine("Migración " + version.ToString("D3") + " aplicada y verificada.");
                }
                stage = "conservacion-final";
                if (!before.SequenceEqual(await Hash(sql, shapes, true))) throw new InvalidOperationException("Cambió un registro original");
                await AssertConstraints(sql, true);
                if (await Scalar(sql, "SELECT CONVERT(int,Activa) FROM res.ActivacionPoliticaCancelacion WHERE Id=1") != 0) throw new InvalidOperationException("Política V2 activa");
                var users = await Read(sql, "SELECT p.name Usuario FROM sys.database_role_members m JOIN sys.database_principals r ON r.principal_id=m.role_principal_id JOIN sys.database_principals p ON p.principal_id=m.member_principal_id WHERE r.name='rol_api'");
                foreach (var user in users)
                {
                    await Execute(sql, "EXECUTE AS USER=N'" + ((string)user["Usuario"]!).Replace("'", "''") + "'");
                    try
                    {
                        if (await Scalar(sql, "EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida=18") != 18 ||
                            await Scalar(sql, "EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida=19") == 19 ||
                            await Scalar(sql, "SELECT HAS_PERMS_BY_NAME('dbo.VersionEsquema','OBJECT','SELECT')") != 0)
                            throw new InvalidOperationException("Permisos de la sonda incorrectos");
                    }
                    finally { await Execute(sql, "REVERT"); }
                }
                if (users.Count == 0) throw new InvalidOperationException("Falta usuario API");
                result["VersionAzure"] = 18; result["DatosOriginalesConservados"] = true; result["Habitaciones"] = 240;
                result["TablasOriginales"] = before.Count; result["RegistrosOriginales"] = before.Sum(x => x.Count);
                result["PoliticaV2Activa"] = false; result["UsuariosApiVerificados"] = users.Count; result["IntegridadValida"] = true;
                result["ObjetosDespues"] = await Read(sql, "SELECT SCHEMA_NAME(schema_id) Esquema,name Nombre,type Tipo FROM sys.objects WHERE is_ms_shipped=0 AND type IN('U','P','V','FN','IF','TF','TR') ORDER BY Esquema,Nombre");
            }
            stage = "terminado"; result["Correcto"] = true;
        }
        catch (Exception error)
        {
            var numbers = new List<int>();
            for (Exception? current = error; current != null; current = current.InnerException)
                if (current is SqlException se) numbers.AddRange(se.Errors.Cast<SqlError>().Select(e => e.Number));
            result["Correcto"] = false; result["Error"] = new { Etapa = stage, Tipo = error.GetType().Name, CodigosSql = numbers.Distinct().ToArray() };
            Environment.ExitCode = 1;
        }
        finally
        {
            SqlConnection.ClearAllPools();
            if (local != null) try { LocalDb("stop", local); } catch { result["CopiaLocalPendienteDeDetener"] = local; }
        }
        result["EtapaFinal"] = stage; result["DuracionMs"] = watch.ElapsedMilliseconds;
        if (output != null) await File.WriteAllTextAsync(output, JsonSerializer.Serialize(result, Json));
        Console.WriteLine(JsonSerializer.Serialize(new { Correcto = result.GetValueOrDefault("Correcto"), Etapa = stage, Error = result.GetValueOrDefault("Error"), Recuperable = result.GetValueOrDefault("RecuperableVerificado"), VersionAzure = result.GetValueOrDefault("VersionAzure"), DatosConservados = result.GetValueOrDefault("DatosOriginalesConservados"), Tablas = result.GetValueOrDefault("TablasOriginales"), Registros = result.GetValueOrDefault("RegistrosOriginales"), DuracionMs = watch.ElapsedMilliseconds }));
    }
}
