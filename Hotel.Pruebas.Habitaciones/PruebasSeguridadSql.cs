using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Hotel.AccesoDatos;
using Hotel.AccesoDatos.Contexto;
using Hotel.Api.Controllers;
using Hotel.Api.Habitaciones;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

public static class PruebasSeguridadSql
{
    public static async Task EjecutarAsync()
    {
        var config = new ConfigurationBuilder().AddUserSecrets(typeof(AuthController).Assembly, optional: false).Build();
        var conexion = config.GetConnectionString("HotelDB") ?? throw new InvalidOperationException("Falta la conexión local.");
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddMemoryCache();
        services.AddAccesoDatos(conexion);
        services.AddLogicaNegocio();
        var actual = new UsuarioPrueba();
        services.AddSingleton<IUsuarioActual>(actual);
        services.AddSingleton<IHasherPassword, HasherPasswordIdentity>();
        services.AddSingleton(Options.Create(new OpcionesJwt
        {
            Emisor = "Hotel.Api", Audiencia = "Hotel.Clientes", Clave = config["Jwt:Clave"]!, MinutosVigencia = 15
        }));
        services.AddSingleton<IGeneradorTokens, GeneradorTokensJwt>();
        await using var provider = services.BuildServiceProvider();
        using var scope = provider.CreateScope();
        var repoPerfil = scope.ServiceProvider.GetRequiredService<IRepositorioPerfil>();
        if (await repoPerfil.EstaInicializadoAsync(default))
            throw new InvalidOperationException("La prueba transaccional no toca un Jefe existente. Ejecútela únicamente antes del aprovisionamiento real.");

        var db = scope.ServiceProvider.GetRequiredService<HotelDbContext>();
        var cuentasAntes = await db.Usuario.CountAsync();
        await using var tx = await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.Serializable);
        var pruebas = 0;
        var archivosTemporales = new List<string>();
        var suplantado = false;
        void Verificar(bool condicion, string mensaje)
        {
            if (!condicion) throw new InvalidOperationException(mensaje);
            pruebas++;
            Console.WriteLine("OK: " + mensaje);
        }
        try
        {
            var puesto = await db.Puesto.AsNoTracking().Where(p => p.Activo).Select(p => p.IdPuesto).FirstAsync();
            var identificador = Guid.NewGuid().ToString("N");
            var password = "P" + Convert.ToBase64String(RandomNumberGenerator.GetBytes(24)) + "9";
            var nueva = "N" + Convert.ToBase64String(RandomNumberGenerator.GetBytes(24)) + "9";
            var nombreInicial = "prueba_" + identificador[..12];
            var datos = new SolicitudAprovisionarJefe(nombreInicial, password,
                new DatosPersonaInicial("PASAPORTE", identificador[..12].ToUpperInvariant(), "Prueba transaccional", "Sin persistencia", identificador + "@example.invalid"),
                new DatosEmpleado(puesto, "MENSUAL", 1, DateOnly.FromDateTime(DateTime.Today)));
            var hasher = scope.ServiceProvider.GetRequiredService<IHasherPassword>();
            var creado = await repoPerfil.AprovisionarAsync(datos, hasher.Hashear(password), default);
            actual.IdUsuario = creado.IdUsuario;
            await db.Database.ExecuteSqlInterpolatedAsync($"EXEC sys.sp_set_session_context @key=N'IdUsuario',@value={creado.IdUsuario}");
            Verificar(creado.Creado, "Aprovisionamiento crea una cuenta dentro de la transacción de prueba");

            var auth = scope.ServiceProvider.GetRequiredService<ServicioAutenticacion>();
            var repo = scope.ServiceProvider.GetRequiredService<IRepositorioSeguridad>();
            var usuario = await repo.ObtenerUsuarioPorIdAsync(creado.IdUsuario, default);
            Verificar(usuario is { DebeCambiarPassword: true } && usuario.PasswordHash != password && hasher.Verificar(usuario.PasswordHash, password), "SQL conserva hash seguro y cambio obligatorio");
            var login = await auth.IniciarSesionAsync(new(nombreInicial, password, "WEB"), null, default);
            var parametrosJwt = new TokenValidationParameters
            {
                ValidIssuer = "Hotel.Api", ValidAudience = "Hotel.Clientes",
                IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(config["Jwt:Clave"]!)),
                ValidateIssuerSigningKey = true, ValidateLifetime = true,
                ValidAlgorithms = [SecurityAlgorithms.HmacSha256]
            };
            var validacionJwt = await new JsonWebTokenHandler().ValidateTokenAsync(login.AccessToken, parametrosJwt);
            Verificar(validacionJwt.IsValid, "El JWT emitido tiene firma, emisor, audiencia y vigencia válidos");
            Verificar(login.Usuario.Roles!.Any(r => r.Codigo == "JEFE") && login.Usuario.Permisos.Any(p => p.Modulo == "HABITACIONES" && p.PuedeEditar), "La autenticación real devuelve rol JEFE y permisos de habitaciones");
            var renovada = await auth.RefrescarAsync(login.RefreshToken, null, default);
            Verificar(renovada.RefreshToken != login.RefreshToken && renovada.RefreshExpira > DateTime.Now, "La renovación rota el refresh token y obtiene el vencimiento real de SQL");
            await RechazarAsync(() => auth.IniciarSesionAsync(new(nombreInicial, "Incorrecta", "WEB"), null, default));
            Verificar(true, "Una contraseña incorrecta se rechaza mediante el servicio y SQL");

