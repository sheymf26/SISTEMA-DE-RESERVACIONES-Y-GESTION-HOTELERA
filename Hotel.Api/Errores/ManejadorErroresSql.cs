using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Hotel.AccesoDatos.Contexto;

namespace Hotel.Api.Errores;

//Traduce los errores de SQL Server a respuestas ProblemDetails (RFC 9457)
//Las reglas de negocio viven en la BD (THROW 50001-50999): su mensaje ya está en español y pensado
//para el usuario, así que se devuelve tal cual en "detail" y el número va en "codigo" para que el front decida
//Cualquier otra excepción no se maneja aquí y termina en un 500 genérico (sin filtrar detalles internos)

public sealed class ManejadorErroresSql(
    IProblemDetailsService problemDetails,
    IHostEnvironment entorno,
    ILogger<ManejadorErroresSql> log) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext http, Exception excepcion, CancellationToken ct)
    {
        var error = excepcion is BaseDatosNoConfiguradaException
            ? new ErrorTraducido(StatusCodes.Status503ServiceUnavailable, "SQL Server no disponible",
                "La conexión con SQL Server todavía no está configurada.", null)
            : excepcion is DbUpdateConcurrencyException
            ? new ErrorTraducido(StatusCodes.Status409Conflict, "Conflicto de concurrencia",
                                 "Otro usuario modificó este registro. Actualice la pantalla e intente de nuevo.", null)
            : BuscarSqlException(excepcion) is { } sql ? Traducir(sql) : null;

        if (error is null) return false;

        if (error.Status == StatusCodes.Status503ServiceUnavailable)
            log.LogWarning("SQL Server no disponible para atender la solicitud.");
        else if (error.Status >= 500)
            log.LogError(excepcion, "Error de base de datos no controlado");
        else
            log.LogInformation("Regla rechazada por la BD {Codigo}: {Detalle}", error.Codigo, error.Detalle);

        var detalle = new ProblemDetails { Status = error.Status, Title = error.Titulo, Detail = error.Detalle };
        if (error.Codigo is int codigo) detalle.Extensions["codigo"] = codigo;
        // En desarrollo se agrega el mensaje crudo de SQL para depurar (nombre de la restricción, etc.)
        if (entorno.IsDevelopment() && error.Codigo is < 50000 && BuscarSqlException(excepcion) is { } crudo)
            detalle.Extensions["sql"] = crudo.Message;

        http.Response.StatusCode = error.Status;
        return await problemDetails.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = http,
            ProblemDetails = detalle,
            Exception = excepcion
        });
    }

    private static SqlException? BuscarSqlException(Exception? ex)
    {
        for (; ex is not null; ex = ex.InnerException)
            if (ex is SqlException sql) return sql;
        return null;
    }

    private static ErrorTraducido? Traducir(SqlException sql)
    {
        //Un THROW dentro de un trigger o SP anidado puede venir acompañado de otros errores: se prioriza el de negocio
        var negocio = sql.Errors.Cast<SqlError>().FirstOrDefault(e => e.Number is >= 50000 and <= 50999);
        if (negocio is not null)
        {
            var (status, titulo) = negocio.Number switch
            {
                50100 or 50101                => (StatusCodes.Status403Forbidden, "Acceso denegado"),
                50401                        => (StatusCodes.Status404NotFound, "No encontrado"),
                50402                        => (StatusCodes.Status409Conflict, "Conflicto de operación"),
                50410                        => (StatusCodes.Status409Conflict, "Pedido atendido por otro empleado"),
                // 019: llave digital y vehículo del huésped
                50445                        => (StatusCodes.Status404NotFound, "No encontrado"),
                50440 or 50442 or 50443 or 50444 or 50447 or 50448 or 50449 => (StatusCodes.Status409Conflict, "Operación no permitida"),
                50420 or 50422 or 50423 or 50424 or 50425 or 50427 => (StatusCodes.Status409Conflict, "Operación de estadía no permitida"),
                50110 or 50111 or 50112       => (StatusCodes.Status401Unauthorized, "Sesión no válida"),
                50030 or 50081 or 50094 or 50113 or 50132 or 50143 or 50144 or 50177 => (StatusCodes.Status404NotFound, "No encontrado"),
                50142 or 50145                => (StatusCodes.Status409Conflict, "Conflicto"),
                // 012: registros inexistentes
                50200 or 50205 or 50220 or 50230 or 50257 or 50259 or 50260 or 50272 or 50280 or 50283 or 50290
                                              => (StatusCodes.Status404NotFound, "No encontrado"),
                // 012: ocupado, repetido, ya resuelto o pendiente de otro paso
                50201 or 50203 or 50204 or 50206 or 50223 or 50236 or 50238 or 50253 or 50261 or 50266 or 50267 or 50269 or 50278 or 50294
                                              => (StatusCodes.Status409Conflict, "Conflicto"),
                // 012: la operación requiere la aprobación del Jefe General
                50263 or 50264 or 50265 or 50268 or 50277
                                              => (StatusCodes.Status409Conflict, "Aprobación requerida"),
                50006 or 50082                => (StatusCodes.Status409Conflict, "Operación concurrente"),
                50303 or 50309 or 50311       => (StatusCodes.Status409Conflict, "Operación no permitida"),
                50322 or 50324 or 50326 or 50328 or 50329 => (StatusCodes.Status409Conflict, "Operación no permitida"),
                50306                        => (StatusCodes.Status403Forbidden, "Autorización del Jefe requerida"),
                50010 or 50011 or 50017 or 50018 => (StatusCodes.Status409Conflict, "Sin disponibilidad"),
                >= 50900                      => (StatusCodes.Status409Conflict, "Operación no permitida"),
                _                             => (StatusCodes.Status400BadRequest, "Regla de negocio")
            };
            return new ErrorTraducido(status, titulo, negocio.Message, negocio.Number);
        }

        //Si la restricción tiene un mensaje propio se usa ese; si no, uno genérico
        var mensajeRestriccion = MensajesRestricciones.Buscar(sql.Message);
        if (sql.Errors.Cast<SqlError>().Any(e => e.Class >= 20) ||
            sql.Number is -2 or 2 or 53 or 64 or 233 or 18456 or 4060 or 10060 or 10061 or 11001)
            return new(StatusCodes.Status503ServiceUnavailable, "SQL Server no disponible",
                "No se pudo conectar con SQL Server. Intente nuevamente más tarde.", null);
        return sql.Number switch
        {
            2627 or 2601 => new(StatusCodes.Status409Conflict, "Registro duplicado",
                                mensajeRestriccion ?? "Ya existe un registro con esos datos.", sql.Number),
            547          => new(StatusCodes.Status400BadRequest, "Datos inválidos",
                                mensajeRestriccion ?? "Los datos no cumplen una validación o hacen referencia a un registro inexistente.", sql.Number),
            1205         => new(StatusCodes.Status409Conflict, "Operación concurrente",
                                "El sistema estaba ocupado con otra operación. Intente de nuevo.", sql.Number),
            _ => null // fallas de conexión, timeouts, etc.: 500
        };
    }

    private sealed record ErrorTraducido(int Status, string Titulo, string Detalle, int? Codigo);
}
