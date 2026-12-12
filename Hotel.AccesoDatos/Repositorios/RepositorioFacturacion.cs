using System.Data;
using System.Text.Json;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Facturacion;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Cumple rol_api: emite, anula y registra Hacienda solo con fac.sp_*; lee fac/res/dbo por EF.
//Ojo: el scaffold dejó Reserva.Factura como 1 a 1 (por el índice filtrado UX_Factura_ReservaVigente),
//pero una reservación puede tener varios comprobantes: siempre se consulta desde db.Factura
public sealed partial class RepositorioFacturacion(HotelDbContext db, EjecutorSp sp) : IRepositorioFacturacion
{
    public async Task<PaginaFacturas> ListarAsync(FiltroFacturas f, CancellationToken ct)
    {
        var consulta = db.Factura.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(f.TipoDocumento))
        {
            var tipo = f.TipoDocumento.Trim().ToUpperInvariant();
            consulta = consulta.Where(x => x.TipoDocumento == tipo);
        }
        if (!string.IsNullOrWhiteSpace(f.Estado))
        {
            var estado = f.Estado.Trim().ToUpperInvariant();
            consulta = consulta.Where(x => x.Estado == estado);
        }
        if (!string.IsNullOrWhiteSpace(f.EstadoHacienda))
        {
            var estado = f.EstadoHacienda.Trim().ToUpperInvariant();
            consulta = consulta.Where(x => x.EstadoHacienda == estado);
        }
        if (f.Desde is { } desde)
        {
            var inicio = desde.ToDateTime(TimeOnly.MinValue);
            consulta = consulta.Where(x => x.FechaEmision >= inicio);
        }
        if (f.Hasta is { } hasta)
        {
            var fin = hasta.AddDays(1).ToDateTime(TimeOnly.MinValue);
            consulta = consulta.Where(x => x.FechaEmision < fin);
        }
        if (f.IdReserva is { } idReserva) consulta = consulta.Where(x => x.IdReserva == idReserva);
        if (f.IdCliente is { } idCliente) consulta = consulta.Where(x => x.IdCliente == idCliente);
        if (!string.IsNullOrWhiteSpace(f.Texto))
        {
            var texto = f.Texto.Trim();
            consulta = consulta.Where(x =>
                x.Consecutivo.Contains(texto) || x.Clave.Contains(texto) || x.NumeroFactura!.Contains(texto)
                || x.IdReservaNavigation.CodigoReserva!.Contains(texto)
                || x.ReceptorNombre.Contains(texto) || x.ReceptorIdentificacion.Contains(texto));
        }

