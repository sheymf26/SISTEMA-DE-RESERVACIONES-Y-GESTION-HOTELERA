using System.ComponentModel.DataAnnotations;
using System.Security.Cryptography;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Validaciones;

namespace Hotel.LogicaNegocio.Reservas;

//Pago con tarjeta desde la app de clientes. La pasarela es SIMULADA (como Hacienda): no hay cobro real.
//El número completo y el CVV nunca se guardan ni se registran; en res.Pago solo queda marca, últimos 4 dígitos y autorización
public sealed record SolicitudPagoTarjeta(
    [MontoPositivo] decimal Monto,
    [Required(ErrorMessage = "Indique el nombre del titular."), StringLength(100), NombrePersonal] string Titular,
    [Required(ErrorMessage = "Indique el número de la tarjeta."), StringLength(19)] string NumeroTarjeta,
    [Range(1, 12, ErrorMessage = "El mes de vencimiento debe estar entre 1 y 12.")] int MesVencimiento,
    [Range(2000, 2100, ErrorMessage = "Indique el año de vencimiento con cuatro dígitos.")] int AnioVencimiento,
    [Required(ErrorMessage = "Indique el código de seguridad."),
     RegularExpression("^[0-9]{3,4}$", ErrorMessage = "El código de seguridad tiene 3 o 4 dígitos.")] string Cvv)
{
    //Un record imprime todas sus propiedades: si llega a un log, que no muestre la tarjeta
    public override string ToString() => $"SolicitudPagoTarjeta {{ Monto = {Monto} }}";
}

public sealed record AutorizacionPago(string Marca, string UltimosDigitos, string Referencia);

public static class PasarelaPagoSimulada
{
    //Tarjetas de prueba que el "banco" rechaza, para poder mostrar ese caso en la app
    public static readonly IReadOnlySet<string> TarjetasRechazadas = new HashSet<string> { "4000000000000002", "5100000000000016" };

    public static AutorizacionPago Autorizar(SolicitudPagoTarjeta s, DateOnly hoy)
    {
        var numero = s.NumeroTarjeta.Replace(" ", "").Replace("-", "");
        //Visa y Mastercard: 16 dígitos; American Express: 15
        var largo = numero.StartsWith("34") || numero.StartsWith("37") ? 15 : 16;
        if (numero.Length != largo || !numero.All(char.IsAsciiDigit) || !Luhn(numero))
            throw new ExcepcionNegocio(TipoError.Validacion, "El número de la tarjeta no es válido.");

        var marca = Marca(numero)
            ?? throw new ExcepcionNegocio(TipoError.Validacion, "Solo se aceptan tarjetas Visa, Mastercard o American Express.");
        if (s.Cvv.Length != (marca == "AMEX" ? 4 : 3))
            throw new ExcepcionNegocio(TipoError.Validacion,
                marca == "AMEX" ? "American Express usa un código de seguridad de 4 dígitos." : "El código de seguridad tiene 3 dígitos.");

        //Vence al final del mes indicado
        var vence = new DateOnly(s.AnioVencimiento, s.MesVencimiento, 1).AddMonths(1).AddDays(-1);
        if (vence < hoy)
            throw new ExcepcionNegocio(TipoError.Validacion, "La tarjeta está vencida.");

        if (TarjetasRechazadas.Contains(numero))
            throw new ExcepcionNegocio(TipoError.Validacion, "El banco emisor rechazó la tarjeta. Pruebe con otra tarjeta.");

        var ultimos = numero[^4..];
        var autorizacion = RandomNumberGenerator.GetString("ABCDEFGHJKLMNPQRSTUVWXYZ23456789", 6);
        return new AutorizacionPago(marca, ultimos, $"SIM {marca} *{ultimos} AUT-{autorizacion}");
    }

    private static string? Marca(string n)
    {
        if (n[0] == '4') return "VISA";
        if (n.StartsWith("34") || n.StartsWith("37")) return n.Length == 15 ? "AMEX" : null;
        var seis = int.Parse(n[..6]);
        if (n[0] == '5' && n[1] is >= '1' and <= '5') return "MASTERCARD";
        if (seis is >= 222100 and <= 272099) return "MASTERCARD";
        return null;
    }

    //Dígito verificador de las tarjetas (algoritmo de Luhn)
    private static bool Luhn(string n)
    {
        var suma = 0;
        for (var i = 0; i < n.Length; i++)
        {
            var d = n[n.Length - 1 - i] - '0';
            if (i % 2 == 1) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
            suma += d;
        }
        return suma % 10 == 0;
    }
}
