using System.Text.RegularExpressions;

namespace Hotel.Api.Errores;

//Mensaje para el usuario según la restricción (CHECK/UNIQUE) que rechazó el dato.
//Así la regla sigue viviendo solo en la BD y aquí solo se traduce. Se agregan conforme crecen los módulos
public static partial class MensajesRestricciones
{
    private static readonly Dictionary<string, string> Mensajes = new(StringComparer.OrdinalIgnoreCase)
    {
        // Personas y seguridad
        ["UQ_Persona_Correo"] = "Ese correo ya está registrado.",
        ["UQ_Persona_Identificacion"] = "Esa identificación ya está registrada.",
        ["CK_Persona_FormatoId"] = "La identificación no tiene el formato correcto: cédula de 9 dígitos, DIMEX de 11 o 12 dígitos o pasaporte de 5 a 20 letras y números.",
        ["CK_Persona_Correo"] = "El correo no es válido.",
        ["UQ_Usuario_Nombre"] = "Ese nombre de usuario ya está en uso.",
        ["CK_Usuario_Nombre"] = "El nombre de usuario debe tener al menos 4 caracteres y no puede contener '@'.",
        ["CK_Empleado_IBAN"] = "La cuenta IBAN debe ser CR seguido de 20 dígitos.",

        // Migración 012
        ["UQ_EspacioParqueo_Codigo"] = "Ya existe un espacio de parqueo con ese código.",
        ["CK_EspacioParqueo_Codigo"] = "El código del espacio solo admite letras, números y guiones.",
        ["UX_EstanciaParqueo_EspacioOcupado"] = "El espacio ya está ocupado. Elija otro espacio disponible.",
        ["UX_EstanciaParqueo_PlacaDentro"] = "Ese vehículo ya está registrado dentro del parqueo.",
        ["CK_EstanciaParqueo_Placa"] = "La placa no es válida (letras y números, de 2 a 10 caracteres).",
        ["UX_Limpieza_EnProceso"] = "La habitación ya está en limpieza.",
        ["UX_SolicitudAprob_PendienteEntidad"] = "Ya existe una solicitud pendiente para esa operación.",
        ["UX_SolicitudAprob_PendienteReferencia"] = "Ya existe una solicitud pendiente para esa operación.",
        ["UX_Cotizacion_Reserva"] = "La cotización ya fue convertida en reservación.",
        ["CK_Pedido_Ubicacion"] = "Indique la mesa o el lugar de entrega.",
        ["CK_InformacionHotel_Correo"] = "El correo del hotel no es válido.",
        ["CK_Cotizacion_Correo"] = "El correo del cliente no es válido.",

        // Habitaciones
        ["UQ_TipoHabitacion_Nombre"] = "Ya existe un tipo de habitación con ese nombre.",
        ["CK_TipoHab_Capacidad"] = "La capacidad base debe ser al menos 1 y la máxima debe estar entre la base y 8.",
        ["CK_TipoHab_Precios"] = "El precio por noche debe ser mayor a cero y el de persona extra no puede ser negativo.",
        ["CK_TipoHab_Camas"] = "La cantidad de camas debe estar entre 1 y 4.",
        ["CK_TipoHab_TipoCama"] = "El tipo de cama debe ser INDIVIDUAL, MATRIMONIAL, QUEEN o KING.",
        ["CK_TipoHab_M2"] = "Los metros cuadrados deben ser mayores a cero.",
        ["CK_TipoHab_Cabys"] = "El código CABYS solo lleva dígitos.",
        ["UQ_Amenidad_Codigo"] = "Ya existe una amenidad con ese código.",
        ["CK_Temporada_Fechas"] = "La fecha final de la temporada no puede ser anterior a la inicial.",
        ["CK_Temporada_Ajuste"] = "El ajuste debe estar entre -90 % y 200 %: positivo para temporada ALTA y negativo para BAJA.",
        ["CK_Bloqueo_Fechas"] = "La fecha final del bloqueo debe ser posterior a la inicial.",
        ["CK_Habitacion_Estado"] = "Estado de habitación inválido.",

        // Reservas
        ["CK_Reserva_MaxNoches"] = "Una reservación puede durar como máximo 60 noches.",
        ["CK_RH_Personas"] = "Cada habitación necesita al menos un adulto y máximo 8 personas.",
        ["CK_Huesped_Id"] = "Indique el tipo y el número de identificación del huésped, o ninguno de los dos.",
        ["CK_Pago_Monto"] = "El monto debe ser mayor a cero.",
        ["CK_Pago_SinTarjeta"] = "La referencia no puede contener un número de tarjeta (13 o más dígitos seguidos): use el número de autorización.",
        ["UX_Descuento_Codigo"] = "Ya existe un descuento con ese código.",
        ["CK_Descuento_Valor"] = "El valor debe ser mayor a cero y, si es porcentaje, como máximo 100.",
        ["CK_Descuento_Codigo"] = "Las promociones necesitan un código; los descuentos de cliente frecuente y las cortesías no llevan código.",
        ["CK_Descuento_Fechas"] = "La fecha final del descuento no puede ser anterior a la inicial.",
        ["CK_Descuento_Usos"] = "Los usos máximos deben ser mayores a cero.",
        ["CK_Pago_Anulacion"] = "Un pago anulado necesita el motivo y la fecha de la anulación.",

        // Recepción y facturación
        ["UQ_Tarjeta_Codigo"] = "Ese código de tarjeta ya existe. Intente emitirla de nuevo.",
        ["UX_Factura_ReservaVigente"] = "La reservación ya tiene un comprobante vigente. Anúlelo antes de emitir otro.",
        ["UX_Factura_NC"] = "Ese comprobante ya fue anulado con una nota de crédito.",

        // Cocina
        ["UQ_CategoriaMenu"] = "Ya existe una categoría con ese nombre.",
        ["UQ_ProductoMenu"] = "Ya existe un producto con ese nombre.",
        ["FK_Producto_Categoria"] = "La categoría indicada no existe.",
        ["CK_Producto_Stock"] = "No hay existencias suficientes de uno o más productos.",
        ["CK_Producto_Precio"] = "El precio debe ser mayor a cero.",
        ["CK_Producto_Cabys"] = "El código CABYS solo lleva dígitos.",

        // Planilla
        ["UQ_Puesto"] = "Ya existe un puesto con ese nombre.",
        ["FK_Puesto_Rol"] = "El rol indicado no existe.",
        ["FK_Empleado_Puesto"] = "El puesto indicado no existe.",
        ["CK_Empleado_Fechas"] = "La fecha de salida no puede ser anterior a la de ingreso.",
        ["CK_Empleado_Salario"] = "El salario debe ser mayor a cero.",
        ["FK_Horas_Empleado"] = "El empleado indicado no existe.",
        ["CK_Horas"] = "Máximo 12 horas ordinarias y 4 extra por día, y 12 en total.",
        ["UX_Planilla_Periodo"] = "Ya existe una planilla vigente para ese periodo: anúlela antes de generar otra.",
        ["CK_Planilla_Fechas"] = "La fecha de pago no puede ser anterior al fin del periodo.",
        ["CK_Planilla_Separacion"] = "Quien genera la planilla no puede aprobarla.",
        ["CK_PD_Neto"] = "Las deducciones no pueden dejar el salario neto en negativo."
    };

    //El nombre de la restricción viene entre comillas en el mensaje de SQL Server (en cualquier idioma)
    public static string? Buscar(string mensajeSql)
    {
        foreach (Match m in NombreRestriccion().Matches(mensajeSql))
            if (Mensajes.TryGetValue(m.Value, out var mensaje)) return mensaje;
        return null;
    }

    [GeneratedRegex(@"\b(CK|UQ|UX|FK|PK)_[A-Za-z0-9_]+")]
    private static partial Regex NombreRestriccion();
}
