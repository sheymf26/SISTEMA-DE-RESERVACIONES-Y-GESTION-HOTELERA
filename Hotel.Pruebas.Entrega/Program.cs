using System.Data;
using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.Api.Notificaciones;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Notificaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Routing;

// MVC valida los metadatos reales de los records antes de cualquier prueba SQL/HTTP.
using(var services=new ServiceCollection().AddLogging().AddMvcCore().AddDataAnnotations().Services.BuildServiceProvider()) {
    var context=new ActionContext(new DefaultHttpContext{RequestServices=services},new RouteData(),new ActionDescriptor());
    foreach(var contract in new object[]{new SolicitudLectura(1),new SolicitudRecordatorio(Guid.NewGuid(),"Prueba","Contrato local","MEDIA",DateTimeOffset.UtcNow.AddDays(1))})
        services.GetRequiredService<IObjectModelValidator>().Validate(context,null,"",contract);
    if(!context.ModelState.IsValid) throw new Exception("Los contratos válidos fueron rechazados por MVC.");
    foreach(var contract in new object[]{new SolicitudLectura(0),new SolicitudRecordatorio(Guid.NewGuid(),"Prueba","Contrato local","ALTA",DateTimeOffset.UtcNow.AddDays(1))}) {
        context.ModelState.Clear(); services.GetRequiredService<IObjectModelValidator>().Validate(context,null,"",contract);
        if(context.ModelState.IsValid) throw new Exception("MVC aceptó un contrato de avisos inválido.");
    }
    Console.WriteLine("OK: MVC valida los contratos reales de lectura y recordatorios");
}
if(args.Contains("--validar-contratos")) return;

