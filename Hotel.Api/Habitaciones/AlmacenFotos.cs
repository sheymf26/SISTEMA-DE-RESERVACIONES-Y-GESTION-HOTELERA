using Hotel.LogicaNegocio.Errores;

namespace Hotel.Api.Habitaciones;

// Fuera de wwwroot: las fotografías se sirven exclusivamente por el controlador autorizado.
public sealed class AlmacenFotos(IWebHostEnvironment entorno, IConfiguration configuracion)
{
    public const long TamanoMaximo = 5 * 1024 * 1024;
    private string Directorio(bool perfil) => configuracion[perfil ? "FotografiasPerfil:Directorio" : "Fotografias:Directorio"]
        ?? Path.Combine(entorno.ContentRootPath, "App_Data", perfil ? "perfiles" : "habitaciones");

    //Logotipo del hotel (012): subcarpeta "hotel" dentro de la carpeta persistente de perfiles, salvo LogoHotel:Directorio
    private string DirectorioLogo => configuracion["LogoHotel:Directorio"] ?? Path.Combine(Directorio(true), "hotel");

    public Task<string> GuardarLogoAsync(IFormFile archivo, CancellationToken ct) => GuardarAsync(archivo, ct, perfil: true, logo: true);

    public string RutaLogo(string nombre) => Ruta(nombre, perfil: true, logo: true);

    public async Task<string> GuardarAsync(IFormFile archivo, CancellationToken ct, bool perfil = false, bool logo = false)
    {
        if (archivo.Length is <= 0 or > TamanoMaximo)
            throw new ExcepcionNegocio(TipoError.Validacion, "La fotografía debe pesar entre 1 byte y 5 MB.");
        var extension = Path.GetExtension(archivo.FileName).ToLowerInvariant();
        await using var entrada = archivo.OpenReadStream();
        var cabecera = new byte[12];
        var longitud = await entrada.ReadAtLeastAsync(cabecera, 12, throwOnEndOfStream: false, cancellationToken: ct);
        var valida = longitud == 12 && extension switch
        {
            ".jpg" or ".jpeg" => archivo.ContentType == "image/jpeg" && cabecera[0] == 0xff && cabecera[1] == 0xd8 && cabecera[2] == 0xff,
            ".png" => archivo.ContentType == "image/png" && cabecera.AsSpan(0, 8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }),
            ".webp" => archivo.ContentType == "image/webp" && cabecera.AsSpan(0, 4).SequenceEqual("RIFF"u8) && cabecera.AsSpan(8, 4).SequenceEqual("WEBP"u8),
            _ => false
        };
        if (!valida) throw new ExcepcionNegocio(TipoError.Validacion, "Seleccione un archivo JPG, PNG o WebP válido.");
        if (extension == ".jpeg") extension = ".jpg";
        var nombre = $"{Guid.NewGuid():N}{extension}";
        Directory.CreateDirectory(logo ? DirectorioLogo : Directorio(perfil));
        await using var salida = new FileStream(Ruta(nombre, perfil, logo), FileMode.CreateNew, FileAccess.Write, FileShare.None);
        await salida.WriteAsync(cabecera.AsMemory(0, longitud), ct);
        await entrada.CopyToAsync(salida, ct);
        return nombre;
    }

    public string Ruta(string nombre, bool perfil = false, bool logo = false)
    {
        var extension = Path.GetExtension(nombre);
        if (Path.GetFileName(nombre) != nombre || !Guid.TryParseExact(Path.GetFileNameWithoutExtension(nombre), "N", out _) ||
            extension is not (".jpg" or ".png" or ".webp"))
            throw new ExcepcionNegocio(TipoError.Validacion, "La referencia de la fotografía no es válida.");
        return Path.Combine(Path.GetFullPath(logo ? DirectorioLogo : Directorio(perfil)), nombre);
    }
}
