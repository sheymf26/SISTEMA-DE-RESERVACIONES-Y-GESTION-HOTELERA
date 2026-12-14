using Microsoft.AspNetCore.OpenApi;
using Microsoft.OpenApi;

namespace Hotel.Api.Seguridad;

//Declara el JWT en el documento OpenAPI: así Scalar muestra el botón para pegar el accessToken y probar los endpoints
public sealed class DocumentacionJwt : IOpenApiDocumentTransformer
{
    private const string Esquema = "Bearer";

    public Task TransformAsync(OpenApiDocument documento, OpenApiDocumentTransformerContext contexto, CancellationToken ct)
    {
        documento.Info.Title = "API de Hotel Paraíso · Sistema de Reservaciones y Gestión Hotelera";
        documento.Info.Description = "Inicie sesión en POST /api/auth/login y use el accessToken como Bearer. " +
                                     "Los errores salen como ProblemDetails; los de la BD traen 'codigo' (50xxx).";
        documento.Components ??= new OpenApiComponents();
        documento.Components.SecuritySchemes ??= new Dictionary<string, IOpenApiSecurityScheme>();
        documento.Components.SecuritySchemes[Esquema] = new OpenApiSecurityScheme
        {
            Type = SecuritySchemeType.Http,
            Scheme = "bearer",
            BearerFormat = "JWT",
            Description = "accessToken devuelto por /api/auth/login"
        };
        documento.Security ??= [];
        documento.Security.Add(new OpenApiSecurityRequirement { [new OpenApiSecuritySchemeReference(Esquema, documento)] = [] });
        return Task.CompletedTask;
    }
}
