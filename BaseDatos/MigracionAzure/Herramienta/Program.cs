using System.Data;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Xml.Linq;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.Dac;

const string azureServer="hotel-sql-progra-2026.database.windows.net";
const string clone="HotelDB_Azure_Preparacion_20261205_A";
var privateRoot=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HotelDB-Migracion-Azure");
var mode=args.FirstOrDefault()??"--info";
SqlTransaction? activeTransaction=null;
var jsonOptions=new JsonSerializerOptions{WriteIndented=true};
void WriteJson(string filename,object value)=>File.WriteAllText(Path.Combine(privateRoot,filename),JsonSerializer.Serialize(value,jsonOptions));
SqlConnection Local(string database)=>new($@"Server=Jafet\SQLEXPRESS;Database={database};Integrated Security=True;Encrypt=True;TrustServerCertificate=True;Application Name=HotelAzureEvaluacion");
SqlCommand Command(SqlConnection c,string text)=>new(text,c){CommandTimeout=180,Transaction=activeTransaction?.Connection==c?activeTransaction:null};
async Task Execute(SqlConnection c,string text){await using var cmd=Command(c,text);await cmd.ExecuteNonQueryAsync();}
async Task<List<Dictionary<string,object?>>> Query(SqlConnection c,string text){await using var cmd=Command(c,text);await using var r=await cmd.ExecuteReaderAsync();var rows=new List<Dictionary<string,object?>>();while(await r.ReadAsync()){var row=new Dictionary<string,object?>();for(int i=0;i<r.FieldCount;i++)row[r.GetName(i)]=r.IsDBNull(i)?null:r.GetValue(i);rows.Add(row);}return rows;}
async Task<T> Scalar<T>(SqlConnection c,string text){await using var cmd=Command(c,text);return (T)(await cmd.ExecuteScalarAsync())!;}
string Q(string name)=>"["+name.Replace("]","]]")+"]";
bool SameMetadata(List<Dictionary<string,object?>> a,List<Dictionary<string,object?>> b,string label){var x=a.Select(r=>JsonSerializer.Serialize(r)).OrderBy(r=>r,StringComparer.Ordinal).ToArray();var y=b.Select(r=>JsonSerializer.Serialize(r)).OrderBy(r=>r,StringComparer.Ordinal).ToArray();if(x.SequenceEqual(y))return true;WriteJson("diferencias-"+label+".json",new{SoloDestino=x.Except(y).ToArray(),SoloOrigen=y.Except(x).ToArray()});Console.WriteLine("Diferencias "+label+": "+JsonSerializer.Serialize(new{SoloDestino=x.Except(y).ToArray(),SoloOrigen=y.Except(x).ToArray()}));return false;}
async Task<Inventory> Inspect(SqlConnection c){
 var tables=await Query(c,"SELECT s.name Esquema,t.name Tabla FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.is_ms_shipped=0 ORDER BY s.name,t.name");
 var result=new Inventory();
 foreach(var table in tables){var schema=(string)table["Esquema"]!;var name=(string)table["Tabla"]!;var full=Q(schema)+"."+Q(name);
  var columns=await Query(c,$"SELECT c.name Columna,c.system_type_id Tipo,c.is_identity Identidad,c.is_computed Calculada FROM sys.columns c WHERE c.object_id=OBJECT_ID(N'{schema}.{name}') ORDER BY c.column_id");
  var dataColumns=columns.Where(x=>Convert.ToInt32(x["Tipo"])!=189).Select(x=>(string)x["Columna"]!).ToArray();
  var hashes=new List<string>();var sql=$"SELECT (SELECT {string.Join(",",dataColumns.Select(x=>"t."+Q(x)))} FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) Fila FROM {full} t";
  await using(var cmd=Command(c,sql))await using(var r=await cmd.ExecuteReaderAsync())while(await r.ReadAsync())hashes.Add(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(r.GetString(0)))));
  hashes.Sort(StringComparer.Ordinal);
  result.Tables.Add(new TableInfo{Schema=schema,Name=name,Count=hashes.Count,Columns=dataColumns,Hash=Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\n",hashes)))),RowversionColumns=columns.Where(x=>Convert.ToInt32(x["Tipo"])==189).Select(x=>(string)x["Columna"]!).ToArray()});
 }
 result.Objects=await Query(c,"SELECT s.name Esquema,o.name Objeto,o.type Tipo FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id WHERE o.is_ms_shipped=0 AND o.parent_object_id=0 AND o.type NOT IN ('S','IT') ORDER BY s.name,o.type,o.name");
 result.Versions=await Query(c,"SELECT Version,Nombre,FechaAplicacion FROM dbo.VersionEsquema ORDER BY Version");
 result.ForeignKeys=await Query(c,"SELECT name Llave,OBJECT_SCHEMA_NAME(parent_object_id) Esquema,OBJECT_NAME(parent_object_id) Tabla,is_disabled Deshabilitada,is_not_trusted NoConfiable FROM sys.foreign_keys ORDER BY name");return result;
}
(string User,SecureString Password) ReadCredential(){
 var xml=XDocument.Load(Path.Combine(privateRoot,"credencial-azure.xml"));var user=xml.Descendants().Single(x=>x.Attribute("N")?.Value=="UserName").Value;var encrypted=xml.Descendants().Single(x=>x.Attribute("N")?.Value=="Password").Value;
 var bytes=ProtectedData.Unprotect(Convert.FromHexString(encrypted),null,DataProtectionScope.CurrentUser);
 try{var password=new SecureString();for(int i=0;i<bytes.Length;i+=2)password.AppendChar((char)(bytes[i]|(bytes[i+1]<<8)));password.MakeReadOnly();return(user,password);}finally{CryptographicOperations.ZeroMemory(bytes);}
}
SqlConnection Azure(string user,SecureString password)=>new(new SqlConnectionStringBuilder{DataSource="tcp:"+azureServer+",1433",InitialCatalog="HotelDB",Encrypt=SqlConnectionEncryptOption.Mandatory,TrustServerCertificate=false,ConnectTimeout=45,ApplicationName="HotelMigracionAzure"}.ConnectionString,new SqlCredential(user,password));
async Task<List<Dictionary<string,object?>>> TargetIdentity(SqlConnection c){
 var id=await Query(c,"SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) Servidor,DB_NAME() BaseActual,CAST(SERVERPROPERTY('EngineEdition') AS int) EdicionMotor,CAST(DATABASEPROPERTYEX(DB_NAME(),'Collation') AS nvarchar(128)) Collation,CONVERT(bigint,DATABASEPROPERTYEX(DB_NAME(),'MaxSizeInBytes')) MaximoBytes");
 if((int)id.Single()["EdicionMotor"]! !=5||(string)id.Single()["BaseActual"]! !="HotelDB")throw new Exception("El destino no corresponde a Azure SQL Database / HotelDB");return id;
}
async Task AssertEmpty(SqlConnection c){var objects=await Scalar<int>(c,"SELECT COUNT(*) FROM sys.objects WHERE is_ms_shipped=0 AND type NOT IN ('S','IT')");if(objects!=0)throw new Exception($"Azure contiene {objects} objetos de usuario; se detiene sin sobrescribir ni borrar.");}

