using System.Data;
using System.Text.RegularExpressions;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

internal static class EnsayoTransicion014
{
    private const string Connection=@"Server=(localdb)\HotelRevisionFinal_20261211B;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelEnsayoTransicion";
    public static async Task EjecutarAsync()
    {
        await using var sql=new SqlConnection(Connection);await sql.OpenAsync();
        if(await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')")!=1||sql.DataSource!=@"(localdb)\HotelRevisionFinal_20261211B")throw new InvalidOperationException("Solo la copia nueva aislada");
        var count=0;void Check(bool yes,string label){if(!yes)throw new InvalidOperationException(label);count++;Console.WriteLine("OK: "+label);}
        async Task Error(Func<Task> action,params int[] codes){try{await action();}catch(SqlException e)when(codes.Contains(e.Number)){return;}throw new InvalidOperationException("Se esperaba el rechazo SQL especificado");}
        // Solo reemplaza en el ensayo los dos procedimientos corregidos de 015. No repite migraciones registradas.
        var root=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"../../../../../Migraciones"));
        foreach(var batch in Regex.Split(await File.ReadAllTextAsync(Path.Combine(root,"015_Facturacion_Datos_Fiscales.sql")),@"^\s*GO\s*$",RegexOptions.Multiline|RegexOptions.IgnoreCase))
            if(Regex.IsMatch(batch,@"CREATE OR ALTER PROCEDURE res\.sp_(CrearReserva|ConvertirCotizacion)\b"))await sql.ExecuteAsync(batch,commandTimeout:120);
        await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);var repo=new RepositorioReservas(db,new EjecutorSp(db));var service=new ServicioReservas(repo,new UsuarioPrueba());
        Check(!(await repo.PoliticaVigenteAsync(default)).AceptacionObligatoria,"014 preparada informa transición inactiva, sin inferir activación por versión del esquema");
        var suffix=Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();var clientParams=new DynamicParameters(new{TipoIdentificacion="PASAPORTE",Identificacion="TR"+suffix,Nombre="Prueba",Apellidos="Transicion",Correo=suffix+"@example.invalid"});clientParams.Add("IdCliente",dbType:DbType.Int32,direction:ParameterDirection.Output);await sql.ExecuteAsync("res.sp_RegistrarCliente",clientParams,commandType:CommandType.StoredProcedure);var client=clientParams.Get<int>("IdCliente");
        var day=DateOnly.FromDateTime(await sql.ExecuteScalarAsync<DateTime>("SELECT DATEADD(DAY,40,CONVERT(DATE,dbo.fn_AhoraCostaRica()))"));
        async Task<int> Room()=>await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdHabitacion FROM hab.Habitacion WHERE Activa=1 AND Estado='DISPONIBLE' AND res.fn_HabitacionDisponible(IdHabitacion,@entry,@exit,NULL)=1 ORDER BY IdHabitacion",new{entry=day.ToDateTime(TimeOnly.MinValue),exit=day.AddDays(1).ToDateTime(TimeOnly.MinValue)});
        async Task<int> OldCreate()
        {
            var p=new DynamicParameters(new{IdCliente=client,FechaEntrada=day.ToDateTime(TimeOnly.MinValue),FechaSalida=day.AddDays(1).ToDateTime(TimeOnly.MinValue),Canal="RECEPCION",Habitaciones=$"[{{\"IdHabitacion\":{await Room()},\"Adultos\":1,\"Ninos\":0}}]",CodigoDescuento=(string?)null,Observaciones="PRUEBA AISLADA TRANSICION",IdUsuario=12});p.Add("IdReserva",dbType:DbType.Int32,direction:ParameterDirection.Output);await sql.ExecuteAsync("res.sp_CrearReserva",p,commandType:CommandType.StoredProcedure);return p.Get<int>("IdReserva");
        }
        async Task<SolicitudReserva> Request(bool accept,int? version)=>new(day,day.AddDays(1),[new(await Room(),null,1)],client,Observaciones:"PRUEBA AISLADA TRANSICION",VersionPoliticaAceptada:version,AceptaPolitica:accept);
        var old=await OldCreate();
        Check(await sql.ExecuteScalarAsync<int>("SELECT VersionPoliticaCancelacion FROM res.Reserva WHERE IdReserva=@old",new{old})==1 && await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM res.AceptacionPoliticaCancelacion WHERE IdReserva=@old",new{old})==0,"El contrato SQL publicado crea reserva histórica sin inventar aceptación durante transición");
        var oldThroughNew=await service.CrearRecepcionAsync(await Request(false,null),default);
        Check(oldThroughNew.CondicionesPolitica?.Version==1,"El backend nuevo admite temporalmente el contrato antiguo y conserva su política histórica");
        var next=await service.CrearRecepcionAsync(await Request(true,2),default);
        Check(next.CondicionesPolitica is{Version:2,Evidencia:"EMPLEADO_CONFIRMA_COMUNICACION_VERBAL"},"El contrato nuevo guarda V2 y evidencia real incluso durante la transición");
        var invalid=await Request(false,2);
        try{await service.CrearRecepcionAsync(invalid,default);throw new InvalidOperationException("Se admitió aceptación incompleta");}catch(ExcepcionNegocio){Check(true,"Una aceptación explícita inválida no se rebaja a política histórica");}
        await Error(()=>sql.ExecuteAsync("res.sp_ActivarPoliticaCancelacion",new{ShaBackend=new string('a',40),ShaFrontend=new string('b',40),ConfirmoPublicacionVerificada=false},commandType:CommandType.StoredProcedure),50311);
        Check(!await sql.ExecuteScalarAsync<bool>("SELECT Activa FROM res.ActivacionPoliticaCancelacion WHERE Id=1"),"No se activa por tener esquema 018 ni sin confirmación de publicación");
        await sql.ExecuteAsync("EXECUTE AS USER='hotel_api_oracle'");try{
            await Error(()=>sql.ExecuteAsync("res.sp_ActivarPoliticaCancelacion",new{ShaBackend=new string('a',40),ShaFrontend=new string('b',40),ConfirmoPublicacionVerificada=true},commandType:CommandType.StoredProcedure),229,50311);
            await Error(()=>sql.ExecuteAsync("UPDATE res.ActivacionPoliticaCancelacion SET Activa=0 WHERE Id=1"),229);
            Check(true,"rol_api no puede activar ni debilitar el control de transición");
        }finally{await sql.ExecuteAsync("REVERT");}
        await sql.ExecuteAsync("res.sp_ActivarPoliticaCancelacion",new{ShaBackend=new string('a',40),ShaFrontend=new string('b',40),ConfirmoPublicacionVerificada=true},commandType:CommandType.StoredProcedure);
        await sql.ExecuteAsync("res.sp_ActivarPoliticaCancelacion",new{ShaBackend=new string('a',40),ShaFrontend=new string('b',40),ConfirmoPublicacionVerificada=true},commandType:CommandType.StoredProcedure);
        Check((await repo.PoliticaVigenteAsync(default)).AceptacionObligatoria,"La activación auditada es idempotente para la misma evidencia y se refleja en la API");
        await Error(async()=>{await OldCreate();},50310);
        Check(true,"Después de activar, el contrato SQL anterior no crea reservas sin aceptación");
        try{await service.CrearRecepcionAsync(await Request(false,null),default);throw new InvalidOperationException("La API admitió contrato antiguo");}catch(ExcepcionNegocio){Check(true,"Después de activar, la API nueva también rechaza el contrato antiguo");}
        var accepted=await service.CrearRecepcionAsync(await Request(true,2),default);Check(accepted.CondicionesPolitica?.Version==2,"Después de activar, la creación compatible continúa funcionando");
        await Error(()=>sql.ExecuteAsync("UPDATE res.ActivacionPoliticaCancelacion SET Activa=0,FechaActivacionUtc=NULL,ShaBackend=NULL,ShaFrontend=NULL,EjecutadaPor=NULL WHERE Id=1"),50312);
        Check(true,"Una activación confirmada no puede deshacerse para admitir reservas sin aceptación");
        Check(await sql.ExecuteScalarAsync<int>("SELECT VersionPoliticaCancelacion FROM res.Reserva WHERE IdReserva=@old",new{old})==1,"La activación no cambia condiciones de reservas históricas");
        Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM hab.Habitacion")==240,"Se conservan las 240 habitaciones");
        Console.WriteLine($"{count} comprobaciones de transición aprobadas. SOLO LocalDB; no se consultó Azure.");
    }
    private sealed class UsuarioPrueba:IUsuarioActual { public int? IdUsuario=>12; }
}
