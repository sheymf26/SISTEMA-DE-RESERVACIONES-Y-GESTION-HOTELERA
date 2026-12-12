using System.Data;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.Dac;

internal static class RetomarRespaldoFinal
{
    private sealed record Shape(string Name, string[] Columns);
    private sealed record Fingerprint(string Name, long Count, string Hash);
    private static string Q(string s)=>"["+s.Replace("]","]]")+"]";
    public static async Task EjecutarAsync(string privateRoot, bool publicacionFinal=false)
    {
        var stage="manifiesto"; var watch=Stopwatch.StartNew();
        var result=new Dictionary<string,object?> { ["AzureConsultado"]=false,["AzureModificado"]=false,["RecuperableVerificado"]=false };
        var path=Path.Combine(privateRoot,"ensayo-revision-final-"+DateTime.UtcNow.ToString("yyyyMMdd-HHmmss")+".json");
        try
        {
            var manifestPath=Directory.GetFiles(privateRoot,"respaldo-revision-final-*.json").OrderDescending().First();
            using var manifest=JsonDocument.Parse(await File.ReadAllTextAsync(manifestPath));
            var file=manifest.RootElement.GetProperty("Archivo").GetString()!;
            if(!Path.GetFullPath(file).StartsWith(Path.GetFullPath(privateRoot)+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))throw new InvalidOperationException("Ruta fuera del almacenamiento privado");
            var sha=Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(file)));
            if(sha!=manifest.RootElement.GetProperty("Sha256").GetString())throw new InvalidOperationException("Huella de respaldo incorrecta");
            var expected=JsonSerializer.Deserialize<List<Fingerprint>>(manifest.RootElement.GetProperty("Antes").GetRawText())!;
            result["Bacpac"]=file;result["Sha256"]=sha;result["ManifiestoOrigen"]=manifestPath;
            var masterConnection=publicacionFinal
                ? @"Server=(localdb)\HotelRevisionPublicacion_20261212C;Database=master;Integrated Security=True;Encrypt=False"
                : @"Server=(localdb)\HotelRevisionFinal_20261211B;Database=master;Integrated Security=True;Encrypt=False";
            await using(var master=new SqlConnection(masterConnection))
            {
                stage="instancia-aislada"; await master.OpenAsync();
                await using var check=new SqlCommand("SELECT SERVERPROPERTY('IsLocalDB')",master);
                if(Convert.ToInt32(await check.ExecuteScalarAsync())!=1)throw new InvalidOperationException("Solo LocalDB");
                check.CommandText="SELECT DB_ID('HotelDB')";
                if(await check.ExecuteScalarAsync() is not DBNull)throw new InvalidOperationException("HotelDB ya existe; se conserva sin sobrescribir");
                // Azure exporta usuarios contenidos. Esta opción se limita a la instancia nueva de laboratorio.
                check.CommandText="EXEC sp_configure 'contained database authentication',1; RECONFIGURE;"; await check.ExecuteNonQueryAsync();
            }
            stage="restauracion-aislada";Console.WriteLine("Restaurando el BACPAC existente en LocalDB nueva; Azure no se consulta.");
            using(var package=BacPackage.Load(file))new DacServices(masterConnection).ImportBacpac(package,"HotelDB",new DacImportOptions{PreserveIdentityLastValues=true,CommandTimeout=120,LongRunningCommandTimeout=0});
            await using var sql=new SqlConnection(masterConnection.Replace("Database=master","Database=HotelDB"));await sql.OpenAsync();
            var shapes=new List<Shape>();
            await using(var cmd=new SqlCommand("SELECT s.name,t.name,c.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id WHERE t.is_ms_shipped=0 AND c.system_type_id<>189 ORDER BY s.name,t.name,c.column_id",sql))
            await using(var reader=await cmd.ExecuteReaderAsync())
            {
                var names=new Dictionary<string,List<string>>();while(await reader.ReadAsync()){var name=Q(reader.GetString(0))+"."+Q(reader.GetString(1));if(!names.ContainsKey(name))names[name]=[];names[name].Add(reader.GetString(2));}
                shapes.AddRange(names.Select(x=>new Shape(x.Key,x.Value.ToArray())));
            }
            async Task<List<Fingerprint>> Hash(bool ignoreVersion=false)
            {
                var rows=new List<Fingerprint>();
                foreach(var shape in shapes.Where(s=>!ignoreVersion||s.Name!="[dbo].[VersionEsquema]"))
                {
                    var hashes=new List<string>();await using var cmd=new SqlCommand($"SELECT (SELECT {string.Join(',',shape.Columns.Select(c=>"t."+Q(c)))} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {shape.Name} t",sql){CommandTimeout=120};
                    await using var reader=await cmd.ExecuteReaderAsync();while(await reader.ReadAsync())hashes.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(reader.GetString(0)))));
                    hashes.Sort(StringComparer.Ordinal);rows.Add(new(shape.Name,hashes.Count,Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('\n',hashes))))));
                }
                return rows.OrderBy(x=>x.Name,StringComparer.Ordinal).ToList();
            }
            stage="comparacion-recuperacion";var recovered=await Hash();
            if(!expected.OrderBy(x=>x.Name,StringComparer.Ordinal).SequenceEqual(recovered))throw new InvalidOperationException("La copia recuperada no coincide");
            result["RecuperableVerificado"]=true;result["Tablas"]=recovered.Count;result["Filas"]=recovered.Sum(x=>x.Count);
            Console.WriteLine($"Recuperación verificada: {recovered.Count} tablas, {recovered.Sum(x=>x.Count)} registros; huellas de datos iguales, excepto ROWVERSION regenerado.");
            var migrationsRoot=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../../Migraciones"));var migrations=new List<object>();result["MigracionesSoloLocalDB"]=migrations;
            foreach(var version in Enumerable.Range(13,6))
            {
                stage="migracion-"+version.ToString("D3");var scriptFile=Directory.GetFiles(migrationsRoot,version.ToString("D3")+"_*.sql").Single();var script=await File.ReadAllTextAsync(scriptFile);
                foreach(var batch in Regex.Split(script,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))if(!string.IsNullOrWhiteSpace(batch)){await using var cmd=new SqlCommand(batch,sql){CommandTimeout=120};await cmd.ExecuteNonQueryAsync();}
                await using var check=new SqlCommand("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=@version",sql);check.Parameters.AddWithValue("@version",version);
                if(Convert.ToInt32(await check.ExecuteScalarAsync())!=1)throw new InvalidOperationException("No se registró la versión");
                migrations.Add(new{Version=version,Correcto=true,Archivo=Path.GetFileName(scriptFile),Sha256=Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(scriptFile)))});Console.WriteLine("Ensayo SOLO LocalDB: "+version.ToString("D3")+" correcto.");
            }
            stage="conservacion";
            if(!expected.Where(x=>x.Name!="[dbo].[VersionEsquema]").OrderBy(x=>x.Name,StringComparer.Ordinal).SequenceEqual(await Hash(true)))throw new InvalidOperationException("El ensayo alteró datos originales");
            result["DatosPreviosConservados"]=true;result["VersionEnsayo"]=18;result["VersionAzureNoModificada"]=12;
            if(publicacionFinal)
            {
                stage="permisos-sonda";
                await using var check=new SqlCommand("EXECUTE AS USER='hotel_api_oracle'",sql);await check.ExecuteNonQueryAsync();
                try
                {
                    check.CommandText="SELECT HAS_PERMS_BY_NAME('dbo.VersionEsquema','OBJECT','SELECT')";
                    if(Convert.ToInt32(await check.ExecuteScalarAsync())!=0)throw new InvalidOperationException("La prueba debe conservar la falta de SELECT directo");
                    check.CommandText="EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida=18";
                    if(Convert.ToInt32(await check.ExecuteScalarAsync())!=18)throw new InvalidOperationException("El rol API no verifica el contrato");
                    check.CommandText="EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida=19";
                    if(Convert.ToInt32(await check.ExecuteScalarAsync())==19)throw new InvalidOperationException("Se admitió un esquema futuro");
                    result["SondaRolApiSinSelectDirecto"]=true;
                }
                finally { check.CommandText="REVERT";await check.ExecuteNonQueryAsync(); }
                check.CommandText="SELECT Activa FROM res.ActivacionPoliticaCancelacion WHERE Id=1";
                if(Convert.ToBoolean(await check.ExecuteScalarAsync()))throw new InvalidOperationException("No activar V2 en ensayo final de secuencia");
                result["PoliticaV2Inactiva"]=true;
            }
            stage="terminado";
        }
        catch(Exception e)
        {
            var errors=new List<int>();for(Exception? x=e;x is not null;x=x.InnerException)if(x is SqlException se)errors.AddRange(se.Errors.Cast<SqlError>().Select(v=>v.Number));
            var known=new[]{"contained database authentication","SQL72014","SQL72045","collation","compatibility level"}.Where(s=>e.ToString().Contains(s,StringComparison.OrdinalIgnoreCase)).ToArray();
            result["Error"]=new{Etapa=stage,Tipo=e.GetType().Name,CodigosSql=errors.Distinct().ToArray(),Indicadores=known};Environment.ExitCode=1;
        }
        result["EtapaFinal"]=stage;result["DuracionMs"]=watch.ElapsedMilliseconds;await File.WriteAllTextAsync(path,JsonSerializer.Serialize(result,new JsonSerializerOptions{WriteIndented=true}));
        Console.WriteLine(JsonSerializer.Serialize(new{EtapaFinal=stage,RecuperableVerificado=result["RecuperableVerificado"],Error=result.GetValueOrDefault("Error"),InformePrivado=path,AzureModificado=false,DuracionMs=watch.ElapsedMilliseconds}));
    }
}
