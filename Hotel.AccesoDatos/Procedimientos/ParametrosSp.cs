using Hotel.LogicaNegocio.Validaciones;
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
        Identificacion = DatosEntrada.Identificacion(p.Identificacion),
        Nombre = DatosEntrada.Texto(p.Nombre),
        Apellidos = DatosEntrada.Texto(p.Apellidos),
        Correo = p.Correo.Trim().ToLowerInvariant(),
        Telefono = DatosEntrada.Telefono(p.Telefono)
    });
}
