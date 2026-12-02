using System.Net;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.HttpsPolicy;

namespace Hotel.Api.Despliegue;

public static class ConfiguracionDespliegue
{
    public static string[] AgregarDespliegue(this WebApplicationBuilder builder)
    {
        var config = builder.Configuration;
        builder.Services.Configure<HttpsRedirectionOptions>(config.GetSection("HttpsRedirection"));
        var desarrollo = builder.Environment.IsDevelopment();
        var origenes = config.GetSection(desarrollo ? "Cors:Origenes" : "Cors:OrigenesProduccion")
            .Get<string[]>() ?? [];
        foreach (var origen in origenes)
        {
            if (!Uri.TryCreate(origen, UriKind.Absolute, out var uri) ||
                uri.AbsolutePath != "/" || uri.Query.Length > 0 || uri.Fragment.Length > 0 ||
                uri.UserInfo.Length > 0 || origen.Contains('*') ||
                (uri.Scheme != "https" && (!desarrollo || uri.Scheme != "http")))
                throw new InvalidOperationException("Configure orígenes CORS explícitos válidos; producción exige HTTPS.");
        }
        origenes = origenes.Select(o => o.TrimEnd('/')).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        builder.Services.AddSingleton(new OrigenesAutorizados(origenes));

        if (config.GetValue<bool>("ASPNETCORE_FORWARDEDHEADERS_ENABLED") ||
            config.GetValue<bool>("DOTNET_FORWARDEDHEADERS_ENABLED") ||
            config.GetValue<bool>("ForwardedHeaders_Enabled"))
            throw new InvalidOperationException("No habilite forwarded headers sin restricciones. Configure Proxy y sus direcciones conocidas.");

        if (config.GetValue<bool>("Proxy:Habilitado"))
        {
            var proxies = config.GetSection("Proxy:ProxiesConocidos").Get<string[]>() ?? [];
            var redes = config.GetSection("Proxy:RedesConocidas").Get<string[]>() ?? [];
            var limite = config.GetValue("Proxy:LimiteReenvios", 1);
            if (proxies.Length + redes.Length == 0 || limite is < 1 or > 5)
                throw new InvalidOperationException("El proxy requiere IP/redes conocidas y un límite de reenvíos entre 1 y 5.");
            var hosts = config["AllowedHosts"];
            if (!desarrollo && (string.IsNullOrWhiteSpace(hosts) || hosts.Split(';').Any(h => h.Trim() == "*")))
                throw new InvalidOperationException("Configure AllowedHosts con el dominio real de la API antes de habilitar el proxy.");
            var direcciones = proxies.Select(IPAddress.Parse).ToArray();
            var networks = redes.Select(System.Net.IPNetwork.Parse).ToArray();
            if (networks.Any(n => n.PrefixLength == 0))
                throw new InvalidOperationException("No se permite confiar en todas las redes del proxy.");
            builder.Services.Configure<ForwardedHeadersOptions>(options =>
            {
                options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
                options.ForwardLimit = limite;
                options.KnownProxies.Clear();
                options.KnownIPNetworks.Clear();
                foreach (var ip in direcciones) options.KnownProxies.Add(ip);
                foreach (var red in networks) options.KnownIPNetworks.Add(red);
            });
        }

        // PORT lo proporcionan algunos proveedores. Una dirección explícita tiene prioridad.
        var puerto = config["PORT"];
        if (!string.IsNullOrWhiteSpace(puerto) && string.IsNullOrWhiteSpace(config["ASPNETCORE_URLS"]))
        {
            if (!int.TryParse(puerto, out var numero) || numero is < 1 or > 65535)
                throw new InvalidOperationException("PORT debe ser un puerto TCP válido.");
            builder.WebHost.UseUrls($"http://0.0.0.0:{numero}");
        }
        return origenes;
    }
}

public sealed record OrigenesAutorizados(string[] Valores);
