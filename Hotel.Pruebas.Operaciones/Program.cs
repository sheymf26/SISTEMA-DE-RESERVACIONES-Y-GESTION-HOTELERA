using System.Data;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Recepcion;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// Servidor fijo: solo el laboratorio privado. No admite credenciales ni un servidor por argumentos.
const string connection=@"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelPruebasOperaciones";
await using var sql=new SqlConnection(connection); await sql.OpenAsync();
if(await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')")!=1 || sql.DataSource!=@"(localdb)\HotelFiscalCodex") throw new Exception("Solo se admite LocalDB aislado.");
var count=0;
void Check(bool ok,string text){if(!ok)throw new Exception(text); count++;Console.WriteLine("OK: "+text);}
async Task Error(Func<Task> work,params int[] expected){try{await work();}catch(SqlException e)when(expected.Contains(e.Number)){return;}throw new Exception("Se esperaba un rechazo SQL: "+string.Join(',',expected));}
var root=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../"));
var script=await File.ReadAllTextAsync(Path.Combine(root,"BaseDatos/Migraciones/018_Estados_Operativos.sql"));
async Task Execute(string text){foreach(var batch in Regex.Split(text,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))if(!string.IsNullOrWhiteSpace(batch))await sql.ExecuteAsync(batch,commandTimeout:60);}
if(args.Contains("--migrar-copia")){
 var tables=(await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE t.name<>'VersionEsquema' ORDER BY s.name,t.name")).ToList();
 async Task<string> Hash(){var b=new StringBuilder();foreach(var table in tables)b.Append(table).Append(string.Join('\n',(await sql.QueryAsync<string>($"SELECT(SELECT t.* FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {table} t")).OrderBy(x=>x,StringComparer.Ordinal)));return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(b.ToString())));}
 var before=await Hash();var old=await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('hab.sp_CheckIn'))");
 if(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=18")==0){
  await Error(()=>Execute(script.Replace("INSERT dbo.VersionEsquema(","THROW 51899,N'Fallo deliberado de laboratorio',1;\nINSERT dbo.VersionEsquema(")),51899);
  await sql.ExecuteAsync("IF @@TRANCOUNT>0 ROLLBACK;SET NOEXEC OFF;");
  Check(before==await Hash() && old==await sql.ExecuteScalarAsync<string>("SELECT OBJECT_DEFINITION(OBJECT_ID('hab.sp_CheckIn'))") && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM sys.tables WHERE object_id=OBJECT_ID('res.OperacionEstadia')")==0,"018 revierte datos, tablas y procedimientos si falla antes del commit");
 }
 await Execute(script);Check(before==await Hash(),"018 conserva todos los registros y credenciales protegidas previas");
 await Execute(script);Check(before==await Hash(),"018 admite repetición sin cambiar datos ni duplicar versión");
}
if(args.Contains("--actualizar-procedimientos-copia"))foreach(var batch in Regex.Split(script,@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
 if(Regex.Replace(batch,@"\A(?:\s+|--[^\r\n]*(?:\r?\n|$)|/\*[\s\S]*?\*/)*","").StartsWith("CREATE OR ALTER",StringComparison.OrdinalIgnoreCase))await sql.ExecuteAsync(batch,commandTimeout:60);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=18")==1,"La copia contiene el esquema 018");
await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);var sp=new EjecutorSp(db);
var reservations=new RepositorioReservas(db,sp);var reception=new RepositorioRecepcion(db,sp);
var today=DateOnly.FromDateTime(await sql.ExecuteScalarAsync<DateTime>("SELECT CONVERT(DATE,dbo.fn_AhoraCostaRica())"));
var legacy=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) r.IdReserva FROM res.Reserva r WHERE r.Estado IN('CHECKIN','CHECKOUT') AND NOT EXISTS(SELECT 1 FROM res.OperacionEstadia o WHERE o.IdReserva=r.IdReserva) ORDER BY r.IdReserva");
if(legacy>0) Check((await db.EstadosOperativos.AsNoTracking().SingleAsync(x=>x.IdReserva==legacy)).HistorialLegado && (await db.EstadosOperativos.AsNoTracking().SingleAsync(x=>x.IdReserva==legacy)).CheckInRealUtc is null,"Las estadías legadas no reciben fechas de check-in inventadas");
async Task<int> Reserve(int days=0){
 var code="O"+Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();var customer=new DynamicParameters(new{TipoIdentificacion="PASAPORTE",Identificacion=code,Nombre="Prueba",Apellidos="Operativa",Correo=code+"@example.invalid"});
 customer.Add("IdCliente",dbType:DbType.Int32,direction:ParameterDirection.Output);await sql.ExecuteAsync("res.sp_RegistrarCliente",customer,commandType:CommandType.StoredProcedure);
 var entry=today.AddDays(days);var exit=entry.AddDays(2);
 var room=await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdHabitacion FROM hab.Habitacion WHERE Activa=1 AND Estado='DISPONIBLE' AND res.fn_HabitacionDisponible(IdHabitacion,@entry,@exit,NULL)=1 ORDER BY IdHabitacion",new{entry=entry.ToDateTime(TimeOnly.MinValue),exit=exit.ToDateTime(TimeOnly.MinValue)});
 if(room==0)throw new Exception("Sin habitación disponible en el laboratorio.");
 return await reservations.CrearAsync(customer.Get<int>("IdCliente"),entry,exit,"RECEPCION",$"[{{\"IdHabitacion\":{room},\"IdTipoHabitacion\":null,\"Adultos\":1,\"Ninos\":0}}]",null,"PRUEBA AISLADA OPERATIVA",12,2,true,default);
}
Task Pay(int id,decimal amount,string type="ANTICIPO")=>reservations.RegistrarPagoAsync(id,new(type,"EFECTIVO",amount,"PRUEBA AISLADA"),12,default);
Task<EstadoOperativoReserva> State(int id,DateTime now)=>sql.QuerySingleAsync<EstadoOperativoReserva>("SELECT * FROM res.fn_EstadosOperativosReserva(@now) WHERE IdReserva=@id",new{id,now});
async Task<ReservaDetalle> Detail(int id)=>await reservations.ObtenerDetalleAsync(id,default)??throw new Exception("Fixture no encontrado");
async Task<int> Full(int days=0){var id=await Reserve(days);await Pay(id,(await Detail(id)).Total);return id;}
var future=await Reserve(10);var initial=await Detail(future);
Check(initial.Operacion is{Situacion:"RESERVA_FUTURA",EstadoPago:"PAGO_PENDIENTE"},"El listado distingue una llegada futura con pago pendiente");
await Pay(future,initial.AnticipoRequerido);
Check((await Detail(future)).Estado=="CONFIRMADA" && (await Detail(future)).Operacion!.EstadoPago=="PAGO_PENDIENTE","Confirmar con el 30 % no se presenta como pago completo ni como hospedaje");
await Pay(future,(await Detail(future)).SaldoTotal,"PAGO_FINAL");
Check((await Detail(future)).Operacion is{Situacion:"RESERVA_FUTURA",EstadoPago:"PAGO_COMPLETO",CheckInRealUtc:null},"Pagar completamente una llegada futura no registra check-in");
var entry=initial.FechaEntrada.ToDateTime(TimeOnly.MinValue).AddHours(6);var hour=await sql.ExecuteScalarAsync<int>("SELECT CONVERT(INT,dbo.fn_Param('HORA_CHECKIN'))");
Check((await State(future,entry.AddSeconds(-1))).Situacion=="RESERVA_FUTURA" && (await State(future,entry)).Situacion=="LLEGADA_PENDIENTE","La medianoche operativa cambia a las 06:00 UTC, no a medianoche UTC");
Check((await State(future,entry.AddHours(hour))).Situacion=="LLEGADA_PENDIENTE" && (await State(future,entry.AddHours(hour).AddSeconds(1))).Situacion=="LLEGADA_ATRASADA","El atraso comienza al superar la hora de ingreso, sin asumir hospedaje");
Check((await State(future,entry.AddDays(2))).Situacion=="PLAZO_ESTADIA_VENCIDO" && (await Detail(future)).Estado=="CONFIRMADA","Una fecha vencida calculada no cambia la reserva ni inventa una ausencia");
await Error(()=>reception.CheckInAsync(future,12,default),50041);Check(true,"El backend rechaza ingreso adelantado aunque esté pagado");
var live=await Reserve();var liveDetail=await Detail(live);await Pay(live,liveDetail.AnticipoRequerido);
await Error(()=>reception.CheckInAsync(live,12,default),50043);
Check((await Detail(live)).Estado=="CONFIRMADA","Check-in con saldo no ocupa habitaciones ni registra un movimiento");
await Pay(live,(await Detail(live)).SaldoTotal,"PAGO_FINAL");await reception.CheckInAsync(live,12,default);await reception.CheckInAsync(live,12,default);
var checkedIn=await Detail(live);
Check(checkedIn.Operacion is{CheckInRealUtc:not null,HistorialLegado:false} && checkedIn.Estado=="CHECKIN","El hospedaje depende del check-in real y conserva su hora UTC");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.OperacionEstadia WHERE IdReserva=@live AND Tipo='CHECKIN'",new{live})==1,"Repetir check-in no duplica el movimiento");
var outHour=await sql.ExecuteScalarAsync<int>("SELECT CONVERT(INT,dbo.fn_Param('HORA_CHECKOUT'))");var plannedExit=checkedIn.FechaSalida.ToDateTime(TimeOnly.MinValue).AddHours(6+outHour);
Check((await State(live,plannedExit)).Situacion=="SALIDA_PENDIENTE" && (await State(live,plannedExit.AddSeconds(1))).Situacion=="SALIDA_ATRASADA","La salida atrasada usa Costa Rica y requiere que el huésped siga hospedado");
Check((await Detail(live)).Estado=="CHECKIN","La hora de salida no realiza check-out automáticamente");
var card=await reception.EmitirTarjetaAsync(checkedIn.Habitaciones[0].IdReservaHabitacion,RandomNumberGenerator.GetBytes(32),"OP-"+Guid.NewGuid().ToString("N")[..8],12,default);
var clientStays=await sql.ExecuteScalarAsync<int>("SELECT EstadiasCompletadas FROM res.Cliente WHERE IdCliente=@id",new{id=checkedIn.Cliente.IdCliente});
async Task<int> Checkout(){await using var c=new SqlConnection(connection);await c.OpenAsync();var r=await c.QueryFirstAsync<ResultadoCheckOut>("hab.sp_CheckOut",new{IdReserva=live,IdUsuario=12},commandType:CommandType.StoredProcedure);return r.IdFactura;}
var checkouts=await Task.WhenAll(Checkout(),Checkout());
Check(checkouts[0]==checkouts[1] && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.OperacionEstadia WHERE IdReserva=@live AND Tipo='CHECKOUT'",new{live})==1,"Dos check-out simultáneos devuelven el mismo comprobante y un solo movimiento");
var departed=await Detail(live);
// 020 (decisión del propietario): la salida anticipada cobra todas las noches reservadas; ya no recorta FechaSalida
Check(departed.Operacion is{Situacion:"CHECKOUT",CheckOutRealUtc:not null} && departed.FechaSalida==checkedIn.FechaSalida,"La salida anticipada conserva las noches reservadas y registra salida real");
Check(await sql.ExecuteScalarAsync<int>("SELECT EstadiasCompletadas FROM res.Cliente WHERE IdCliente=@id",new{id=checkedIn.Cliente.IdCliente})==clientStays+1,"Repetir salida no duplica la estadía completada del cliente");
Check((await reception.ObtenerTarjetaAsync(card,default))!.Estado=="EXPIRADA" && await sql.ExecuteScalarAsync<string>("SELECT Estado FROM hab.Habitacion WHERE IdHabitacion=@room",new{room=checkedIn.Habitaciones[0].IdHabitacion})=="LIMPIEZA","El check-out vence tarjetas y deja la habitación en limpieza");

var blocked=await Full();await reception.CheckInAsync(blocked,12,default);var blockedDetail=await Detail(blocked);
var order=await sql.QuerySingleAsync<int>("INSERT coc.Pedido(IdReservaHabitacion,IdHabitacion,Notas) VALUES(@line,@room,N'PRUEBA AISLADA OPERATIVA');SELECT CONVERT(INT,SCOPE_IDENTITY());",new{line=blockedDetail.Habitaciones[0].IdReservaHabitacion,room=blockedDetail.Habitaciones[0].IdHabitacion});
await Error(async()=>{await reception.CheckOutAsync(blocked,12,default);},50051);
Check((await Detail(blocked)).Estado=="CHECKIN" && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.OperacionEstadia WHERE IdReserva=@blocked AND Tipo='CHECKOUT'",new{blocked})==0,"Un pedido sin entregar impide cerrar y no deja salida ni factura parcial");
await sql.ExecuteAsync("coc.sp_CancelarPedido",new{IdPedido=order,Motivo="PRUEBA AISLADA OPERATIVA",IdClienteSolicitante=(int?)null,IdUsuario=12},commandType:CommandType.StoredProcedure);await reception.CheckOutAsync(blocked,12,default);

var absent=await Reserve();await Pay(absent,(await Detail(absent)).AnticipoRequerido);
await Error(()=>reception.NoShowAsync(absent,"Comprobación de prueba realizada",12,default),50422);
Check(true,"No se confirma no-show el mismo día ni antes de llegar");
// Fixture de llegada de ayer sin ingreso: únicamente en la copia, sin reescribir historial real.
await sql.ExecuteAsync("UPDATE res.Reserva SET FechaEntrada=DATEADD(DAY,-1,FechaEntrada) WHERE IdReserva=@absent",new{absent});
var invoicesBefore=await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.Factura WHERE IdReserva=@absent",new{absent});
await reservations.EjecutarMantenimientoAsync(default);
Check((await Detail(absent)).Estado=="CONFIRMADA" && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.Factura WHERE IdReserva=@absent",new{absent})==invoicesBefore,"El mantenimiento no convierte llegadas antiguas en ausencias ni genera cargos");
var panel=await reception.ObtenerPanelAsync(null,default);
Check(panel.Fecha==today && panel.Llegadas.Any(x=>x.IdReserva==absent) && panel.Hospedados.All(x=>x.Estado=="CHECKIN"),"Recepción incluye llegadas anteriores pendientes y solo muestra hospedados reales");
Check((await reservations.ListarAsync(new(){Estado="CONFIRMADA",Tamano=100},default)).Items.Any(x=>x.IdReserva==absent && x.Operacion is not null),"EF Core integra la situación operativa en el listado paginado");
await sql.ExecuteAsync("UPDATE adm.ControlNotificaciones SET UltimaRevisionUtc=NULL WHERE Id=1");await new RepositorioNotificaciones(sp).ProgramarAsync(default);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA' AND IdOrigen=@absent AND Tipo='LLEGADA_ATRASADA' AND Prioridad='IMPORTANTE' AND FechaCancelacionUtc IS NULL",new{absent})==1,"Una llegada anterior pendiente genera un único aviso importante para Recepción");
Check(await sql.ExecuteScalarAsync<DateTime>("SELECT FechaProgramadaUtc FROM adm.Notificacion WHERE Origen='LLEGADA' AND IdOrigen=@future AND Tipo='LLEGADA_ATRASADA' AND FechaCancelacionUtc IS NULL",new{future})==entry.AddHours(hour).AddSeconds(1),"El aviso de atraso se programa al superar la hora prevista, sin esperar otra hora");
await Error(()=>reception.NoShowAsync(absent," ",12,default),50421);await Error(()=>reception.NoShowAsync(absent,"Comprobación de prueba realizada",0,default),50100);Check(true,"La ausencia exige motivo y autorización existentes");
var oldPct=await sql.ExecuteScalarAsync<decimal>("SELECT Valor FROM dbo.Parametro WHERE Clave='PCT_PENALIZACION_NO_SHOW'");
try{
 await sql.ExecuteAsync("UPDATE dbo.Parametro SET Valor=50 WHERE Clave='PCT_PENALIZACION_NO_SHOW'");
 var net=(await Detail(absent)).MontoPagado;var reason="PRUEBA AISLADA: huésped no se presentó, comprobación realizada";
 await Error(()=>sql.ExecuteAsync("res.sp_RegistrarNoShow",new{IdReserva=absent,IdUsuario=12,Motivo=reason,MontoPagadoEsperado=net+.01m,PorcentajeEsperado=50},commandType:CommandType.StoredProcedure),50425);
 await Error(()=>sql.ExecuteAsync("res.sp_RegistrarNoShow",new{IdReserva=absent,IdUsuario=12,Motivo=reason,MontoPagadoEsperado=net,PorcentajeEsperado=100},commandType:CommandType.StoredProcedure),50425);
 Check((await Detail(absent)).Estado=="CONFIRMADA","Un resumen desactualizado de pagos o porcentaje no confirma una ausencia ni genera cargos");
 await reception.NoShowAsync(absent,reason,12,default);await reception.NoShowAsync(absent,reason,12,default);
 var state=(await Detail(absent)).Operacion!;
 Check(state.Situacion=="NO_SHOW" && state.EstadoPago=="REEMBOLSO_PENDIENTE" && state.SaldoPorCobrar==0 && state.SaldoAFavor==net- Math.Round(net/2,2,MidpointRounding.AwayFromZero),"La ausencia conserva penalización configurada y separa reembolso de una deuda ficticia");
 Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.OperacionEstadia WHERE IdReserva=@absent AND Tipo='NO_SHOW'",new{absent})==1 && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.Factura WHERE IdReserva=@absent",new{absent})==1,"Repetir ausencia no duplica penalización ni historial");
 await Error(()=>reception.NoShowAsync(absent,"Otro motivo que no debe sobrescribir",12,default),50423);Check(true,"Un motivo posterior no sobrescribe la confirmación original");
 await Error(()=>Pay(absent,state.SaldoAFavor+.01m,"REEMBOLSO"),50424);Check(true,"No se devuelve dinero por encima del remanente permitido");
 await Pay(absent,state.SaldoAFavor,"REEMBOLSO");Check((await Detail(absent)).Operacion is{SaldoAFavor:0,SaldoPorCobrar:0,EstadoPago:"SIN_COBRO_PENDIENTE"},"Registrar el reembolso interno actualiza el saldo sin simular una transferencia");
 foreach(var percent in new[]{0m,100m}){
  await sql.ExecuteAsync("UPDATE dbo.Parametro SET Valor=@percent WHERE Clave='PCT_PENALIZACION_NO_SHOW'",new{percent});
  var edge=await Reserve();await Pay(edge,(await Detail(edge)).AnticipoRequerido);await sql.ExecuteAsync("UPDATE res.Reserva SET FechaEntrada=DATEADD(DAY,-1,FechaEntrada) WHERE IdReserva=@edge",new{edge});
  var paid=(await Detail(edge)).MontoPagado;await reception.NoShowAsync(edge,"PRUEBA AISLADA: caso extremo de retención",12,default);var op=(await Detail(edge)).Operacion!;
  Check(op.SaldoPorCobrar==0 && op.SaldoAFavor==(percent==0?paid:0) && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM fac.Factura WHERE IdReserva=@edge",new{edge})==(percent==0?0:1),$"No-show con retención {percent} % conserva el remanente y evita comprobantes de cero");
 }
}finally{await sql.ExecuteAsync("UPDATE dbo.Parametro SET Valor=@oldPct WHERE Clave='PCT_PENALIZACION_NO_SHOW'",new{oldPct});}
var expired=await Reserve(30);await sql.ExecuteAsync("UPDATE res.Reserva SET FechaExpiracion=DATEADD(MINUTE,-1,SYSDATETIME()) WHERE IdReserva=@expired",new{expired});await reservations.EjecutarMantenimientoAsync(default);
Check((await Detail(expired)).Estado=="EXPIRADA","La expiración del bloqueo sin anticipo se conserva");
var competing=await Full();await sql.ExecuteAsync("UPDATE res.Reserva SET FechaEntrada=DATEADD(DAY,-1,FechaEntrada) WHERE IdReserva=@competing",new{competing});
var competingReview=await Detail(competing);
async Task<int> Race(bool enter){await using var c=new SqlConnection(connection);await c.OpenAsync();try{if(enter)await c.ExecuteAsync("hab.sp_CheckIn",new{IdReserva=competing,IdUsuario=12},commandType:CommandType.StoredProcedure);else await c.ExecuteAsync("res.sp_RegistrarNoShow",new{IdReserva=competing,IdUsuario=12,Motivo="PRUEBA AISLADA: comprobar concurrencia de ausencia",MontoPagadoEsperado=competingReview.MontoPagado,PorcentajeEsperado=competingReview.Operacion!.PorcentajeNoShow},commandType:CommandType.StoredProcedure);return 0;}catch(SqlException e){return e.Number;}}
var races=await Task.WhenAll(Race(true),Race(false));Check(races.Count(x=>x==0)==1 && races.All(x=>x is 0 or 50040 or 50422),"Check-in y no-show simultáneos producen una sola decisión válida");
await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle';");
try{Check((await Detail(absent)).Operacion is not null,"rol_api consulta estados operativos sin permisos administrativos nuevos");await Error(()=>sql.ExecuteAsync("UPDATE res.OperacionEstadia SET Motivo=N'No permitido' WHERE 1=0"),229);Check(true,"rol_api no modifica el historial directamente");}finally{await sql.ExecuteAsync("REVERT;");}
await Error(()=>sql.ExecuteAsync("UPDATE res.OperacionEstadia SET Motivo=Motivo WHERE IdReserva=@live",new{live}),50427);Check(true,"El historial de movimientos no se reescribe");
await sql.ExecuteAsync("UPDATE adm.ControlNotificaciones SET UltimaRevisionUtc=NULL WHERE Id=1");await new RepositorioNotificaciones(sp).ProgramarAsync(default);
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM adm.Notificacion WHERE Origen='LLEGADA' AND IdOrigen=@absent AND FechaCancelacionUtc IS NULL",new{absent})==0,"Confirmar ausencia cancela los avisos operativos de llegada");
var delivery=await new RepositorioNotificaciones(sp).EstadoEntregaAsync(12,default);Check(!string.IsNullOrEmpty(delivery.RevisionRecepcion),"El flujo compartido incluye revisiones de reservas y recepción");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion")==240,"Se conservan las 240 habitaciones");
Console.WriteLine($"{count} comprobaciones operativas aprobadas. Solo LocalDB HotelFiscalCodex; sin Azure.");
