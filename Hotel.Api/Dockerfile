FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY Hotel.Dominio/Hotel.Dominio.csproj Hotel.Dominio/
COPY Hotel.LogicaNegocio/Hotel.LogicaNegocio.csproj Hotel.LogicaNegocio/
COPY Hotel.AccesoDatos/Hotel.AccesoDatos.csproj Hotel.AccesoDatos/
COPY Hotel.Api/Hotel.Api.csproj Hotel.Api/
COPY deploy/VerificarDespliegue/VerificarDespliegue.csproj deploy/VerificarDespliegue/
RUN dotnet restore Hotel.Api/Hotel.Api.csproj
RUN dotnet restore deploy/VerificarDespliegue/VerificarDespliegue.csproj
COPY Hotel.Dominio/ Hotel.Dominio/
COPY Hotel.LogicaNegocio/ Hotel.LogicaNegocio/
COPY Hotel.AccesoDatos/ Hotel.AccesoDatos/
COPY Hotel.Api/ Hotel.Api/
COPY deploy/VerificarDespliegue/ deploy/VerificarDespliegue/
RUN dotnet publish Hotel.Api/Hotel.Api.csproj --configuration Release --no-restore --output /out /p:UseAppHost=false

RUN dotnet publish deploy/VerificarDespliegue/VerificarDespliegue.csproj --configuration Release --no-restore --output /comprobacion /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_ENVIRONMENT=Production \
    ASPNETCORE_HTTP_PORTS=8080 \
    Fotografias__Directorio=/data/habitaciones \
    FotografiasPerfil__Directorio=/data/perfiles
RUN mkdir -p /data/habitaciones /data/perfiles && chown -R app:app /data
COPY --from=build /out/ ./
COPY --from=build /comprobacion/ ./comprobacion/
USER $APP_UID
EXPOSE 8080
ENTRYPOINT ["dotnet", "Hotel.Api.dll"]