        var total = await consulta.CountAsync(ct);
        var items = await consulta
            .OrderByDescending(x => x.FechaEmision).ThenByDescending(x => x.IdFactura)
            .Skip((f.Pagina - 1) * f.Tamano).Take(f.Tamano)
            .Select(x => new FacturaResumen(
                x.IdFactura, x.NumeroFactura!, x.TipoDocumento, x.Consecutivo, x.Clave, x.TipoFactura,
                x.IdReserva, x.IdReservaNavigation.CodigoReserva!, x.IdCliente, x.ReceptorNombre, x.ReceptorIdentificacion,
                x.FechaEmision, x.Total, x.Estado, x.EstadoHacienda))
            .ToListAsync(ct);
        if (items.Count > 0)
        {
            var modos = (await sp.ConsultarAsync<ModalidadFactura>("fac.sp_ModalidadesFacturas",
                new { IdsJson = JsonSerializer.Serialize(items.Select(i => i.IdFactura)) }, ct)).ToDictionary(x => x.IdFactura);
            items = items.Select(i => modos.TryGetValue(i.IdFactura, out var m)
                ? i with { Modalidad = m.Modalidad, IdentificadorPublico = m.IdentificadorPublico } : i).ToList();
        }
        return new PaginaFacturas(total, f.Pagina, f.Tamano, items);
    }

    public Task<FacturaDto?> ObtenerAsync(int idFactura, CancellationToken ct) =>
        db.Factura.AsNoTracking().AsSplitQuery()
            .Where(x => x.IdFactura == idFactura)
            .Select(x => new FacturaDto(
                x.IdFactura, x.NumeroFactura!, x.TipoDocumento, x.Consecutivo, x.Clave, x.CodigoActividad,
                x.TipoFactura, x.CondicionVenta, x.MedioPago, x.Moneda,
                x.IdReserva, x.IdReservaNavigation.CodigoReserva!, x.IdCliente,
                x.ReceptorNombre, x.ReceptorTipoId, x.ReceptorIdentificacion, x.ReceptorCorreo,
                x.FechaEmision, x.Subtotal, x.Descuento, x.Impuesto, x.Total, x.Estado,
                x.IdFacturaReferenciaNavigation == null ? null : new ComprobanteReferencia(
                    x.IdFacturaReferenciaNavigation.IdFactura, x.IdFacturaReferenciaNavigation.NumeroFactura!,
                    x.IdFacturaReferenciaNavigation.TipoDocumento, x.IdFacturaReferenciaNavigation.Consecutivo),
                x.RazonReferencia,
                x.InverseIdFacturaReferenciaNavigation == null ? null : new ComprobanteReferencia(
                    x.InverseIdFacturaReferenciaNavigation.IdFactura, x.InverseIdFacturaReferenciaNavigation.NumeroFactura!,
                    x.InverseIdFacturaReferenciaNavigation.TipoDocumento, x.InverseIdFacturaReferenciaNavigation.Consecutivo),
                x.MotivoAnulacion, x.FechaAnulacion,
                x.EstadoHacienda, x.MensajeHacienda, x.FechaEnvioHacienda, x.FechaRespuestaHacienda,
                x.XmlComprobante != null,
                x.FacturaDetalle.OrderBy(l => l.NumeroLinea).Select(l => new LineaFacturaDto(
                    l.NumeroLinea, l.TipoLinea, l.CodigoCabys, l.Descripcion, l.Cantidad, l.UnidadMedida,
                    l.PrecioUnitario, l.MontoTotal ?? 0, l.PorcentajeDescuento, l.MontoDescuento, l.NaturalezaDescuento,
                    l.SubTotal ?? 0, l.PorcentajeImpuesto, l.MontoImpuesto ?? 0, l.TotalLinea ?? 0)).ToList()))
            .FirstOrDefaultAsync(ct);

    public Task<int?> ObtenerClienteDeFacturaAsync(int idFactura, CancellationToken ct) =>
        db.Factura.AsNoTracking()
            .Where(x => x.IdFactura == idFactura)
            .Select(x => (int?)x.IdCliente)
            .FirstOrDefaultAsync(ct);

    public async Task<ArchivoXml?> ObtenerXmlAsync(int idFactura, bool respuesta, CancellationToken ct)
    {
        var fila = await db.Factura.AsNoTracking()
            .Where(x => x.IdFactura == idFactura)
            .Select(x => new { x.Clave, Xml = respuesta ? x.XmlRespuesta : x.XmlComprobante })
            .FirstOrDefaultAsync(ct);
        return fila?.Xml is null ? null : new ArchivoXml($"SIM-{fila.Clave.Trim()}{(respuesta ? "-respuesta" : "")}.xml", fila.Xml);
    }

    //Comprobantes (procedimientos)

    public async Task<int> GenerarFacturaEstadiaAsync(int idReserva, int idUsuario, CancellationToken ct)
    {
        var parametros = new DynamicParameters(new { IdReserva = idReserva, IdUsuario = idUsuario });
        parametros.Add("IdFactura", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("fac.sp_GenerarFacturaEstadia", parametros, ct);
        return parametros.Get<int>("IdFactura");
    }

    public Task<NotaCreditoEmitida?> AnularAsync(int idFactura, string motivo, int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<NotaCreditoEmitida>("fac.sp_AnularFactura",
            new { IdFactura = idFactura, Motivo = motivo, IdUsuario = idUsuario }, ct);

    //Hacienda

    //Primero los que quedaron a medias (ENVIADA) y luego los nuevos, del más viejo al más nuevo
    public async Task<List<int>> ListarPorEnviarAsync(int maximo, CancellationToken ct) =>
        (await sp.ConsultarAsync<int>("fac.sp_ListarSimulacionesPendientes", new { Maximo = maximo }, ct)).ToList();

    public async Task<ComprobanteHacienda?> ObtenerParaHaciendaAsync(int idFactura, CancellationToken ct)
    {
        var c = await db.Factura.AsNoTracking().AsSplitQuery()
            .Where(x => x.IdFactura == idFactura)
            .Select(x => new ComprobanteHacienda(
                x.IdFactura, x.TipoDocumento, x.Clave, x.Consecutivo, x.CodigoActividad, x.FechaEmision,
                x.CondicionVenta, x.MedioPago, x.Moneda, x.TipoCambio,
                x.ReceptorNombre, x.ReceptorTipoId, x.ReceptorIdentificacion, x.ReceptorCorreo,
                x.Subtotal, x.Descuento, x.Impuesto, x.Total, x.EstadoHacienda,
                x.IdFacturaReferenciaNavigation == null ? null : x.IdFacturaReferenciaNavigation.Clave,
                x.IdFacturaReferenciaNavigation == null ? null : x.IdFacturaReferenciaNavigation.TipoDocumento,
                x.IdFacturaReferenciaNavigation == null ? null : x.IdFacturaReferenciaNavigation.FechaEmision,
                x.RazonReferencia,
                x.FacturaDetalle.OrderBy(l => l.NumeroLinea).Select(l => new LineaFacturaDto(
                    l.NumeroLinea, l.TipoLinea, l.CodigoCabys, l.Descripcion, l.Cantidad, l.UnidadMedida,
                    l.PrecioUnitario, l.MontoTotal ?? 0, l.PorcentajeDescuento, l.MontoDescuento, l.NaturalezaDescuento,
                    l.SubTotal ?? 0, l.PorcentajeImpuesto, l.MontoImpuesto ?? 0, l.TotalLinea ?? 0)).ToList()))
            .FirstOrDefaultAsync(ct);
        if (c is null) return null;
        c = c with { DatosComprobante = await ObtenerDatosComprobanteAsync(idFactura, ct) };
        if (c.MedioPago is not null) return c;

        //Medio de pago de Hacienda: el método con el que más se pagó la reservación
        var idReserva = await db.Factura.Where(x => x.IdFactura == idFactura).Select(x => x.IdReserva).FirstAsync(ct);
        var metodo = await db.Pago.AsNoTracking()
            .Where(p => p.IdReserva == idReserva && !p.Anulado && p.TipoMovimiento != "REEMBOLSO")
            .GroupBy(p => p.Metodo)
            .OrderByDescending(g => g.Sum(p => p.Monto))
            .Select(g => g.Key)
            .FirstOrDefaultAsync(ct);
        return c with
        {
            MedioPago = metodo switch
            {
                "EFECTIVO" => "01",
                "TARJETA" => "02",
                "TRANSFERENCIA" => "04",
                "SINPE" => "06",
                _ => null
            }
        };
    }

    public Task RegistrarEstadoHaciendaAsync(int idFactura, string estado, byte[]? xmlComprobante, byte[]? xmlRespuesta,
                                             string? mensaje, string? medioPago, CancellationToken ct)
    {
        var parametros = new DynamicParameters(new { IdFactura = idFactura, EstadoHacienda = estado, Mensaje = mensaje, MedioPago = medioPago });
        //VARBINARY(MAX) explícito: Dapper mandaría byte[] como VARBINARY(8000) y un XML largo se cortaría
        parametros.Add("XmlComprobante", xmlComprobante, DbType.Binary, size: -1);
        parametros.Add("XmlRespuesta", xmlRespuesta, DbType.Binary, size: -1);
        return sp.EjecutarAsync("fac.sp_RegistrarEstadoHacienda", parametros, ct);
    }
}

internal sealed record ModalidadFactura(int IdFactura, string Modalidad, string IdentificadorPublico);
