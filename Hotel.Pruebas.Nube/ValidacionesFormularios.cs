using System.Globalization;
using Hotel.LogicaNegocio.Validaciones;
using Hotel.LogicaNegocio.Seguridad;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Cotizaciones;
using Hotel.LogicaNegocio.Configuracion;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;

// Contratos reales mediante MVC; no abre conexiones SQL ni modifica datos.
internal static class ValidacionesFormularios
{
    public static int Ejecutar()
    {
        var services = new ServiceCollection(); services.AddLogging(); services.AddMvcCore().AddDataAnnotations();
        using var provider = services.BuildServiceProvider();
        var count = 0;
        void Check(bool yes, string label) { if (!yes) throw new InvalidOperationException(label); count++; Console.WriteLine("OK: " + label); }
        void Validate(object data, bool expected, string label, string? fragment = null)
        {
            var context = new ActionContext(new DefaultHttpContext { RequestServices = provider }, new RouteData(), new ActionDescriptor());
            provider.GetRequiredService<IObjectModelValidator>().Validate(context, null, "", data);
            Check(context.ModelState.IsValid == expected && (fragment is null || context.ModelState.Values.SelectMany(v => v.Errors).Any(e => e.ErrorMessage.Contains(fragment))), label);
        }
        var person = new DatosPersona("CEDULA", "8-1234-5678", "María José", "O’Connor", "persona@example.invalid", "+506 (2222)-3333");
        Validate(person, true, "MVC admite nombres Unicode, prefijo 8 y documentos/contactos normalizables");
        foreach (var name in new[] { "Ana123", "---", "<script>" }) Validate(person with { Nombre = name }, false, "MVC rechaza nombre personal inválido antes de SQL");
        Validate(person with { Nombre = "李", Apellidos = "Jean-Luc" }, true, "MVC conserva nombres extranjeros y guiones");
        Validate(person with { Identificacion = "12345678" }, false, "MVC rechaza cédula incompleta");
        Validate(person with { Identificacion = "012345678" }, false, "MVC rechaza cédula con cero inicial");
        Validate(person with { TipoIdentificacion = "DIMEX", Identificacion = "12345678901" }, true, "MVC admite DIMEX de once dígitos");
        Validate(person with { TipoIdentificacion = "DIMEX", Identificacion = "123456789012" }, true, "MVC admite DIMEX de doce dígitos");
        Validate(person with { TipoIdentificacion = "DIMEX", Identificacion = "02345678901" }, false, "MVC rechaza DIMEX con cero inicial");
        Validate(person with { TipoIdentificacion = "PASAPORTE", Identificacion = "ab-12345" }, true, "MVC admite pasaporte compatible sin exigir cédula nacional");
        Validate(person with { TipoIdentificacion = "PENDIENTE" }, false, "Un registro nuevo no puede apropiarse de la excepción histórica del Jefe");
        foreach (var email in new[] { "a@@b.cr", "a@b", "a..b@hotel.cr", "a b@hotel.cr" }) Validate(person with { Correo = email }, false, "MVC rechaza correo incorrecto");
        Validate(person with { Telefono = "123" }, false, "MVC rechaza teléfono incompleto");
        Validate(person with { Telefono = "+44 20 1234 5678" }, true, "MVC permite código de país internacional");
        Validate(new DatosContacto("Nombre123", "Apellidos", "a@example.invalid"), false, "Editar contacto también valida nombre personal");
        Validate(new EditarPerfil("Ana", "Li", "a@example.invalid", "22223333 ext1"), false, "Editar perfil no permite extensiones arbitrarias en teléfono");
        Validate(new DatosHuesped("Ana Li"), true, "El huésped puede omitir identificación según el contrato existente");
        Validate(new DatosHuesped("Ana Li", "CEDULA", "123"), false, "La identificación opcional del huésped se valida si se proporciona");
        Validate(new DatosHuesped("Huésped 123"), false, "El nombre del huésped no admite números");
        var ingreso = new DateOnly(2026, 12, 11);
        Validate(new SolicitudReserva(ingreso, ingreso, [new(null, 1, 1)]), false, "MVC rechaza una estadía de cero noches");
        Validate(new SolicitudReserva(default, ingreso, [new(null, 1, 1)]), false, "MVC rechaza una fecha de entrada omitida");
        Validate(new SolicitudReserva(ingreso, ingreso.AddDays(1), [new(null, 1, 1)]), true, "MVC conserva estadía válida de una noche");
        Validate(new FiltroDisponibilidad { FechaEntrada = ingreso, FechaSalida = ingreso.AddDays(-1) }, false, "Disponibilidad valida orden de fechas antes de consultar SQL");
        Validate(new SolicitudBloqueo(ingreso, ingreso, "Prueba"), true, "El bloqueo inclusivo admite un solo día");
        Validate(new SolicitudPlanilla("QUINCENAL", ingreso, ingreso.AddDays(-1), ingreso), false, "Planilla rechaza intervalo invertido");
        Validate(new SolicitudPlanilla("QUINCENAL", ingreso, ingreso.AddDays(1), ingreso), false, "Planilla no permite pagar antes del cierre del periodo");
        Validate(new DatosEmpleado(1, "MENSUAL", 100, default), false, "Empleado exige fecha de ingreso presente");
        foreach (var amount in new[] { -1m, 0m, 10_000_000_000m, 100.001m })
            Validate(new DatosLaborales(1, "MENSUAL", amount), false, "Salario exige monto positivo, acotado y con dos decimales");
        Validate(new AjusteLineaPlanilla(0, 0, 0), true, "Ajustes monetarios permiten cero");
        Validate(new AjusteLineaPlanilla(1.001m, 0, 0), false, "Ajuste de planilla no redondea silenciosamente decimales");
        Validate(new DatosProductoMenu(1, "Combo 2", null, 99999999999m, 5), false, "Precio excesivo informa límite numérico", "límite numérico");
        Validate(new DatosProductoMenu(1, "Combo 2", null, 1500m, 5), true, "Los nombres comerciales admiten números");
        Validate(new ItemPedido(1, 51), false, "Pedido limita cantidad por producto");
        var type = new DatosTipoHabitacion("Suite 2", 2, 4, 2, "QUEEN", 100m, 0m);
        Validate(type, true, "Tarifa adicional cero sigue permitida");
        Validate(type with { PrecioPersonaExtra = 1.001m }, false, "Tarifa adicional respeta precisión decimal");
        Validate(type with { CapacidadBase = 4, CapacidadMaxima = 2 }, false, "Capacidades contradictorias se rechazan antes de SQL");
        Validate(new DatosTemporada("Baja", "BAJA", ingreso, ingreso, 10m), false, "Temporada baja no acepta ajuste positivo");
        Validate(new DatosTemporada("Baja", "BAJA", ingreso, ingreso, -10m), true, "Temporada baja conserva ajuste negativo e intervalo inclusivo");
        var discount = new DatosDescuento("Promo 2", "PROMOCION", "PORCENTAJE", 100, "HOSPEDAJE");
        Validate(discount, true, "Descuento de 100 % conserva política existente");
        Validate(discount with { Valor = 101 }, false, "Promoción no admite porcentaje mayor a 100");
        Validate(discount with { UsosMaximos = 0 }, false, "Cero usos no se convierte silenciosamente en ilimitado");
        Validate(new DatosHotel("Hotel 2", "+506 2222-3333", "hotel@example.invalid"), true, "Contacto del hotel admite nombre comercial y teléfono normalizable");
        Validate(new DatosCotizacion(ingreso, ingreso.AddDays(-1), [new(1, 1, 1)], NombreCliente: "Empresa 2"), false, "Cotización rechaza intervalo invertido");
        Check(DatosEntrada.Texto("  Jose\u0301   李 ") == "José 李" && DatosEntrada.Identificacion(" 8-1234-5678 ") == "812345678" && DatosEntrada.Telefono("+506 (2222)-3333") == "+50622223333", "Normalización conserva Unicode e identificadores sin separadores");
        var culture = CultureInfo.CurrentCulture;
        try { CultureInfo.CurrentCulture = CultureInfo.GetCultureInfo("es-CR"); Validate(new DatosLaborales(1, "MENSUAL", 390000.25m), true, "El salario decimal no depende de separadores de la cultura del servidor"); }
        finally { CultureInfo.CurrentCulture = culture; }
        return count;
    }
}
