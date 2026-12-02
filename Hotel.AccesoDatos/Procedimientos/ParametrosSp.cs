using Dapper;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.AccesoDatos.Procedimientos;

//Parámetros que se repiten en varios procedimientos
internal static class ParametrosSp
{
    //Datos de dbo.Persona normalizados (los usan sp_RegistrarCliente y sp_RegistrarEmpleado)
    public static DynamicParameters Persona(DatosPersona p) => new(new
    {
        p.TipoIdentificacion,
        Identificacion = p.Identificacion.Trim().ToUpperInvariant(),
        Nombre = p.Nombre.Trim(),
        Apellidos = p.Apellidos.Trim(),
        Correo = p.Correo.Trim().ToLowerInvariant(),
        Telefono = string.IsNullOrWhiteSpace(p.Telefono) ? null : p.Telefono.Trim()
    });
}
