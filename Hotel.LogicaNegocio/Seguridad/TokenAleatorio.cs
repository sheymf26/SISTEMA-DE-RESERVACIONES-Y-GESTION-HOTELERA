using System.Buffers.Text;
using System.Security.Cryptography;
using System.Text;

namespace Hotel.LogicaNegocio.Seguridad;

//Tokens de un solo dueño (QR de la habitación, enlace de recuperación): 256 bits aleatorios en Base64Url.
//La BD solo guarda el SHA-256, así que una copia robada de la base no sirve para abrir puertas ni cambiar contraseñas
public static class TokenAleatorio
{
    //Sin 0/O ni 1/I para que el código impreso en la tarjeta no se confunda al leerlo
    private const string Alfabeto = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    public static (string Token, byte[] Hash) Generar()
    {
        var token = Base64Url.EncodeToString(RandomNumberGenerator.GetBytes(32));
        return (token, Hash(token));
    }

    public static byte[] Hash(string token) => SHA256.HashData(Encoding.UTF8.GetBytes(token.Trim()));

    public static string Codigo(int largo) => RandomNumberGenerator.GetString(Alfabeto, largo);
}
