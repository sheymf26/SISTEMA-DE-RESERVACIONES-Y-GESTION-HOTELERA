using System.Net;
using System.Security.Cryptography;
using Microsoft.Data.SqlClient;
using Hotel.AccesoDatos.Contexto;
using Hotel.Api.Estado;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Diagnostics.HealthChecks;

internal static class PruebasMantenimiento
{
    public static async Task EjecutarSqlLocalAsync()
    {
        const string connection=@"Server=(localdb)\HotelRevisionPublicacion_20261212C;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelMantenimientoAislado";
        await using var sql=new SqlConnection(connection);await sql.OpenAsync();
        await using(var guard=new SqlCommand("SELECT CONVERT(int,SERVERPROPERTY('IsLocalDB'))",sql))
            if(Convert.ToInt32(await guard.ExecuteScalarAsync())!=1 || sql.DataSource!=@"(localdb)\HotelRevisionPublicacion_20261212C") throw new InvalidOperationException("Solo copia aislada fija");
        async Task<string> Snapshot() { await using var cmd=new SqlCommand("SELECT CONCAT((SELECT COUNT(*) FROM hab.Habitacion),':',(SELECT COUNT(*) FROM res.Reserva),':',(SELECT COUNT(*) FROM res.Pago))",sql);return (string)(await cmd.ExecuteScalarAsync())!; }
        var before=await Snapshot();var key=Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
        var config=new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string,string?> { ["ConnectionStrings:HotelDB"]=connection,["Despliegue:SoloSondas"]="true" }).Build();
        await using(var services=new ServiceCollection().AddDbContext<HotelDbContext>(o=>o.UseSqlServer(sql)).BuildServiceProvider())
        {
            await using var impersonate=new SqlCommand("EXECUTE AS USER='hotel_api_oracle'",sql);await impersonate.ExecuteNonQueryAsync();
            var old=Environment.GetEnvironmentVariable("HOTEL_ESQUEMA_REQUERIDO");
            try
            {
                var health=new EstadoSqlServer(config,services.GetRequiredService<IServiceScopeFactory>());
                foreach(var required in new[]{18,19})
                {
                    Environment.SetEnvironmentVariable("HOTEL_ESQUEMA_REQUERIDO",required.ToString());
                    var result=await health.CheckHealthAsync(new HealthCheckContext());
                    if(result.Status!=(required==18?HealthStatus.Healthy:HealthStatus.Unhealthy))throw new InvalidOperationException("La sonda no respeta el contrato usando rol_api");
                }
                impersonate.CommandText="SELECT HAS_PERMS_BY_NAME('dbo.VersionEsquema','OBJECT','SELECT')";
                if(Convert.ToInt32(await impersonate.ExecuteScalarAsync())!=0)throw new InvalidOperationException("Se amplió la lectura directa del rol API");
                Console.WriteLine("OK: Readiness real funciona con rol_api sin SELECT directo y rechaza esquema futuro");
            }
            finally { Environment.SetEnvironmentVariable("HOTEL_ESQUEMA_REQUERIDO",old);impersonate.CommandText="REVERT";await impersonate.ExecuteNonQueryAsync(); }
        }
        foreach(var required in new[]{18,19})
        {
            await using var api=new ApiTemporal(key,new(){["ConnectionStrings__HotelDB"]=connection,["Despliegue__SoloSondas"]="true",["HOTEL_ESQUEMA_REQUERIDO"]=required.ToString()});
            await api.IniciarAsync();
            using var ready=await api.EnviarAsync("/health/ready",reenviado:false);
            if(ready.StatusCode!=(required==18?HttpStatusCode.OK:HttpStatusCode.ServiceUnavailable)) throw new InvalidOperationException("Readiness no distingue esquema compatible e incompatible");
            Console.WriteLine("OK: Readiness real distingue requisito de esquema "+required+" contra la copia 018");
            using var write=await api.EnviarAsync("/api/reservas",HttpMethod.Post,json:"{}");
            if(write.StatusCode!=HttpStatusCode.ServiceUnavailable) throw new InvalidOperationException("El cierre permitió operaciones");
        }
        if(before!=await Snapshot())throw new InvalidOperationException("Cambió el inventario de la copia");
        Console.WriteLine("4 comprobaciones SQL/HTTP locales aprobadas; esquema consultado, sin migraciones ni escrituras.");
    }
    public static async Task EjecutarAsync()
    {
        var checks=0;
        void Check(bool ok,string description) { if(!ok) throw new InvalidOperationException(description); checks++; Console.WriteLine("OK: "+description); }
        var key=Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
        // Proceso real de API; ninguna conexión SQL configurada y sin servicios de hotel registrados.
        await using(var api=new ApiTemporal(key,new(){["Despliegue__SoloSondas"]="true"}))
        {
            await api.IniciarAsync();
            foreach(var path in new[]{"/api/reservas","/api/reservas/1/cancelacion","/api/reservas/1/devolucion-cancelacion","/api/reservas/1/pagos","/api/recepcion/reservas/1/checkin","/api/recepcion/reservas/1/checkout","/api/auth/login"})
            {
                using var response=await api.EnviarAsync(path,HttpMethod.Post,json:"{}");
                Check(response.StatusCode==HttpStatusCode.ServiceUnavailable && (await response.Content.ReadAsStringAsync()).Contains("mantenimiento") &&
                    response.Headers.CacheControl?.NoStore==true && response.Headers.RetryAfter is not null,"Cierre real rechaza "+path);
            }
            using var read=await api.EnviarAsync("/api/notificaciones",HttpMethod.Get);
            Check(read.StatusCode==HttpStatusCode.ServiceUnavailable,"También se bloquean GET operativos, que pueden generar escrituras");
            using var spoof=await api.EnviarAsync("/health/ready/../api/reservas",HttpMethod.Post,json:"{}");
            Check(spoof.StatusCode==HttpStatusCode.ServiceUnavailable,"Un prefijo de sonda no permite eludir el cierre");
            using var live=await api.EnviarAsync("/health",reenviado:false);
            Check(live.StatusCode==HttpStatusCode.OK,"Liveness informa el proceso real durante cierre");
            using var ready=await api.EnviarAsync("/health/ready",reenviado:false);
            Check(ready.StatusCode==HttpStatusCode.ServiceUnavailable && !(await ready.Content.ReadAsStringAsync()).Contains("mantenimiento"),"Readiness no finge conexión SQL disponible");
        }
        await using(var restarted=new ApiTemporal(key,new(){["Despliegue__SoloSondas"]="true"}))
        {
            await restarted.IniciarAsync();
            using var response=await restarted.EnviarAsync("/api/reservas",HttpMethod.Post,json:"{}");
            Check(response.StatusCode==HttpStatusCode.ServiceUnavailable,"El cierre de arranque se conserva al reiniciar el proceso");
        }
        await using(var normal=new ApiTemporal(key,new(){["Despliegue__SoloSondas"]="false"}))
        {
            await normal.IniciarAsync();
            using var response=await normal.EnviarAsync("/api/reservas",HttpMethod.Get);
            Check(response.StatusCode==HttpStatusCode.Unauthorized,"Reapertura explícita conserva la autenticación");
        }
        Console.WriteLine($"{checks} comprobaciones de mantenimiento aprobadas. Sin Azure ni datos reales.");
    }
}
