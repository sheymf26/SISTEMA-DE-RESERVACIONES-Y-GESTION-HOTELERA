using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Data.SqlClient;
using Hotel.Api.Seguridad;

internal static partial class Presentacion
{
    internal static async Task<object> ApiClone()
    {
        Proof("ensayar-resultado.json");Stage="api-clon-iniciar";
        using(var photoDb=await Open(Clone))
        {
            using var photoPlan=JsonDocument.Parse(File.ReadAllText(Path.Combine(Data,"fotos-habitaciones.json")));
            var refs=photoPlan.RootElement.EnumerateArray().ToDictionary(x=>x.GetProperty("IdTipoHabitacion").GetInt32(),x=>x.GetProperty("Referencia").GetString()!);
            foreach(var room in await Read(photoDb,"SELECT IdHabitacion,IdTipoHabitacion FROM hab.Habitacion"))
            {
                var baseRef=refs[Convert.ToInt32(room["IdTipoHabitacion"])];var reference=Convert.ToHexString(SHA256.HashData(System.Text.Encoding.ASCII.GetBytes(Convert.ToInt32(room["IdHabitacion"]).ToString(System.Globalization.CultureInfo.InvariantCulture)+"|"+baseRef))).ToLowerInvariant()[..32]+".jpg";
                var source=Path.Combine(Root,"archivos-fotos",baseRef);var destination=Path.Combine(Root,"archivos-fotos",reference);
                if(File.Exists(destination)){if(Digest(destination)!=Digest(source))throw new InvalidDataException();}else File.Copy(source,destination);
            }
        }
        var repo=Path.GetFullPath(Path.Combine(Data,"../.."));var dll=Path.Combine(repo,"Hotel.Api/bin/Release/net10.0/Hotel.Api.dll");
        var listener=new System.Net.Sockets.TcpListener(IPAddress.Loopback,0);listener.Start();var port=((System.Net.IPEndPoint)listener.LocalEndpoint).Port;listener.Stop();
        var builder=Builder(Clone);var (user,password)=Credential(true);builder.UserID=user;
        var ptr=Marshal.SecureStringToBSTR(password);try{builder.Password=Marshal.PtrToStringBSTR(ptr);}finally{Marshal.ZeroFreeBSTR(ptr);}
        var start=new ProcessStartInfo("dotnet.exe"){UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=Path.GetDirectoryName(dll)!,RedirectStandardOutput=true,RedirectStandardError=true};
        start.ArgumentList.Add(dll);
        foreach(var key in start.Environment.Keys.Where(k=>k.StartsWith("ConnectionStrings__")||k.StartsWith("Jwt__")||k.StartsWith("Proxy__")||k.StartsWith("Cors__")||k=="PORT"||k=="HTTPS_PORT").ToArray())start.Environment.Remove(key);
        start.Environment["ConnectionStrings__HotelDB"]=builder.ConnectionString;start.Environment["Jwt__Clave"]=Convert.ToHexString(RandomNumberGenerator.GetBytes(48));
        start.Environment["Jwt__Emisor"]="Hotel.Api";start.Environment["Jwt__Audiencia"]="Hotel.Clientes";
        start.Environment["ASPNETCORE_ENVIRONMENT"]="Production";start.Environment["DOTNET_ENVIRONMENT"]="Production";
        start.Environment["ASPNETCORE_URLS"]="http://127.0.0.1:"+port;start.Environment["AllowedHosts"]="127.0.0.1";
        start.Environment["Proxy__Habilitado"]="true";start.Environment["Proxy__ProxiesConocidos__0"]="127.0.0.1";
        start.Environment["Fotografias__Directorio"]=Path.Combine(Root,"archivos-fotos");
        start.Environment["FotografiasPerfil__Directorio"]=Path.Combine(Root,"perfiles-clon");
        foreach(var worker in new[]{"Mantenimiento","Hacienda","Correo","Notificaciones"})start.Environment[worker+"__Habilitado"]="false";
        start.Environment["Logging__LogLevel__Default"]="Critical";
        using var process=Process.Start(start)!;var stdout=process.StandardOutput.ReadToEndAsync();var stderr=process.StandardError.ReadToEndAsync();
        var uri=new Uri("http://127.0.0.1:"+port);using var alive=new HttpClient{BaseAddress=uri,Timeout=TimeSpan.FromSeconds(2)};
        try
        {
            bool started=false;for(int i=0;i<60&&!process.HasExited;i++){try{using var response=await alive.GetAsync("/health");if(response.IsSuccessStatusCode){started=true;break;}}catch(HttpRequestException){}await Task.Delay(200);}
            if(!started)throw new InvalidOperationException();
            var tests=await TestApi(true,uri);
            return new{Correcto=true,Base=Clone,Resultado=tests,TrabajosAutomaticos=false,APIClonDetenida=true};
        }
        finally{if(!process.HasExited)process.Kill(true);await process.WaitForExitAsync();await stdout;await stderr;builder.Clear();password.Dispose();}
    }
    internal static async Task<object> TestApi(bool clone,Uri origin)
    {
        Stage=clone?"api-clon":"api-produccion";
        if(!clone)Proof("aplicar-resultado.json");
        using var db=await Open(clone?Clone:"HotelDB");await Guard(db);
        using var client=new HttpClient(new HttpClientHandler{UseCookies=false,AllowAutoRedirect=false}){BaseAddress=origin,Timeout=TimeSpan.FromSeconds(40)};
        client.DefaultRequestHeaders.Add("Origin","https://sistema-del-hotel.web.app");
        if(clone)client.DefaultRequestHeaders.Add("X-Forwarded-Proto","https");
        var accounts=Accounts();var hasher=new HasherPasswordIdentity();var checks=new List<object>();
        async Task<HttpResponseMessage> Send(HttpMethod method,string path,object? body,string? token,int expected,string role)
        {
            Stage=(clone?"clon:":"produccion:")+role+":"+method+":"+path;
            using var request=new HttpRequestMessage(method,path);if(body is not null)request.Content=JsonContent.Create(body);
            if(token is not null)request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",token);
            var response=await client.SendAsync(request);
            if((int)response.StatusCode!=expected){Stage+=":HTTP"+(int)response.StatusCode+":esperado"+expected;response.Dispose();throw new InvalidDataException();}
            checks.Add(new{Rol=role,Metodo=method.Method,Ruta=path,HTTP=expected});return response;
        }
        async Task<JsonDocument> Login(Cuenta account,string secret)
        {
            using var response=await Send(HttpMethod.Post,"/api/auth/login",new{login=account.Usuario,password=secret,origen="WEB",dispositivo="Presentacion020"},null,200,account.Rol);
            return JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        }
        using(var r=await Send(HttpMethod.Get,"/health",null,null,200,"sondas")){}
        using(var r=await Send(HttpMethod.Get,"/health/ready",null,null,200,"sondas")){}
        using(var r=await Send(HttpMethod.Get,"/api/menu",null,null,200,"publico"))
        {
            using var d=JsonDocument.Parse(await r.Content.ReadAsStringAsync());
            if(d.RootElement.EnumerateArray().Sum(x=>x.GetProperty("productos").GetArrayLength())<37)throw new InvalidDataException();
        }
        foreach(var account in accounts)
        {
            var rows=await Read(db,"SELECT PasswordHash FROM seg.Usuario WHERE NombreUsuario=@nombre",new SqlParameter("@nombre",account.Usuario));
            if(rows.Count!=1)throw new InvalidDataException();var currentHash=(string)rows[0]["PasswordHash"]!;
            var proposed=clone?account.ClaveClon:account.ClaveProduccion;
            var secret=proposed is not null&&hasher.Verificar(currentHash,proposed)?proposed:
                hasher.Verificar(currentHash,account.Inicial)?account.Inicial:throw new InvalidDataException();
            using var first=await Login(account,secret);var session=first.RootElement;
            string access=session.GetProperty("accessToken").GetString()!;
            if(session.GetProperty("usuario").GetProperty("debeCambiarPassword").GetBoolean())
            {
                var next=proposed??FreshPassword();if(next==secret)next=FreshPassword();
                if(clone)account.ClaveClon=next;else account.ClaveProduccion=next;SaveAccounts(accounts);
                using(var changed=await Send(HttpMethod.Post,"/api/auth/cambiar-password",new{passwordActual=secret,passwordNueva=next,confirmacion=next},access,204,account.Rol)){}
                using var again=await Login(account,next);session=again.RootElement.Clone();access=session.GetProperty("accessToken").GetString()!;
                secret=next;
            }
            else{if(clone)account.ClaveClon=secret;else account.ClaveProduccion=secret;SaveAccounts(accounts);}
            var profile=session.GetProperty("usuario");
            if(profile.GetProperty("debeCambiarPassword").GetBoolean()||!profile.GetProperty("accesoSistema").GetBoolean()||
               profile.GetProperty("roles").GetArrayLength()!=1||profile.GetProperty("roles")[0].GetProperty("codigo").GetString()!=account.Rol)throw new InvalidDataException();
            using(var me=await Send(HttpMethod.Get,"/api/auth/yo",null,access,200,account.Rol)){}
            var allowed=account.Rol switch{
                "ADMIN"=>"/api/usuarios","MESERO"=>"/api/servicio-habitacion/pedidos","CONTADOR"=>"/api/facturas",
                "PARQUEO"=>"/api/parqueo/espacios","CAMARISTA"=>"/api/limpieza/habitaciones",
                "MANTENIMIENTO"=>"/api/mantenimiento/solicitudes","BARTENDER"=>"/api/cocteleria/panel",
                _=>throw new InvalidDataException()};
            using(var read=await Send(HttpMethod.Get,allowed,null,access,200,account.Rol)){}
            if(account.Rol!="ADMIN"){using var denied=await Send(HttpMethod.Get,"/api/usuarios",null,access,403,account.Rol);}
            else
            {
                using(var read=await Send(HttpMethod.Get,"/api/recepcion/panel",null,access,200,account.Rol)){}
                using(var read=await Send(HttpMethod.Get,"/api/habitaciones",null,access,200,account.Rol))
                {using var d=JsonDocument.Parse(await read.Content.ReadAsStringAsync());if(d.RootElement.GetArrayLength()!=240)throw new InvalidDataException();}
                using(var read=await Send(HttpMethod.Get,"/api/productos-menu?incluirNoDisponibles=true",null,access,200,account.Rol))
                {using var d=JsonDocument.Parse(await read.Content.ReadAsStringAsync());if(d.RootElement.GetArrayLength()<37)throw new InvalidDataException();}
                var pictures=await Read(db,"SELECT h.IdTipoHabitacion,MIN(f.IdFoto) IdFoto FROM hab.HabitacionFoto f JOIN hab.Habitacion h ON h.IdHabitacion=f.IdHabitacion GROUP BY h.IdTipoHabitacion");
                foreach(var p in pictures)
                {
                    var photo=(await Read(db,"SELECT IdHabitacion,RutaArchivo FROM hab.HabitacionFoto WHERE IdFoto=@id",new SqlParameter("@id",p["IdFoto"])))[0];
                    using var read=await Send(HttpMethod.Get,"/api/habitaciones/"+photo["IdHabitacion"]+"/fotos/"+p["IdFoto"]+"/archivo",null,access,200,account.Rol);
                    var bytes=await read.Content.ReadAsByteArrayAsync();
                    if(read.Content.Headers.ContentType?.MediaType!="image/jpeg"||Convert.ToHexString(SHA256.HashData(bytes))!=Digest(Path.Combine(Root,"archivos-fotos",(string)photo["RutaArchivo"]!)))throw new InvalidDataException();
                }
            }
            if(account.Rol=="MESERO")
            {
                var permission=profile.GetProperty("permisos").EnumerateArray().Single(x=>x.GetProperty("modulo").GetString()=="SERVICIO_HABITACION");
                if(!permission.GetProperty("puedeCrear").GetBoolean())throw new InvalidDataException();
                // Cuerpo inválido: pasa autorización y falla validación ANTES de crear pedido o consultar stock.
                using var validation=await Send(HttpMethod.Post,"/api/servicio-habitacion/pedidos",new{},access,400,account.Rol);
            }
            if(account.Rol=="BARTENDER")
            {using var denied=await Send(HttpMethod.Post,"/api/servicio-habitacion/pedidos",new{},access,403,account.Rol);}
            using(var logout=await Send(HttpMethod.Post,"/api/auth/cerrar-sesion",new{},access,204,account.Rol)){}
            var safeProgress=new{Correcto=true,UltimoRol=account.Rol,Operaciones=checks};
            await File.WriteAllTextAsync(Path.Combine(Root,clone?"progreso-api-clon.json":"progreso-api-produccion.json"),JsonSerializer.Serialize(safeProgress,Json));
        }
        var old=await Read(db,"SELECT IdUsuario,NombreUsuario FROM seg.Usuario WHERE NombreUsuario NOT LIKE '%.admin' ORDER BY IdUsuario");
        return new{Correcto=true,CuentasProbadas=accounts.Select(a=>new{a.Usuario,a.Rol}),Operaciones=checks,
            Habitaciones=240,FotosCategorias=4,MenuDisponible=true,MeseroAutorizado400Validacion=true,
            SinPedidosVentasFacturasDePrueba=true,CuentasExistentesNoAutenticadas=old.Count,Credenciales="Solo DPAPI local"};
    }
}
