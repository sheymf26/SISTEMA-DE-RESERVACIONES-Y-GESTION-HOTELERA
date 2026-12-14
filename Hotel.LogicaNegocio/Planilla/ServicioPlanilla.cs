using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Aprobaciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Reservas;

namespace Hotel.LogicaNegocio.Planilla;

//Módulo PLANILLA: puestos, empleados, registro de horas y planillas (generar -> ajustar -> aprobar -> pagar).
//Quien genera una planilla no puede aprobarla (lo exige la BD)
public sealed class ServicioPlanilla(IRepositorioPlanilla repo, IRepositorioAprobaciones aprobaciones, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    //Puestos

    public Task<List<PuestoDto>> ListarPuestosAsync(bool incluirInactivos, CancellationToken ct) =>
        repo.ListarPuestosAsync(incluirInactivos, ct);

    public Task<int> CrearPuestoAsync(DatosPuesto d, CancellationToken ct) => repo.CrearPuestoAsync(d with { Nombre = d.Nombre.Trim() }, ct);

    public async Task ActualizarPuestoAsync(int idPuesto, DatosPuesto d, CancellationToken ct)
    {
        if (!await repo.ActualizarPuestoAsync(idPuesto, d with { Nombre = d.Nombre.Trim() }, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El puesto no existe.");
    }

    //Empleados

    public Task<PaginaEmpleados> ListarEmpleadosAsync(FiltroEmpleados f, CancellationToken ct) => repo.ListarEmpleadosAsync(f, ct);

    public async Task<EmpleadoDto> ObtenerEmpleadoAsync(int idEmpleado, CancellationToken ct) =>
        await repo.ObtenerEmpleadoAsync(idEmpleado, ct) ?? throw EmpleadoNoExiste();

    //Para darle acceso al sistema se le crea usuario después (/api/usuarios con su IdPersona = IdEmpleado)
    public async Task<EmpleadoDto> RegistrarEmpleadoAsync(SolicitudEmpleado s, CancellationToken ct)
    {
        var e = s.Empleado;
        var id = await repo.RegistrarEmpleadoAsync(s with { Empleado = e with { CuentaIBAN = LimpiarIban(e.CuentaIBAN) } }, IdUsuario, ct);
        return await ObtenerEmpleadoAsync(id, ct);
    }

    //Un cambio de salario hecho por alguien que no es el Jefe General queda pendiente de aprobación (012):
    //se guardan los demás datos con el salario actual y se avisa con la solicitud creada
    public async Task<EmpleadoDto> ActualizarDatosLaboralesAsync(int idEmpleado, DatosLaborales d, CancellationToken ct)
    {
        var actual = await ObtenerEmpleadoAsync(idEmpleado, ct);
        var idSolicitud = await aprobaciones.SolicitarCambioSalarioAsync(idEmpleado, d.TipoSalario, d.MontoSalario, d.MotivoCambio, IdUsuario, ct);
        var guardar = idSolicitud is null ? d : d with { TipoSalario = actual.TipoSalario, MontoSalario = actual.MontoSalario };
        if (!await repo.ActualizarDatosLaboralesAsync(idEmpleado, guardar with { CuentaIBAN = LimpiarIban(d.CuentaIBAN) }, ct))
            throw EmpleadoNoExiste();
        if (idSolicitud is int id) throw ServicioAprobaciones.Pendiente(id, "El cambio de salario");
        return await ObtenerEmpleadoAsync(idEmpleado, ct);
    }

    public async Task<EmpleadoDto> ActualizarContactoAsync(int idEmpleado, DatosContacto d, CancellationToken ct)
    {
        if (!await repo.ActualizarContactoAsync(idEmpleado, d, ct)) throw EmpleadoNoExiste();
        return await ObtenerEmpleadoAsync(idEmpleado, ct);
    }

    public async Task DarDeBajaAsync(int idEmpleado, SolicitudBajaEmpleado s, CancellationToken ct)
    {
        if (idEmpleado == IdUsuario)
            throw new ExcepcionNegocio(TipoError.Conflicto, "No puede darse de baja a sí mismo.");
        if (!await repo.CambiarEstadoAsync(idEmpleado, false, s.FechaSalida, ct)) throw EmpleadoNoExiste();
    }

    //Reingreso: la BD le devuelve el rol de su puesto y reactiva su usuario (rh.trg_Empleado_Validar, 020)
    public async Task ReactivarAsync(int idEmpleado, CancellationToken ct)
    {
        if (!await repo.CambiarEstadoAsync(idEmpleado, true, null, ct)) throw EmpleadoNoExiste();
    }

    //Horas

    public Task<List<RegistroHorasDto>> ListarHorasAsync(FiltroHoras f, CancellationToken ct) => repo.ListarHorasAsync(f, ct);

    public async Task<int> GuardarHorasAsync(SolicitudHoras s, CancellationToken ct)
    {
        if (s.HorasOrdinarias + s.HorasExtra <= 0)
            throw new ExcepcionNegocio(TipoError.Validacion, "Registre al menos una hora.");
        if (await repo.ObtenerEmpleadoAsync(s.IdEmpleado, ct) is not { } empleado) throw EmpleadoNoExiste();
        if (s.Fecha < empleado.FechaIngreso || (empleado.FechaSalida is { } salida && s.Fecha > salida))
            throw new ExcepcionNegocio(TipoError.Validacion, "La fecha está fuera del periodo laboral del empleado.");
        return await repo.GuardarHorasAsync(s, ct);
    }

    //Solo las horas aprobadas entran en la planilla
    public Task<int> AprobarHorasAsync(SolicitudAprobarHoras s, CancellationToken ct) =>
        repo.AprobarHorasAsync(s.IdsRegistro.Distinct().ToList(), IdUsuario, ct);

    //Planillas

    public Task<List<PlanillaResumen>> ListarPlanillasAsync(FiltroPlanillas f, CancellationToken ct) => repo.ListarPlanillasAsync(f, ct);

    public async Task<PlanillaDto> ObtenerPlanillaAsync(int idPlanilla, CancellationToken ct) =>
        await repo.ObtenerPlanillaAsync(idPlanilla, ct) ?? throw PlanillaNoExiste();

    public async Task<PlanillaDto> GenerarPlanillaAsync(SolicitudPlanilla s, CancellationToken ct)
    {
        var id = await repo.GenerarPlanillaAsync(s, IdUsuario, ct);
        return await ObtenerPlanillaAsync(id, ct);
    }

    public async Task<PlanillaDto> AjustarLineaAsync(int idPlanilla, int idLinea, AjusteLineaPlanilla a, CancellationToken ct)
    {
        if (!await repo.AjustarLineaAsync(idPlanilla, idLinea, a, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "La línea no pertenece a la planilla.");
        return await ObtenerPlanillaAsync(idPlanilla, ct);
    }

    public async Task<PlanillaDto> AprobarAsync(int idPlanilla, CancellationToken ct)
    {
        await repo.AprobarAsync(idPlanilla, IdUsuario, ct);
        return await ObtenerPlanillaAsync(idPlanilla, ct);
    }

    public async Task<PlanillaDto> PagarAsync(int idPlanilla, CancellationToken ct)
    {
        await repo.PagarAsync(idPlanilla, IdUsuario, ct);
        return await ObtenerPlanillaAsync(idPlanilla, ct);
    }

    public async Task<PlanillaDto> AnularAsync(int idPlanilla, CancellationToken ct)
    {
        await repo.AnularAsync(idPlanilla, IdUsuario, ct);
        return await ObtenerPlanillaAsync(idPlanilla, ct);
    }

    private static string? LimpiarIban(string? iban) =>
        string.IsNullOrWhiteSpace(iban) ? null : new string(iban.Where(c => !char.IsWhiteSpace(c)).ToArray()).ToUpperInvariant();

    private static ExcepcionNegocio EmpleadoNoExiste() => new(TipoError.NoEncontrado, "El empleado no existe.");
    private static ExcepcionNegocio PlanillaNoExiste() => new(TipoError.NoEncontrado, "La planilla no existe.");
}
