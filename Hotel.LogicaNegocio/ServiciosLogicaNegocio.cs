using Hotel.LogicaNegocio.Aprobaciones;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Configuracion;
using Hotel.LogicaNegocio.Cotizaciones;
using Hotel.LogicaNegocio.Correo;
using Hotel.LogicaNegocio.Facturacion;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Parqueo;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Recepcion;
using Hotel.LogicaNegocio.Reportes;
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
        services.AddScoped<ServicioCocina>();
        services.AddScoped<ServicioPlanilla>();
        services.AddScoped<ServicioReportes>();
        services.AddScoped<ServicioCorreos>();
        // Migración 012
        services.AddScoped<ServicioParqueo>();
        services.AddScoped<ServicioEstadiaCliente>(); // 019: llave digital y vehículo del huésped
        services.AddScoped<ServicioLimpieza>();
        services.AddScoped<ServicioMantenimiento>();
        services.AddScoped<ServicioCocteleria>();
        services.AddScoped<ServicioAprobaciones>();
        services.AddScoped<ServicioConfiguracion>();
        services.AddScoped<ServicioCotizaciones>();
        services.AddScoped<Hotel.LogicaNegocio.Notificaciones.ServicioNotificaciones>();
        return services;
    }
}
