using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.AccesoDatos.Repositorios;

public sealed class RepositorioPerfil(EjecutorSp sp) : IRepositorioPerfil
{
    public Task<PerfilUsuario?> ObtenerAsync(int id, CancellationToken ct)
        => sp.ConsultarUnoAsync<PerfilUsuario>("seg.sp_ConsultarPerfil", new { IdUsuario = id }, ct);
    public Task<IReadOnlyList<RolSesion>> RolesAsync(int id, CancellationToken ct)
        => sp.ConsultarAsync<RolSesion>("seg.sp_RolesSesion", new { IdUsuario = id }, ct);
    public Task EditarAsync(int id, EditarPerfil datos, CancellationToken ct)
        => sp.EjecutarAsync("seg.sp_EditarPerfil", new { IdUsuario = id, datos.Nombre, datos.Apellidos, datos.Correo, datos.Telefono }, ct);
    public Task CambiarNombreAsync(int id, string nombre, CancellationToken ct)
        => sp.EjecutarAsync("seg.sp_CambiarNombreUsuario", new { IdUsuario = id, NombreUsuario = nombre }, ct);
    public Task GuardarFotoAsync(int id, string referencia, CancellationToken ct)
        => sp.EjecutarAsync("seg.sp_GuardarFotoPerfil", new { IdUsuario = id, RutaArchivo = referencia }, ct);
    public Task<bool> EstaInicializadoAsync(CancellationToken ct)
        => sp.ConsultarUnoAsync<bool>("seg.sp_EstadoAprovisionamiento", ct: ct);
    public Task<bool> RequiereTipoIdentificacionAsync(CancellationToken ct)
        => sp.ConsultarUnoAsync<bool>("seg.sp_RequisitosAprovisionamiento", ct: ct);
    public async Task<ResultadoAprovisionamiento> AprovisionarAsync(SolicitudAprovisionarJefe datos, string hash, CancellationToken ct)
        => await sp.ConsultarUnoAsync<ResultadoAprovisionamiento>("seg.sp_AprovisionarJefe", new
        {
            datos.NombreUsuario, PasswordHash = hash,
            datos.Persona.Nombre, datos.Persona.Apellidos, datos.Persona.Correo,
            datos.Persona.TipoIdentificacion, datos.Persona.Identificacion, datos.Persona.Telefono,
            datos.Empleado.IdPuesto, datos.Empleado.TipoSalario, datos.Empleado.MontoSalario, datos.Empleado.FechaIngreso
        }, ct) ?? throw new InvalidOperationException("El aprovisionamiento no devolvió resultado.");
}
