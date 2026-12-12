using System.Data;
using System.Diagnostics;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.Dac;

internal static class RespaldoRevisionFinal
{
    private sealed record Shape(string Name, string[] Columns);
    private sealed record Fingerprint(string Name, long Count, string Hash);
    private static string Q(string s) => "[" + s.Replace("]", "]]") + "]";
    public static async Task EjecutarAsync(string privateRoot, Func<(string User, SecureString Password)> credential)
    {
        var stage = "credencial"; var watch = Stopwatch.StartNew();
        var report = new Dictionary<string, object?> { ["FechaUtc"] = DateTime.UtcNow, ["AzureModificado"] = false, ["RecuperableVerificado"] = false };
        var suffix = DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N")[..8];
        var file = Path.Combine(privateRoot, "HotelDB-Azure-revision-final-" + suffix + ".bacpac");
        var reportPath = Path.Combine(privateRoot, "respaldo-revision-final-" + suffix + ".json");
        try
        {
            var cred = credential(); using var password = cred.Password;
            var b = new SqlConnectionStringBuilder { DataSource = "tcp:hotel-sql-progra-2026.database.windows.net,1433", InitialCatalog = "HotelDB", Encrypt = SqlConnectionEncryptOption.Mandatory, TrustServerCertificate = false, ConnectTimeout = 45, ApplicationName = "HotelRespaldoFinalLectura" };
            await using var source = new SqlConnection(b.ConnectionString, new SqlCredential(cred.User, password)); stage = "conexion"; await source.OpenAsync();
            await using (var cmd = new SqlCommand("SELECT CONVERT(int,SERVERPROPERTY('EngineEdition'))", source)) if (Convert.ToInt32(await cmd.ExecuteScalarAsync()) != 5) throw new InvalidOperationException("Motor inesperado");
            var shapes = new List<Shape>();
            await using (var cmd = new SqlCommand("SELECT s.name,t.name,c.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id WHERE t.is_ms_shipped=0 AND c.system_type_id<>189 ORDER BY s.name,t.name,c.column_id", source))
            await using (var r = await cmd.ExecuteReaderAsync())
            {
                var cols = new Dictionary<string, List<string>>();
                while (await r.ReadAsync()) { var name = Q(r.GetString(0)) + "." + Q(r.GetString(1)); if (!cols.ContainsKey(name)) cols[name] = []; cols[name].Add(r.GetString(2)); }
                shapes.AddRange(cols.Select(p => new Shape(p.Key, p.Value.ToArray())));
            }
            async Task<List<Fingerprint>> Hash(SqlConnection sql, bool excludeVersion = false)
            {
                var result = new List<Fingerprint>();
                await using var transaction = (SqlTransaction)await sql.BeginTransactionAsync(IsolationLevel.Snapshot);
                foreach (var shape in shapes.Where(s => !excludeVersion || s.Name != "[dbo].[VersionEsquema]"))
                {
                    var rows = new List<string>();
                    await using var cmd = new SqlCommand($"SELECT (SELECT {string.Join(',', shape.Columns.Select(c => "t." + Q(c)))} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {shape.Name} t", sql, transaction) { CommandTimeout = 120 };
                    await using var reader = await cmd.ExecuteReaderAsync();
                    while (await reader.ReadAsync()) rows.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(reader.GetString(0)))));
                    rows.Sort(StringComparer.Ordinal); result.Add(new(shape.Name, rows.Count, Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('\n', rows))))));
                }
                await transaction.CommitAsync(); return result;
            }
            stage = "fotografia-previa"; var before = await Hash(source); report["Antes"] = before;
            if (File.Exists(file)) throw new InvalidOperationException("Respaldo ya existe");
            stage = "exportacion-bacpac"; Console.WriteLine("Etapa: exportación BACPAC privada, sin escrituras en Azure.");
            b.UserID = cred.User; b.Password = new System.Net.NetworkCredential("", password).Password;
            new DacServices(b.ConnectionString).ExportBacpac(file, "HotelDB", new DacExportOptions { CommandTimeout = 120, LongRunningCommandTimeout = 0 }, null);
            b.Clear();
            stage = "comparacion-posterior"; var after = await Hash(source); report["Despues"] = after;
            if (!before.SequenceEqual(after)) throw new InvalidOperationException("Hubo actividad concurrente; se requiere otra ventana para un respaldo verificable");
            report["Archivo"] = file; report["Sha256"] = Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(file)));
            const string labMaster = @"Server=(localdb)\HotelRevisionFinal_20261211;Database=master;Integrated Security=True;Encrypt=False";
            stage = "verificacion-destino-aislado";
            await using (var master = new SqlConnection(labMaster))
            {
                await master.OpenAsync(); await using var check = new SqlCommand("SELECT DB_ID('HotelDB')", master);
                if (await check.ExecuteScalarAsync() is not DBNull) throw new InvalidOperationException("El destino aislado ya contiene HotelDB; no se sobrescribe");
            }
            stage = "restauracion-aislada"; Console.WriteLine("Etapa: restauración de respaldo exclusivamente en LocalDB HotelRevisionFinal_20261211.");
            using (var package = BacPackage.Load(file)) new DacServices(labMaster).ImportBacpac(package, "HotelDB", new DacImportOptions { PreserveIdentityLastValues = true, CommandTimeout = 120, LongRunningCommandTimeout = 0 });
            await using var restored = new SqlConnection(labMaster.Replace("Database=master", "Database=HotelDB")); await restored.OpenAsync();
            stage = "comparacion-restauracion"; var recovered = await Hash(restored);
            if (!before.SequenceEqual(recovered)) throw new InvalidOperationException("La restauración no coincide con la fotografía de origen");
            report["RecuperableVerificado"] = true; report["Tablas"] = recovered.Count; report["Filas"] = recovered.Sum(t => t.Count); report["DestinoAislado"] = @"(localdb)\HotelRevisionFinal_20261211 / HotelDB";
            // El ensayo se permite SOLO en esta instancia nueva, nunca sobre source/Azure.
            stage = "ensayo-migraciones";
            var migrationsRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../Migraciones"));
            var migrations = new List<object>();
            foreach (var version in Enumerable.Range(13, 6))
            {
                var filename = Directory.GetFiles(migrationsRoot, version.ToString("D3") + "_*.sql").Single();
                var text = await File.ReadAllTextAsync(filename);
                foreach (var batch in Regex.Split(text, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase)) if (!string.IsNullOrWhiteSpace(batch)) { await using var cmd = new SqlCommand(batch, restored) { CommandTimeout = 120 }; await cmd.ExecuteNonQueryAsync(); }
                await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=@version", restored); check.Parameters.AddWithValue("@version", version);
                if (Convert.ToInt32(await check.ExecuteScalarAsync()) != 1) throw new InvalidOperationException("El ensayo no registró la versión");
                migrations.Add(new { Version = version, Correcto = true }); Console.WriteLine("Ensayo SOLO LocalDB: " + version.ToString("D3") + " correcto.");
            }
            var unchanged = await Hash(restored, true);
            if (!before.Where(t => t.Name != "[dbo].[VersionEsquema]").SequenceEqual(unchanged)) throw new InvalidOperationException("El ensayo cambió datos anteriores");
            report["MigracionesEnsayadasSoloLocalDB"] = migrations; report["DatosPreviosConservadosEnEnsayo"] = true; report["VersionAzure"] = 12; report["VersionEnsayo"] = 18;
            stage = "terminado";
        }
        catch (Exception e)
        {
            report["Error"] = new { Etapa = stage, Tipo = e.GetType().Name, ErrorSql = e is SqlException se ? (int?)se.Number : null };
            Environment.ExitCode = 1;
        }
        report["EtapaFinal"] = stage; report["DuracionMs"] = watch.ElapsedMilliseconds;
        await File.WriteAllTextAsync(reportPath, JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
        Console.WriteLine(JsonSerializer.Serialize(new { EtapaFinal = stage, RecuperableVerificado = report["RecuperableVerificado"], InformePrivado = reportPath, Error = report.GetValueOrDefault("Error"), AzureModificado = false, DuracionMs = watch.ElapsedMilliseconds }));
    }
}
