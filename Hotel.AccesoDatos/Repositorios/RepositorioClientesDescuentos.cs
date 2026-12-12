using Hotel.LogicaNegocio.Validaciones;
using System.Data;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

public sealed class RepositorioClientes(HotelDbContext db, EjecutorSp sp) : IRepositorioClientes
{
    private static readonly string[] EstadosVigentes = ["PENDIENTE", "CONFIRMADA", "CHECKIN"];

    public Task<List<ClienteDto>> BuscarAsync(string? texto, int maximo, CancellationToken ct)
    {
        var consulta = db.Cliente.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(texto))
            consulta = consulta.Where(c =>
                c.IdClienteNavigation.Identificacion.Contains(texto)
                || (c.IdClienteNavigation.Nombre + " " + c.IdClienteNavigation.Apellidos).Contains(texto)
                || c.IdClienteNavigation.Correo.Contains(texto));
        return Proyectar(consulta.OrderBy(c => c.IdClienteNavigation.Apellidos).ThenBy(c => c.IdClienteNavigation.Nombre))
            .Take(maximo)
            .ToListAsync(ct);
    }

    public Task<ClienteDto?> ObtenerAsync(int idCliente, CancellationToken ct) =>
        Proyectar(db.Cliente.AsNoTracking().Where(c => c.IdCliente == idCliente)).FirstOrDefaultAsync(ct);

    //Cliente de recepción: sin usuario de la app
    public async Task<int> RegistrarAsync(DatosPersona persona, CancellationToken ct)
    {
        var parametros = ParametrosSp.Persona(persona);
        parametros.Add("IdCliente", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("res.sp_RegistrarCliente", parametros, ct);
        return parametros.Get<int>("IdCliente");
    }

    //rol_api solo puede actualizar Nombre, Apellidos, Correo y Telefono de dbo.Persona
    public async Task<bool> ActualizarContactoAsync(int idCliente, DatosContacto d, CancellationToken ct)
    {
        d = d with { Nombre = DatosEntrada.Texto(d.Nombre), Apellidos = DatosEntrada.Texto(d.Apellidos), Telefono = DatosEntrada.Telefono(d.Telefono) };
        return
        await db.Persona
            .Where(p => p.IdPersona == idCliente && p.Cliente != null)
            .ExecuteUpdateAsync(s => s
                .SetProperty(p => p.Nombre, d.Nombre.Trim())
                .SetProperty(p => p.Apellidos, d.Apellidos.Trim())
                .SetProperty(p => p.Correo, d.Correo.Trim().ToLowerInvariant())
                .SetProperty(p => p.Telefono, string.IsNullOrWhiteSpace(d.Telefono) ? null : d.Telefono.Trim()), ct) > 0;
    }

    //Ordenar ANTES de llamar: EF no traduce un OrderBy sobre el DTO ya proyectado
    private static IQueryable<ClienteDto> Proyectar(IQueryable<Cliente> clientes) =>
        clientes.Select(c => new ClienteDto(
            c.IdCliente, c.IdClienteNavigation.TipoIdentificacion, c.IdClienteNavigation.Identificacion,
            c.IdClienteNavigation.Nombre, c.IdClienteNavigation.Apellidos, c.IdClienteNavigation.Correo,
            c.IdClienteNavigation.Telefono, c.EsFrecuente, c.EstadiasCompletadas, c.Activo, c.FechaRegistro,
            c.Reserva.Count(r => EstadosVigentes.Contains(r.Estado))));
}

//rol_api tiene INSERT/UPDATE directo en res.Descuento; trg_Descuento_Control protege los ya usados
public sealed class RepositorioDescuentos(HotelDbContext db) : IRepositorioDescuentos
{
    public Task<List<DescuentoDto>> ListarAsync(bool incluirInactivos, CancellationToken ct) =>
        db.Descuento.AsNoTracking()
            .Where(d => incluirInactivos || d.Activo)
            .OrderBy(d => d.Clase).ThenBy(d => d.Nombre)
            .Select(d => new DescuentoDto(
                d.IdDescuento, d.Codigo, d.Nombre, d.Clase, d.Tipo, d.Valor, d.AplicaA, d.FechaInicio, d.FechaFin,
                d.IdTemporada, d.IdTemporadaNavigation == null ? null : d.IdTemporadaNavigation.Nombre,
                d.MinNoches, d.UsosMaximos,
                d.Reserva.Count(r => r.Estado != "CANCELADA" && r.Estado != "EXPIRADA"),
                d.Activo))
            .ToListAsync(ct);

    public async Task<int> CrearAsync(DatosDescuento d, CancellationToken ct)
    {
        var descuento = new Descuento { Activo = true };
        Copiar(d, descuento);
        db.Descuento.Add(descuento);
        await db.SaveChangesAsync(ct);
        return descuento.IdDescuento;
    }

    public async Task<bool> ActualizarAsync(int idDescuento, DatosDescuento d, CancellationToken ct)
    {
        var descuento = await db.Descuento.FindAsync([idDescuento], ct);
        if (descuento is null) return false;
        Copiar(d, descuento);
        await db.SaveChangesAsync(ct);
        return true;
    }

    public async Task<bool> CambiarEstadoAsync(int idDescuento, bool activo, CancellationToken ct) =>
        await db.Descuento.Where(d => d.IdDescuento == idDescuento)
            .ExecuteUpdateAsync(s => s.SetProperty(d => d.Activo, activo), ct) > 0;

    public Task<List<PoliticaCancelacionDto>> ListarPoliticasAsync(CancellationToken ct) =>
        db.PoliticaCancelacion.AsNoTracking()
            .Where(p => p.Activa)
            .OrderByDescending(p => p.HorasMinimas)
            .Select(p => new PoliticaCancelacionDto(p.Nombre, p.HorasMinimas, p.PorcentajePenalizacion))
            .ToListAsync(ct);

    private static void Copiar(DatosDescuento d, Descuento x)
    {
        x.Codigo = string.IsNullOrWhiteSpace(d.Codigo) ? null : d.Codigo.Trim().ToUpperInvariant();
        x.Nombre = d.Nombre.Trim();
        x.Clase = d.Clase;
        x.Tipo = d.Tipo;
        x.Valor = d.Valor;
        x.AplicaA = d.AplicaA;
        x.FechaInicio = d.FechaInicio;
        x.FechaFin = d.FechaFin;
        x.IdTemporada = d.IdTemporada;
        x.MinNoches = d.MinNoches;
        x.UsosMaximos = d.UsosMaximos;
    }
}
