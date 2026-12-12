# Migración HotelDB a Azure: expediente cerrado

**La migración ya fue realizada y validada. No volver a ejecutar las herramientas ni importar datos.**

Este directorio conserva la documentación y el código utilizado como archivo histórico. No forma parte de las migraciones incrementales de `BaseDatos/Migraciones` ni debe incorporarse a automatizaciones de despliegue.

Consultar [INFORME_FINAL.txt](INFORME_FINAL.txt) y los resultados guardados en `evidencias/`. El cierre se basa exclusivamente en evidencia existente; no se repitieron consultas a las bases, importaciones ni pruebas.

## Contenido revisado

- `EVALUACION_PREVIA.txt`: evaluación anterior a modificar Azure; conserva el planteamiento previo. Los ajustes efectivamente aplicados se documentan en el informe final.
- `ObtenerCredencialAzure.ps1`: entrada protegida de credenciales de Windows. No contiene una contraseña y no debe ejecutarse para este cierre.
- `Herramienta/Hotel.Azure.Migracion.csproj`: referencias de la herramienta; la referencia al proyecto de acceso a datos se normalizó a una ruta relativa.
- `Herramienta/Program.cs`: herramienta histórica con operaciones de migración y verificación. No ejecutarla de nuevo.
- `Herramienta/SchemaCompiler.cs`: adaptación de intercalaciones para el esquema de destino.
- `Herramienta/BackendCheck.cs`: comprobaciones de lectura ya ejecutadas y documentadas.
- `evidencias/`: cuatro logs de texto revisados de compilación y pruebas.

No se incluyen BAK, BACPAC, DACPAC, datos de tablas, credenciales DPAPI, claves privadas, tokens ni artefactos `bin/obj`. Los respaldos y resultados privados completos permanecen fuera del repositorio. `.gitignore` evita incluir accidentalmente esos materiales en este directorio.

## Siguiente objetivo

Conectar el backend ASP.NET Core publicado en Oracle con Azure SQL. La evidencia existente confirma compatibilidad del esquema y que las reglas de Azure admiten la IP de Oracle. La conexión real desde Oracle no se ha probado ni configurado; se realizará únicamente en la siguiente etapa autorizada.
