namespace Hotel.LogicaNegocio.Errores;

//Tipo de error que la API traduce a un código HTTP
public enum TipoError
{
    Validacion,          // 400
    NoAutorizado,        // 401
    Prohibido,           // 403
    NoEncontrado,        // 404
    Conflicto,           // 409
    Bloqueado,           // 423
    DemasiadosIntentos,  // 429
    AprobacionRequerida  // 409: se creó una solicitud para el Jefe General y el cambio queda pendiente
}

//Regla validada en C# (las de la BD llegan como SqlException); el mensaje se muestra tal cual al usuario
public sealed class ExcepcionNegocio(TipoError tipo, string mensaje) : Exception(mensaje)
{
    public TipoError Tipo { get; } = tipo;

    //Solicitud de aprobación creada (solo con AprobacionRequerida)
    public int? IdSolicitud { get; init; }

    public static ExcepcionNegocio PendienteDeAprobacion(int idSolicitud, string mensaje) =>
        new(TipoError.AprobacionRequerida, mensaje) { IdSolicitud = idSolicitud };
}
