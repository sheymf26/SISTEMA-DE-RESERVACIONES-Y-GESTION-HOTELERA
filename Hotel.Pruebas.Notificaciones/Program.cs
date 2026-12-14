using System.Data;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.ComponentModel.DataAnnotations;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Notificaciones;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// Destino fijo, privado y aislado. No admite credenciales, opciones de servidor ni conexiones a producción.
const string connection = @"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelPruebasNotificaciones";
await using var sql = new SqlConnection(connection); await sql.OpenAsync();
if (await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')") != 1 || sql.DataSource != @"(localdb)\HotelFiscalCodex")
    throw new Exception("Se requiere la copia LocalDB aislada HotelFiscalCodex.");
int checks = 0;
void Check(bool ok, string text) { if (!ok) throw new Exception(text); checks++; Console.WriteLine("OK: " + text); }
async Task Error(Func<Task> work, params int[] numbers) {
    try { await work(); } catch(SqlException e) when(numbers.Contains(e.Number)) { return; }
    throw new Exception("Se esperaba rechazo SQL " + string.Join(',', numbers));
}
var root = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../"));
var script = await File.ReadAllTextAsync(Path.Combine(root,"BaseDatos/Migraciones/016_Centro_Notificaciones.sql"));
async Task Execute(string text) {
    foreach(var batch in Regex.Split(text,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
        if(!string.IsNullOrWhiteSpace(batch)) await sql.ExecuteAsync(batch, commandTimeout:60);
}
if(args.Contains("--migrar-copia")) {
    var tables = (await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.name<>'VersionEsquema' ORDER BY s.name,t.name")).ToList();
    async Task<string> Hash() {
        var b = new StringBuilder();
        foreach(var table in tables) b.Append(table).Append(string.Join('\n',(await sql.QueryAsync<string>($"SELECT (SELECT t.* FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {table} t")).OrderBy(x=>x,StringComparer.Ordinal)));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(b.ToString())));
    }
    var before = await Hash();
    if(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=16")==0) {
        await Error(()=>Execute(script.Replace("INSERT dbo.VersionEsquema(","THROW 51699,N'Fallo deliberado antes del commit',1;\nINSERT dbo.VersionEsquema(")),51699);
        await sql.ExecuteAsync("IF @@TRANCOUNT>0 ROLLBACK; SET NOEXEC OFF;");
        Check(before==await Hash() && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM sys.tables WHERE object_id=OBJECT_ID('adm.Notificacion')")==0,"016 revierte completamente tablas, triggers y datos ante fallo deliberado");
    }
    await Execute(script);
    Check(before==await Hash(),"016 conserva todos los registros originales, incluidas credenciales protegidas");
    await Execute(script);
    Check(before==await Hash(),"016 es repetible sin duplicar versión ni modificar el hotel");
}
if(args.Contains("--actualizar-procedimientos-copia"))
    foreach(var batch in Regex.Split(script,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
        if(batch.TrimStart().StartsWith("CREATE OR ALTER",StringComparison.OrdinalIgnoreCase)) await sql.ExecuteAsync(batch,commandTimeout:60);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=16")==1,"La copia contiene esquema 016");
// Fixtures identificados y persistentes SOLO en esta copia. Los procedimientos con XACT_ABORT
// necesitan probar rechazos fuera de una transacción exterior que ocultaría sus límites reales.
IDbTransaction? tx = null;
await using var db = new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
var sp = new EjecutorSp(db);
var repo = new RepositorioNotificaciones(sp);
async Task<int> Employee(string role) {
    var suffix=Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
    var position=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdPuesto FROM rh.Puesto WHERE Activo=1 ORDER BY IdPuesto");
    var employee=await new RepositorioPlanilla(db,sp).RegistrarEmpleadoAsync(new(new("PASAPORTE","N"+suffix,"Prueba","Notificaciones",suffix+"@example.invalid"),
        new(position,"MENSUAL",100000,DateOnly.FromDateTime(DateTime.Today))),12,default);
    var p=new DynamicParameters(new{IdPersona=employee,NombreUsuario="n_"+suffix,PasswordHash=new Hotel.Api.Seguridad.HasherPasswordIdentity().Hashear(Guid.NewGuid().ToString("N")),CodigoRol=role,IdUsuarioAdmin=12});
    p.Add("IdUsuario",dbType:DbType.Int32,direction:ParameterDirection.Output);
    await sql.ExecuteAsync("seg.sp_CrearUsuario",p,commandType:CommandType.StoredProcedure);
    return p.Get<int>("IdUsuario");
}
var chef = await Employee("COCINERO"); var other = await Employee("COCINERO"); var reception = await Employee("RECEPCIONISTA"); var admin = await Employee("ADMIN");
var beforeCount = await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion",transaction:tx);
var reminder = new SolicitudRecordatorio(Guid.NewGuid(),"PRUEBA AISLADA · Revisión","Recordatorio privado de prueba, sin datos reales.","MEDIA",DateTimeOffset.UtcNow.AddDays(2));
var id = await repo.CrearRecordatorioAsync(chef,reminder,default);
Check(id==await repo.CrearRecordatorioAsync(chef,reminder,default),"La misma clave de recordatorio no duplica avisos");
var simultaneous=reminder with{Clave=Guid.NewGuid()};
async Task<long> ConcurrentReminder() {
    await using var c=new SqlConnection(connection); await c.OpenAsync();
    return await c.QuerySingleAsync<long>("adm.sp_CrearRecordatorio",new{IdUsuario=chef,simultaneous.Clave,simultaneous.Titulo,simultaneous.Descripcion,simultaneous.Prioridad,FechaProgramadaUtc=simultaneous.FechaProgramadaUtc.UtcDateTime},commandType:CommandType.StoredProcedure);
}
var concurrent=await Task.WhenAll(ConcurrentReminder(),ConcurrentReminder());
Check(concurrent[0]==concurrent[1],"Dos solicitudes simultáneas crean un único recordatorio");
await Error(()=>repo.CrearRecordatorioAsync(chef,reminder with{Titulo="No sobrescribir el original"},default),50402);
Check(true,"Reutilizar la clave con otros datos no sobrescribe un recordatorio");
Check((await repo.ListarAsync(chef,new(){Vista="FUTURAS"},default)).Any(n=>n.IdNotificacion==id),"El recordatorio futuro queda persistente para su dueño");
Check(!(await repo.ListarAsync(other,new(),default)).Any(n=>n.IdNotificacion==id),"Otro empleado no ve recordatorios privados");
await Error(()=>repo.CancelarRecordatorioAsync(other,id,default),50401);
Check(true,"No se cancela el recordatorio de otro empleado");
await Error(()=>repo.LeerAsync(other,id,null,default),50401);
Check(true,"No se marca como leído el aviso de otro usuario");
Check((await repo.ResumenAsync(chef,default)).SinLeer==0,"Un recordatorio futuro no aumenta la campanita antes de su hora");
await Error(()=>repo.LeerAsync(chef,id,null,default),50401);
Check(true,"No se lee anticipadamente un aviso programado");
var date = reminder.FechaProgramadaUtc.AddHours(-6).Date;
Check((await repo.CalendarioAsync(chef,DateOnly.FromDateTime(date),default)).Any(d=>d.Fecha==date && d.Programadas>0),"El calendario usa la fecha futura del evento en Costa Rica");
await repo.CancelarRecordatorioAsync(chef,id,default);
Check((await repo.ListarAsync(chef,new(),default)).Single(n=>n.IdNotificacion==id).FechaCancelacionUtc is not null,"Cancelar conserva el recordatorio en historial");
await Error(()=>repo.CrearRecordatorioAsync(chef,reminder with {Clave=Guid.NewGuid(),FechaProgramadaUtc=DateTimeOffset.UtcNow.AddMinutes(-1)},default),50400);
Check(true,"SQL rechaza programación pasada");
await Error(()=>repo.CrearRecordatorioAsync(chef,reminder with {Clave=Guid.NewGuid(),Prioridad="ALTA"},default),50400);
Check(true,"Solo existen las tres prioridades solicitadas");

// Evento real de aprobación: destino Jefe, confirmación personal al solicitante.
var approvalParameters=new DynamicParameters(new{Resumen="PRUEBA AISLADA NOTIFICACIONES",Motivo="Comprobar destinatarios sin ejecutar una operación financiera.",IdUsuario=admin});
approvalParameters.Add("IdSolicitud",dbType:DbType.Int32,direction:ParameterDirection.Output);
await sql.ExecuteAsync("adm.sp_SolicitarExcepcion",approvalParameters,commandType:CommandType.StoredProcedure);
var approval = approvalParameters.Get<int>("IdSolicitud");
var key = "APROBACION:"+approval+":PENDIENTE";
var eventId = await sql.ExecuteScalarAsync<long>("SELECT IdNotificacion FROM adm.Notificacion WHERE ClaveEvento=@key",new{key},tx);
Check((await repo.ListarAsync(12,new(),default)).Any(n=>n.IdNotificacion==eventId),"El Jefe recibe la aprobación real pendiente");
Check(!(await repo.ListarAsync(chef,new(),default)).Any(n=>n.IdNotificacion==eventId),"Un cocinero no recibe avisos administrativos privados");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.NotificacionUsuario WHERE IdNotificacion=@eventId AND IdUsuario=12",new{eventId},tx)==1,"Varios roles no duplican el destinatario");
var approvalsBefore = (await repo.ResumenAsync(12,default)).Modulos.Single(x=>x.Modulo=="aprobaciones").Cantidad;
await repo.LeerAsync(12,eventId,null,default);
Check((await repo.ResumenAsync(12,default)).Modulos.Single(x=>x.Modulo=="aprobaciones").Cantidad==approvalsBefore,"Leer un aviso no resuelve aprobaciones ni reduce su contador operativo");
await repo.LeerAsync(12,eventId,null,default);
Check((await repo.ListarAsync(12,new(){Vista="LEIDAS"},default)).Any(n=>n.IdNotificacion==eventId),"La lectura repetida es idempotente y queda en historial");
await sql.ExecuteAsync("EXEC adm.sp_CancelarSolicitud @IdSolicitud=@approval,@Motivo='Prueba aislada',@IdUsuario=@admin",new{approval,admin},tx);
Check((await repo.ListarAsync(admin,new(),default)).Any(n=>n.Tipo=="APROBACION"),"El solicitante recibe el cambio de estado de su solicitud");

// Pedido sintético exclusivamente en LocalDB; se prueban transiciones del trigger y contadores.
var order = await sql.QuerySingleAsync<int>("INSERT coc.Pedido(IdReservaHabitacion,IdHabitacion,Estado,Destino,Ubicacion,Notas) SELECT TOP(1) h.IdReservaHabitacion,h.IdHabitacion,'PENDIENTE','RESTAURANTE','PRUEBA AISLADA','No preparar' FROM res.ReservaHabitacion h JOIN res.Reserva r ON r.IdReserva=h.IdReserva WHERE h.Estado='ACTIVA' AND r.Estado='CHECKIN' ORDER BY h.IdReservaHabitacion DESC; SELECT CONVERT(INT,SCOPE_IDENTITY());",transaction:tx);
var orderEvents = (await repo.ListarAsync(chef,new(){Tipo="PEDIDO"},default)).Where(n=>n.Descripcion.Contains("#"+order+" ·")).ToList();
Check(orderEvents.Count==1 && orderEvents[0].Prioridad=="IMPORTANTE","Un pedido nuevo crea un aviso importante real de Cocina");
var pending = (await repo.ResumenAsync(chef,default)).Modulos.Single(m=>m.Modulo=="cocina").Cantidad;
await repo.LeerAsync(chef,orderEvents[0].IdNotificacion,null,default);
Check((await repo.ResumenAsync(chef,default)).Modulos.Single(m=>m.Modulo=="cocina").Cantidad==pending,"Leer el pedido no lo acepta ni reduce pendientes de Cocina");
await sql.ExecuteAsync("UPDATE coc.Pedido SET Notas=Notas WHERE IdPedido=@order",new{order},tx);
Check((await repo.ListarAsync(chef,new(){Tipo="PEDIDO"},default)).Count(n=>n.Descripcion.Contains("#"+order+" ·"))==orderEvents.Count,"Actualizar sin cambio de negocio no duplica avisos de pedidos");
await sql.ExecuteAsync("UPDATE coc.Pedido SET Estado='CONFIRMADO',FechaConfirmado=SYSDATETIME() WHERE IdPedido=@order",new{order},tx);
Check((await repo.ResumenAsync(chef,default)).Modulos.Single(m=>m.Modulo=="cocina").Cantidad==pending-1,"Aceptar el pedido reduce el contador operativo para todos los cocineros");
// 020 (opción B del propietario): las etapas del pedido ya no generan avisos; el pedido nuevo sigue disponible para todos
var otherEvents=await repo.ListarAsync(other,new(){Tipo="PEDIDO"},default);
Check(otherEvents.Any(n=>n.Descripcion.Contains("#"+order+" ·")) && !otherEvents.Any(n=>n.Descripcion.Contains("#"+order+" · CONFIRMADO")),"El otro cocinero recupera el pedido tras desconectarse y las etapas no generan avisos");
Check(!(await repo.ListarAsync(reception,new(){Tipo="PEDIDO"},default)).Any(n=>n.Descripcion.Contains("#"+order+" ·")),"Recepción sin permiso de Cocina no recibe los pedidos privados");

// Corte de lectura: ni recordatorios futuros ni avisos que llegaron después del clic se marcan por accidente.
async Task<long> Personal(string type="PRUEBA_CORTE") => await sql.QuerySingleAsync<long>(
    "INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,IdDestinatario) VALUES(CONVERT(VARCHAR(36),NEWID()),@type,'MEDIA',N'PRUEBA AISLADA',N'Aviso de prueba',N'Personal','notificaciones',@chef); SELECT CONVERT(BIGINT,SCOPE_IDENTITY());",new{chef,type});
var first=await Personal(); var cutoff=(await repo.ResumenAsync(chef,default)).UltimoId; var later=await Personal();
var future=await repo.CrearRecordatorioAsync(chef,reminder with{Clave=Guid.NewGuid()},default);
await repo.LeerAsync(chef,null,cutoff,default);
var cutItems=await repo.ListarAsync(chef,new(){Tipo="PRUEBA_CORTE"},default);
Check(cutItems.Single(n=>n.IdNotificacion==first).FechaLecturaUtc is not null && cutItems.Single(n=>n.IdNotificacion==later).FechaLecturaUtc is null,
    "Marcar todas respeta el límite y conserva sin leer los avisos posteriores");
Check((await repo.ListarAsync(chef,new(){Vista="FUTURAS"},default)).Single(n=>n.IdNotificacion==future).FechaLecturaUtc is null,
    "Marcar todas no adelanta la lectura de recordatorios futuros");
await sql.ExecuteAsync("UPDATE adm.Notificacion SET FechaProgramadaUtc=DATEADD(MINUTE,-1,SYSUTCDATETIME()) WHERE IdNotificacion=@future",new{future});
Check((await repo.ListarAsync(chef,new(){Vista="SIN_LEER"},default)).Any(n=>n.IdNotificacion==future),"Un recordatorio vencido durante una desconexión se recupera como sin leer");
for(var j=0;j<21;j++) await Personal("PRUEBA_PAGINACION");
var p1=await repo.ListarAsync(chef,new(){Tipo="PRUEBA_PAGINACION"},default);
var p2=await repo.ListarAsync(chef,new(){Tipo="PRUEBA_PAGINACION",Pagina=2},default);
Check(p1.Count==20 && p2.Count==1 && p1[0].TotalRegistros==21 && !p1.Select(n=>n.IdNotificacion).Intersect(p2.Select(n=>n.IdNotificacion)).Any(),
    "La paginación conserva el total y no repite avisos entre páginas");
await Error(()=>repo.ListarAsync(chef,new(){Pagina=0},default),50400);
Check(true,"SQL rechaza paginación inválida");

// Una reserva de prueba sin pagos permite verificar programación y cancelación sin movimientos financieros.
var entry=DateOnly.FromDateTime(await sql.ExecuteScalarAsync<DateTime>("SELECT CONVERT(DATE,DATEADD(HOUR,-6,SYSUTCDATETIME()))")).AddDays(5);
var room=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdHabitacion FROM hab.Habitacion WHERE Estado='DISPONIBLE' AND Activa=1 AND res.fn_HabitacionDisponible(IdHabitacion,@entry,@exit,NULL)=1 ORDER BY IdHabitacion",new{entry=entry.ToDateTime(TimeOnly.MinValue),exit=entry.AddDays(1).ToDateTime(TimeOnly.MinValue)});
var client=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdCliente FROM res.Cliente ORDER BY IdCliente");
var booking=await new RepositorioReservas(db,sp).CrearAsync(client,entry,entry.AddDays(1),"RECEPCION",$"[{{\"IdHabitacion\":{room},\"IdTipoHabitacion\":null,\"Adultos\":1,\"Ninos\":0}}]",null,"PRUEBA AISLADA NOTIFICACIONES",12,2,true,default);
await sql.ExecuteAsync("UPDATE adm.ControlNotificaciones SET UltimaRevisionUtc=NULL WHERE Id=1");
await repo.ProgramarAsync(default);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA' AND IdOrigen=@booking AND FechaProgramadaUtc>SYSUTCDATETIME()",new{booking})==2,
    "La reserva programa llegada y atraso futuros sin anticipar su entrega");
var scheduledBefore=await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA'");
await sql.ExecuteAsync("UPDATE adm.ControlNotificaciones SET UltimaRevisionUtc=NULL WHERE Id=1"); await repo.ProgramarAsync(default);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA'")==scheduledBefore,"Reprogramar no duplica recordatorios de llegadas");
await sql.ExecuteAsync("EXEC res.sp_CancelarReserva @IdReserva=@booking,@Motivo=N'Prueba aislada sin pagos',@IdUsuario=12",new{booking});
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA' AND IdOrigen=@booking AND FechaCancelacionUtc IS NULL",new{booking})==0,
    "Cancelar la reserva invalida sus recordatorios operativos y conserva el historial");

await sql.ExecuteAsync("INSERT seg.UsuarioRol(IdUsuario,IdRol) SELECT @chef,IdRol FROM seg.Rol WHERE Codigo='RECEPCIONISTA'; DELETE seg.UsuarioRol WHERE IdUsuario=@chef AND IdRol=(SELECT IdRol FROM seg.Rol WHERE Codigo='COCINERO');",new{chef},tx);
Check((await repo.ListarAsync(chef,new(){Tipo="PEDIDO"},default)).Count==0,"Quitar responsabilidades revoca también la lectura del historial privado del módulo");
await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle';",transaction:tx);
try {
    Check((await repo.ListarAsync(other,new(),default)).Any(),"rol_api consulta avisos mediante procedimientos");
    await Error(()=>sql.ExecuteAsync("SELECT TOP(1) * FROM adm.Notificacion",transaction:tx),229);
    Check(true,"rol_api no lee las tablas de notificaciones directamente");
    await Error(()=>sql.ExecuteAsync("UPDATE adm.Notificacion SET Titulo=N'No permitido' WHERE 1=0"),229);
    Check(true,"rol_api tampoco modifica avisos directamente");
} finally { await sql.ExecuteAsync("REVERT;",transaction:tx); }
var inactive=await Employee("COCINERO");
await sql.ExecuteAsync("UPDATE rh.Empleado SET Activo=0,FechaSalida=FechaIngreso WHERE IdEmpleado=@inactive",new{inactive});
await Error(()=>repo.ResumenAsync(inactive,default),50100);
Check(true,"Un empleado inactivo no consulta ni siquiera contadores operativos");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion",transaction:tx)==240,"Se conservan las 240 habitaciones");
var bad = new SolicitudRecordatorio(Guid.Empty," "," ","OTRA",DateTimeOffset.UtcNow.AddDays(-1));
Check(!Validator.TryValidateObject(bad,new ValidationContext(bad),new List<ValidationResult>(),true),"El contrato rechaza datos incompletos antes de SQL");
Console.WriteLine($"{checks} comprobaciones aprobadas. Solo LocalDB HotelFiscalCodex; ningún acceso a Azure.");
