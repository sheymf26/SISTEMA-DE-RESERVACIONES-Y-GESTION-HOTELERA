using Hotel.LogicaNegocio.Validaciones;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Seguridad;

public sealed class ServicioPerfil(IRepositorioPerfil repo, IUsuarioActual usuario)
{
    private int Id => usuario.IdUsuario ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public async Task<RespuestaPerfil> ObtenerAsync(CancellationToken ct)
    {
        var perfil = await DatosAsync(ct);
        return new(perfil.IdUsuario, perfil.NombreUsuario, perfil.Nombre, perfil.Apellidos,
            perfil.Correo, perfil.Telefono, perfil.Activo, perfil.DebeCambiarPassword,
            await repo.RolesAsync(Id, ct), UrlFoto(perfil.RutaArchivo));
    }

    public async Task<RespuestaPerfil> EditarAsync(EditarPerfil datos, CancellationToken ct)
    {
        await repo.EditarAsync(Id, datos with
        {
            Nombre = DatosEntrada.Texto(datos.Nombre), Apellidos = DatosEntrada.Texto(datos.Apellidos),
            Correo = datos.Correo.Trim().ToLowerInvariant(), Telefono = DatosEntrada.Telefono(datos.Telefono)
        }, ct);
        return await ObtenerAsync(ct);
    }

    public async Task<RespuestaPerfil> CambiarNombreAsync(CambiarNombreUsuario datos, CancellationToken ct)
    {
        await repo.CambiarNombreAsync(Id, datos.NombreUsuario, ct);
        return await ObtenerAsync(ct);
    }

    public async Task<RespuestaPerfil> GuardarFotoAsync(string referencia, CancellationToken ct)
    {
        await repo.GuardarFotoAsync(Id, referencia, ct);
        return await ObtenerAsync(ct);
    }

    public async Task<string> ArchivoAsync(CancellationToken ct)
        => (await DatosAsync(ct)).RutaArchivo
            ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "Todavía no hay fotografía de perfil.");

    private async Task<PerfilUsuario> DatosAsync(CancellationToken ct)
        => await repo.ObtenerAsync(Id, ct)
            ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "No se encontró su perfil.");

    public static string? UrlFoto(string? referencia)
        => referencia is null ? null : $"/api/perfil/foto?v={Uri.EscapeDataString(referencia)}";
}
