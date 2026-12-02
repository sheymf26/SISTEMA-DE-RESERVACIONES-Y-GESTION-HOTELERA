using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Seguridad;

//Administración de usuarios y roles (módulo SEGURIDAD). Los SP vuelven a exigir el permiso con @IdUsuarioAdmin
public sealed class ServicioUsuarios(IRepositorioSeguridad repo, IHasherPassword hasher, IUsuarioActual usuarioActual, IRepositorioPerfil perfiles)
{
    private int IdAdmin => usuarioActual.IdUsuario
                           ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<List<UsuarioResumen>> ListarAsync(CancellationToken ct) => repo.ListarUsuariosAsync(IdAdmin, ct);

    public Task<List<RolResumen>> ListarRolesAsync(CancellationToken ct) => repo.ListarRolesAsync(IdAdmin, ct);

    public async Task<int> CrearAsync(SolicitudCrearUsuario solicitud, CancellationToken ct)
    {
        if (solicitud.CodigoRol == "JEFE" && !(await perfiles.RolesAsync(IdAdmin, ct)).Any(r => r.Codigo == "JEFE"))
            throw new ExcepcionNegocio(TipoError.Prohibido, "Solo un Jefe General puede autorizar ese rol.");
        PoliticaPassword.Validar(solicitud.PasswordTemporal);
        await ExigirRolAsync(solicitud.CodigoRol, ct);
        return await repo.CrearUsuarioAsync(solicitud.IdPersona, solicitud.NombreUsuario,
            hasher.Hashear(solicitud.PasswordTemporal), solicitud.CodigoRol, IdAdmin, ct);
    }

    public async Task AsignarRolAsync(int idUsuario, string codigoRol, CancellationToken ct)
    {
        await ExigirJerarquiaAsync(idUsuario, codigoRol, ct);
        await ExigirRolAsync(codigoRol, ct);
        await repo.AsignarRolAsync(IdAdmin, idUsuario, codigoRol, ct);
    }

    public async Task QuitarRolAsync(int idUsuario, string codigoRol, CancellationToken ct)
    {
        await ExigirJerarquiaAsync(idUsuario, codigoRol, ct);
        await repo.QuitarRolAsync(IdAdmin, idUsuario, codigoRol, ct);
    }

    //La BD impide desactivarse a sí mismo (50109) y avisa si el usuario no existe (50113).
    //Desactivar dispara el trigger de seg.Usuario: renueva el SecurityStamp y revoca sus sesiones
    public async Task CambiarEstadoAsync(int idUsuario, bool activo, CancellationToken ct)
    {
        await ExigirJerarquiaAsync(idUsuario, null, ct);
        await repo.CambiarEstadoUsuarioAsync(IdAdmin, idUsuario, activo, ct);
    }

    private async Task ExigirJerarquiaAsync(int objetivo, string? rol, CancellationToken ct)
    {
        if (rol != "JEFE" && !(await perfiles.RolesAsync(objetivo, ct)).Any(r => r.Codigo == "JEFE")) return;
        if (!(await perfiles.RolesAsync(IdAdmin, ct)).Any(r => r.Codigo == "JEFE"))
            throw new ExcepcionNegocio(TipoError.Prohibido, "Un Administrador no puede administrar una cuenta del Jefe General.");
    }

    //seg.sp_AsignarRol no avisa si el código no existe: se valida antes para no responder "éxito" sin hacer nada
    private async Task ExigirRolAsync(string codigoRol, CancellationToken ct)
    {
        if (!await repo.ExisteRolAsync(codigoRol, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, $"El rol {codigoRol} no existe o está inactivo.");
    }
}
