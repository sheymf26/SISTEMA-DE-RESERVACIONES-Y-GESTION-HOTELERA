using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.LogicaNegocio.Reservas;

//Clientes registrados en recepción (sin cuenta en la app) y sus datos de contacto
public sealed class ServicioClientes(IRepositorioClientes repo)
{
    public Task<List<ClienteDto>> BuscarAsync(string? texto, CancellationToken ct) => repo.BuscarAsync(texto?.Trim(), 30, ct);

    public async Task<ClienteDto> ObtenerAsync(int idCliente, CancellationToken ct) =>
        await repo.ObtenerAsync(idCliente, ct) ?? throw ClienteNoExiste();

    //res.sp_RegistrarCliente sin usuario: si la persona ya existía (por ejemplo, un empleado) se reutiliza
    public Task<int> RegistrarAsync(DatosPersona persona, CancellationToken ct) => repo.RegistrarAsync(persona, ct);

    public async Task ActualizarContactoAsync(int idCliente, DatosContacto datos, CancellationToken ct)
    {
        if (!await repo.ActualizarContactoAsync(idCliente, datos, ct)) throw ClienteNoExiste();
    }

    private static ExcepcionNegocio ClienteNoExiste() => new(TipoError.NoEncontrado, "El cliente no existe.");
}

//Catálogo de descuentos. No son acumulables; un descuento ya usado no cambia sus condiciones (trg_Descuento_Control)
public sealed class ServicioDescuentos(IRepositorioDescuentos repo)
{
    public Task<List<DescuentoDto>> ListarAsync(bool incluirInactivos, CancellationToken ct) => repo.ListarAsync(incluirInactivos, ct);

    public Task<int> CrearAsync(DatosDescuento datos, CancellationToken ct) => repo.CrearAsync(datos, ct);

    public async Task ActualizarAsync(int idDescuento, DatosDescuento datos, CancellationToken ct)
    {
        if (!await repo.ActualizarAsync(idDescuento, datos, ct)) throw DescuentoNoExiste();
    }

    public async Task CambiarEstadoAsync(int idDescuento, bool activo, CancellationToken ct)
    {
        if (!await repo.CambiarEstadoAsync(idDescuento, activo, ct)) throw DescuentoNoExiste();
    }

    public Task<List<PoliticaCancelacionDto>> ListarPoliticasAsync(CancellationToken ct) => repo.ListarPoliticasAsync(ct);

    private static ExcepcionNegocio DescuentoNoExiste() => new(TipoError.NoEncontrado, "El descuento no existe.");
}
