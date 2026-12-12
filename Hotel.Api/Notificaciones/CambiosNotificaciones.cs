using System.Collections.Concurrent;
using System.Threading.Channels;

namespace Hotel.Api.Notificaciones;

// Solo invalidaciones; nunca se difunden mensajes, usuarios, tokens ni datos del hotel.
// Cada lector conserva como máximo una señal pendiente, aunque se confirmen muchas operaciones.
public sealed class CambiosNotificaciones
{
    private readonly ConcurrentDictionary<Guid, (int Usuario, Channel<bool> Canal)> lectores = new();
    private readonly object limite = new();
    public sealed class LimiteConexionesException() : Exception("Límite de conexiones de avisos alcanzado.");
    public Suscripcion Suscribir(int usuario = 0)
    {
        var key = Guid.NewGuid();
        var canal = Channel.CreateBounded<bool>(new BoundedChannelOptions(1) { FullMode = BoundedChannelFullMode.DropOldest, SingleReader = true });
        lock (limite)
        {
            if (lectores.Count >= 64 || lectores.Values.Count(x => x.Usuario == usuario) >= 3) throw new LimiteConexionesException();
            lectores[key] = (usuario, canal);
        }
        return new Suscripcion(canal.Reader, () => { if (lectores.TryRemove(key, out var c)) c.Canal.Writer.TryComplete(); });
    }
    public void Avisar() { foreach (var c in lectores.Values) c.Canal.Writer.TryWrite(true); }
    public sealed class Suscripcion(ChannelReader<bool> lector, Action cerrar) : IDisposable
    {
        public ChannelReader<bool> Lector { get; } = lector;
        public void Dispose() => cerrar();
    }
}