            var requisito = new RequisitoPermiso(Modulos.Habitaciones, AccionPermiso.Editar);
            var principal = new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim("sub", creado.IdUsuario.ToString()), new Claim("password_pendiente", "true") }, "prueba"));
            var contexto = new AuthorizationHandlerContext(new[] { requisito }, principal, null);
            await new ManejadorPermiso(repo, scope.ServiceProvider.GetRequiredService<IMemoryCache>()).HandleAsync(contexto);
            Verificar(!contexto.HasSucceeded, "El servidor deniega permisos administrativos mientras exige cambiar contraseña");

            var perfil = scope.ServiceProvider.GetRequiredService<ServicioPerfil>();
            var cambiado = await perfil.CambiarNombreAsync(new("renombrado_" + identificador[..12]), default);
            Verificar(cambiado.IdUsuario == creado.IdUsuario && cambiado.Roles.Any(r => r.Codigo == "JEFE"), "Cambiar usuario conserva identificador y rol");
            Verificar(await repo.ObtenerUsuarioLoginAsync(nombreInicial, default) is null, "El nombre de usuario anterior deja de identificar la cuenta");
            await auth.IniciarSesionAsync(new(cambiado.NombreUsuario, password, "WEB"), null, default);
            var repetido = await repoPerfil.AprovisionarAsync(datos, hasher.Hashear(nueva), default);
            Verificar(!repetido.Creado && repetido.IdUsuario == creado.IdUsuario, "Reaprovisionar después del cambio de nombre no recrea ni restablece la cuenta");

            var editado = await perfil.EditarAsync(new("Nombre actualizado", "Apellido actualizado", identificador + "@example.invalid", "12345678"), default);
            Verificar(editado.Nombre == "Nombre actualizado" && editado.Apellidos == "Apellido actualizado", "La información personal se vuelve a leer desde SQL");
            var png = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2kAAAAASUVORK5CYII=");
            var entorno = new EntornoPrueba { ContentRootPath = Path.Combine(AppContext.BaseDirectory, "AssetsSqlPrueba") };
            var almacen = new AlmacenFotos(entorno, config);
            var archivo = new FormFile(new MemoryStream(png), 0, png.Length, "archivo", "perfil.png")
            {
                Headers = new HeaderDictionary(), ContentType = "image/png"
            };
            var referencia = await almacen.GuardarAsync(archivo, default, perfil: true);
            var rutaFoto = almacen.Ruta(referencia, perfil: true);
            archivosTemporales.Add(rutaFoto);
            await perfil.GuardarFotoAsync(referencia, default);
            Verificar((await perfil.ObtenerAsync(default)).FotoUrl!.Contains(referencia), "La referencia de foto queda asociada al identificador correcto");
            var almacenReabierto = new AlmacenFotos(entorno, config);
            Verificar(File.ReadAllBytes(almacenReabierto.Ruta(referencia, perfil: true)).SequenceEqual(png), "La foto permanece en disco al volver a abrir el almacenamiento del backend");

            var selloAntes = (await repo.ObtenerEstadoSesionAsync(creado.IdUsuario, default))!.SecurityStamp;
            await RechazarAsync(() => auth.CambiarPasswordAsync(creado.IdUsuario, new(password, nueva, "ConfirmacionDistinta"), default));
            Verificar((await repoPerfil.ObtenerAsync(creado.IdUsuario, default))!.DebeCambiarPassword, "Una confirmación incorrecta no cambia la contraseña ni la restricción");
            await auth.CambiarPasswordAsync(creado.IdUsuario, new(password, nueva, nueva), default);
            var estado = (await repo.ObtenerEstadoSesionAsync(creado.IdUsuario, default))!;
            Verificar(!(await repoPerfil.ObtenerAsync(creado.IdUsuario, default))!.DebeCambiarPassword && estado.SecurityStamp != selloAntes, "Cambiar contraseña elimina la restricción y rota el sello de las sesiones");
            Verificar(!await db.RefreshToken.AnyAsync(t => t.IdUsuario == creado.IdUsuario && t.FechaRevocacion == null), "El trigger revoca las sesiones anteriores");
            await RechazarAsync(() => auth.IniciarSesionAsync(new(cambiado.NombreUsuario, password, "WEB"), null, default));
            await auth.IniciarSesionAsync(new(cambiado.NombreUsuario, nueva, "WEB"), null, default);
            Verificar(true, "Solo la contraseña nueva permite iniciar sesión");
            var permisoNormal = new AuthorizationHandlerContext(new[] { requisito }, new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim("sub", creado.IdUsuario.ToString()) }, "prueba")), null);
            await new ManejadorPermiso(repo, scope.ServiceProvider.GetRequiredService<IMemoryCache>()).HandleAsync(permisoNormal);
            Verificar(permisoNormal.HasSucceeded, "Después del cambio el Jefe obtiene permisos reales");

            await db.Database.ExecuteSqlRawAsync("CREATE USER HotelIntegracionPrueba WITHOUT LOGIN; ALTER ROLE rol_api ADD MEMBER HotelIntegracionPrueba; EXECUTE AS USER='HotelIntegracionPrueba';");
            suplantado = true;
            Verificar((await repo.ObtenerEstadoSesionAsync(creado.IdUsuario, default)) is { Activo: true }
                && (await repoPerfil.ObtenerAsync(creado.IdUsuario, default))!.IdUsuario == creado.IdUsuario,
                "Los procedimientos de sesión y perfil funcionan con rol_api");
            var habitaciones = await scope.ServiceProvider.GetRequiredService<IRepositorioHabitaciones>().ListarGestionAsync(new(IdEdificio: 1, Piso: 3), default);
            Verificar(habitaciones.Total == 10 && habitaciones.Elementos.All(h => h.Piso == 3), "El repositorio EF consulta y filtra las habitaciones reales");
            var repoHabitaciones = scope.ServiceProvider.GetRequiredService<IRepositorioHabitaciones>();
            var habitacion = habitaciones.Elementos[0];
            var editada = await repoHabitaciones.EditarGestionAsync(habitacion.IdHabitacion,
                new(habitacion.Tipo.IdTipoHabitacion, habitacion.Activa, habitacion.Estado, habitacion.RowVersion,
                    habitacion.AmenidadesEspecificas.Select(a => a.IdAmenidad).ToArray()), creado.IdUsuario, default);
            Verificar(editada.RowVersion != habitacion.RowVersion, "La edición integrada utiliza los procedimientos y renueva ROWVERSION");
            var conFoto = await repoHabitaciones.AgregarFotoAsync(editada.IdHabitacion, editada.RowVersion, Guid.NewGuid().ToString("N") + ".png", true, creado.IdUsuario, default);
            var nuevaFoto = conFoto.Fotos.First(f => !editada.Fotos.Any(a => a.IdFoto == f.IdFoto));
            Verificar(conFoto.Fotos.Count == editada.Fotos.Count + 1, "La galería de habitaciones guarda referencias con autorización real");
            var sinFoto = await repoHabitaciones.CambiarFotoAsync(conFoto.IdHabitacion, nuevaFoto.IdFoto, conFoto.RowVersion, true, creado.IdUsuario, default);
            Verificar(sinFoto.Fotos.Count == editada.Fotos.Count, "La eliminación autorizada retira solamente la referencia solicitada");
        }
        finally
        {
            if (suplantado) await db.Database.ExecuteSqlRawAsync("REVERT;");
            await tx.RollbackAsync();
            foreach (var archivo in archivosTemporales)
                if (File.Exists(archivo)) File.Delete(archivo);
        }
        Verificar(await db.Usuario.CountAsync() == cuentasAntes, "La transacción de prueba se revierte sin conservar cuentas ni cambios personales");
        Console.WriteLine($"{pruebas} comprobaciones de seguridad con SQL Server aprobadas; ninguna cuenta de prueba quedó registrada.");
    }

    private static async Task RechazarAsync(Func<Task> accion)
    {
        try { await accion(); }
        catch (ExcepcionNegocio) { return; }
        throw new InvalidOperationException("Una credencial inválida fue aceptada.");
    }

    private sealed class UsuarioPrueba : IUsuarioActual
    {
        public int? IdUsuario { get; set; }
    }
}
