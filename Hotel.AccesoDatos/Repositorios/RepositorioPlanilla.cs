using Hotel.LogicaNegocio.Validaciones;
using System.Data;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Cumple rol_api: altas y estados de planilla por rh.sp_*; lo demás por EF sobre las tablas y columnas concedidas.
//Los nombres de quien creó/aprobó se leen de dbo.Persona (IdUsuario = IdPersona), nunca de seg.Usuario
public sealed class RepositorioPlanilla(HotelDbContext db, EjecutorSp sp) : IRepositorioPlanilla
{
    //Puestos

    public Task<List<PuestoDto>> ListarPuestosAsync(bool incluirInactivos, CancellationToken ct) =>
        db.Puesto.AsNoTracking()
            .Where(p => incluirInactivos || p.Activo)
            .OrderBy(p => p.Nombre)
            .Select(p => new PuestoDto(p.IdPuesto, p.Nombre, p.IdRol, p.Activo, p.Empleado.Count(e => e.Activo)))
            .ToListAsync(ct);

    public async Task<int> CrearPuestoAsync(DatosPuesto d, CancellationToken ct)
    {
        var puesto = new Puesto { Nombre = d.Nombre, IdRol = d.IdRol, Activo = d.Activo };
        db.Puesto.Add(puesto);
        await db.SaveChangesAsync(ct);
        return puesto.IdPuesto;
    }

    public async Task<bool> ActualizarPuestoAsync(int idPuesto, DatosPuesto d, CancellationToken ct) =>
        await db.Puesto.Where(p => p.IdPuesto == idPuesto)
            .ExecuteUpdateAsync(s => s.SetProperty(p => p.Nombre, d.Nombre).SetProperty(p => p.IdRol, d.IdRol)
                                      .SetProperty(p => p.Activo, d.Activo), ct) > 0;

    //Empleados

    public async Task<PaginaEmpleados> ListarEmpleadosAsync(FiltroEmpleados f, CancellationToken ct)
    {
        var consulta = db.Empleado.AsNoTracking();
        if (f.IdPuesto is { } idPuesto) consulta = consulta.Where(e => e.IdPuesto == idPuesto);
        if (f.Activo is { } activo) consulta = consulta.Where(e => e.Activo == activo);
        if (!string.IsNullOrWhiteSpace(f.Texto))
        {
            var texto = f.Texto.Trim();
            consulta = consulta.Where(e =>
                (e.IdEmpleadoNavigation.Nombre + " " + e.IdEmpleadoNavigation.Apellidos).Contains(texto)
                || e.IdEmpleadoNavigation.Identificacion.Contains(texto) || e.IdEmpleadoNavigation.Correo.Contains(texto));
        }
        var total = await consulta.CountAsync(ct);
        var items = await consulta
            .OrderBy(e => e.IdEmpleadoNavigation.Apellidos).ThenBy(e => e.IdEmpleadoNavigation.Nombre)
            .Skip((f.Pagina - 1) * f.Tamano).Take(f.Tamano)
            .Select(e => new EmpleadoResumen(e.IdEmpleado, e.IdEmpleadoNavigation.Nombre + " " + e.IdEmpleadoNavigation.Apellidos,
                e.IdEmpleadoNavigation.Identificacion, e.IdEmpleadoNavigation.Correo, e.IdEmpleadoNavigation.Telefono,
                e.IdPuesto, e.IdPuestoNavigation.Nombre, e.TipoSalario, e.MontoSalario, e.FechaIngreso, e.FechaSalida, e.Activo))
            .ToListAsync(ct);
        return new PaginaEmpleados(total, f.Pagina, f.Tamano, items);
    }

    public Task<EmpleadoDto?> ObtenerEmpleadoAsync(int idEmpleado, CancellationToken ct) =>
        db.Empleado.AsNoTracking()
            .Where(e => e.IdEmpleado == idEmpleado)
            .Select(e => new EmpleadoDto(e.IdEmpleado, e.IdEmpleadoNavigation.TipoIdentificacion, e.IdEmpleadoNavigation.Identificacion,
                e.IdEmpleadoNavigation.Nombre, e.IdEmpleadoNavigation.Apellidos, e.IdEmpleadoNavigation.Correo,
                e.IdEmpleadoNavigation.Telefono, e.IdPuesto, e.IdPuestoNavigation.Nombre, e.TipoSalario, e.MontoSalario,
                e.CuentaIBAN, e.FechaIngreso, e.FechaSalida, e.Activo))
            .FirstOrDefaultAsync(ct);

