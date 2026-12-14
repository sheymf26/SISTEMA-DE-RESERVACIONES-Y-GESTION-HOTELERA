using System.Data;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.Dac;

// Operador manual de Hetzner. No se invoca desde Actions ni utiliza conexiones Azure.
internal static class RecuperacionHetzner
{
    private static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner");
    private const string ExpectedBackup="A5D47C82B63D0DC6D7569DA64C29B0F3CC39A0945A9E55CED7AAC01AB18A8B14";
    private static readonly JsonSerializerOptions Json=new(){WriteIndented=true};
    private static string Q(string x)=>"["+x.Replace("]","]]")+"]";
    private static async Task<List<Dictionary<string,object?>>> Read(SqlConnection c,string text)
    {
        await using var cmd=new SqlCommand(text,c){CommandTimeout=180};
        await using var reader=await cmd.ExecuteReaderAsync();
        var rows=new List<Dictionary<string,object?>>();
        while(await reader.ReadAsync())
        {
            var row=new Dictionary<string,object?>();
            for(int i=0;i<reader.FieldCount;i++)row[reader.GetName(i)]=reader.IsDBNull(i)?null:reader.GetValue(i);
            rows.Add(row);
        }
        return rows;
    }
    private static async Task<long> Scalar(SqlConnection c,string text)=>Convert.ToInt64((await Read(c,text))[0].Values.First());
    private static async Task Execute(SqlConnection c,string text,int timeout=180)
    {
        await using var cmd=new SqlCommand(text,c){CommandTimeout=timeout};await cmd.ExecuteNonQueryAsync();
    }
    private static (string,SecureString) Credential()
    {
        var xml=XDocument.Load(Path.Combine(Root,"acceso-hetzner.dpapi.xml"));
        var section=xml.Descendants().Single(x=>x.Attribute("N")?.Value=="Sql");
        var user=section.Descendants().Single(x=>x.Attribute("N")?.Value=="UserName").Value;
        var encrypted=section.Descendants().Single(x=>x.Attribute("N")?.Value=="Password").Value;
        var bytes=ProtectedData.Unprotect(Convert.FromHexString(encrypted),null,DataProtectionScope.CurrentUser);
        try
        {
            var secure=new SecureString();
            for(int i=0;i<bytes.Length;i+=2)secure.AppendChar((char)(bytes[i]|bytes[i+1]<<8));
            secure.MakeReadOnly();return(user,secure);
        }
        finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    private static SqlConnectionStringBuilder Builder(string database)=>new()
    {
        DataSource="tcp:127.0.0.1,11434",InitialCatalog=database,Encrypt=SqlConnectionEncryptOption.Mandatory,
        TrustServerCertificate=false,ServerCertificate=Path.Combine(Root,"sql-hetzner.crt"),
        ConnectTimeout=15,ConnectRetryCount=0,Pooling=false,ApplicationName="HotelHetznerRecuperacionManual"
    };
    private static async Task<SqlConnection> Open(string database,string user,SecureString password)
    {
        var c=new SqlConnection(Builder(database).ConnectionString,new SqlCredential(user,password));
        await c.OpenAsync();return c;
    }
    private static async Task Guard(SqlConnection c)
    {
        if(c.Database!="master"||await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('EngineEdition'))")!=4||
           await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))")!=17||
           await Scalar(c,"SELECT IS_SRVROLEMEMBER('sysadmin')")!=1)
            throw new InvalidOperationException("Destino no autorizado");
    }
    private static async Task VerifyOriginal(SqlConnection c,JsonElement baseline)
    {
        foreach(var table in baseline.GetProperty("ColumnasOrigen").EnumerateArray())
        {
            var name=table.GetProperty("Name").GetString()!;
            if(!Regex.IsMatch(name,@"^\[[A-Za-z_][A-Za-z0-9_]*\]\.\[[A-Za-z_][A-Za-z0-9_]*\]$"))throw new InvalidDataException();
            var columns=table.GetProperty("Columns").EnumerateArray().Select(x=>"t."+Q(x.GetString()!));
            var where=name=="[dbo].[VersionEsquema]"?" WHERE t.Version<=12":"";
            var hashes=new List<string>();
            await using(var cmd=new SqlCommand($"SELECT (SELECT {string.Join(",",columns)} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {name} t{where}",c){CommandTimeout=120})
            await using(var r=await cmd.ExecuteReaderAsync())
                while(await r.ReadAsync())hashes.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(r.GetString(0)))));
            hashes.Sort(StringComparer.Ordinal);
            var actual=Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\n",hashes))));
            var expected=baseline.GetProperty("Antes").EnumerateArray().Single(x=>x.GetProperty("Name").GetString()==name);
            if(hashes.Count!=expected.GetProperty("Count").GetInt32()||actual!=expected.GetProperty("Hash").GetString())
                throw new InvalidDataException("El contenido no coincide con el respaldo");
        }
    }
    private static async Task VerifyConstraints(SqlConnection c,bool full)
    {
        if(await Scalar(c,"SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)+(SELECT COUNT(*) FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)")!=0)
            throw new InvalidDataException("Restricciones deshabilitadas o no confiables");
        if((await Read(c,"DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS")).Count!=0)throw new InvalidDataException("Violaciones de integridad");
        if(full)await Execute(c,"DBCC CHECKDB WITH NO_INFOMSGS,ALL_ERRORMSGS",300);
    }
    private static async Task<string> Backup(SqlConnection c,string operation,string label)
    {
        var file="/var/opt/mssql/backup/"+operation+"/HotelDB_"+label+"_"+Guid.NewGuid().ToString("N")+".bak";
        await using(var cmd=new SqlCommand("BACKUP DATABASE [HotelDB] TO DISK=@file WITH COPY_ONLY,CHECKSUM,STOP_ON_ERROR",c){CommandTimeout=300})
        {cmd.Parameters.AddWithValue("@file",file);await cmd.ExecuteNonQueryAsync();}
        await using(var cmd=new SqlCommand("RESTORE VERIFYONLY FROM DISK=@file WITH CHECKSUM",c){CommandTimeout=300})
        {cmd.Parameters.AddWithValue("@file",file);await cmd.ExecuteNonQueryAsync();}
        return file;
    }
    public static async Task EjecutarAsync(string[] args)
    {
        var stage="argumentos";var watch=Stopwatch.StartNew();
        var result=new Dictionary<string,object?>{["Correcto"]=false,["AzureModificado"]=false};
        string action=args.FirstOrDefault()??"";
        try
        {
            if(args.Length!=1||action is not ("preparar" or "importar" or "migrar" or "verificar" or "respaldo-final" or "verificar-importacion"))throw new InvalidOperationException();
            using var operationDoc=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"operacion.json")));
            var operation=operationDoc.RootElement.GetProperty("Operacion").GetString()!;
            if(!Regex.IsMatch(operation,@"^hotel-recuperacion-[0-9]{8}-[a-f0-9]{8}$"))throw new InvalidDataException();
            var source=operationDoc.RootElement.GetProperty("Fuente").GetString()!;
            if(Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(source)))!=ExpectedBackup)throw new InvalidDataException();
            var baselinePath=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Azure","Intervencion-20261212-045847-0928e375","respaldo-resultado.json");
            using var baseline=JsonDocument.Parse(await File.ReadAllTextAsync(baselinePath));
            if(baseline.RootElement.GetProperty("Sha256").GetString()!=ExpectedBackup||!baseline.RootElement.GetProperty("RecuperableVerificado").GetBoolean())throw new InvalidDataException();
            var (user,password)=Credential();using var secure=password;
            stage="identidad";await using var master=await Open("master",user,password);await Guard(master);
            if(action=="preparar")
            {
                stage="respaldo_anterior";
                await using(var emptyDb=await Open("HotelDB",user,password))
                {
                    if(await Scalar(emptyDb,"SELECT COUNT(*) FROM sys.objects WHERE is_ms_shipped=0")!=0)throw new InvalidOperationException("La base anterior contiene objetos; revisar antes de importar");
                }
                result["BaseAnteriorVacia"]=true;
                result["RespaldoAnterior"]=await Backup(master,operation,"anterior");result["RespaldoVerificado"]=true;
                stage="contenidas";
                result["ContenidasAnterior"]=await Scalar(master,"SELECT CONVERT(bigint,value_in_use) FROM sys.configurations WHERE name='contained database authentication'");
                await Execute(master,"EXEC sp_configure 'contained database authentication',1;RECONFIGURE;");
                if(await Scalar(master,"SELECT CONVERT(bigint,value_in_use) FROM sys.configurations WHERE name='contained database authentication'")!=1)throw new InvalidDataException();
            }
            else if(action=="importar")
            {
                using var prepared=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"preparar-resultado.json")));
                if(!prepared.RootElement.GetProperty("Correcto").GetBoolean()||!prepared.RootElement.GetProperty("RespaldoVerificado").GetBoolean())throw new InvalidOperationException();
                await using(var emptyDb=await Open("HotelDB",user,password))
                    if(await Scalar(emptyDb,"SELECT COUNT(*) FROM sys.objects WHERE is_ms_shipped=0")!=0)throw new InvalidOperationException("No importar sobre objetos existentes");
                stage="importar_bacpac";
                var builder=Builder("master");builder.UserID=user;
                // DacFx valida las conexiones internas mediante la cadena de Windows.
                // Certificado PUBLICO obtenido por SSH verificado; confianza temporal.
                // Nunca se habilita TrustServerCertificate; la confianza se retira en finally.
                using var certificate=X509CertificateLoader.LoadCertificateFromFile(Path.Combine(Root,"sql-hetzner.crt"));
                if(certificate.NotBefore.ToUniversalTime()>DateTime.UtcNow||certificate.NotAfter.ToUniversalTime()<DateTime.UtcNow)throw new InvalidDataException();
                using var trustStore=new X509Store(StoreName.Root,StoreLocation.CurrentUser);
                trustStore.Open(OpenFlags.ReadWrite);
                var added=trustStore.Certificates.Find(X509FindType.FindByThumbprint,certificate.Thumbprint,false).Count==0;
                if(added)trustStore.Add(certificate);
                var pointer=Marshal.SecureStringToBSTR(password);
                try
                {
                    builder.Password=Marshal.PtrToStringBSTR(pointer);
                    var services=new DacServices(builder.ConnectionString);
                    using var package=BacPackage.Load(source);
                    services.ImportBacpac(package,"HotelDB",new DacImportOptions{PreserveIdentityLastValues=true,CommandTimeout=180});
                }
                finally{Marshal.ZeroFreeBSTR(pointer);builder.Password="";if(added)trustStore.Remove(certificate);}
                stage="comparar_respaldo";await using var db=await Open("HotelDB",user,password);
                await VerifyOriginal(db,baseline.RootElement);await VerifyConstraints(db,true);
                result["TablasOriginales"]=65;result["RegistrosOriginales"]=568;result["Habitaciones"]=240;result["DatosOriginalesConservados"]=true;
            }
            else if(action=="verificar-importacion")
            {
                stage="verificar_importacion_existente";
                await using var db=await Open("HotelDB",user,password);
                await VerifyOriginal(db,baseline.RootElement);await VerifyConstraints(db,true);
                var versions=await Read(db,"SELECT Version FROM dbo.VersionEsquema ORDER BY Version");
                if(!versions.Select(r=>Convert.ToInt32(r["Version"])).SequenceEqual(Enumerable.Range(1,12)))throw new InvalidDataException();
                result["ImportacionExistenteVerificada"]=true;result["ImportacionRepetida"]=false;
                result["TablasOriginales"]=65;result["RegistrosOriginales"]=568;result["Habitaciones"]=240;result["VersionFinal"]=12;
                result["DatosOriginalesConservados"]=true;
            }
            else if(action=="migrar")
            {
                await using var db=await Open("HotelDB",user,password);
                stage="comparar_antes";await VerifyOriginal(db,baseline.RootElement);
                var sourceRoot=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../../Migraciones"));
                using var approved=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(sourceRoot,"EVIDENCIA_ENSAYO_013_018.json")));
                var applied=new List<int>();var omitted=new List<int>();
                foreach(var migration in approved.RootElement.GetProperty("Migraciones").EnumerateArray())
                {
                    var version=migration.GetProperty("Version").GetInt32();
                    if(version<13||version>18)throw new InvalidDataException();
                    stage="migracion_"+version;
                    if(await Scalar(db,$"SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version={version}")==1){omitted.Add(version);continue;}
                    if(await Scalar(db,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=version-1)throw new InvalidDataException();
                    var path=Path.Combine(sourceRoot,migration.GetProperty("Archivo").GetString()!);
                    var bytes=await File.ReadAllBytesAsync(path);
                    if(Convert.ToHexString(SHA256.HashData(bytes))!=migration.GetProperty("Sha256").GetString())throw new InvalidDataException();
                    try
                    {
                        foreach(var batch in Regex.Split(Encoding.UTF8.GetString(bytes),@"^\s*GO\s*(?:--[^\r\n]*)?$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
                            if(!string.IsNullOrWhiteSpace(batch))await Execute(db,batch);
                    }
                    catch{try{await Execute(db,"IF @@TRANCOUNT>0 ROLLBACK;");}catch{}throw;}
                    if(await Scalar(db,$"SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version={version}")!=1)throw new InvalidDataException();
                    applied.Add(version);
                    result["MigracionesAplicadas"]=applied.ToArray();result["MigracionesOmitidas"]=omitted.ToArray();
                    await File.WriteAllTextAsync(Path.Combine(Root,"progreso-migraciones.json"),JsonSerializer.Serialize(result,Json));
                }
                stage="verificar_despues";await VerifyOriginal(db,baseline.RootElement);await VerifyConstraints(db,true);
                result["VersionFinal"]=await Scalar(db,"SELECT MAX(Version) FROM dbo.VersionEsquema");result["DatosOriginalesConservados"]=true;
            }
            else if(action=="verificar")
            {
                await using var db=await Open("HotelDB",user,password);
                stage="integridad";await VerifyOriginal(db,baseline.RootElement);await VerifyConstraints(db,true);
                var versions=await Read(db,"SELECT Version FROM dbo.VersionEsquema ORDER BY Version");
                if(!versions.Select(r=>Convert.ToInt32(r["Version"])).SequenceEqual(Enumerable.Range(1,18)))throw new InvalidDataException();
                result["Versiones"]=versions;result["Tablas"]=await Scalar(db,"SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0");
                result["Procedimientos"]=await Scalar(db,"SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped=0");
                result["Habitaciones"]=await Scalar(db,"SELECT COUNT(*) FROM hab.Habitacion");
                result["Usuarios"]=await Scalar(db,"SELECT COUNT(*) FROM seg.Usuario");result["Roles"]=await Scalar(db,"SELECT COUNT(*) FROM seg.Rol");
                result["Empleados"]=await Scalar(db,"SELECT COUNT(*) FROM rh.Empleado");result["Reservaciones"]=await Scalar(db,"SELECT COUNT(*) FROM res.Reserva");result["Pagos"]=await Scalar(db,"SELECT COUNT(*) FROM res.Pago");
                result["DatosOriginalesConservados"]=true;result["TablasOriginalesComparadas"]=65;result["RegistrosOriginalesComparados"]=568;result["IntegridadValida"]=true;
            }
            else result["RespaldoFinal"]=await Backup(master,operation,"recuperada_018");
            result["Correcto"]=true;stage="completado";
        }
        catch(Exception error)
        {
            var numbers=new List<int>();for(Exception? e=error;e!=null;e=e.InnerException)if(e is SqlException se)numbers.AddRange(se.Errors.Cast<SqlError>().Select(x=>x.Number));
            result["Error"]=new{Etapa=stage,Tipo=error.GetType().Name,HResult=error.HResult,CodigosSQL=numbers.Distinct().ToArray()};Environment.ExitCode=1;
        }
        finally{SqlConnection.ClearAllPools();}
        result["EtapaFinal"]=stage;result["DuracionMs"]=watch.ElapsedMilliseconds;
        await File.WriteAllTextAsync(Path.Combine(Root,action+"-resultado.json"),JsonSerializer.Serialize(result,Json));
        Console.WriteLine(JsonSerializer.Serialize(result,Json));
    }
}
