using System.ComponentModel.DataAnnotations;
using System.Globalization;
using System.Text;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.Api.Seguridad;

public static class AprovisionamientoJefe
{
    public static async Task EjecutarAsync(IServiceProvider servicios, IConfiguration configuracion, bool desarrollo, bool interactivo = false)
    {
        using var scope = servicios.CreateScope();
        var repo = scope.ServiceProvider.GetRequiredService<IRepositorioPerfil>();
        if (await repo.EstaInicializadoAsync(CancellationToken.None))
        {
            Console.WriteLine("La cuenta inicial ya existe. No se recreó ni se restablecieron credenciales.");
            return;
        }

        var requiereTipo = await repo.RequiereTipoIdentificacionAsync(CancellationToken.None);
        var seccion = configuracion.GetSection("Aprovisionamiento:Jefe");
        string Campo(string clave, string etiqueta, bool secreto = false)
        {
            var valor = seccion[clave];
            if (!string.IsNullOrWhiteSpace(valor)) return valor;
            if (!interactivo || Console.IsInputRedirected)
                throw new InvalidOperationException($"Falta Aprovisionamiento:Jefe:{clave}. Configure el secreto o ejecute --aprovisionar-jefe --interactivo en su terminal.");
            Console.Write(etiqueta + ": ");
            return secreto ? LeerSecreto() : Console.ReadLine()?.Trim() ?? "";
        }

        var persona = new DatosPersonaInicial(
            requiereTipo ? Campo("Persona:TipoIdentificacion", "Tipo de identificación (CEDULA/DIMEX/PASAPORTE)") : null,
            Campo("Persona:Identificacion", "Identificación real"),
            Campo("Persona:Nombre", "Nombre real"),
            Campo("Persona:Apellidos", "Apellidos reales"),
            Campo("Persona:Correo", "Correo real"),
            seccion["Persona:Telefono"]);
        if (!int.TryParse(Campo("Empleado:IdPuesto", "Identificador del puesto activo"), out var puesto))
            throw new InvalidOperationException("El identificador de puesto debe ser un entero.");
        if (!decimal.TryParse(Campo("Empleado:MontoSalario", "Monto salarial real (punto decimal)"), NumberStyles.Number, CultureInfo.InvariantCulture, out var monto))
            throw new InvalidOperationException("El monto salarial no es válido.");
        if (!DateOnly.TryParseExact(Campo("Empleado:FechaIngreso", "Fecha de ingreso (AAAA-MM-DD)"), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var ingreso))
            throw new InvalidOperationException("La fecha de ingreso no es válida.");
        var empleado = new DatosEmpleado(puesto, Campo("Empleado:TipoSalario", "Tipo salarial (MENSUAL/POR_HORA)"), monto, ingreso, seccion["Empleado:CuentaIBAN"]);
        var datos = new SolicitudAprovisionarJefe(
            Campo("NombreUsuario", "Usuario inicial"),
            Campo("Password", "Contraseña inicial", secreto: true), persona, empleado);
        Validator.ValidateObject(datos, new ValidationContext(datos), true);
        Validator.ValidateObject(persona, new ValidationContext(persona), true);
        Validator.ValidateObject(empleado, new ValidationContext(empleado), true);
        if (!desarrollo) PoliticaPassword.Validar(datos.Password);
        var hash = scope.ServiceProvider.GetRequiredService<IHasherPassword>().Hashear(datos.Password);
        var resultado = await repo.AprovisionarAsync(datos, hash, CancellationToken.None);
        Console.WriteLine(resultado.Creado
            ? "Jefe General creado; debe cambiar la contraseña inicial."
            : "La cuenta ya estaba registrada. No se modificaron sus datos.");
    }

    private static string LeerSecreto()
    {
        var texto = new StringBuilder();
        while (true)
        {
            var tecla = Console.ReadKey(intercept: true);
            if (tecla.Key == ConsoleKey.Enter) break;
            if (tecla.Key == ConsoleKey.Backspace)
            {
                if (texto.Length > 0) texto.Length--;
            }
            else if (!char.IsControl(tecla.KeyChar)) texto.Append(tecla.KeyChar);
        }
        Console.WriteLine();
        return texto.ToString();
    }
}
