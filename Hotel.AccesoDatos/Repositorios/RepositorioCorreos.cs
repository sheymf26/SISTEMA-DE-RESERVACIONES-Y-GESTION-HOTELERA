using Hotel.AccesoDatos.Contexto;
using Hotel.LogicaNegocio.Correo;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//rol_api tiene SELECT y UPDATE sobre dbo.ColaCorreo (los correos los encola la BD, nunca el API)
public sealed class RepositorioCorreos(HotelDbContext db) : IRepositorioCorreos
{
    public Task<List<CorreoPendiente>> ListarPendientesAsync(int maximo, CancellationToken ct) =>
        db.ColaCorreo.AsNoTracking()
            .Where(c => c.Estado == "PENDIENTE")
            .OrderBy(c => c.IdCorreo)
            .Take(maximo)
            .Select(c => new CorreoPendiente(c.IdCorreo, c.Destinatario, c.Asunto, c.Cuerpo, c.Tipo, c.Intentos))
            .ToListAsync(ct);

    public async Task<int> ObtenerMaxIntentosAsync(CancellationToken ct)
    {
        var valor = await db.Parametro.AsNoTracking()
            .Where(p => p.Clave == "MAX_INTENTOS_CORREO")
            .Select(p => (decimal?)p.Valor)
            .FirstOrDefaultAsync(ct);
        return valor is { } v ? Math.Clamp((int)v, 1, 10) : 5;
    }

    public Task MarcarEnviadoAsync(long idCorreo, string? cuerpoReemplazo, CancellationToken ct) =>
        db.ColaCorreo.Where(c => c.IdCorreo == idCorreo)
            .ExecuteUpdateAsync(s => s
                .SetProperty(c => c.Estado, "ENVIADO")
                .SetProperty(c => c.FechaEnvio, DateTime.Now)
                .SetProperty(c => c.Intentos, c => (byte)(c.Intentos + 1))
                .SetProperty(c => c.UltimoError, (string?)null)
                .SetProperty(c => c.Cuerpo, c => cuerpoReemplazo ?? c.Cuerpo), ct);

    //Sigue PENDIENTE (se reintenta en la siguiente vuelta) hasta agotar los intentos
    public Task MarcarErrorAsync(long idCorreo, string error, int maxIntentos, CancellationToken ct)
    {
        var mensaje = error.Length > 500 ? error[..500] : error;
        return db.ColaCorreo.Where(c => c.IdCorreo == idCorreo)
            .ExecuteUpdateAsync(s => s
                .SetProperty(c => c.Intentos, c => (byte)(c.Intentos + 1))
                .SetProperty(c => c.UltimoError, mensaje)
                .SetProperty(c => c.Estado, c => c.Intentos + 1 >= maxIntentos ? "ERROR" : "PENDIENTE"), ct);
    }
}
