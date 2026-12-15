using System.Data;
using System.Diagnostics;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Xml.Linq;
using Microsoft.Data.SqlClient;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Seguridad;

await Presentacion.Run(args);

internal static partial class Presentacion
{
    internal static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Presentacion-20261215");
    internal static readonly string Data=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../"));
    internal const string Clone="HotelDB_Presentacion_20261215_862d94";
    internal static readonly JsonSerializerOptions Json=new(){WriteIndented=true,PropertyNameCaseInsensitive=true};
    internal static string Stage="inicio";
    internal sealed class Cuenta
    {
        public string Rol{get;set;}="";public string Usuario{get;set;}="";public string Nombre{get;set;}="";
        public string Identificacion{get;set;}="";public string Correo{get;set;}="";public int IdPuesto{get;set;}
        public string Inicial{get;set;}="";public string HashInicial{get;set;}="";
        public string? ClaveClon{get;set;}public string? ClaveProduccion{get;set;}
    }
    internal static async Task Run(string[] args)
    {
        var mode=args.SingleOrDefault()??"";object result;
        try
        {
            result=mode switch
            {
                "preparar"=>await Prepare(),"restaurar-clon"=>await Restore(),"ensayar"=>await Rehearse(),
                "api-clon"=>await ApiClone(),"aplicar"=>await Apply(),"api-produccion"=>await TestApi(false,new Uri("https://hotel-api-cr.duckdns.org")),
                _=>throw new InvalidOperationException()
            };
        }
        catch(Exception e)
        {
            var numbers=new List<int>();var sqlObjects=new List<string>();for(Exception? x=e;x!=null;x=x.InnerException)if(x is SqlException s){numbers.AddRange(s.Errors.Cast<SqlError>().Select(a=>a.Number));foreach(SqlError err in s.Errors){if(!string.IsNullOrWhiteSpace(err.Procedure))sqlObjects.Add(err.Procedure);foreach(System.Text.RegularExpressions.Match match in System.Text.RegularExpressions.Regex.Matches(err.Message,@"(?:constraint|index|object) '([A-Za-z0-9_.]+)'"))sqlObjects.Add(match.Groups[1].Value);}}
            result=new{Correcto=false,Modo=mode,Etapa=Stage,Tipo=e.GetType().Name,SQL=numbers.Distinct().ToArray(),ObjetosSQL=sqlObjects.Distinct().ToArray()};Environment.ExitCode=1;
        }
        var text=JsonSerializer.Serialize(result,Json);await File.WriteAllTextAsync(Path.Combine(Root,mode+"-resultado.json"),text);Console.WriteLine(text);
    }
    internal static string Q(string x)=>"["+x.Replace("]","]]")+"]";
    internal static string L(string x)=>"N'"+x.Replace("'","''")+"'";
    internal static string Digest(string file)=>Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(file)));
    internal static void Proof(string file)
    {
        using var d=JsonDocument.Parse(File.ReadAllText(Path.Combine(Root,file)));
        if(!d.RootElement.GetProperty("Correcto").GetBoolean())throw new InvalidOperationException();
    }
    internal static (string,SecureString) Credential(bool api=false)
    {
        var folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner");
        var x=XDocument.Load(Path.Combine(folder,api?"cuenta-api.dpapi.xml":"acceso-hetzner.dpapi.xml"));
        var section=api?x.Root!:x.Descendants().Single(e=>e.Attribute("N")?.Value=="Sql");
        var name=section.Descendants().Single(e=>e.Attribute("N")?.Value=="UserName").Value;
        var bytes=ProtectedData.Unprotect(Convert.FromHexString(section.Descendants().Single(e=>e.Attribute("N")?.Value=="Password").Value),null,DataProtectionScope.CurrentUser);
        try{var s=new SecureString();for(int i=0;i<bytes.Length;i+=2)s.AppendChar((char)(bytes[i]|bytes[i+1]<<8));s.MakeReadOnly();return(name,s);}
        finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    internal static SqlConnectionStringBuilder Builder(string database)=>new()
    {
        DataSource="tcp:127.0.0.1,11436",InitialCatalog=database,Encrypt=SqlConnectionEncryptOption.Mandatory,TrustServerCertificate=false,
        ServerCertificate=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner","sql-hetzner.crt"),
        HostNameInCertificate="hotel-sql.hetzner.internal",Pooling=false,ConnectTimeout=15,ConnectRetryCount=0,ApplicationName="HotelPresentacion020"
    };
    internal static async Task<SqlConnection> Open(string db="HotelDB")
    {
        if(db!="master"&&db!="HotelDB"&&db!=Clone)throw new InvalidOperationException();
        var (u,p)=Credential();var c=new SqlConnection(Builder(db).ConnectionString,new SqlCredential(u,p));await c.OpenAsync();
        if(await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('EngineEdition'))")!=4||await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))")!=17)throw new InvalidOperationException();
        return c;
    }
    internal static async Task<List<Dictionary<string,object?>>> Read(SqlConnection c,string text,params SqlParameter[] pars)
    {
        using var cmd=new SqlCommand(text,c){CommandTimeout=120};cmd.Parameters.AddRange(pars);using var reader=await cmd.ExecuteReaderAsync();
        var rows=new List<Dictionary<string,object?>>();while(await reader.ReadAsync()){var row=new Dictionary<string,object?>();for(int i=0;i<reader.FieldCount;i++)row[reader.GetName(i)]=reader.IsDBNull(i)?null:reader.GetValue(i);rows.Add(row);}return rows;
    }
    internal static async Task<long> Scalar(SqlConnection c,string text)=>Convert.ToInt64((await Read(c,text))[0].Values.First());
    internal static async Task Exec(SqlConnection c,string text,params SqlParameter[] pars)
    {using var cmd=new SqlCommand(text,c){CommandTimeout=180};cmd.Parameters.AddRange(pars);await cmd.ExecuteNonQueryAsync();}
    internal static string FreshPassword()
    {
        string value;do{value=RandomNumberGenerator.GetString("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789!@#%",22);}
        while(!value.Any(char.IsDigit)||!value.Any(char.IsUpper)||!value.Any(char.IsLower)||!value.Any(x=>!char.IsLetterOrDigit(x)));
        PoliticaPassword.Validar(value);return value;
    }
    internal static List<Cuenta> Accounts()
    {
        var bytes=ProtectedData.Unprotect(File.ReadAllBytes(Path.Combine(Root,"credenciales.dpapi")),null,DataProtectionScope.CurrentUser);
        try{return JsonSerializer.Deserialize<List<Cuenta>>(bytes,Json)!;}finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    internal static void SaveAccounts(List<Cuenta> values)
    {
        var bytes=JsonSerializer.SerializeToUtf8Bytes(values,Json);try{File.WriteAllBytes(Path.Combine(Root,"credenciales.dpapi"),ProtectedData.Protect(bytes,null,DataProtectionScope.CurrentUser));}
        finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    internal static async Task<object> Prepare()
    {
        Stage="plan";using var c=await Open();await Guard(c);
        using var plan=JsonDocument.Parse(File.ReadAllText(Path.Combine(Data,"catalogo-presentacion.json")));
        if(File.Exists(Path.Combine(Root,"credenciales.dpapi")))
        {var old=Accounts();if(old.Count!=7)throw new InvalidDataException();return new{Correcto=true,Cuentas=old.Select(x=>new{x.Rol,x.Usuario}),Reutilizadas=true};}
        var accounts=new List<Cuenta>();var hasher=new HasherPasswordIdentity();
        foreach(var item in plan.RootElement.GetProperty("rolesNuevos").EnumerateArray())
        {
            var role=item.GetProperty("rol").GetString()!;var user=item.GetProperty("usuario").GetString()!;
            var puestos=await Read(c,"SELECT p.IdPuesto FROM rh.Puesto p JOIN seg.Rol r ON r.IdRol=p.IdRol WHERE r.Codigo=@r AND r.Activo=1 AND p.Activo=1",new SqlParameter("@r",role));
            if(puestos.Count!=1||await Scalar(c,"SELECT COUNT(*) FROM seg.Usuario WHERE NombreUsuario="+L(user))!=0)throw new InvalidDataException();
            var pwd=FreshPassword();accounts.Add(new(){Rol=role,Usuario=user,Nombre=item.GetProperty("nombre").GetString()!,
                Identificacion=item.GetProperty("identificacion").GetString()!,Correo="presentacion."+role.ToLowerInvariant()+"@hotel.example.invalid",
                IdPuesto=Convert.ToInt32(puestos[0]["IdPuesto"]),Inicial=pwd,HashInicial=hasher.Hashear(pwd)});
        }
        if(accounts.Select(a=>a.Inicial).Distinct().Count()!=7)throw new InvalidDataException();SaveAccounts(accounts);
        return new{Correcto=true,Cuentas=accounts.Select(a=>new{a.Rol,a.Usuario}),Credenciales="DPAPI local; no se imprimen",Version=20};
    }
    internal static async Task Guard(SqlConnection c)
    {
        if(!(await Read(c,"SELECT Version FROM dbo.VersionEsquema ORDER BY Version")).Select(x=>Convert.ToInt32(x["Version"])).SequenceEqual(Enumerable.Range(1,20))||
           await Scalar(c,"SELECT COUNT(*) FROM hab.Habitacion")!=240||await Scalar(c,"SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0")!=83||
           await Scalar(c,"SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped=0")!=185)throw new InvalidDataException();
        if(await Scalar(c,"SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)+(SELECT COUNT(*) FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)")!=0)throw new InvalidDataException();
    }
    internal static async Task<object> Restore()
    {
        Stage="restaurar-clon";Proof("respaldo-antes.json");Proof("copia-respaldo-antes.json");
        using var copy=JsonDocument.Parse(File.ReadAllText(Path.Combine(Root,"copia-respaldo-antes.json")));
        if(Digest(copy.RootElement.GetProperty("Archivo").GetString()!)!=copy.RootElement.GetProperty("SHA256").GetString()!.ToUpperInvariant())throw new InvalidDataException();
        using var backup=JsonDocument.Parse(File.ReadAllText(Path.Combine(Root,"respaldo-antes.json")));var file=backup.RootElement.GetProperty("Archivo").GetString()!;
        if(!file.StartsWith("/var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/HotelDB_020_pre_presentacion_",StringComparison.Ordinal))throw new InvalidDataException();
        using var c=await Open("master");if(await Scalar(c,"SELECT COUNT(*) FROM sys.databases WHERE name="+L(Clone))!=0)throw new InvalidOperationException();
        var files=await Read(c,"RESTORE FILELISTONLY FROM DISK=@file",new SqlParameter("@file",file));
        if(files.Count!=2)throw new InvalidDataException();
        var moves=files.Select(x=>"MOVE "+L((string)x["LogicalName"]!)+" TO "+L("/var/opt/mssql/data/"+Clone+((string)x["Type"]! =="L"?".ldf":".mdf")));
        await Exec(c,"RESTORE DATABASE "+Q(Clone)+" FROM DISK=@file WITH CHECKSUM,"+string.Join(",",moves),new SqlParameter("@file",file));
        await Exec(c,"ALTER DATABASE "+Q(Clone)+" SET TRUSTWORTHY OFF;ALTER DATABASE "+Q(Clone)+" SET DB_CHAINING OFF;");
        c.ChangeDatabase(Clone);await Guard(c);
        if(await Scalar(c,"SELECT COUNT(*) FROM sys.service_queues WHERE is_ms_shipped=0 AND is_activation_enabled=1")!=0||
           await Scalar(c,"SELECT COUNT(*) FROM sys.sql_expression_dependencies WHERE referenced_database_name IS NOT NULL OR referenced_server_name IS NOT NULL")!=0)throw new InvalidDataException();
        return new{Correcto=true,Base=Clone,Version=20,Trustworthy=false,DbChaining=false,ActivacionColas=false,DependenciasExternas=false};
    }
    internal static async Task<string> SnapshotSql(SqlConnection c)
    {
        var columns=await Read(c,"SELECT SCHEMA_NAME(t.schema_id) S,t.name T,col.name C FROM sys.tables t JOIN sys.columns col ON col.object_id=t.object_id WHERE t.is_ms_shipped=0 AND col.system_type_id<>189 ORDER BY S,T,col.column_id");
        return string.Join(" UNION ALL ",columns.GroupBy(x=>Q((string)x["S"]!)+"."+Q((string)x["T"]!)).Select(g=>
            "SELECT "+L(g.Key)+" Tabla,CONVERT(varchar(64),HASHBYTES('SHA2_256',(SELECT "+string.Join(",",g.Select(x=>"t."+Q((string)x["C"]!)))+
            " FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES)),2) Huella FROM "+g.Key+" t"));
    }
    internal static async Task<Dictionary<string,int>> Snapshot(SqlConnection c,string query)
    {
        var rows=await Read(c,query);return rows.Select(r=>(string)r["Tabla"]!+":"+(string)r["Huella"]!).GroupBy(x=>x).ToDictionary(g=>g.Key,g=>g.Count());
    }
    internal static void Preserved(Dictionary<string,int> before,Dictionary<string,int> after)
    {if(before.Any(x=>!after.TryGetValue(x.Key,out var count)||count<x.Value))throw new InvalidDataException("Cambios no previstos en registros anteriores");}
    internal static bool Same(Dictionary<string,int> a,Dictionary<string,int> b)=>a.Count==b.Count&&a.All(x=>b.GetValueOrDefault(x.Key)==x.Value);
    internal static async Task<string> Schema(SqlConnection c)
    {
        var rows=await Read(c,"SELECT SCHEMA_NAME(o.schema_id) S,o.name N,o.type T,m.definition D FROM sys.objects o LEFT JOIN sys.sql_modules m ON m.object_id=o.object_id WHERE o.is_ms_shipped=0 ORDER BY S,N,T");
        return Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(rows)));
    }
    internal static async Task Begin(SqlConnection c)
    {await Exec(c,"SET XACT_ABORT ON;SET DEADLOCK_PRIORITY LOW;SET LOCK_TIMEOUT 5000;SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;BEGIN TRANSACTION;DECLARE @l int;EXEC @l=sys.sp_getapplock @Resource=N'HotelDB.DatosPresentacion020',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=5000;IF @l<0 THROW 52920,N'Carga ocupada',1;");}
    internal static async Task Seed(SqlConnection c)
    {
        var accounts=Accounts();var admin=await Scalar(c,"SELECT MIN(u.IdUsuario) FROM seg.Usuario u JOIN seg.UsuarioRol ur ON ur.IdUsuario=u.IdUsuario JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE r.Codigo='JEFE' AND u.Activo=1");
        var values=JsonSerializer.Serialize(accounts.Select(a=>new{a.Rol,a.Usuario,a.Nombre,a.Identificacion,a.Correo,PasswordHash=a.HashInicial,a.IdPuesto}));
        await Exec(c,await File.ReadAllTextAsync(Path.Combine(Data,"CargarDatos020.sql")),
            new SqlParameter("@Catalogo",SqlDbType.NVarChar,-1){Value=await File.ReadAllTextAsync(Path.Combine(Data,"catalogo-presentacion.json"))},
            new SqlParameter("@Credenciales",SqlDbType.NVarChar,-1){Value=values},new SqlParameter("@Fotos",SqlDbType.NVarChar,-1){Value=await File.ReadAllTextAsync(Path.Combine(Data,"fotos-habitaciones.json"))},
            new SqlParameter("@IdAdministrador",SqlDbType.Int){Value=checked((int)admin)});
    }
    internal static async Task Validate(SqlConnection c)
    {
        await Guard(c);
        if(await Scalar(c,"SELECT COUNT(DISTINCT IdHabitacion) FROM hab.HabitacionFoto")!=240)throw new InvalidDataException();
        foreach(var account in Accounts())
            if(await Scalar(c,"SELECT COUNT(*) FROM seg.Usuario u JOIN seg.UsuarioRol ur ON ur.IdUsuario=u.IdUsuario JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE u.NombreUsuario="+L(account.Usuario)+" AND r.Codigo="+L(account.Rol)+" AND u.Activo=1")!=1)throw new InvalidDataException();
        using var catalog=JsonDocument.Parse(File.ReadAllText(Path.Combine(Data,"catalogo-presentacion.json")));
        foreach(var p in catalog.RootElement.GetProperty("productos").EnumerateArray())
            if(await Scalar(c,"SELECT COUNT(*) FROM coc.ProductoMenu WHERE Nombre="+L(p.GetProperty("nombre").GetString()!)+" AND Disponible=1 AND Stock IS NULL")!=1)throw new InvalidDataException();
        if((await Read(c,"DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS")).Count!=0)throw new InvalidDataException();
    }
    internal static async Task<object> Rehearse()
    {
        Stage="ensayar-base";using var c=await Open(Clone);await Guard(c);var query=await SnapshotSql(c);var schema=await Schema(c);Stage="ensayar-huellas";var before=await Snapshot(c,query);
        try{await Begin(c);Stage="ensayar-carga-rollback";await Seed(c);Preserved(before,await Snapshot(c,query));await Exec(c,"ROLLBACK;");}
        catch{try{await Exec(c,"IF @@TRANCOUNT>0 ROLLBACK;");}catch{}throw;}
        if(!Same(before,await Snapshot(c,query))||schema!=await Schema(c))throw new InvalidDataException("Rollback");
        try
        {
            await Begin(c);await Seed(c);var first=await Snapshot(c,query);Preserved(before,first);await Validate(c);
            await Seed(c);if(!Same(first,await Snapshot(c,query))||schema!=await Schema(c))throw new InvalidDataException("Idempotencia");
            await Exec(c,"COMMIT;SET TRANSACTION ISOLATION LEVEL READ COMMITTED;SET LOCK_TIMEOUT -1;");
        }
        catch{try{await Exec(c,"IF @@TRANCOUNT>0 ROLLBACK;");}catch{}throw;}
        await Exec(c,"DBCC CHECKDB WITH NO_INFOMSGS,ALL_ERRORMSGS");
        return new{Correcto=true,Base=Clone,Rollback=true,Idempotencia=true,RegistrosPreviosConservados=true,RegistrosPrevios=before.Values.Sum(),
            EsquemaSinCambios=true,Version=20,UsuariosNuevos=7,ProductosNuevos=31,Fotos=240,
            ScriptSHA256=Digest(Path.Combine(Data,"CargarDatos020.sql")),CatalogoSHA256=Digest(Path.Combine(Data,"catalogo-presentacion.json")),FotosSHA256=Digest(Path.Combine(Data,"fotos-habitaciones.json"))};
    }
    internal static async Task<object> Apply()
    {
        Stage="aplicar";Proof("ensayar-resultado.json");Proof("api-clon-resultado.json");Proof("fotos-copiadas.json");Proof("copia-respaldo-antes.json");
        using var proof=JsonDocument.Parse(File.ReadAllText(Path.Combine(Root,"ensayar-resultado.json")));
        foreach(var pair in new[]{("ScriptSHA256","CargarDatos020.sql"),("CatalogoSHA256","catalogo-presentacion.json"),("FotosSHA256","fotos-habitaciones.json")})
            if(proof.RootElement.GetProperty(pair.Item1).GetString()!=Digest(Path.Combine(Data,pair.Item2)))throw new InvalidDataException();
        using var c=await Open();await Guard(c);var query=await SnapshotSql(c);var schema=await Schema(c);
        int previous=0;try
        {
            await Begin(c);var before=await Snapshot(c,query);previous=before.Values.Sum();await Seed(c);
            Preserved(before,await Snapshot(c,query));await Validate(c);if(schema!=await Schema(c))throw new InvalidDataException();
            await Exec(c,"COMMIT;SET TRANSACTION ISOLATION LEVEL READ COMMITTED;SET LOCK_TIMEOUT -1;");
        }
        catch{try{await Exec(c,"IF @@TRANCOUNT>0 ROLLBACK;");}catch{}throw;}
        await Exec(c,"DBCC CHECKDB WITH NO_INFOMSGS,ALL_ERRORMSGS");
        return new{Correcto=true,Version=20,EsquemaSinCambios=true,RegistrosAnteriores=previous,RegistrosConservados=true,
            Usuarios=await Scalar(c,"SELECT COUNT(*) FROM seg.Usuario"),Productos=await Scalar(c,"SELECT COUNT(*) FROM coc.ProductoMenu"),
            Habitaciones=await Scalar(c,"SELECT COUNT(*) FROM hab.Habitacion"),HabitacionesConFoto=await Scalar(c,"SELECT COUNT(DISTINCT IdHabitacion) FROM hab.HabitacionFoto"),
            UsuariosExistentesSinModificar=true,StockAnteriorSinModificar=true,MigracionesEjecutadas=false};
    }
}
