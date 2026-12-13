using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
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
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Hotel.AccesoDatos;

public static class ServiciosAccesoDatos
{
    public static IServiceCollection AddAccesoDatos(this IServiceCollection services, string? cadenaConexion)
    {
        services.AddScoped<SesionUsuarioInterceptor>();
        services.AddScoped<ConexionConfiguradaInterceptor>();
        services.AddDbContext<HotelDbContext>((sp, opciones) => opciones
            .UseSqlServer(cadenaConexion)
            .AddInterceptors(sp.GetRequiredService<ConexionConfiguradaInterceptor>(),
                sp.GetRequiredService<SesionUsuarioInterceptor>()));
        services.AddScoped<EjecutorSp>();
        services.AddScoped<IRepositorioSeguridad, RepositorioSeguridad>();
        services.AddScoped<IRepositorioPerfil, RepositorioPerfil>();
        services.AddScoped<IRepositorioCatalogoHabitaciones, RepositorioCatalogoHabitaciones>();
        services.AddScoped<IRepositorioHabitaciones, RepositorioHabitaciones>();
        services.AddScoped<IRepositorioReservas, RepositorioReservas>();
        services.AddScoped<IRepositorioClientes, RepositorioClientes>();
        services.AddScoped<IRepositorioDescuentos, RepositorioDescuentos>();
        services.AddScoped<IRepositorioRecepcion, RepositorioRecepcion>();
        services.AddScoped<IRepositorioFacturacion, RepositorioFacturacion>();
        services.AddScoped<IRepositorioCocina, RepositorioCocina>();
        services.AddScoped<IRepositorioPlanilla, RepositorioPlanilla>();
        services.AddScoped<IRepositorioReportes, RepositorioReportes>();
        services.AddScoped<IRepositorioCorreos, RepositorioCorreos>();
        // Migración 012
        services.AddScoped<IRepositorioParqueo, RepositorioParqueo>();
        services.AddScoped<IRepositorioEstadiaCliente, RepositorioEstadiaCliente>(); // 019
        services.AddScoped<IRepositorioLimpiezaMantenimiento, RepositorioLimpiezaMantenimiento>();
        services.AddScoped<IRepositorioCocteleria, RepositorioCocteleria>();
        services.AddScoped<IRepositorioAprobaciones, RepositorioAprobaciones>();
        services.AddScoped<IRepositorioConfiguracion, RepositorioConfiguracion>();
        services.AddScoped<IRepositorioCotizaciones, RepositorioCotizaciones>();
        services.AddScoped<Hotel.LogicaNegocio.Notificaciones.IRepositorioNotificaciones, RepositorioNotificaciones>();
        return services;
    }
}
