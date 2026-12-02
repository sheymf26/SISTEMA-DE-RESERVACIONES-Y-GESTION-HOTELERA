using System.Data.Common;
using Microsoft.EntityFrameworkCore.Diagnostics;

namespace Hotel.AccesoDatos.Contexto;

public sealed class BaseDatosNoConfiguradaException()
    : Exception("SQL Server todavía no está configurado.");

// Permite iniciar el proceso sin SQL, pero ninguna operación simula una conexión.
public sealed class ConexionConfiguradaInterceptor : DbConnectionInterceptor
{
    public override InterceptionResult ConnectionOpening(
        DbConnection connection, ConnectionEventData eventData, InterceptionResult result)
    {
        if (string.IsNullOrWhiteSpace(connection.ConnectionString))
            throw new BaseDatosNoConfiguradaException();
        return result;
    }

    public override ValueTask<InterceptionResult> ConnectionOpeningAsync(
        DbConnection connection, ConnectionEventData eventData, InterceptionResult result,
        CancellationToken cancellationToken = default)
        => ValueTask.FromResult(ConnectionOpening(connection, eventData, result));
}
