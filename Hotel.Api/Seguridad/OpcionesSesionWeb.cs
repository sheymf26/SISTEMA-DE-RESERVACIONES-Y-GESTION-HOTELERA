namespace Hotel.Api.Seguridad;

public sealed class OpcionesSesionWeb
{
    public const string NombreCookie = "hotel_refresh";
    public const string RutaCookie = "/api/auth";
    public bool PermitirCookiesEntreSitios { get; set; }

    public CookieOptions CrearCookie(DateTimeOffset? expira) => new()
    {
        HttpOnly = true,
        Secure = true,
        SameSite = PermitirCookiesEntreSitios ? SameSiteMode.None : SameSiteMode.Strict,
        Path = RutaCookie,
        Expires = expira
    };
}
