using System.Data;
using System.Diagnostics;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.TransactSql.ScriptDom;

internal static class Actualizacion019020
{
    static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Entrega019020","Revision-20261214");
    static readonly string Scripts=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../../Migraciones"));
    static readonly string Id="5d20020638ca7c";
    static readonly string Clone="HotelDB_Ensayo019020_"+Id;
    static readonly string Instance="HotelEnsayo019020_"+Id;
    static readonly string Backup="/var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/HotelDB_018_ensayo019020_"+Id+".bak";
    static readonly JsonSerializerOptions Json=new(){WriteIndented=true};
    record Shape(string Name,string[] Columns);
    record RowHash(string Name,int Count,string Hash);
    static string Q(string s)=>"["+s.Replace("]","]]")+"]";
    static string L(string s)=>"N'"+s.Replace("'","''")+"'";
    static async Task<List<Dictionary<string,object?>>> Read(SqlConnection c,string text)
    {
        using var cmd=new SqlCommand(text,c){CommandTimeout=120};
        using var r=await cmd.ExecuteReaderAsync();var rows=new List<Dictionary<string,object?>>();
        while(await r.ReadAsync()){var row=new Dictionary<string,object?>();for(int i=0;i<r.FieldCount;i++)row[r.GetName(i)]=r.IsDBNull(i)?null:r.GetValue(i);rows.Add(row);}return rows;
    }
    static async Task<long> Scalar(SqlConnection c,string text)=>Convert.ToInt64((await Read(c,text))[0].Values.First());
    static async Task Execute(SqlConnection c,string text,int timeout=180){using var cmd=new SqlCommand(text,c){CommandTimeout=timeout};await cmd.ExecuteNonQueryAsync();}
    static (string,SecureString) Credential()
    {
        var path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner","acceso-hetzner.dpapi.xml");
        var x=XDocument.Load(path).Descendants().Single(e=>e.Attribute("N")?.Value=="Sql");
        var bytes=ProtectedData.Unprotect(Convert.FromHexString(x.Descendants().Single(e=>e.Attribute("N")?.Value=="Password").Value),null,DataProtectionScope.CurrentUser);
        try{var p=new SecureString();for(int i=0;i<bytes.Length;i+=2)p.AppendChar((char)(bytes[i]|bytes[i+1]<<8));p.MakeReadOnly();return(x.Descendants().Single(e=>e.Attribute("N")?.Value=="UserName").Value,p);}finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    static async Task<SqlConnection> Open(bool local,string database)
    {
        SqlConnection c;
        if(local)c=new($@"Server=(localdb)\{Instance};Database={database};Integrated Security=True;Encrypt=False;Pooling=False;Application Name=HotelEnsayo019020");
        else
        {
            var (u,p)=Credential();
            var b=new SqlConnectionStringBuilder{DataSource="tcp:127.0.0.1,11435",InitialCatalog=database,Encrypt=SqlConnectionEncryptOption.Mandatory,TrustServerCertificate=false,
                ServerCertificate=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner","sql-hetzner.crt"),Pooling=false,ConnectTimeout=15,ConnectRetryCount=0,ApplicationName="HotelRevision019020"};
            c=new(b.ConnectionString,new SqlCredential(u,p));
        }
        await c.OpenAsync();
        if(local){if(await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('IsLocalDB'))")!=1)throw new InvalidOperationException();}
        else if(await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('EngineEdition'))")!=4||await Scalar(c,"SELECT CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))")!=17)throw new InvalidOperationException();
        return c;
    }
    static void Local(string action)
    {
        var psi=new ProcessStartInfo("SqlLocalDB.exe"){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true};
        psi.ArgumentList.Add(action);psi.ArgumentList.Add(Instance);if(action=="create")psi.ArgumentList.Add("-s");
        using var p=Process.Start(psi)!;p.StandardOutput.ReadToEnd();p.StandardError.ReadToEnd();p.WaitForExit();if(p.ExitCode!=0)throw new InvalidOperationException("LocalDB rechazada");
    }
    static async Task<List<Shape>> Shapes(SqlConnection c)
    {
        var rows=await Read(c,"SELECT s.name S,t.name T,col.name C FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns col ON col.object_id=t.object_id WHERE t.is_ms_shipped=0 AND col.system_type_id<>189 ORDER BY s.name,t.name,col.column_id");
        return rows.GroupBy(x=>Q((string)x["S"]!)+"."+Q((string)x["T"]!)).Select(g=>new Shape(g.Key,g.Select(r=>(string)r["C"]!).ToArray())).ToList();
    }
    static async Task<List<RowHash>> Hash(SqlConnection c,List<Shape> shapes,bool expectMesero=false)
    {
        var result=new List<RowHash>();
        foreach(var s in shapes)
        {
            var columns=s.Columns.Select(x=>expectMesero&&s.Name=="[seg].[RolModulo]"&&x=="PuedeCrear"
              ?"CASE WHEN t.IdRol=(SELECT IdRol FROM seg.Rol WHERE Codigo='MESERO') AND t.IdModulo=(SELECT IdModulo FROM seg.Modulo WHERE Codigo='SERVICIO_HABITACION') THEN CAST(1 AS bit) ELSE t.PuedeCrear END AS [PuedeCrear]":"t."+Q(x));
            var where=s.Name=="[dbo].[VersionEsquema]"?" WHERE t.Version<=18":"";
            var hashes=new List<string>();
            using(var cmd=new SqlCommand($"SELECT (SELECT {string.Join(",",columns)} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {s.Name} t{where}",c){CommandTimeout=120})
            using(var r=await cmd.ExecuteReaderAsync())while(await r.ReadAsync())hashes.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(r.GetString(0)))));
            hashes.Sort(StringComparer.Ordinal);
            result.Add(new(s.Name,hashes.Count,Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\n",hashes))))));
        }
        return result;
    }
    static async Task<string> Metadata(SqlConnection c)
    {
        var a=await Read(c,"SELECT SCHEMA_NAME(o.schema_id) S,o.name N,o.type T,m.definition D FROM sys.objects o LEFT JOIN sys.sql_modules m ON m.object_id=o.object_id WHERE o.is_ms_shipped=0 ORDER BY S,N,T");
        var b=await Read(c,"SELECT class,major_id,minor_id,grantee_principal_id,permission_name,state FROM sys.database_permissions ORDER BY class,major_id,minor_id,grantee_principal_id,permission_name,state");
        var checks=await Read(c,"SELECT name,definition,is_disabled,is_not_trusted FROM sys.check_constraints ORDER BY name");
        return JsonSerializer.Serialize(new{a,b,checks});
    }
    static async Task Integrity(SqlConnection c)
    {
        if(await Scalar(c,"SELECT COUNT(*) FROM hab.Habitacion")!=240)throw new InvalidDataException("Habitaciones");
        if(await Scalar(c,"SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)+(SELECT COUNT(*) FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)")!=0)throw new InvalidDataException("Restricciones");
        if((await Read(c,"DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS")).Count!=0)throw new InvalidDataException("Integridad");
        await Execute(c,"DBCC CHECKDB WITH NO_INFOMSGS,ALL_ERRORMSGS",180);
        if(await Scalar(c,"SELECT CONVERT(int,Activa) FROM res.ActivacionPoliticaCancelacion WHERE Id=1")!=0)throw new InvalidDataException("V2");
    }
    static string Source(int v,string db,bool fail=false)
    {
        var file=v==19?"019_Llave_Digital_Vehiculos.sql":"020_Correcciones_Pruebas_Integrales.sql";
        var expected=v==19?"90E3319741A479FE0140D48432880BD2669136769FF163A05E43C9DD80329C41":"30A1F6FCB8888405B3367F223A1C37296CAF616239164ACD0DAB5F573F757C32";
        var bytes=File.ReadAllBytes(Path.Combine(Scripts,file));if(Convert.ToHexString(SHA256.HashData(bytes))!=expected)throw new InvalidDataException("Hash SQL");
        var text=Encoding.UTF8.GetString(bytes).TrimStart('\uFEFF');
        if(db!="HotelDB")text=text.Replace("DB_NAME()<>N'HotelDB'","DB_NAME()<>"+L(db));
        if(fail)text=text.Replace("INSERT dbo.VersionEsquema(Version,Nombre)", "THROW 52998,N'Fallo controlado de ensayo',1;\nINSERT dbo.VersionEsquema(Version,Nombre)");
        return text;
    }
    static async Task Batches(SqlConnection c,string text)
    {
        foreach(var batch in Regex.Split(text,@"^\s*GO\s*(?:--[^\r\n]*)?$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
            if(!string.IsNullOrWhiteSpace(batch))await Execute(c,batch);
    }
    static async Task Restore(bool local)
    {
        if(local)Local("create");
        using var master=await Open(local,"master");var db=local?"HotelDB":Clone;
        if(await Scalar(master,$"SELECT COUNT(*) FROM sys.databases WHERE name={L(db)}")!=0)throw new InvalidOperationException("Destino de ensayo existe");
        if(local)await Execute(master,"EXEC sp_configure 'show advanced options',1;RECONFIGURE;EXEC sp_configure 'max server memory (MB)',512;RECONFIGURE;EXEC sp_configure 'contained database authentication',1;RECONFIGURE;");
        string source;
        if(local){using var doc=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"copia-respaldo.json")));source=doc.RootElement.GetProperty("Archivo").GetString()!;}
        else source=Backup;
        var files=await Read(master,$"RESTORE FILELISTONLY FROM DISK={L(source)}");
        var folder=local?Path.Combine(Root,"DatosLocalDB"):"/var/opt/mssql/data";
        if(local)Directory.CreateDirectory(folder);
        var moves=new List<string>();int n=0;
        foreach(var f in files)
        {
            var kind=(string)f["Type"]!;if(kind is not ("D" or "L"))throw new InvalidDataException();
            var target=local?Path.Combine(folder,$"{db}_{++n}.{(kind=="L"?"ldf":"mdf")}"):$"{folder}/{Clone}_{++n}.{(kind=="L"?"ldf":"mdf")}";
            moves.Add("MOVE "+L((string)f["LogicalName"]!)+" TO "+L(target));
        }
        await Execute(master,$"RESTORE DATABASE {Q(db)} FROM DISK={L(source)} WITH CHECKSUM,{string.Join(",",moves)}",300);
        if(!local)await Execute(master,$"ALTER DATABASE {Q(db)} SET TRUSTWORTHY OFF;ALTER DATABASE {Q(db)} SET DB_CHAINING OFF;");
        using var c=await Open(local,db);
        if(await Scalar(c,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=18)throw new InvalidDataException();
        await Integrity(c);
        await File.WriteAllTextAsync(Path.Combine(Root,local?"localdb.json":"clon-linux.json"),JsonSerializer.Serialize(new{Instancia=local?Instance:null,Base=db,Respaldo=source,Correcto=true},Json));
    }
    static async Task<object> Rehearse(bool local)
    {
        var db=local?"HotelDB":Clone;using var c=await Open(local,db);
        if(await Scalar(c,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=18)throw new InvalidOperationException("Ensayo debe iniciar en18");
        var shapes=await Shapes(c);var original=await Hash(c,shapes);var expected=await Hash(c,shapes,true);
        var versions=new List<int>();var failures=new List<int>();
        foreach(var v in new[]{19,20})
        {
            var before=JsonSerializer.Serialize(await Hash(c,shapes));var metadata=await Metadata(c);
            try{await Batches(c,Source(v,db,true));throw new InvalidOperationException("No rechazo fallo deliberado");}
            catch(SqlException e)when(e.Number==52998){await Execute(c,"IF @@TRANCOUNT>0 ROLLBACK;SET NOEXEC OFF;");}
            if(before!=JsonSerializer.Serialize(await Hash(c,shapes))||metadata!=await Metadata(c))throw new InvalidDataException("Rollback no conserva estado");
            failures.Add(v);await Batches(c,Source(v,db));versions.Add(v);
            if(await Scalar(c,$"SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version={v}")!=1)throw new InvalidDataException();
            var after=JsonSerializer.Serialize(await Hash(c,shapes));var metaAfter=await Metadata(c);
            await Batches(c,Source(v,db));
            if(after!=JsonSerializer.Serialize(await Hash(c,shapes))||metaAfter!=await Metadata(c))throw new InvalidDataException("Idempotencia");
            await Execute(c,"SET NOEXEC OFF;");
        }
        if(JsonSerializer.Serialize(expected)!=JsonSerializer.Serialize(await Hash(c,shapes)))throw new InvalidDataException("Cambio no autorizado en datos");
        await Integrity(c);
        if(await Scalar(c,"SELECT COUNT(*) FROM hab.VehiculoReserva")!=0)throw new InvalidDataException();
        var versionsFinal=await Read(c,"SELECT Version FROM dbo.VersionEsquema ORDER BY Version");
        if(!versionsFinal.Select(x=>Convert.ToInt32(x["Version"])).SequenceEqual(Enumerable.Range(1,20)))throw new InvalidDataException("Historia");
        var oldProbe=await Scalar(c,"EXEC res.sp_VerificarEsquemaAplicacion 18");
        var newProbe=await Scalar(c,"EXEC res.sp_VerificarEsquemaAplicacion 20");
        if(oldProbe!=18||newProbe!=20)throw new InvalidDataException("Sondas");
        return new{Correcto=true,Base=db,Plataforma=local?"LocalDB Windows":"SQL Server Linux",Aplicadas=versions,FallosRevertidos=failures,Idempotentes=versions,
            TablasOriginales=shapes.Count,RegistrosOriginales=original.Sum(x=>x.Count),DatosConservadosExceptoPermisoMesero=true,Habitaciones=240,
            Tablas=await Scalar(c,"SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0"),Procedimientos=await Scalar(c,"SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped=0"),VersionFinal=20,V2Activa=false,Probe018=oldProbe,Probe020=newProbe};
    }
    static object Parse()
    {
        var rows=new List<object>();
        foreach(var v in new[]{19,20})
        {
            var parser=new TSql170Parser(true);using var reader=new StringReader(Source(v,"HotelDB"));
            var fragment=(TSqlScript)parser.Parse(reader,out var errors);
            if(errors.Count>0)throw new InvalidDataException("SQL no analiza");
            rows.Add(new{Version=v,Lotes=fragment.Batches.Count,Tipos=fragment.Batches.SelectMany(x=>x.Statements).Select(x=>x.GetType().Name).Distinct().Order().ToArray()});
        }
        return new{Correcto=true,Analisis=rows};
    }

    static (string,SecureString) ApiCredential()
    {
        var path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner","cuenta-api.dpapi.xml");
        var x=XDocument.Load(path);var bytes=ProtectedData.Unprotect(Convert.FromHexString(x.Descendants().Single(e=>e.Attribute("N")?.Value=="Password").Value),null,DataProtectionScope.CurrentUser);
        try{var p=new SecureString();for(int i=0;i<bytes.Length;i+=2)p.AppendChar((char)(bytes[i]|bytes[i+1]<<8));p.MakeReadOnly();return(x.Descendants().Single(e=>e.Attribute("N")?.Value=="UserName").Value,p);}finally{CryptographicOperations.ZeroMemory(bytes);}
    }
    static async Task<object> Compatibility(bool old)
    {
        using var db=await Open(false,Clone);
        if(await Scalar(db,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=20)throw new InvalidOperationException();
        var identity=(await Read(db,"SELECT IdUsuario,NombreUsuario,CONVERT(varchar(36),SecurityStamp) Stamp FROM seg.Usuario WHERE IdUsuario=12 AND Activo=1")).Single();
        var repo=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../../../"));
        // BaseDirectory: repo/BaseDatos/MigracionAzure/Herramienta/bin/Release/net10...
        repo=Directory.GetParent(Scripts)!.Parent!.FullName;
        var dll=old?Path.Combine(Root,"api018","Hotel.Api.dll"):Path.Combine(repo,"Hotel.Api","bin","Release","net10.0","Hotel.Api.dll");
        var listener=new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback,0);listener.Start();var port=((System.Net.IPEndPoint)listener.LocalEndpoint).Port;listener.Stop();
        var key=Convert.ToHexString(RandomNumberGenerator.GetBytes(48));
        var (user,secure)=ApiCredential();using var password=secure;
        var b=new SqlConnectionStringBuilder{DataSource="tcp:127.0.0.1,11435",InitialCatalog=Clone,Encrypt=SqlConnectionEncryptOption.Mandatory,TrustServerCertificate=false,
            ServerCertificate=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Hetzner","sql-hetzner.crt"),HostNameInCertificate="hotel-sql.hetzner.internal",ConnectRetryCount=0,ConnectTimeout=15,UserID=user};
        var pointer=System.Runtime.InteropServices.Marshal.SecureStringToBSTR(password);
        try{b.Password=System.Runtime.InteropServices.Marshal.PtrToStringBSTR(pointer);}finally{System.Runtime.InteropServices.Marshal.ZeroFreeBSTR(pointer);}
        var start=new ProcessStartInfo("dotnet.exe"){WorkingDirectory=Path.GetDirectoryName(dll)!,UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true};
        start.ArgumentList.Add(dll);
        foreach(var k in start.Environment.Keys.Where(k=>k.StartsWith("ConnectionStrings__")||k.StartsWith("Jwt__")||k.StartsWith("Proxy__")||k.StartsWith("Cors__")||k.Contains("FORWARDEDHEADERS_ENABLED")||k=="PORT"||k=="HTTPS_PORT").ToArray())start.Environment.Remove(k);
        start.Environment["ASPNETCORE_ENVIRONMENT"]="Production";start.Environment["DOTNET_ENVIRONMENT"]="Production";start.Environment["ASPNETCORE_URLS"]=$"http://127.0.0.1:{port}";
        start.Environment["ConnectionStrings__HotelDB"]=b.ConnectionString;start.Environment["Jwt__Clave"]=key;start.Environment["Jwt__Emisor"]="HotelEnsayo019020";start.Environment["Jwt__Audiencia"]="HotelEnsayo019020";
        start.Environment["Proxy__Habilitado"]="true";start.Environment["Proxy__ProxiesConocidos__0"]="127.0.0.1";start.Environment["AllowedHosts"]="127.0.0.1";
        foreach(var worker in new[]{"Mantenimiento","Hacienda","Correo","Notificaciones"})start.Environment[worker+"__Habilitado"]="false";
        start.Environment["Logging__LogLevel__Default"]="Critical";
        using var process=Process.Start(start)!;var stdout=process.StandardOutput.ReadToEndAsync();var stderr=process.StandardError.ReadToEndAsync();
        using var client=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false}){BaseAddress=new Uri($"http://127.0.0.1:{port}"),Timeout=TimeSpan.FromSeconds(15)};
        var rows=new List<object>();
        try
        {
            bool live=false;for(int i=0;i<40&&!process.HasExited;i++){try{using var r=await client.GetAsync("/health");if(r.IsSuccessStatusCode){live=true;break;}}catch(HttpRequestException){}await Task.Delay(250);}
            if(!live)throw new InvalidOperationException("API de ensayo no inicio");
            string Enc(object x)=>Convert.ToBase64String(JsonSerializer.SerializeToUtf8Bytes(x)).TrimEnd('=').Replace('+','-').Replace('/','_');
            var now=DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            var claims=new Dictionary<string,object>{{"iss","HotelEnsayo019020"},{"aud","HotelEnsayo019020"},{"sub",identity["IdUsuario"]!.ToString()!},{"name",identity["NombreUsuario"]!},{"stamp",identity["Stamp"]!},{"sistema",true},{"app",true},{"iat",now},{"nbf",now-5},{"exp",now+120},{"jti",Guid.NewGuid().ToString("N")}};
            var unsigned=Enc(new{alg="HS256",typ="JWT"})+"."+Enc(claims);
            var token=unsigned+"."+Convert.ToBase64String(HMACSHA256.HashData(Encoding.UTF8.GetBytes(key),Encoding.ASCII.GetBytes(unsigned))).TrimEnd('=').Replace('+','-').Replace('/','_');
            foreach(var path in new[]{"/health/ready","/api/auth/yo","/api/habitaciones","/api/reportes/resumen","/api/recepcion/panel","/api/categorias-menu","/api/productos-menu","/api/reservas?pagina=1&tamano=5","/api/facturas?pagina=1&tamano=5"})
            {
                using var request=new HttpRequestMessage(HttpMethod.Get,path);request.Headers.Add("X-Forwarded-Proto","https");request.Headers.Authorization=new("Bearer",token);
                using var response=await client.SendAsync(request);
                if(!response.IsSuccessStatusCode)throw new InvalidOperationException("Lectura incompatible "+path+" "+(int)response.StatusCode);
                rows.Add(new{Ruta=path,HTTP=(int)response.StatusCode});
                if(path=="/api/habitaciones"){using var document=JsonDocument.Parse(await response.Content.ReadAsStringAsync());if(document.RootElement.GetArrayLength()!=240)throw new InvalidDataException();}
            }
            return new{Correcto=true,Backend=old?"018":"020",Base=Clone,Lecturas=rows,SinEscrituras=true,TrabajosAutomaticosDeshabilitados=true};
        }
        finally{if(!process.HasExited)process.Kill(true);await process.WaitForExitAsync();await stdout;await stderr;b.Clear();}
    }


