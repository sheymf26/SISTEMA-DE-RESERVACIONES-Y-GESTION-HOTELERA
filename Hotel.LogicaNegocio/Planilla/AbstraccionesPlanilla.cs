using Hotel.LogicaNegocio.Reservas;

namespace Hotel.LogicaNegocio.Planilla;

//rol_api: alta de empleado y planillas SOLO por rh.sp_*; CRUD directo en rh.Puesto, rh.RegistroHoras, columnas laborales
//de rh.Empleado, contacto de dbo.Persona y ajustes de rh.PlanillaDetalle (los triggers protegen lo ya aprobado)
public interface IRepositorioPlanilla
{
    //Puestos
    Task<List<PuestoDto>> ListarPuestosAsync(bool incluirInactivos, CancellationToken ct);
    Task<int> CrearPuestoAsync(DatosPuesto datos, CancellationToken ct);
    Task<bool> ActualizarPuestoAsync(int idPuesto, DatosPuesto datos, CancellationToken ct);

    //Empleados
    Task<PaginaEmpleados> ListarEmpleadosAsync(FiltroEmpleados filtro, CancellationToken ct);
    Task<EmpleadoDto?> ObtenerEmpleadoAsync(int idEmpleado, CancellationToken ct);
    Task<int> RegistrarEmpleadoAsync(SolicitudEmpleado solicitud, int idUsuario, CancellationToken ct);
    Task<bool> ActualizarDatosLaboralesAsync(int idEmpleado, DatosLaborales datos, CancellationToken ct);
    Task<bool> ActualizarContactoAsync(int idEmpleado, DatosContacto datos, CancellationToken ct);
    Task<bool> CambiarEstadoAsync(int idEmpleado, bool activo, DateOnly? fechaSalida, CancellationToken ct);

    //Horas
    Task<List<RegistroHorasDto>> ListarHorasAsync(FiltroHoras filtro, CancellationToken ct);
    Task<int> GuardarHorasAsync(SolicitudHoras solicitud, CancellationToken ct);
    Task<int> AprobarHorasAsync(IReadOnlyCollection<int> idsRegistro, int idUsuario, CancellationToken ct);

    //Planillas
    Task<List<PlanillaResumen>> ListarPlanillasAsync(FiltroPlanillas filtro, CancellationToken ct);
    Task<PlanillaDto?> ObtenerPlanillaAsync(int idPlanilla, CancellationToken ct);
    Task<int> GenerarPlanillaAsync(SolicitudPlanilla solicitud, int idUsuario, CancellationToken ct);
    Task<bool> AjustarLineaAsync(int idPlanilla, int idLinea, AjusteLineaPlanilla ajuste, CancellationToken ct);
    Task AprobarAsync(int idPlanilla, int idUsuario, CancellationToken ct);
    Task PagarAsync(int idPlanilla, int idUsuario, CancellationToken ct);
    Task AnularAsync(int idPlanilla, int idUsuario, CancellationToken ct);
}
