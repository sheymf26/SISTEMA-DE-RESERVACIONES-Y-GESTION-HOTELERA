param(
    [ValidateSet('x64', 'arm64')]
    [string]$Arquitectura = 'x64',
    [string]$DirectorioSalida
)

$ErrorActionPreference = 'Stop'
$raizHotel = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (-not $DirectorioSalida) {
    $DirectorioSalida = Join-Path $raizHotel "artifacts/oracle/$Arquitectura"
}
$DirectorioSalida = [IO.Path]::GetFullPath($DirectorioSalida)
$null = New-Item -ItemType Directory -Force -Path $DirectorioSalida

# PublishContainer no utiliza .dockerignore: detenerse antes de incluir archivos privados.
$privadosHotel = @(Get-ChildItem (Join-Path $raizHotel 'Hotel.Api') -Recurse -File |
    Where-Object {
        $_.FullName -notmatch '[\\/](bin|obj)[\\/]' -and (
            $_.FullName -match '[\\/]App_Data[\\/]' -or
            $_.Name -match '(^\.env|secrets\.json$|appsettings\..*\.local\.json$|\.(key|pem|pfx|p12)$)'
        )
    })
if ($privadosHotel.Count) {
    throw 'La carpeta API contiene datos o archivos privados. Revisar la publicación; no se movió ni eliminó nada.'
}
foreach ($archivoHotel in Get-ChildItem (Join-Path $raizHotel 'Hotel.Api') -Filter 'appsettings*.json') {
    $configHotel = Get-Content -LiteralPath $archivoHotel.FullName -Raw | ConvertFrom-Json
    if ($configHotel.Jwt.Clave -or $configHotel.Inicializacion.Clave -or
        $configHotel.Aprovisionamiento.Jefe.Password -or
        @($configHotel.ConnectionStrings.PSObject.Properties | Where-Object Value).Count) {
        throw 'Hay valores privados en appsettings. Utilizar secretos del entorno antes de empaquetar.'
    }
}
$archivoImagenHotel = Join-Path $DirectorioSalida "hotel-api-$Arquitectura.tar.gz"
$argumentosHotel = @(
    'publish', (Join-Path $raizHotel 'Hotel.Api/Hotel.Api.csproj'),
    '-c', 'Release', '--os', 'linux', '--arch', $Arquitectura, '--self-contained', 'false',
    '/t:PublishContainer', '--artifacts-path', (Join-Path $DirectorioSalida 'build'),
    '/p:UseAppHost=false', '/p:ContainerBaseImage=mcr.microsoft.com/dotnet/aspnet:10.0',
    '/p:ContainerUser=1654', '/p:ContainerRepository=hotel-api',
    "/p:ContainerImageTag=oracle-$Arquitectura", "/p:ContainerArchiveOutputPath=$archivoImagenHotel",
    '--disable-build-servers', '-m:1'
)
& dotnet @argumentosHotel
if ($LASTEXITCODE -ne 0) { throw 'No se generó la imagen.' }
Get-FileHash -LiteralPath $archivoImagenHotel -Algorithm SHA256 |
    Select-Object Path, Hash
