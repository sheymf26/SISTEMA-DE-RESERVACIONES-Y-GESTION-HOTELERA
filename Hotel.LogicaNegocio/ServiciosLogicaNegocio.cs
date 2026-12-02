using Hotel.LogicaNegocio.Facturacion;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Recepcion;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.Extensions.DependencyInjection;

namespace Hotel.LogicaNegocio;

public static class ServiciosLogicaNegocio
{
    public static IServiceCollection AddLogicaNegocio(this IServiceCollection services)
    {
        services.AddScoped<ServicioAutenticacion>();
        services.AddScoped<ServicioUsuarios>();
        services.AddScoped<ServicioPerfil>();
        services.AddScoped<ServicioCatalogoHabitaciones>();
        services.AddScoped<ServicioHabitaciones>();
        services.AddScoped<ServicioReservas>();
        services.AddScoped<ServicioClientes>();
        services.AddScoped<ServicioDescuentos>();
        services.AddScoped<ServicioRecepcion>();
        services.AddScoped<ServicioFacturacion>();
        services.AddScoped<ServicioHacienda>();
        return services;
    }
}
