using System.Diagnostics;
using System.Security;
using System.Text.Json;
using Microsoft.Data.SqlClient;

// Modo independiente de SOLO lectura. No invoca instalación, migraciones ni fixtures.
internal static class RevisionFinalAzure
{
    public static async Task EjecutarAsync(string privateRoot, Func<(string User, SecureString Password)> credential)
    {
        var watch = Stopwatch.StartNew(); var stage = "credencial";
        try
        {
            var cred = credential(); using var password = cred.Password;
            var builder = new SqlConnectionStringBuilder { DataSource = "tcp:hotel-sql-progra-2026.database.windows.net,1433", InitialCatalog = "HotelDB", Encrypt = SqlConnectionEncryptOption.Mandatory, TrustServerCertificate = false, ConnectTimeout = 45, ApplicationName = "HotelRevisionFinalSoloLectura" };
            await using var sql = new SqlConnection(builder.ConnectionString, new SqlCredential(cred.User, password));
            stage = "conexion-tls"; await sql.OpenAsync();
            async Task<List<Dictionary<string, object?>>> Read(string query)
            {
                await using var cmd = new SqlCommand(query, sql) { CommandTimeout = 60 };
                await using var reader = await cmd.ExecuteReaderAsync(); var rows = new List<Dictionary<string, object?>>();
                while (await reader.ReadAsync()) { var row = new Dictionary<string, object?>(); for (var i = 0; i < reader.FieldCount; i++) row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i); rows.Add(row); }
                return rows;
            }
            stage = "identidad";
            var identity = await Read("SELECT CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) Servidor,DB_NAME() Base,CONVERT(int,SERVERPROPERTY('EngineEdition')) Motor");
            if ((int)identity[0]["Motor"]! != 5 || (string)identity[0]["Base"]! != "HotelDB") throw new InvalidOperationException("Destino incorrecto");
            stage = "versiones"; var versions = await Read("SELECT Version,Nombre,FechaAplicacion FROM dbo.VersionEsquema ORDER BY Version");
            stage = "tablas"; var tables = await Read("SELECT s.name Esquema,t.name Tabla FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.is_ms_shipped=0 ORDER BY s.name,t.name");
            var counts = new List<object>();
            foreach (var t in tables)
            {
                var schema = (string)t["Esquema"]!; var name = (string)t["Tabla"]!;
                var count = await Read($"SELECT COUNT_BIG(*) Cantidad FROM [{schema.Replace("]", "]]")}].[{name.Replace("]", "]]")}]");
                counts.Add(new { Esquema = schema, Tabla = name, Cantidad = count[0]["Cantidad"] });
            }
            stage = "integridad";
            var constraints = await Read("SELECT name Nombre,'FK' Tipo,is_disabled Deshabilitada,is_not_trusted NoConfiable FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1 UNION ALL SELECT name,'CHECK',is_disabled,is_not_trusted FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1");
            var violations = await Read("DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS");
            stage = "permisos"; var roles = await Read("SELECT IS_ROLEMEMBER('db_owner') EsDbOwner,IS_ROLEMEMBER('rol_api') EsRolApi");
            stage = "modalidad"; var tier = await Read("SELECT edition,service_objective FROM sys.database_service_objectives WHERE database_id=DB_ID()");
            stage = "objetos"; var modules = await Read("SELECT SCHEMA_NAME(schema_id) Esquema,name Nombre,type Tipo FROM sys.objects WHERE is_ms_shipped=0 AND type IN ('P','V','FN','IF','TF','TR') ORDER BY Esquema,Nombre");
            var path = Path.Combine(privateRoot, "revision-final-lectura-" + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + ".json");
            await File.WriteAllTextAsync(path, JsonSerializer.Serialize(new { Correcto = true, FechaUtc = DateTime.UtcNow, Identidad = identity, Versiones = versions, Tablas = counts, RestriccionesNoConfiables = constraints, Violaciones = violations.Count, RolesConexion = roles, Modalidad = tier, Objetos = modules, CambiosEjecutados = false, RespaldoVigenteComprobado = false, DuracionMs = watch.ElapsedMilliseconds }, new JsonSerializerOptions { WriteIndented = true }));
            Console.WriteLine(JsonSerializer.Serialize(new { Correcto = true, Identidad = identity, Versiones = versions, CantidadTablas = counts.Count, RestriccionesNoConfiables = constraints.Count, Violaciones = violations.Count, RolesConexion = roles, Modalidad = tier, InformePrivado = path, CambiosEjecutados = false, DuracionMs = watch.ElapsedMilliseconds }));
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(JsonSerializer.Serialize(new { Correcto = false, Etapa = stage, Excepcion = e.GetType().Name, ErrorSql = e is SqlException se ? (int?)se.Number : null, DuracionMs = watch.ElapsedMilliseconds, CambiosEjecutados = false }));
            Environment.ExitCode = 1;
        }
    }
}