try{
 if(mode=="--actualizar-019-020"){await Actualizacion019020.EjecutarAsync(args.Skip(1).ToArray());return;}
 if(mode=="--hetzner"){await RecuperacionHetzner.EjecutarAsync(args.Skip(1).ToArray());return;}
 if(mode=="--intervencion-productiva"){await IntervencionProductiva.EjecutarAsync(privateRoot,ReadCredential,args.Skip(1).ToArray());return;}
 if(mode=="--revision-final-lectura"){await RevisionFinalAzure.EjecutarAsync(privateRoot,ReadCredential);return;}
 if(mode=="--respaldo-revision-final"){await RespaldoRevisionFinal.EjecutarAsync(privateRoot,ReadCredential);return;}
 if(mode=="--retomar-respaldo-revision-final"){await RetomarRespaldoFinal.EjecutarAsync(privateRoot);return;}
 if(mode=="--ensayo-publicacion-final"){await RetomarRespaldoFinal.EjecutarAsync(privateRoot,true);return;}
 if(mode=="--ensayar-transicion-014"){await EnsayoTransicion014.EjecutarAsync();return;}
 if(mode=="--scriptdom-info"){
  foreach(var t in new[]{typeof(Microsoft.SqlServer.TransactSql.ScriptDom.ColumnDefinition),typeof(Microsoft.SqlServer.TransactSql.ScriptDom.CreateTableStatement),typeof(Microsoft.SqlServer.TransactSql.ScriptDom.CreateTypeTableStatement)}){Console.WriteLine(t.Name);foreach(var p in t.GetProperties().Where(p=>p.Name.Contains("Collat")||p.Name.Contains("Name")||p.Name.Contains("Definition")||p.Name.Contains("Expression")||p.Name=="DataType"))Console.WriteLine(p.Name+":"+p.PropertyType.Name);}return;
 }
 if(mode=="--info"){Console.WriteLine("DacFx "+typeof(DacServices).Assembly.GetName().Version);var options=new DacImportOptions();foreach(var p in options.GetType().GetProperties())Console.WriteLine(p.Name+"="+(p.GetValue(options)??"<null>"));if(options.DatabaseSpecification is not null)foreach(var p in options.DatabaseSpecification.GetType().GetProperties())Console.WriteLine("Especificacion."+p.Name+"="+(p.GetValue(options.DatabaseSpecification)??"<null>"));return;}
 if(!Directory.Exists(privateRoot))throw new Exception("Falta el directorio privado con ACL restringida.");
 if(mode=="--evaluar"){
  await using var c=Local(clone);await c.OpenAsync();if(await Scalar<string>(c,"SELECT @@SERVERNAME")!="Jafet\\SQLEXPRESS"||await Scalar<string>(c,"SELECT DB_NAME()")!=clone)throw new Exception("Copia de origen incorrecta");
  var inventory=await Inspect(c);WriteJson("origen-inventario.json",inventory);Console.WriteLine($"Origen restaurado: {clone}. Tablas={inventory.Tables.Count}, filas={inventory.Tables.Sum(t=>t.Count)}, objetos={inventory.Objects.Count}.");
  var incompatible=await Query(c,"SELECT SCHEMA_NAME(o.schema_id) Esquema,o.name Objeto FROM sys.sql_modules m JOIN sys.objects o ON o.object_id=m.object_id WHERE m.definition LIKE '%xp[_]%' OR m.definition LIKE '%sp[_]configure%' OR m.definition LIKE '%EXECUTE AS LOGIN%' OR m.definition LIKE '%OPENROWSET%' OR m.definition LIKE '%msdb.%' OR m.definition LIKE '%IS[_]SRVROLEMEMBER%' OR m.definition LIKE '%SUSER[_]%' ");WriteJson("revision-transactsql.json",incompatible);Console.WriteLine("Módulos que requieren revisión específica: "+JsonSerializer.Serialize(incompatible));
  var file=Path.Combine(privateRoot,"HotelDB_Azure_"+Guid.NewGuid().ToString("N")+".bacpac");var export=new DacExportOptions{TargetEngineVersion=EngineVersion.Latest,VerifyExtraction=true,TempDirectoryForTableData=privateRoot,CommandTimeout=180,LongRunningCommandTimeout=0};
  var svc=new DacServices(c.ConnectionString);svc.ProgressChanged+=(_,e)=>Console.WriteLine("DacFx: "+e.Status+" "+e.Message);svc.ExportBacpac(file,clone,export,null);
  using(var package=BacPackage.Load(file))Console.WriteLine("BACPAC reabierto y validado: "+Path.GetFileName(file));
  var after=await Inspect(c);if(inventory.Tables.Count!=after.Tables.Count||inventory.Tables.Any(t=>!after.Tables.Any(a=>a.Schema==t.Schema&&a.Name==t.Name&&a.Hash==t.Hash&&a.Count==t.Count)))throw new Exception("Cambió el conjunto de origen durante la exportación.");
  WriteJson("exportacion-aprobada.json",new{Bacpac=file,Sha256=Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(file))),VersionDacFx=typeof(DacServices).Assembly.GetName().Version?.ToString(),Source=clone,SourceServer="Jafet\\SQLEXPRESS",Tables=inventory.Tables.Count,Rows=inventory.Tables.Sum(t=>t.Count),CompatibilityValidated=true});Console.WriteLine("Evaluación DacFx para Azure y exportación completas, sin excluir objetos incompatibles.");return;
 }
 if(mode=="--ensayar-importacion"){
  const string test="HotelDB_Azure_Ensayo_Bacpac_20261205_A";
  await using var c=Local(test);await c.OpenAsync();await AssertEmpty(c);
  using var manifest=JsonDocument.Parse(File.ReadAllText(Path.Combine(privateRoot,"exportacion-aprobada.json")));
  var file=manifest.RootElement.GetProperty("Bacpac").GetString()!;
  if(Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(file)))!=manifest.RootElement.GetProperty("Sha256").GetString())throw new Exception("Cambió el BACPAC validado");
  using var package=BacPackage.Load(file);var options=new DacImportOptions{PreserveIdentityLastValues=true,CommandTimeout=180,LongRunningCommandTimeout=0};
  var svc=new DacServices(c.ConnectionString);svc.ProgressChanged+=(_,e)=>{if(!e.Message.Contains("Procesando tabla"))Console.WriteLine("DacFx: "+e.Status+" "+e.Message);};svc.ImportBacpac(package,test,options);
  await using var source=Local(clone);await source.OpenAsync();var before=await Inspect(source);var after=await Inspect(c);
  var differences=before.Tables.Where(t=>!after.Tables.Any(a=>a.Schema==t.Schema&&a.Name==t.Name&&a.Count==t.Count&&a.Hash==t.Hash)).Select(t=>t.Schema+"."+t.Name).ToArray();
  if(differences.Length>0)throw new Exception("Diferencias de datos en ensayo: "+string.Join(",",differences));
  Console.WriteLine($"Ensayo BACPAC correcto: {after.Tables.Count} tablas y {after.Tables.Sum(t=>t.Count)} registros coinciden por SHA256; los ROWVERSION se regeneran.");
  WriteJson("ensayo-bacpac.json",new{Correcto=true,Tablas=after.Tables.Count,Filas=after.Tables.Sum(t=>t.Count),DestinoLocal=test});return;
 }
 if(mode=="--restaurar-permisos"){
  var cred=ReadCredential();using var secure=cred.Password;await using var c=Azure(cred.User,secure);await c.OpenAsync();await TargetIdentity(c);await using var source=Local("HotelDB");await source.OpenAsync();
  var sql="SELECT p.class Clase,p.permission_name Permiso,p.state Estado,CASE WHEN p.class=3 THEN SCHEMA_NAME(p.major_id) WHEN p.class=1 THEN OBJECT_SCHEMA_NAME(p.major_id) ELSE '' END Esquema,CASE WHEN p.class=1 THEN OBJECT_NAME(p.major_id) ELSE '' END Objeto,CASE WHEN p.class=1 AND p.minor_id>0 THEN COL_NAME(p.major_id,p.minor_id) ELSE '' END Columna FROM sys.database_permissions p WHERE p.grantee_principal_id=DATABASE_PRINCIPAL_ID('rol_api') ORDER BY p.class,p.major_id,p.minor_id";
  var permissions=await Query(source,sql);var existing=await Query(c,sql);if(existing.Select(r=>JsonSerializer.Serialize(r)).Except(permissions.Select(r=>JsonSerializer.Serialize(r))).Any())throw new Exception("Hay permisos adicionales no esperados; no se revocan automáticamente.");
  activeTransaction=c.BeginTransaction();try{
   foreach(var p in permissions){var kind=Convert.ToInt32(p["Clase"]);var permission=(string)p["Permiso"]!;if(!System.Text.RegularExpressions.Regex.IsMatch(permission,@"^[A-Z ]+$"))throw new Exception("Permiso no reconocido");var state=(string)p["Estado"]!;
    var action=state switch{"G" or "W"=>"GRANT","D"=>"DENY","R"=>"REVOKE",_=>throw new Exception("Estado no reconocido")};var scope=kind switch{0=>"",3=>" ON SCHEMA::"+Q((string)p["Esquema"]!),1=>" ON OBJECT::"+Q((string)p["Esquema"]!)+"."+Q((string)p["Objeto"]!),_=>throw new Exception("Ámbito no evaluado: "+kind)};
    if(kind==1&&!string.IsNullOrEmpty((string?)p["Columna"]))scope+=" ("+Q((string)p["Columna"]!)+")";
    await Execute(c,action+" "+permission+scope+(state=="R"?" FROM ":" TO ")+"[rol_api]"+(state=="W"?" WITH GRANT OPTION":""));
   }
   if(!SameMetadata(await Query(c,sql),permissions,"permisos-restauracion"))throw new Exception("No coinciden los permisos después de restaurarlos");activeTransaction.Commit();activeTransaction.Dispose();activeTransaction=null;WriteJson("permisos-rol-api-restaurados.json",new{Correcto=true,Cantidad=permissions.Count});Console.WriteLine($"Restaurados y comparados {permissions.Count} permisos de rol_api; no se modificaron usuarios, contraseñas ni registros.");
  }finally{if(activeTransaction is not null){try{activeTransaction.Rollback();}catch{}activeTransaction.Dispose();activeTransaction=null;}}return;
 }
 if(mode=="--alinear-nombres"){
  var cred=ReadCredential();using var secure=cred.Password;await using var c=Azure(cred.User,secure);await c.OpenAsync();await TargetIdentity(c);await using var source=Local("HotelDB");await source.OpenAsync();var before=await Inspect(c);
  var fk="SELECT s.name Esquema,t.name Tabla,f.name Nombre,'F' Tipo,p.name Columna,rs.name EsquemaReferido,rt.name TablaReferida,r.name ColumnaReferida,k.constraint_column_id Orden FROM sys.foreign_keys f JOIN sys.tables t ON t.object_id=f.parent_object_id JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.foreign_key_columns k ON k.constraint_object_id=f.object_id JOIN sys.columns p ON p.object_id=k.parent_object_id AND p.column_id=k.parent_column_id JOIN sys.tables rt ON rt.object_id=k.referenced_object_id JOIN sys.schemas rs ON rs.schema_id=rt.schema_id JOIN sys.columns r ON r.object_id=k.referenced_object_id AND r.column_id=k.referenced_column_id";
  var pk="SELECT s.name Esquema,t.name Tabla,i.name Nombre,CASE WHEN i.is_primary_key=1 THEN 'PK' ELSE 'UQ' END Tipo,c.name Columna,k.key_ordinal Orden FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.indexes i ON i.object_id=t.object_id JOIN sys.index_columns k ON k.object_id=i.object_id AND k.index_id=i.index_id JOIN sys.columns c ON c.object_id=k.object_id AND c.column_id=k.column_id WHERE i.is_primary_key=1 OR i.is_unique_constraint=1";
  List<(string Schema,string Name,string Signature)> Group(List<Dictionary<string,object?>> rows)=>rows.GroupBy(r=>r["Esquema"]+"|"+r["Tabla"]+"|"+r["Tipo"]+"|"+r["Nombre"]).Select(g=>(Schema:(string)g.First()["Esquema"]!,Name:(string)g.First()["Nombre"]!,Signature:string.Join("\n",g.Select(r=>JsonSerializer.Serialize(r.Where(p=>p.Key!="Nombre").ToDictionary(p=>p.Key,p=>p.Value))).OrderBy(x=>x,StringComparer.Ordinal)))).ToList();
  var renames=new List<(string Schema,string Old,string New)>();foreach(var query in new[]{fk,pk}){var expected=Group(await Query(source,query));var actual=Group(await Query(c,query));if(expected.Count!=actual.Count)throw new Exception("Difiere la cantidad de restricciones");
   var remaining=new List<(string Schema,string Name,string Signature)>();foreach(var e in expected){var exact=actual.FindIndex(a=>a.Name==e.Name&&a.Schema==e.Schema&&a.Signature==e.Signature);if(exact>=0)actual.RemoveAt(exact);else remaining.Add(e);}
   foreach(var e in remaining.OrderBy(e=>e.Name,StringComparer.Ordinal)){var candidates=actual.Where(a=>a.Signature==e.Signature).OrderBy(a=>a.Name,StringComparer.Ordinal).ToArray();if(candidates.Length==0)throw new Exception("Falta la relación o clave: "+e.Name);var selected=candidates[0];actual.Remove(selected);renames.Add((e.Schema,selected.Name,e.Name));}
   if(actual.Count!=0)throw new Exception("Quedan restricciones sin correspondencia");}
  activeTransaction=c.BeginTransaction();try{foreach(var item in renames){await using var cmd=Command(c,"EXEC sys.sp_rename @objname=@actual,@newname=@nuevo,@objtype=N'OBJECT'");cmd.Parameters.AddWithValue("@actual",Q(item.Schema)+"."+Q(item.Old));cmd.Parameters.AddWithValue("@nuevo",item.New);await cmd.ExecuteNonQueryAsync();}
   var after=await Inspect(c);if(before.Tables.Any(t=>!after.Tables.Any(a=>a.Schema==t.Schema&&a.Name==t.Name&&a.Hash==t.Hash&&a.Count==t.Count)))throw new Exception("Cambió un dato durante el ajuste de nombres");activeTransaction.Commit();activeTransaction.Dispose();activeTransaction=null;
   WriteJson("nombres-restricciones-restaurados.json",renames.Select(r=>new{r.Schema,r.Old,r.New}).ToArray());Console.WriteLine($"Restaurados {renames.Count} nombres originales de FK/PK/UQ, sin modificar registros ni relaciones.");
  }finally{if(activeTransaction is not null){try{activeTransaction.Rollback();}catch{}activeTransaction.Dispose();activeTransaction=null;}}return;
 }
 if(mode is "--backend-local" or "--verificar-azure"){
  var live=mode=="--verificar-azure";SecureString? secure=null;SqlConnection connection;
  if(live){var cred=ReadCredential();secure=cred.Password;connection=Azure(cred.User,secure);}else connection=Local("HotelDB_Azure_Ensayo_Compatible_20261205_A");
  await using var c=connection;await c.OpenAsync();if(live)await TargetIdentity(c);var before=await Inspect(c);int checks=await BackendCheck.Run(c);var after=await Inspect(c);
  if(before.Tables.Any(t=>!after.Tables.Any(a=>t.Schema==a.Schema&&t.Name==a.Name&&t.Hash==a.Hash&&t.Count==a.Count)))throw new Exception("Las pruebas alteraron registros");
  await using var origin=Local("HotelDB");await origin.OpenAsync();var original=await Inspect(origin);if(original.Tables.Count!=after.Tables.Count||original.Tables.Any(t=>!after.Tables.Any(a=>t.Schema==a.Schema&&t.Name==a.Name&&t.Hash==a.Hash&&t.Count==a.Count)))throw new Exception("El destino no coincide con el origen local actual");
  var constraints=await Query(c,"DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS");if(constraints.Count!=0)throw new Exception("Violaciones de restricciones");await Execute(c,"DBCC CHECKDB WITH NO_INFOMSGS,ALL_ERRORMSGS");
  var modules=await Query(c,"SELECT s.name Esquema,o.name Objeto,o.type Tipo FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id WHERE o.is_ms_shipped=0 AND o.type IN ('P','V','FN','IF','TF','TR') ORDER BY s.name,o.type,o.name");
  if(JsonSerializer.Serialize(modules)!=JsonSerializer.Serialize(await Query(origin,"SELECT s.name Esquema,o.name Objeto,o.type Tipo FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id WHERE o.is_ms_shipped=0 AND o.type IN ('P','V','FN','IF','TF','TR') ORDER BY s.name,o.type,o.name")))throw new Exception("Faltan módulos SQL");
  var fkSql="SELECT f.name Llave,OBJECT_SCHEMA_NAME(f.parent_object_id) Esquema,OBJECT_NAME(f.parent_object_id) Tabla,p.name Columna,OBJECT_SCHEMA_NAME(f.referenced_object_id) EsquemaReferido,OBJECT_NAME(f.referenced_object_id) TablaReferida,r.name ColumnaReferida,k.constraint_column_id Orden FROM sys.foreign_keys f JOIN sys.foreign_key_columns k ON k.constraint_object_id=f.object_id JOIN sys.columns p ON p.object_id=k.parent_object_id AND p.column_id=k.parent_column_id JOIN sys.columns r ON r.object_id=k.referenced_object_id AND r.column_id=k.referenced_column_id ORDER BY f.name,k.constraint_column_id";
  if(!SameMetadata(await Query(c,fkSql),await Query(origin,fkSql),"fk"))throw new Exception("Difieren las relaciones y columnas de las FK");
  var pkSql="SELECT s.name Esquema,t.name Tabla,i.name Clave,i.is_primary_key Primaria,i.is_unique_constraint Unica,c.name Columna,k.key_ordinal Orden FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.indexes i ON i.object_id=t.object_id JOIN sys.index_columns k ON k.object_id=i.object_id AND k.index_id=i.index_id JOIN sys.columns c ON c.object_id=k.object_id AND c.column_id=k.column_id WHERE i.is_primary_key=1 OR i.is_unique_constraint=1 ORDER BY s.name,t.name,i.name,k.key_ordinal";
  if(!SameMetadata(await Query(c,pkSql),await Query(origin,pkSql),"pk"))throw new Exception("Difieren las PK o claves únicas");
  var permissionSql="SELECT p.class_desc Clase,p.permission_name Permiso,p.state_desc Estado,CASE WHEN p.class=3 THEN SCHEMA_NAME(p.major_id) WHEN p.class=1 THEN OBJECT_SCHEMA_NAME(p.major_id) ELSE '' END Esquema,CASE WHEN p.class=1 THEN OBJECT_NAME(p.major_id) ELSE '' END Objeto,CASE WHEN p.class=1 AND p.minor_id>0 THEN COL_NAME(p.major_id,p.minor_id) ELSE '' END Columna FROM sys.database_permissions p WHERE p.grantee_principal_id=DATABASE_PRINCIPAL_ID('rol_api') ORDER BY Clase,Esquema,Objeto,Columna,Permiso,Estado";
  if(!SameMetadata(await Query(c,permissionSql),await Query(origin,permissionSql),"permisos"))throw new Exception("Difieren los permisos de rol_api");
  Console.WriteLine("Relaciones FK, PK, claves únicas y permisos de rol_api coinciden con el origen.");
  if(live){
   var cred=ReadCredential();using var password=cred.Password;var rules=await Query(c,"SELECT start_ip_address Inicio,end_ip_address Fin FROM sys.database_firewall_rules");bool serverRead=true;
   try{await using var master=new SqlConnection(new SqlConnectionStringBuilder(c.ConnectionString){InitialCatalog="master"}.ConnectionString,new SqlCredential(cred.User,password));await master.OpenAsync();rules.AddRange(await Query(master,"SELECT start_ip_address Inicio,end_ip_address Fin FROM sys.firewall_rules"));}catch{serverRead=false;}
   static uint Ip(string value){var b=System.Net.IPAddress.Parse(value).GetAddressBytes();return ((uint)b[0]<<24)|((uint)b[1]<<16)|((uint)b[2]<<8)|b[3];}
   var oracle=Ip("129.213.78.248");bool allowed=rules.Any(r=>Ip((string)r["Inicio"]!)<=oracle&&Ip((string)r["Fin"]!)>=oracle);
   WriteJson("conectividad-oracle-evaluacion.json",new{FirewallServidorConsultado=serverRead,IPOracleAutorizadaEnReglas=allowed,ConexionDesdeOracleProbada=false,OracleModificado=false});
   Console.WriteLine($"Firewall Azure: IP Oracle autorizada={allowed}; reglas servidor consultadas={serverRead}. Oracle no fue contactado ni modificado.");
   Console.WriteLine("Recurso Azure final: "+JsonSerializer.Serialize(await TargetIdentity(c))+" "+JsonSerializer.Serialize(await Query(c,"SELECT edition,service_objective,elastic_pool_name FROM sys.database_service_objectives WHERE database_id=DB_ID()")));
  }
  WriteJson(live?"verificacion-final-azure.json":"backend-local.json",new{Correcto=true,PruebasBackend=checks,Tablas=after.Tables.Count,Filas=after.Tables.Sum(t=>t.Count),Modulos=modules,Versiones=after.Versions,OrigenLocalActualCoincide=true,NoSeModificaronRegistros=true});
  Console.WriteLine("Integridad y comparación con el origen actual correctas: "+after.Tables.Sum(t=>t.Count)+" registros.");secure?.Dispose();return;
 }
 if(mode=="--preparar-compatible"){
  await using var source=Local(clone);await source.OpenAsync();var original=File.ReadAllText(Path.Combine(privateRoot,"plan-azure-solo-esquema.sql"));var compiled=await SchemaCompiler.Prepare(source,original);File.WriteAllText(Path.Combine(privateRoot,"plan-compatible.sql"),compiled);WriteJson("plan-compatible.json",new{Sha256=Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(compiled))),NoDatabaseChanges=true});return;
 }
 if(mode is "--ensayar-compatible" or "--migrar-compatible"){
  bool live=mode=="--migrar-compatible";SecureString? secure=null;SqlConnection target;
  if(live){var cred=ReadCredential();secure=cred.Password;target=Azure(cred.User,secure);}else target=Local("HotelDB_Azure_Ensayo_Compatible_20261205_A");
  await using var c=target;await c.OpenAsync();if(live)await TargetIdentity(c);await AssertEmpty(c);
  var expected=live?"HotelDB":"HotelDB_Azure_Ensayo_Compatible_20261205_A";if(await Scalar<string>(c,"SELECT DB_NAME()")!=expected)throw new Exception("Destino incorrecto");
  var oldService=live?JsonSerializer.Serialize(await Query(c,"SELECT edition,service_objective,elastic_pool_name FROM sys.database_service_objectives WHERE database_id=DB_ID()")):"";
  var oldSize=live?await Scalar<long>(c,"SELECT CONVERT(bigint,DATABASEPROPERTYEX(DB_NAME(),'MaxSizeInBytes'))"):0;
  var script=File.ReadAllText(Path.Combine(privateRoot,"plan-compatible.sql"));using var plan=JsonDocument.Parse(File.ReadAllText(Path.Combine(privateRoot,"plan-compatible.json")));
  if(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(script)))!=plan.RootElement.GetProperty("Sha256").GetString())throw new Exception("El plan cambió después de validarlo");
  await using var source=Local(clone);await source.OpenAsync();var before=await Inspect(source);
  if(live){await using var original=Local("HotelDB");await original.OpenAsync();var current=await Inspect(original);if(current.Tables.Any(t=>!before.Tables.Any(s=>s.Schema==t.Schema&&s.Name==t.Name&&s.Hash==t.Hash&&s.Count==t.Count)))throw new Exception("El origen cambió desde el respaldo; requiere actualizar la copia de preparación antes de migrar.");}
  var blocks=System.Text.RegularExpressions.Regex.Split(script,@"(?im)^[ \t]*GO[ \t]*\r?$").Where(x=>!string.IsNullOrWhiteSpace(x)).ToArray();
  activeTransaction=c.BeginTransaction(IsolationLevel.Serializable);
  try{
   await Execute(c,"SET XACT_ABORT ON");int block=0;foreach(var batch in blocks){try{await Execute(c,batch);}catch(Exception e){throw new Exception("Lote "+(block+1)+": "+e.Message);}block++;if(block%100==0)Console.WriteLine($"Esquema: {block}/{blocks.Length} lotes");}
   foreach(var table in before.Tables)await Execute(c,$"ALTER TABLE {Q(table.Schema)}.{Q(table.Name)} NOCHECK CONSTRAINT ALL");
   foreach(var table in before.Tables){
    var full=Q(table.Schema)+"."+Q(table.Name);var columns=await Query(source,$"SELECT name Columna FROM sys.columns WHERE object_id=OBJECT_ID(N'{table.Schema}.{table.Name}') AND is_computed=0 AND system_type_id<>189 ORDER BY column_id");
    var names=columns.Select(x=>(string)x["Columna"]!).ToArray();await using var cmd=Command(source,$"SELECT {string.Join(",",names.Select(Q))} FROM {full}");await using var reader=await cmd.ExecuteReaderAsync();
    using var bulk=new SqlBulkCopy(c,SqlBulkCopyOptions.KeepIdentity|SqlBulkCopyOptions.KeepNulls,activeTransaction){DestinationTableName=full,BulkCopyTimeout=180};foreach(var name in names)bulk.ColumnMappings.Add(name,name);await bulk.WriteToServerAsync(reader);
   }
   foreach(var table in before.Tables)await Execute(c,$"ALTER TABLE {Q(table.Schema)}.{Q(table.Name)} WITH CHECK CHECK CONSTRAINT ALL");
   var ids=await Query(source,"SELECT SCHEMA_NAME(t.schema_id) Esquema,t.name Tabla,CONVERT(varchar(40),i.last_value) Ultimo FROM sys.identity_columns i JOIN sys.tables t ON t.object_id=i.object_id WHERE i.last_value IS NOT NULL");
   foreach(var id in ids){var full=Q((string)id["Esquema"]!)+"."+Q((string)id["Tabla"]!);var last=(string)id["Ultimo"]!;if(!System.Text.RegularExpressions.Regex.IsMatch(last,@"^-?\d+$"))throw new Exception("Contador inválido");await Execute(c,$"DBCC CHECKIDENT ('{full}',RESEED,{last}) WITH NO_INFOMSGS");}
   var after=await Inspect(c);var differences=before.Tables.Where(t=>!after.Tables.Any(a=>a.Schema==t.Schema&&a.Name==t.Name&&a.Count==t.Count&&a.Hash==t.Hash)).Select(t=>t.Schema+"."+t.Name).ToArray();if(differences.Length>0||before.Tables.Count!=after.Tables.Count)throw new Exception("Diferencias de registros: "+string.Join(",",differences));
   var objectKeys=before.Objects.Select(o=>o["Esquema"]+"."+o["Objeto"]+":"+o["Tipo"]).Order().ToArray();var afterKeys=after.Objects.Select(o=>o["Esquema"]+"."+o["Objeto"]+":"+o["Tipo"]).Order().ToArray();if(!objectKeys.SequenceEqual(afterKeys))throw new Exception("No coinciden los objetos del esquema");
   if(after.ForeignKeys.Count!=before.ForeignKeys.Count||after.ForeignKeys.Any(f=>Convert.ToBoolean(f["Deshabilitada"])||Convert.ToBoolean(f["NoConfiable"])))throw new Exception("Llaves foráneas no confiables o ausentes");
   if((await Query(c,"DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS")).Count!=0)throw new Exception("CHECKCONSTRAINTS falló");
   var collationsSql="SELECT s.name Esquema,t.name Tabla,c.name Columna,c.collation_name Intercalacion FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id WHERE c.collation_name IS NOT NULL ORDER BY s.name,t.name,c.name";
   if(JsonSerializer.Serialize(await Query(source,collationsSql))!=JsonSerializer.Serialize(await Query(c,collationsSql)))throw new Exception("Las intercalaciones de columnas no coinciden");
   if(live&&(oldSize!=await Scalar<long>(c,"SELECT CONVERT(bigint,DATABASEPROPERTYEX(DB_NAME(),'MaxSizeInBytes'))")||oldService!=JsonSerializer.Serialize(await Query(c,"SELECT edition,service_objective,elastic_pool_name FROM sys.database_service_objectives WHERE database_id=DB_ID()"))))throw new Exception("Cambió la configuración del recurso Azure");
   activeTransaction.Commit();activeTransaction.Dispose();activeTransaction=null;secure?.Dispose();
   WriteJson(live?"migracion-azure-confirmada.json":"ensayo-compatible.json",new{Correcto=true,Tablas=after.Tables.Count,Filas=after.Tables.Sum(t=>t.Count),Objetos=after.Objects.Count,LlavesForaneas=after.ForeignKeys.Count,Destino=expected,IntercalacionesDeColumnasPreservadas=true});
   Console.WriteLine($"Migración confirmada en {expected}: {after.Tables.Count} tablas, {after.Tables.Sum(t=>t.Count)} filas, {after.Objects.Count} objetos; SHA256, intercalaciones, identidad y restricciones verificados.");
  }finally{if(activeTransaction is not null){try{activeTransaction.Rollback();}catch{}activeTransaction.Dispose();activeTransaction=null;}}
  return;
 }
 if(mode=="--plan-azure"){
  var cred=ReadCredential();using var password=cred.Password;await using var c=Azure(cred.User,password);await c.OpenAsync();await TargetIdentity(c);await AssertEmpty(c);
  var security=await Query(c,"SELECT IS_MEMBER('db_owner') EsPropietario,IS_SRVROLEMEMBER('sysadmin') EsSysadmin,HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','CONTROL') ControlBase");Console.WriteLine("Seguridad del destino: "+JsonSerializer.Serialize(security));
  using var manifest=JsonDocument.Parse(File.ReadAllText(Path.Combine(privateRoot,"exportacion-aprobada.json")));var file=manifest.RootElement.GetProperty("Bacpac").GetString()!;
  var schemaFile=Path.Combine(privateRoot,"HotelDB_esquema_"+Guid.NewGuid().ToString("N")+".dacpac");
  new DacServices(Local(clone).ConnectionString).Extract(schemaFile,clone,"HotelDB",new Version(1,0),"Evaluación de esquema para Azure",null,new DacExtractOptions{ExtractAllTableData=false,VerifyExtraction=true,ExtractReferencedServerScopedElements=false});
  File.WriteAllText(Path.Combine(privateRoot,"esquema-aprobado-ruta.txt"),schemaFile);
  using var package=DacPackage.Load(schemaFile);
  var options=new DacDeployOptions{CreateNewDatabase=false,ScriptDatabaseOptions=false,BlockOnPossibleDataLoss=true,DropObjectsNotInSource=false,AllowIncompatiblePlatform=true};
  var cb=new SqlConnectionStringBuilder(c.ConnectionString){UserID=cred.User};var svc=new DacServices(cb.ConnectionString,password);
  var plan=svc.GenerateDeployScript(package,"HotelDB",options);File.WriteAllText(Path.Combine(privateRoot,"plan-azure-solo-esquema.sql"),plan);
  Console.WriteLine("Plan generado sin ejecutarlo. Opciones de intercalación:");foreach(var p in typeof(DacDeployOptions).GetProperties().Where(p=>p.Name.Contains("Collation")||p.Name.Contains("Database")))Console.WriteLine(p.Name+"="+p.GetValue(options));
  foreach(var line in plan.Split('\n').Where(l=>l.Contains("COLLATE",StringComparison.OrdinalIgnoreCase)||l.Contains("ALTER DATABASE",StringComparison.OrdinalIgnoreCase)||l.Contains("CREATE DATABASE",StringComparison.OrdinalIgnoreCase)).Take(12))Console.WriteLine(line.Trim());return;
 }
 if(mode=="--destino"){
  var cred=ReadCredential();using var password=cred.Password;await using var c=Azure(cred.User,password);await c.OpenAsync();var identity=await TargetIdentity(c);Console.WriteLine(JsonSerializer.Serialize(identity));await AssertEmpty(c);var service=await Query(c,"SELECT edition,service_objective,elastic_pool_name FROM sys.database_service_objectives WHERE database_id=DB_ID()");WriteJson("destino-antes.json",new{Identity=identity,Service=service,Empty=true});Console.WriteLine("Destino confirmado vacío; modalidad existente: "+JsonSerializer.Serialize(service));return;
 }
 throw new Exception("Modo no autorizado: "+mode);
}catch(Exception e){Console.Error.WriteLine("ERROR: "+e.GetType().Name+": "+e.Message);Environment.ExitCode=1;}

public sealed class TableInfo{public string Schema{get;set;}="";public string Name{get;set;}="";public long Count{get;set;}public string[] Columns{get;set;}=[];public string Hash{get;set;}="";public string[] RowversionColumns{get;set;}=[];}
public sealed class Inventory{public List<TableInfo> Tables{get;set;}=[];public List<Dictionary<string,object?>> Objects{get;set;}=[];public List<Dictionary<string,object?>> Versions{get;set;}=[];public List<Dictionary<string,object?>> ForeignKeys{get;set;}=[];}
