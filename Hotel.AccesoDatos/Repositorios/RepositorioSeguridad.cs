using System.Data;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//rol_api tiene DENY sobre todo el esquema seg: TODO pasa por procedimientos seg.* (solo dbo.Parametro se lee con EF)
public sealed class RepositorioSeguridad(HotelDbContext db, EjecutorSp sp) : IRepositorioSeguridad
{
    //Login y sesión

    public Task<UsuarioLogin?> ObtenerUsuarioLoginAsync(string login, CancellationToken ct) =>
        sp.ConsultarUnoAsync<UsuarioLogin>("seg.sp_ObtenerUsuarioLogin", new { Login = login }, ct);

    //seg.sp_ObtenerUsuario reutiliza sp_ObtenerUsuarioLogin: AccesoSistema/AccesoApp se calculan en un solo lugar
    public Task<UsuarioLogin?> ObtenerUsuarioPorIdAsync(int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<UsuarioLogin>("seg.sp_ObtenerUsuario", new { IdUsuario = idUsuario }, ct);

    public async Task<ResultadoIntento> RegistrarIntentoAsync(string login, bool exitoso, string origen, string? ip,
                                                             string? dispositivo, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<ResultadoIntento>("seg.sp_RegistrarIntentoLogin",
            new { Login = login, Exitoso = exitoso, Origen = origen, Ip = ip, Dispositivo = dispositivo }, ct)
        ?? new ResultadoIntento();

    public Task<IReadOnlyList<PermisoModulo>> ObtenerPermisosAsync(int idUsuario, CancellationToken ct) =>
        sp.ConsultarAsync<PermisoModulo>("seg.sp_ObtenerPermisos", new { IdUsuario = idUsuario }, ct);

    public Task<DateTime> GuardarRefreshTokenAsync(int idUsuario, byte[] tokenHash, string? ip, string? dispositivo,
                                                   CancellationToken ct) =>
        sp.ConsultarUnoAsync<DateTime>("seg.sp_GuardarRefreshToken",
            new { IdUsuario = idUsuario, TokenHash = tokenHash, Ip = ip, Dispositivo = dispositivo }, ct);

    //Token inválido, reutilizado o vencido: el SP lanza 50110-50112 y la API responde 401
    public async Task<TokenRotado> RotarRefreshTokenAsync(byte[] hashActual, byte[] hashNuevo, string? ip, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<TokenRotado>("seg.sp_RotarRefreshToken",
            new { TokenHashActual = hashActual, TokenHashNuevo = hashNuevo, Ip = ip }, ct)
        ?? throw new InvalidOperationException("seg.sp_RotarRefreshToken no devolvió el usuario.");

    public Task CerrarSesionAsync(int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_CerrarSesion", new { IdUsuario = idUsuario }, ct);

    public Task<EstadoSesion?> ObtenerEstadoSesionAsync(int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<EstadoSesion>("seg.sp_ObtenerEstadoSesion", new { IdUsuario = idUsuario }, ct);

    public Task<decimal?> ObtenerParametroAsync(string clave, CancellationToken ct) =>
        db.Parametro.AsNoTracking()
            .Where(p => p.Clave == clave)
            .Select(p => (decimal?)p.Valor)
            .FirstOrDefaultAsync(ct);

    //Contraseña

    public async Task<string?> ObtenerPasswordHashAsync(int idUsuario, CancellationToken ct) =>
        await ObtenerUsuarioPorIdAsync(idUsuario, ct) is { Activo: true } usuario ? usuario.PasswordHash : null;

    //El trigger de seg.Usuario renueva el sello y revoca los refresh tokens
    public Task CambiarPasswordAsync(int idUsuario, string passwordHash, CancellationToken ct, string? hashEsperado = null) =>
        hashEsperado is null
            ? sp.EjecutarAsync("seg.sp_CambiarPassword", new { IdUsuario = idUsuario, PasswordHash = passwordHash }, ct)
            : sp.EjecutarAsync("seg.sp_CambiarPasswordVerificado", new { IdUsuario = idUsuario, PasswordHash = passwordHash, HashEsperado = hashEsperado }, ct);

    //No avisa si el login existe: con uno desconocido, inactivo o con demasiadas solicitudes el SP no hace nada
    public Task SolicitarRecuperacionAsync(string login, byte[] tokenHash, string enlace, string? ip, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_SolicitarRecuperacion", new { Login = login, TokenHash = tokenHash, Enlace = enlace, Ip = ip }, ct);

    //Token vencido, usado o inexistente: 50114 (400)
    public Task RestablecerPasswordAsync(byte[] tokenHash, string passwordHash, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_RestablecerPassword", new { TokenHash = tokenHash, PasswordHash = passwordHash }, ct);

    //Altas

    public async Task<int> RegistrarClienteAsync(DatosPersona persona, string nombreUsuario, string passwordHash,
                                                 CancellationToken ct)
    {
        var parametros = ParametrosSp.Persona(persona);
        parametros.Add("NombreUsuario", nombreUsuario);
        parametros.Add("PasswordHash", passwordHash);
        parametros.Add("IdCliente", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("res.sp_RegistrarCliente", parametros, ct);
        return parametros.Get<int>("IdCliente");
    }

    public async Task<bool> ExisteAdministradorAsync(CancellationToken ct) =>
        await sp.ConsultarUnoAsync<bool>("seg.sp_HayAdministrador", null, ct);

    //Empleado + usuario ADMIN en una sola transacción: si falla el usuario, no queda un empleado suelto
    public async Task<int> InicializarAdministradorAsync(DatosPersona persona, DatosEmpleado empleado, string nombreUsuario,
                                                         string passwordHash, CancellationToken ct)
    {
        await using var transaccion = await db.Database.BeginTransactionAsync(ct);

        var parametros = ParametrosSp.Persona(persona);
        parametros.Add("IdPuesto", empleado.IdPuesto);
        parametros.Add("TipoSalario", empleado.TipoSalario);
        parametros.Add("MontoSalario", empleado.MontoSalario);
        parametros.Add("CuentaIBAN", empleado.CuentaIBAN);
        parametros.Add("FechaIngreso", empleado.FechaIngreso);
        parametros.Add("IdEmpleado", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("rh.sp_RegistrarEmpleado", parametros, ct);

        var idUsuario = await CrearUsuarioSpAsync(parametros.Get<int>("IdEmpleado"), nombreUsuario, passwordHash, "ADMIN", null, ct);
        await transaccion.CommitAsync(ct);
        return idUsuario;
    }

    //Usuario creado por un administrador: la contraseña es temporal, así que se marca DebeCambiarPassword
    public async Task<int> CrearUsuarioAsync(int idPersona, string nombreUsuario, string passwordHash, string codigoRol,
                                             int idUsuarioAdmin, CancellationToken ct)
    {
        await using var transaccion = await db.Database.BeginTransactionAsync(ct);
        var idUsuario = await CrearUsuarioSpAsync(idPersona, nombreUsuario, passwordHash, codigoRol, idUsuarioAdmin, ct);
        await sp.EjecutarAsync("seg.sp_ExigirCambioPassword", new { IdUsuarioAdmin = idUsuarioAdmin, IdUsuario = idUsuario }, ct);
        await transaccion.CommitAsync(ct);
        return idUsuario;
    }

    //Administración

    public async Task<bool> ExisteRolAsync(string codigoRol, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<bool>("seg.sp_ExisteRol", new { CodigoRol = codigoRol }, ct);

    public Task AsignarRolAsync(int idUsuarioAdmin, int idUsuario, string codigoRol, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_AsignarRol",
            new { IdUsuarioAdmin = idUsuarioAdmin, IdUsuario = idUsuario, CodigoRol = codigoRol }, ct);

    public Task QuitarRolAsync(int idUsuarioAdmin, int idUsuario, string codigoRol, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_QuitarRol",
            new { IdUsuarioAdmin = idUsuarioAdmin, IdUsuario = idUsuario, CodigoRol = codigoRol }, ct);

    //La BD exige SEGURIDAD:E, impide desactivarse a sí mismo (50109) y avisa si no existe (50113)
    public Task CambiarEstadoUsuarioAsync(int idUsuarioAdmin, int idUsuario, bool activo, CancellationToken ct) =>
        sp.EjecutarAsync("seg.sp_CambiarEstadoUsuario",
            new { IdUsuarioAdmin = idUsuarioAdmin, IdUsuario = idUsuario, Activo = activo }, ct);

    public async Task<List<UsuarioResumen>> ListarUsuariosAsync(int idUsuarioAdmin, CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaUsuario>("seg.sp_ListarUsuarios", new { IdUsuarioAdmin = idUsuarioAdmin }, ct))
        .Select(u => new UsuarioResumen(u.IdUsuario, u.NombreUsuario, u.NombreCompleto, u.Correo, u.Activo,
                                        u.DebeCambiarPassword, u.BloqueadoHasta, u.UltimoAcceso,
                                        u.Roles?.Split(',').ToList() ?? []))
        .ToList();

    //El SP devuelve una fila por rol y módulo: aquí se agrupa por rol
    public async Task<List<RolResumen>> ListarRolesAsync(int idUsuarioAdmin, CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaRolModulo>("seg.sp_ListarRoles", new { IdUsuarioAdmin = idUsuarioAdmin }, ct))
        .GroupBy(f => f.Codigo)
        .Select(g =>
        {
            var r = g.First();
            return new RolResumen(r.Codigo, r.Nombre, r.Ambito, r.Activo,
                g.Where(f => f.Modulo is not null)
                 .Select(f => new PermisoModulo(f.Modulo!, f.NombreModulo!, f.PuedeVer == true, f.PuedeCrear == true,
                                                f.PuedeEditar == true, f.PuedeAnular == true))
                 .ToList());
        })
        .ToList();

    //Apoyo

    private async Task<int> CrearUsuarioSpAsync(int idPersona, string nombreUsuario, string passwordHash, string codigoRol,
                                                int? idUsuarioAdmin, CancellationToken ct)
    {
        var parametros = new DynamicParameters(new
        {
            IdPersona = idPersona,
            NombreUsuario = nombreUsuario,
            PasswordHash = passwordHash,
            CodigoRol = codigoRol,
            IdUsuarioAdmin = idUsuarioAdmin
        });
        parametros.Add("IdUsuario", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("seg.sp_CrearUsuario", parametros, ct);
        return parametros.Get<int>("IdUsuario");
    }

    private sealed class FilaUsuario
    {
        public int IdUsuario { get; init; }
        public string NombreUsuario { get; init; } = "";
        public string NombreCompleto { get; init; } = "";
        public string Correo { get; init; } = "";
        public bool Activo { get; init; }
        public bool DebeCambiarPassword { get; init; }
        public DateTime? BloqueadoHasta { get; init; }
        public DateTime? UltimoAcceso { get; init; }
        public string? Roles { get; init; }
    }

    private sealed class FilaRolModulo
    {
        public string Codigo { get; init; } = "";
        public string Nombre { get; init; } = "";
        public string Ambito { get; init; } = "";
        public bool Activo { get; init; }
        public string? Modulo { get; init; }
        public string? NombreModulo { get; init; }
        public bool? PuedeVer { get; init; }
        public bool? PuedeCrear { get; init; }
        public bool? PuedeEditar { get; init; }
        public bool? PuedeAnular { get; init; }
    }
}