    //rh.sp_RegistrarEmpleado exige PLANILLA:C (migración 010)
    public async Task<int> RegistrarEmpleadoAsync(SolicitudEmpleado s, int idUsuario, CancellationToken ct)
    {
        var parametros = ParametrosSp.Persona(s.Persona);
        parametros.Add("IdPuesto", s.Empleado.IdPuesto);
        parametros.Add("TipoSalario", s.Empleado.TipoSalario);
        parametros.Add("MontoSalario", s.Empleado.MontoSalario);
        parametros.Add("CuentaIBAN", s.Empleado.CuentaIBAN);
        parametros.Add("FechaIngreso", s.Empleado.FechaIngreso);
        parametros.Add("IdUsuarioAdmin", idUsuario);
        parametros.Add("IdEmpleado", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("rh.sp_RegistrarEmpleado", parametros, ct);
        return parametros.Get<int>("IdEmpleado");
    }

    public async Task<bool> ActualizarDatosLaboralesAsync(int idEmpleado, DatosLaborales d, CancellationToken ct) =>
        await db.Empleado.Where(e => e.IdEmpleado == idEmpleado)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.IdPuesto, d.IdPuesto).SetProperty(e => e.TipoSalario, d.TipoSalario)
                                      .SetProperty(e => e.MontoSalario, d.MontoSalario).SetProperty(e => e.CuentaIBAN, d.CuentaIBAN), ct) > 0;

    public async Task<bool> ActualizarContactoAsync(int idEmpleado, DatosContacto d, CancellationToken ct)
    {
        d = d with { Nombre = DatosEntrada.Texto(d.Nombre), Apellidos = DatosEntrada.Texto(d.Apellidos), Telefono = DatosEntrada.Telefono(d.Telefono) };
        return
        await db.Persona
            .Where(p => p.IdPersona == idEmpleado && p.Empleado != null)
            .ExecuteUpdateAsync(s => s
                .SetProperty(p => p.Nombre, d.Nombre.Trim())
                .SetProperty(p => p.Apellidos, d.Apellidos.Trim())
                .SetProperty(p => p.Correo, d.Correo.Trim().ToLowerInvariant())
                .SetProperty(p => p.Telefono, string.IsNullOrWhiteSpace(d.Telefono) ? null : d.Telefono.Trim()), ct) > 0;
    }

    public async Task<bool> CambiarEstadoAsync(int idEmpleado, bool activo, DateOnly? fechaSalida, CancellationToken ct) =>
        await db.Empleado.Where(e => e.IdEmpleado == idEmpleado)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.Activo, activo).SetProperty(e => e.FechaSalida, fechaSalida), ct) > 0;

    //Horas

    public Task<List<RegistroHorasDto>> ListarHorasAsync(FiltroHoras f, CancellationToken ct) =>
        db.RegistroHoras.AsNoTracking()
            .Where(r => (f.IdEmpleado == null || r.IdEmpleado == f.IdEmpleado)
                        && (f.Desde == null || r.Fecha >= f.Desde)
                        && (f.Hasta == null || r.Fecha <= f.Hasta)
                        && (f.Aprobado == null || r.Aprobado == f.Aprobado))
            .OrderBy(r => r.Fecha).ThenBy(r => r.IdEmpleado)
            .Take(1000)
            .Select(r => new RegistroHorasDto(r.IdRegistro, r.IdEmpleado,
                r.IdEmpleadoNavigation.IdEmpleadoNavigation.Nombre + " " + r.IdEmpleadoNavigation.IdEmpleadoNavigation.Apellidos,
                r.Fecha, r.HorasOrdinarias, r.HorasExtra, r.Aprobado))
            .ToListAsync(ct);

    //Corregir un día lo deja otra vez sin aprobar
    public async Task<int> GuardarHorasAsync(SolicitudHoras s, CancellationToken ct)
    {
        var registro = await db.RegistroHoras.FirstOrDefaultAsync(r => r.IdEmpleado == s.IdEmpleado && r.Fecha == s.Fecha, ct);
        if (registro is null)
        {
            registro = new RegistroHoras { IdEmpleado = s.IdEmpleado, Fecha = s.Fecha };
            db.RegistroHoras.Add(registro);
        }
        registro.HorasOrdinarias = s.HorasOrdinarias;
        registro.HorasExtra = s.HorasExtra;
        registro.Aprobado = false;
        registro.AprobadoPor = null;
        await db.SaveChangesAsync(ct);
        return registro.IdRegistro;
    }

    public Task<int> AprobarHorasAsync(IReadOnlyCollection<int> idsRegistro, int idUsuario, CancellationToken ct) =>
        db.RegistroHoras.Where(r => idsRegistro.Contains(r.IdRegistro) && !r.Aprobado)
            .ExecuteUpdateAsync(s => s.SetProperty(r => r.Aprobado, true).SetProperty(r => r.AprobadoPor, idUsuario), ct);

    //Planillas

    public async Task<List<PlanillaResumen>> ListarPlanillasAsync(FiltroPlanillas f, CancellationToken ct)
    {
        var consulta = db.Planilla.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(f.Estado))
        {
            var estado = f.Estado.Trim().ToUpperInvariant();
            consulta = consulta.Where(p => p.Estado == estado);
        }
        if (f.Anio is { } anio) consulta = consulta.Where(p => p.FechaInicio.Year == anio);
        return await Resumir(consulta.OrderByDescending(p => p.FechaInicio).ThenByDescending(p => p.IdPlanilla)).ToListAsync(ct);
    }

    public async Task<PlanillaDto?> ObtenerPlanillaAsync(int idPlanilla, CancellationToken ct)
    {
        var resumen = await Resumir(db.Planilla.AsNoTracking().Where(p => p.IdPlanilla == idPlanilla)).FirstOrDefaultAsync(ct);
        if (resumen is null) return null;
        var lineas = await db.PlanillaDetalle.AsNoTracking()
            .Where(d => d.IdPlanilla == idPlanilla)
            .OrderBy(d => d.IdEmpleadoNavigation.IdEmpleadoNavigation.Apellidos)
            .Select(d => new LineaPlanillaDto(d.IdPlanillaDetalle, d.IdEmpleado,
                d.IdEmpleadoNavigation.IdEmpleadoNavigation.Nombre + " " + d.IdEmpleadoNavigation.IdEmpleadoNavigation.Apellidos,
                d.IdEmpleadoNavigation.IdPuestoNavigation.Nombre, d.SalarioBase, d.HorasOrdinarias, d.HorasExtra, d.MontoHorasExtra,
                d.Bonificaciones, d.SalarioBruto ?? 0, d.PorcentajeCCSS, d.DeduccionCCSS ?? 0, d.ImpuestoRenta, d.OtrasDeducciones,
                d.SalarioNeto ?? 0))
            .ToListAsync(ct);
        return new PlanillaDto(resumen, lineas);
    }

    public async Task<int> GenerarPlanillaAsync(SolicitudPlanilla s, int idUsuario, CancellationToken ct)
    {
        var parametros = new DynamicParameters(new
        {
            s.TipoPeriodo, s.FechaInicio, s.FechaFin, s.FechaPago, IdUsuario = idUsuario
        });
        parametros.Add("IdPlanilla", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("rh.sp_GenerarPlanilla", parametros, ct);
        return parametros.Get<int>("IdPlanilla");
    }

    //trg_PlanillaDetalle_Control rechaza el cambio si la planilla ya no está en BORRADOR (50123)
    public async Task<bool> AjustarLineaAsync(int idPlanilla, int idLinea, AjusteLineaPlanilla a, CancellationToken ct) =>
        await db.PlanillaDetalle.Where(d => d.IdPlanillaDetalle == idLinea && d.IdPlanilla == idPlanilla)
            .ExecuteUpdateAsync(s => s.SetProperty(d => d.Bonificaciones, a.Bonificaciones)
                                      .SetProperty(d => d.ImpuestoRenta, a.ImpuestoRenta)
                                      .SetProperty(d => d.OtrasDeducciones, a.OtrasDeducciones), ct) > 0;

    public Task AprobarAsync(int idPlanilla, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("rh.sp_AprobarPlanilla", new { IdPlanilla = idPlanilla, IdUsuario = idUsuario }, ct);

    public Task PagarAsync(int idPlanilla, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("rh.sp_PagarPlanilla", new { IdPlanilla = idPlanilla, IdUsuario = idUsuario }, ct);

    public Task AnularAsync(int idPlanilla, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("rh.sp_AnularPlanilla", new { IdPlanilla = idPlanilla, IdUsuario = idUsuario }, ct);

    private IQueryable<PlanillaResumen> Resumir(IQueryable<Planilla> planillas) =>
        planillas.Select(p => new PlanillaResumen(
            p.IdPlanilla, p.TipoPeriodo, p.FechaInicio, p.FechaFin, p.FechaPago, p.Estado,
            p.PlanillaDetalle.Count(),
            p.PlanillaDetalle.Sum(d => d.SalarioBruto) ?? 0,
            (p.PlanillaDetalle.Sum(d => d.DeduccionCCSS) ?? 0) + p.PlanillaDetalle.Sum(d => d.ImpuestoRenta + d.OtrasDeducciones),
            p.PlanillaDetalle.Sum(d => d.SalarioNeto) ?? 0,
            db.Persona.Where(x => x.IdPersona == p.CreadaPor).Select(x => x.Nombre + " " + x.Apellidos).FirstOrDefault() ?? "",
            db.Persona.Where(x => x.IdPersona == p.AprobadaPor).Select(x => x.Nombre + " " + x.Apellidos).FirstOrDefault(),
            p.FechaCreacion, p.FechaAprobacion));
}