    static async Task VerifyDefinitions(SqlConnection c)
    {
        string Normalize(string text)
        {
            var m=Regex.Match(text,@"(?im)^(?:CREATE(?:\s+OR\s+ALTER)?|ALTER)\s+(?:PROCEDURE|TRIGGER|FUNCTION)\s+");
            if(!m.Success)throw new InvalidDataException("Definicion ausente");
            return Regex.Replace(text[m.Index..].Replace("\r\n","\n").Trim(),@"\A(?:CREATE(?:\s+OR\s+ALTER)?|ALTER)\s+","CREATE ",RegexOptions.IgnoreCase);
        }
        int count=0;
        foreach(var v in new[]{19,20})
            foreach(var batch in Regex.Split(Source(v,"HotelDB"),@"^\s*GO\s*(?:--[^\r\n]*)?$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
            {
                var m=Regex.Match(batch,@"(?im)^CREATE\s+OR\s+ALTER\s+(?:PROCEDURE|TRIGGER|FUNCTION)\s+([A-Za-z_]+\.[A-Za-z_0-9]+)");
                if(!m.Success)continue;
                var actual=await Read(c,$"SELECT OBJECT_DEFINITION(OBJECT_ID({L(m.Groups[1].Value)})) Definicion");
                if(actual[0]["Definicion"] is not string text||Normalize(text)!=Normalize(batch))throw new InvalidDataException("Definicion difiere del SQL aprobado");
                count++;
            }
        if(count!=40)throw new InvalidDataException();
        using var baseline=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"modulos-produccion.json")));
        var previous=baseline.RootElement.GetProperty("Parametros").EnumerateArray().ToArray();
        var names=previous.Select(x=>x.GetProperty("Nombre").GetString()!).Distinct().Select(L);
        var current=await Read(c,"SELECT OBJECT_SCHEMA_NAME(p.object_id)+'.'+OBJECT_NAME(p.object_id) Nombre,p.parameter_id Orden,p.name Parametro,TYPE_NAME(p.user_type_id) Tipo,p.max_length Largo,p.precision Precision,p.scale Escala,p.is_output Salida FROM sys.parameters p WHERE OBJECT_SCHEMA_NAME(p.object_id)+'.'+OBJECT_NAME(p.object_id) IN("+string.Join(",",names)+") ORDER BY Nombre,Orden");
        foreach(var old in previous)
        {
            var row=current.Single(x=>(string)x["Nombre"]! ==old.GetProperty("Nombre").GetString()&&Convert.ToInt32(x["Orden"])==old.GetProperty("Orden").GetInt32());
            if(JsonSerializer.Serialize(row)!=JsonSerializer.Serialize(old))throw new InvalidDataException("Firma incompatible");
        }
        var extra=current.Where(x=>!previous.Any(p=>p.GetProperty("Nombre").GetString()==(string)x["Nombre"]!&&p.GetProperty("Orden").GetInt32()==Convert.ToInt32(x["Orden"]))).ToArray();
        if(extra.Length!=1||(string)extra[0]["Nombre"]! !="fac.sp_GenerarFacturaEstadia"||(string)extra[0]["Parametro"]! !="@DesdeCheckOut")throw new InvalidDataException();
        if(await Scalar(c,"SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0")!=83||await Scalar(c,"SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped=0")!=185)throw new InvalidDataException();
        if(await Scalar(c,"SELECT COUNT(*) FROM sys.check_constraints WHERE name IN('CK_FD_Tipo','CK_ColaCorreo_Tipo','CK_PreferenciaNotificacion_Tipo') AND is_disabled=0 AND is_not_trusted=0")!=3)throw new InvalidDataException();
        if(await Scalar(c,"SELECT COUNT(*) FROM sys.check_constraints WHERE name='CK_FD_Tipo' AND definition LIKE '%CARGO_SERVICIO%'")!=1)throw new InvalidDataException();
    }
    static async Task<object> ValidateClone()
    {
        using var c=await Open(false,Clone);await VerifyDefinitions(c);
        return new{Correcto=true,DefinicionesExactas=40,ParametrosAnterioresCompatibles=113,ParametroNuevoOpcional="@DesdeCheckOut",Base=Clone};
    }
    static void RequireProof(string filename)
    {
        using var d=JsonDocument.Parse(File.ReadAllText(Path.Combine(Root,filename)));
        if(!d.RootElement.GetProperty("Correcto").GetBoolean())throw new InvalidOperationException("Falta evidencia aprobada");
    }
    static async Task<object> ProductionBackup()
    {
        RequireProof("ensayar-linux-resultado.json");RequireProof("compatibilidad-018-resultado.json");RequireProof("compatibilidad-020-resultado.json");RequireProof("validar-clon-resultado.json");
        using var c=await Open(false,"HotelDB");
        if(await Scalar(c,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=18)throw new InvalidOperationException("La version de produccion cambio");
        await Integrity(c);
        var file="/var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/HotelDB_018_pre019020_"+Guid.NewGuid().ToString("N")+".bak";
        using(var cmd=new SqlCommand("BACKUP DATABASE [HotelDB] TO DISK=@archivo WITH COPY_ONLY,CHECKSUM,STOP_ON_ERROR",c){CommandTimeout=180}){cmd.Parameters.AddWithValue("@archivo",file);await cmd.ExecuteNonQueryAsync();}
        using(var cmd=new SqlCommand("RESTORE VERIFYONLY FROM DISK=@archivo WITH CHECKSUM",c){CommandTimeout=180}){cmd.Parameters.AddWithValue("@archivo",file);await cmd.ExecuteNonQueryAsync();}
        return new{Correcto=true,Archivo=file,Verificado=true,FechaUtc=DateTime.UtcNow,Version=18};
    }
    static async Task<object> ApplyProduction()
    {
        RequireProof("ensayar-linux-resultado.json");RequireProof("compatibilidad-018-resultado.json");RequireProof("compatibilidad-020-resultado.json");RequireProof("validar-clon-resultado.json");
        using var backup=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"respaldo-produccion-resultado.json")));
        if(!backup.RootElement.GetProperty("Correcto").GetBoolean()||DateTime.UtcNow-backup.RootElement.GetProperty("FechaUtc").GetDateTime()>TimeSpan.FromHours(2))throw new InvalidOperationException("Respaldo no vigente");
        using var copy=JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(Root,"copia-respaldo-produccion.json")));
        var localFile=copy.RootElement.GetProperty("Archivo").GetString()!;
        if(!copy.RootElement.GetProperty("Correcto").GetBoolean()||Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(localFile)))!=copy.RootElement.GetProperty("SHA256").GetString()!.ToUpperInvariant())throw new InvalidDataException("Copia externa no coincide");
        using var c=await Open(false,"HotelDB");
        if(await Scalar(c,"SELECT MAX(Version) FROM dbo.VersionEsquema")!=18)throw new InvalidOperationException("Produccion no esta en018");
        var precheck=await Read(c,await File.ReadAllTextAsync(Path.Combine(Scripts,"Precomprobacion_019_020.sql")));
        if(precheck.Any(r=>(string)r["Resultado"]! == "DETENER"))throw new InvalidOperationException("Precomprobacion rechazada");
        var applied=new List<int>();List<RowHash>? before=null;
        try
        {
            await Execute(c,"SET XACT_ABORT ON;SET LOCK_TIMEOUT 10000;SET DEADLOCK_PRIORITY LOW;SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;BEGIN TRANSACTION;DECLARE @lock int;EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;IF @lock<0 THROW 52995,N'Actualizacion ocupada.',1;");
            var history=await Read(c,"SELECT Version FROM dbo.VersionEsquema WITH(UPDLOCK,HOLDLOCK) ORDER BY Version");
            if(!history.Select(x=>Convert.ToInt32(x["Version"])).SequenceEqual(Enumerable.Range(1,18)))throw new InvalidDataException();
            var shapes=await Shapes(c);before=await Hash(c,shapes);var expected=await Hash(c,shapes,true);
            foreach(var v in new[]{19,20}){await Batches(c,Source(v,"HotelDB"));applied.Add(v);}
            if(JsonSerializer.Serialize(expected)!=JsonSerializer.Serialize(await Hash(c,shapes)))throw new InvalidDataException("Cambio imprevisto en registros");
            await VerifyDefinitions(c);
            if(await Scalar(c,"SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)+(SELECT COUNT(*) FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)")!=0)throw new InvalidDataException();
            if(await Scalar(c,"SELECT CONVERT(int,Activa) FROM res.ActivacionPoliticaCancelacion WHERE Id=1")!=0||await Scalar(c,"SELECT COUNT(*) FROM hab.Habitacion")!=240)throw new InvalidDataException();
            if(await Scalar(c,"EXEC res.sp_VerificarEsquemaAplicacion 18")!=18||await Scalar(c,"EXEC res.sp_VerificarEsquemaAplicacion 20")!=20)throw new InvalidDataException();
            await Execute(c,"COMMIT;SET TRANSACTION ISOLATION LEVEL READ COMMITTED;SET LOCK_TIMEOUT -1;");
        }
        catch{try{await Execute(c,"IF @@TRANCOUNT>0 ROLLBACK;SET NOEXEC OFF;");}catch{}throw;}
        await Integrity(c);
        return new{Correcto=true,VersionFinal=20,Aplicadas=applied,TransaccionConfirmada=true,TablasOriginales=before!.Count,RegistrosOriginales=before.Sum(x=>x.Count),DatosConservadosExceptoPermisoMesero=true,Habitaciones=240,Tablas=83,Procedimientos=185,V2Activa=false,BackendPublicado=false,MarcadorOracleModificado=false};
    }

    public static async Task EjecutarAsync(string[] args)
    {
        var action=args.FirstOrDefault()??"";object result;var watch=Stopwatch.StartNew();
        try
        {
            if(args.Length!=1 && !(args.Length==2 && action=="aplicar-produccion" && args[1]=="--escritores-confirmados"))throw new InvalidOperationException();
            result=action switch
            {
                "analizar"=>Parse(),
                "validar-clon"=>await ValidateClone(),
                "respaldo-produccion"=>await ProductionBackup(),
                "aplicar-produccion" when args.Length==2=>await ApplyProduction(),
                "compatibilidad-018"=>await Compatibility(true),
                "compatibilidad-020"=>await Compatibility(false),
                "restaurar-linux"=>await RestoreResult(false),
                "restaurar-local"=>await RestoreResult(true),
                "ensayar-linux"=>await Rehearse(false),
                "ensayar-local"=>await Rehearse(true),
                _=>throw new InvalidOperationException("Modo no permitido")
            };
        }
        catch(Exception error)
        {
            var numbers=new List<int>();for(Exception? e=error;e!=null;e=e.InnerException)if(e is SqlException se)numbers.AddRange(se.Errors.Cast<SqlError>().Select(x=>x.Number));
            result=new{Correcto=false,Accion=action,Tipo=error.GetType().Name,HResult=error.HResult,SQL=numbers.Distinct().ToArray()};
            Environment.ExitCode=1;
        }
        var json=JsonSerializer.Serialize(result,Json);await File.WriteAllTextAsync(Path.Combine(Root,action+"-resultado.json"),json);
        Console.WriteLine(json);
    }
    static async Task<object> RestoreResult(bool local){await Restore(local);return new{Correcto=true,Base=local?"HotelDB":Clone,Instancia=local?Instance:null};}
}