// Destino fijo y aislado; ningún argumento permite elegir servidor o introducir credenciales.
const string connection = @"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelPruebasEntrega";
await using var sql = new SqlConnection(connection); await sql.OpenAsync();
if(await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')")!=1 || sql.DataSource!=@"(localdb)\HotelFiscalCodex") throw new Exception("Solo LocalDB aislado.");
var checks=0;
void Check(bool ok,string message) { if(!ok) throw new Exception(message); checks++; Console.WriteLine("OK: "+message); }
async Task Expected(Func<Task> action,int number) { try { await action(); } catch(SqlException e) when(e.Number==number){return;} throw new Exception("Rechazo SQL esperado: "+number); }
var root=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../"));
var script=await File.ReadAllTextAsync(Path.Combine(root,"BaseDatos/Migraciones/017_Entrega_Notificaciones_Cocina.sql"));
async Task Execute(string text) { foreach(var batch in Regex.Split(text,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase)) if(!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch,commandTimeout:60); }
if(args.Contains("--migrar-copia")) {
    var tables=(await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.name<>'VersionEsquema' ORDER BY s.name,t.name")).ToList();
    async Task<string> Hash() {
        var b=new StringBuilder();
        foreach(var table in tables) b.Append(table).Append(string.Join('\n',(await sql.QueryAsync<string>($"SELECT (SELECT t.* FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {table} t")).OrderBy(x=>x,StringComparer.Ordinal)));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(b.ToString())));
    }
    var before=await Hash(); var old=await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('coc.sp_CambiarEstadoPedido'))");
    if(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=17")==0) {
        await Expected(()=>Execute(script.Replace("INSERT dbo.VersionEsquema(","THROW 51799,N'Fallo deliberado de laboratorio',1;\nINSERT dbo.VersionEsquema(")),51799);
        await sql.ExecuteAsync("IF @@TRANCOUNT>0 ROLLBACK; SET NOEXEC OFF;");
        Check(before==await Hash() && old==await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('coc.sp_CambiarEstadoPedido'))") &&
            await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM sys.tables WHERE object_id=OBJECT_ID('coc.AceptacionPedido')")==0,"017 revierte datos, procedimiento y tabla ante un fallo deliberado");
    }
    await Execute(script); Check(before==await Hash(),"017 conserva todos los registros y credenciales protegidas anteriores");
    await Execute(script); Check(before==await Hash(),"017 reconoce una ejecución repetida sin modificar datos");
}
if(args.Contains("--actualizar-procedimientos-copia")) foreach(var batch in Regex.Split(script,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
    if(Regex.Replace(batch,@"\A(?:\s+|--[^\r\n]*(?:\r?\n|$)|/\*[\s\S]*?\*/)*","").StartsWith("CREATE OR ALTER",StringComparison.OrdinalIgnoreCase)) await sql.ExecuteAsync(batch,commandTimeout:60);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=17")==1,"La copia tiene el esquema 017");
await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
if(args.Contains("--servir-interfaz")){await RevisionInterfaz.EjecutarAsync(sql,db,root);return;}
var sp=new EjecutorSp(db); var notifications=new RepositorioNotificaciones(sp);
async Task<int> Employee(string role) {
    var suffix=Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
    var position=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdPuesto FROM rh.Puesto WHERE Activo=1 ORDER BY IdPuesto");
    var employee=await new RepositorioPlanilla(db,sp).RegistrarEmpleadoAsync(new(new("PASAPORTE","E"+suffix,"Prueba","Entrega",suffix+"@example.invalid"),new(position,"MENSUAL",100000,DateOnly.FromDateTime(DateTime.Today))),12,default);
    var p=new DynamicParameters(new{IdPersona=employee,NombreUsuario="e_"+suffix,PasswordHash=new HasherPasswordIdentity().Hashear(Guid.NewGuid().ToString("N")),CodigoRol=role,IdUsuarioAdmin=12});
    p.Add("IdUsuario",dbType:DbType.Int32,direction:ParameterDirection.Output);
    await sql.ExecuteAsync("seg.sp_CrearUsuario",p,commandType:CommandType.StoredProcedure);
    var id=p.Get<int>("IdUsuario");
    await sql.ExecuteAsync("UPDATE seg.Usuario SET DebeCambiarPassword=0 WHERE IdUsuario=@id",new{id});
    return id;
}
var a=await Employee("COCINERO"); var b=await Employee("COCINERO"); var admin=await Employee("ADMIN"); var reception=await Employee("RECEPCIONISTA");
var menu=new RepositorioCocina(db,sp);
var category=await menu.CrearCategoriaAsync(new("PRUEBA ENTREGA "+Guid.NewGuid().ToString("N")[..8]),default);
var product=await menu.CrearProductoAsync(new(category,"PRUEBA AISLADA · No preparar "+Guid.NewGuid().ToString("N")[..8],null,1000,5,100),default);
var room=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) h.IdReservaHabitacion FROM res.ReservaHabitacion h JOIN res.Reserva r ON r.IdReserva=h.IdReserva WHERE h.Estado='ACTIVA' AND r.Estado='CHECKIN' ORDER BY h.IdReservaHabitacion DESC");
Check(room>0,"La prueba usa una estadía de la copia aislada");
var key=Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
var tokens=new GeneradorTokensJwt(Options.Create(new OpcionesJwt{Emisor="Hotel.Api",Audiencia="Hotel.Clientes",Clave=key,MinutosVigencia=5}));
async Task<string> Token(int id) => tokens.GenerarAcceso(new UsuarioLogin{IdUsuario=id,NombreUsuario="prueba-entrega",SecurityStamp=await sql.ExecuteScalarAsync<Guid>("SELECT SecurityStamp FROM seg.Usuario WHERE IdUsuario=@id",new{id}),Activo=true,AccesoSistema=true}).Token;
var tokenA=await Token(a); var tokenB=await Token(b); var tokenAdmin=await Token(admin); var tokenReception=await Token(reception);
await using var api=new LocalApi(root,key,connection); await api.Start();
using(var anon=await api.Send("/api/notificaciones/flujo")) Check(anon.StatusCode==HttpStatusCode.Unauthorized,"El flujo rechaza conexiones anónimas");
await using var streamA=await api.Stream(tokenA); await using var streamB=await api.Stream(tokenB); await using var streamR=await api.Stream(tokenReception,"?idUsuario="+a);
var initialA=await streamA.State(); var initialB=await streamB.State(); var initialR=await streamR.State();
int Pending(EstadoEntregaNotificaciones state) => state.Resumen.Modulos.Single(x=>x.Modulo=="cocina").Cantidad;
Check(initialR.Resumen.Modulos.Single(x=>x.Modulo=="cocina").Cantidad==0,"Un parámetro de usuario no permite suscribirse a la Cocina de otro empleado");
Check(streamA.NoStore,"El flujo protegido no se almacena en caché");
using(var fallback=await api.Send("/api/notificaciones/estado",tokenA)) {
    var state=await JsonSerializer.DeserializeAsync<EstadoEntregaNotificaciones>(await fallback.Content.ReadAsStreamAsync(),new JsonSerializerOptions(JsonSerializerDefaults.Web));
    Check(fallback.IsSuccessStatusCode && state is not null && Pending(state)==Pending(initialA),"La consulta de respaldo recupera el mismo estado autorizado que el flujo");
}
async Task<int> CreateOrder() {
    using var result=await api.Send("/api/cocina/pedidos",tokenAdmin,HttpMethod.Post,new{idReservaHabitacion=room,items=new[]{new{idProducto=product,cantidad=1}},notas="PRUEBA AISLADA ENTREGA"});
    if(result.StatusCode!=HttpStatusCode.Created) throw new Exception("No se creó el pedido HTTP de laboratorio: "+(int)result.StatusCode);
    using var body=JsonDocument.Parse(await result.Content.ReadAsStringAsync()); return body.RootElement.GetProperty("seguimiento").GetProperty("idPedido").GetInt32();
}
var watch=Stopwatch.StartNew(); var first=await CreateOrder();
var firstA=await streamA.Until(x=>Pending(x)==Pending(initialA)+1); var firstB=await streamB.Until(x=>Pending(x)==Pending(initialB)+1);
Check(watch.Elapsed<TimeSpan.FromSeconds(5),"Dos cocineros reciben el pedido HTTP confirmado sin esperar el sondeo de 15 segundos");
Check(firstA.RevisionCocina!=initialA.RevisionCocina && firstB.RevisionCocina!=initialB.RevisionCocina,"El tablero recibe una revisión operativa nueva en ambos dispositivos");
var second=await CreateOrder(); await streamA.Until(x=>Pending(x)==Pending(initialA)+2); await streamB.Until(x=>Pending(x)==Pending(initialB)+2);
var eventId=await sql.ExecuteScalarAsync<long>("SELECT MIN(IdNotificacion) FROM adm.Notificacion WHERE Origen='PEDIDO' AND IdOrigen=@first AND Modulo='COCINA'",new{first});
using(var read=await api.Send($"/api/notificaciones/{eventId}/lectura",tokenA,HttpMethod.Put,new{})) Check(read.IsSuccessStatusCode,"El cocinero puede leer el aviso del pedido");
var readA=await streamA.Until(x=>x.Resumen.Leidas>firstA.Resumen.Leidas);
Check(Pending(readA)==Pending(initialA)+2,"Leer el aviso no acepta pedidos ni reduce la condición de alarma");

var accept=await Task.WhenAll(api.Send($"/api/cocina/pedidos/{first}/estado",tokenA,HttpMethod.Put,new{estado="CONFIRMADO"}),api.Send($"/api/cocina/pedidos/{first}/estado",tokenB,HttpMethod.Put,new{estado="CONFIRMADO"}));
try {
    Check(accept.Count(x=>x.StatusCode==HttpStatusCode.OK)==1 && accept.Count(x=>x.StatusCode==HttpStatusCode.Conflict)==1,"Dos aceptaciones HTTP simultáneas producen un ganador y un conflicto 409");
    var winner=accept[0].IsSuccessStatusCode?a:b; var winnerToken=winner==a?tokenA:tokenB;
    Check(await sql.ExecuteScalarAsync<int>("SELECT IdUsuario FROM coc.AceptacionPedido WHERE IdPedido=@first",new{first})==winner &&
        await sql.ExecuteScalarAsync<int>("SELECT IdUsuarioCocina FROM coc.Pedido WHERE IdPedido=@first",new{first})==winner,"La asignación y su auditoría pertenecen al primer cocinero");
    var afterA=await streamA.Until(x=>Pending(x)==Pending(initialA)+1); var afterB=await streamB.Until(x=>Pending(x)==Pending(initialB)+1);
    Check(Pending(afterA)>0 && Pending(afterB)>0,"Aceptar un pedido mantiene las alertas para el otro pendiente en ambos dispositivos");
    using(var repeat=await api.Send($"/api/cocina/pedidos/{first}/estado",winnerToken,HttpMethod.Put,new{estado="CONFIRMADO"})) Check(repeat.StatusCode==HttpStatusCode.OK,"Repetir la aceptación del ganador es idempotente");
    Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM coc.AceptacionPedido WHERE IdPedido=@first",new{first})==1,"No se duplica la aceptación ni se sobrescribe el responsable");
    using(var progress=await api.Send($"/api/cocina/pedidos/{first}/estado",winner==a?tokenB:tokenA,HttpMethod.Put,new{estado="EN_PREPARACION"})) Check(progress.IsSuccessStatusCode,"La etapa siguiente conserva el flujo autorizado existente");
    Check(await sql.ExecuteScalarAsync<int>("SELECT IdUsuarioCocina FROM coc.Pedido WHERE IdPedido=@first",new{first})==winner,"Avanzar otra etapa no reasigna al cocinero que aceptó");
    bool barPreserves;
    await using(var trial=await sql.BeginTransactionAsync()) {
        try {
            await sql.ExecuteAsync("coc.sp_AvanzarPedidoBar",new{IdPedido=first,Hasta="EMPAQUETADO",IdUsuario=winner==a?b:a},trial,commandType:CommandType.StoredProcedure);
            barPreserves=await sql.ExecuteScalarAsync<int>("SELECT IdUsuarioCocina FROM coc.Pedido WHERE IdPedido=@first",new{first},trial)==winner;
        } finally { await trial.RollbackAsync(); }
    }
    Check(barPreserves,"El avance automático de Bar también conserva al primer responsable");
} finally { foreach(var result in accept) result.Dispose(); }
using(var cancel=await api.Send($"/api/cocina/pedidos/{second}/cancelacion",tokenAdmin,HttpMethod.Post,new{motivo="PRUEBA AISLADA · Cancelar pedido sin preparar"})) Check(cancel.IsSuccessStatusCode,"Cancelar un pedido pendiente usa el flujo existente");
await streamA.Until(x=>Pending(x)==Pending(initialA)); await streamB.Until(x=>Pending(x)==Pending(initialB));
Check(true,"Cancelar el último pedido de prueba elimina su condición de alarma en ambos dispositivos");

// Recuperar snapshot nuevo tras desconectar: no se reenvían mensajes transitorios ni se pierden pendientes.
await streamB.DisposeAsync(); var missed=await CreateOrder(); await streamA.Until(x=>Pending(x)==Pending(initialA)+1);
await using(var recovered=await api.Stream(tokenB)) Check(Pending(await recovered.State())==Pending(initialB)+1,"Reconectar recupera el pedido creado durante la desconexión");
// El sello se cambia SOLO en una cuenta efímera del laboratorio, nunca en el Jefe ni en producción.
await sql.ExecuteAsync("UPDATE seg.Usuario SET SecurityStamp=NEWID() WHERE IdUsuario=@a",new{a});
using(var wake=await api.Send("/api/notificaciones/recordatorios",tokenAdmin,HttpMethod.Post,new{clave=Guid.NewGuid(),titulo="PRUEBA AISLADA",descripcion="Revalidar sesiones",prioridad="MEDIA",fechaProgramadaUtc=DateTimeOffset.UtcNow.AddDays(1)})) Check(wake.IsSuccessStatusCode,"Una operación propia despierta la revalidación sin difundir su contenido privado");
Check(await streamA.Revoked(),"Una sesión revocada deja de recibir datos aunque el flujo ya estuviera abierto");
using(var invalid=await api.Send("/api/notificaciones/flujo",tokenA)) Check(invalid.StatusCode==HttpStatusCode.Unauthorized,"El sello revocado tampoco puede abrir otro flujo");
await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle';");
try {
    Check(Pending(await notifications.EstadoEntregaAsync(b,default))>=1,"rol_api obtiene el estado de entrega por procedimiento sin privilegios nuevos");
    await Expected(()=>sql.ExecuteAsync("UPDATE coc.AceptacionPedido SET IdUsuario=IdUsuario WHERE 1=0"),229);
    Check(true,"rol_api no puede reasignar aceptaciones directamente");
    await Expected(()=>sql.ExecuteAsync("coc.sp_AvanzarPedidoBar",new{IdPedido=first,Hasta="EMPAQUETADO",IdUsuario=b},commandType:CommandType.StoredProcedure),229);
    Check(true,"El avance interno de Bar continúa bloqueado a la ejecución directa por rol_api");
} finally { await sql.ExecuteAsync("REVERT;"); }
await sql.ExecuteAsync("UPDATE rh.Empleado SET Activo=0,FechaSalida=FechaIngreso WHERE IdEmpleado=@b",new{b});
await Expected(()=>sql.ExecuteAsync("coc.sp_CambiarEstadoPedido",new{IdPedido=missed,EstadoNuevo="CONFIRMADO",IdUsuario=b},commandType:CommandType.StoredProcedure),50100);
Check(true,"Un empleado inactivo no puede aceptar otro pedido aunque conserve un rol anterior");
var bus=new CambiosNotificaciones(); using(var sub=bus.Suscribir()) {
    for(var n=0;n<1000;n++) bus.Avisar();
    Check(sub.Lector.TryRead(out _) && !sub.Lector.TryRead(out _),"Mil invalidaciones se agrupan en una señal sin colas crecientes");
}
using(var one=bus.Suscribir(1)) using(var two=bus.Suscribir(1)) using(var three=bus.Suscribir(1)) {
    var blocked=false; try{using var fourth=bus.Suscribir(1);}catch(CambiosNotificaciones.LimiteConexionesException){blocked=true;}
    Check(blocked,"El límite de tres flujos por usuario evita conexiones crecientes sin cambiar infraestructura");
}
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion")==240,"Se conservan las 240 habitaciones en la copia");
Console.WriteLine($"{checks} comprobaciones de entrega aprobadas. HTTP y SQL exclusivamente locales; sin Azure.");

sealed class LocalApi : IAsyncDisposable
{
    private readonly Process process; private readonly HttpClient client;
    public LocalApi(string root,string key,string connection) {
        var listener=new TcpListener(IPAddress.Loopback,0); listener.Start(); var port=((IPEndPoint)listener.LocalEndpoint).Port; listener.Stop();
        var start=new ProcessStartInfo("dotnet"){WorkingDirectory=Path.Combine(root,"Hotel.Api"),UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true};
        start.ArgumentList.Add(Path.Combine(root,"Hotel.Api/bin/Release/net10.0/Hotel.Api.dll"));
        foreach(var name in start.Environment.Keys.Where(k=>k.StartsWith("ConnectionStrings__")||k.StartsWith("Jwt__")||k.StartsWith("Proxy__")||k.StartsWith("Cors__")||k.Contains("FORWARDEDHEADERS_ENABLED")||k=="PORT").ToArray()) start.Environment.Remove(name);
        foreach(var pair in new Dictionary<string,string>{["ASPNETCORE_ENVIRONMENT"]="Production",["DOTNET_ENVIRONMENT"]="Production",["ASPNETCORE_URLS"]=$"http://127.0.0.1:{port}",["ConnectionStrings__HotelDB"]=connection,["Jwt__Clave"]=key,["Jwt__Emisor"]="Hotel.Api",["Jwt__Audiencia"]="Hotel.Clientes",["Mantenimiento__Habilitado"]="false",["Hacienda__Habilitado"]="false",["Correo__Habilitado"]="false",["Notificaciones__Habilitado"]="false",["Proxy__Habilitado"]="true",["Proxy__ProxiesConocidos__0"]="127.0.0.1",["AllowedHosts"]="127.0.0.1"}) start.Environment[pair.Key]=pair.Value;
        process=new Process{StartInfo=start}; process.OutputDataReceived+=(_,_)=>{}; process.ErrorDataReceived+=(_,_)=>{};
        client=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false}){BaseAddress=new Uri($"http://127.0.0.1:{port}"),Timeout=TimeSpan.FromSeconds(20)};
    }
    public async Task Start() { process.Start(); process.BeginOutputReadLine(); process.BeginErrorReadLine();
        for(var n=0;n<60&&!process.HasExited;n++){try{using var r=await client.GetAsync("/health");if(r.IsSuccessStatusCode)return;}catch(HttpRequestException){} await Task.Delay(100);}throw new Exception("No inició la API aislada."); }
    private static HttpRequestMessage Request(string path,string? token,HttpMethod? method,object? body) {
        var r=new HttpRequestMessage(method??HttpMethod.Get,path); r.Headers.Add("X-Forwarded-Proto","https");
        if(token is not null) r.Headers.Authorization=new AuthenticationHeaderValue("Bearer",token);
        if(body is not null) r.Content=new StringContent(JsonSerializer.Serialize(body),Encoding.UTF8,"application/json"); return r;
    }
    public Task<HttpResponseMessage> Send(string path,string? token=null,HttpMethod? method=null,object? body=null) => client.SendAsync(Request(path,token,method,body));
    public async Task<EventStream> Stream(string token,string query="") {
        var r=await client.SendAsync(Request("/api/notificaciones/flujo"+query,token,null,null),HttpCompletionOption.ResponseHeadersRead);
        if(!r.IsSuccessStatusCode) throw new Exception("No se abrió el flujo de laboratorio: "+(int)r.StatusCode);
        return new EventStream(r,await r.Content.ReadAsStreamAsync());
    }
    public async ValueTask DisposeAsync(){if(!process.HasExited)process.Kill(true);await process.WaitForExitAsync();process.Dispose();client.Dispose();}
}
sealed class EventStream(HttpResponseMessage response,Stream stream) : IAsyncDisposable
{
    private readonly StreamReader reader=new(stream); private bool closed;
    private static readonly JsonSerializerOptions Json=new(JsonSerializerDefaults.Web);
    public bool NoStore=>response.Headers.CacheControl?.NoStore==true;
    private async Task<(string Event,string Data)> Frame(CancellationToken ct) {
        string type=""; var data=new StringBuilder();
        while(true){var line=await reader.ReadLineAsync(ct);if(line is null)throw new Exception("El flujo terminó antes del evento esperado.");
            if(line.StartsWith("event:"))type=line[6..].Trim();else if(line.StartsWith("data:"))data.Append(line[5..].TrimStart());
            if(line.Length==0&&data.Length>0)return(type,data.ToString());}
    }
    public async Task<EstadoEntregaNotificaciones> State(){using var timeout=new CancellationTokenSource(TimeSpan.FromSeconds(5));while(true){var f=await Frame(timeout.Token);if(f.Event=="estado")return JsonSerializer.Deserialize<EstadoEntregaNotificaciones>(f.Data,Json)!;}}
    public async Task<EstadoEntregaNotificaciones> Until(Func<EstadoEntregaNotificaciones,bool> predicate){using var timeout=new CancellationTokenSource(TimeSpan.FromSeconds(5));while(true){var f=await Frame(timeout.Token);if(f.Event=="estado"){var s=JsonSerializer.Deserialize<EstadoEntregaNotificaciones>(f.Data,Json)!;if(predicate(s))return s;}}}
    public async Task<bool> Revoked(){using var timeout=new CancellationTokenSource(TimeSpan.FromSeconds(5));while(true){var f=await Frame(timeout.Token);if(f.Event=="revocada")return true;}}
    public ValueTask DisposeAsync(){if(!closed){closed=true;reader.Dispose();response.Dispose();}return ValueTask.CompletedTask;}
}
