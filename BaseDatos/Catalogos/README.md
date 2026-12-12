# Catálogo territorial fiscal de Costa Rica

`Territorio_Fiscal_CR_2026.csv` contiene 7 provincias, 84 cantones y 494 distritos. Se usan códigos territoriales completos: provincia `1`, cantón `101`, distrito `10101`. Los códigos parciales del XML representativo se derivan de ellos al generar la simulación.

Fuente principal: Registro Nacional / Instituto Geográfico Nacional, [División Territorial Administrativa 2026, tabla por provincia, cantón y distrito](https://www.snitcr.go.cr/pdfs/ign_repositorio/DTA-TABLA%20POR%20PROVINCIA-CANT%C3%93N-DISTRITO%202026.pdf). Se extrajeron las tablas por columnas y se comprobó visualmente su correspondencia. SHA-256 del PDF consultado: `85d417f117cf7c040cba8cafb6c4875768267f30e8d4bbb56317e7a84b111132`.

La extracción de la tabla de áreas proporcionó 493 distritos. La fila `70605`, Duacarí, cantón Guácimo (`706`), provincia Limón (`7`), se contrastó con el catálogo oficial [Centros Poblados y Localidades 2026 del SNIT](https://www.snitcr.go.cr/pdfs/repositorio_especializado/Centros%20Poblados%20y%20Localidades%20%282026%29.pdf) y los [códigos territoriales del INEC](https://inec.cr/wwwisis/documentos/Clasificacion_Industrial/Codigos_Territorial_CR_07.pdf). No se inventaron códigos ni combinaciones.

La migración 015 incluye los valores para ejecutarse sin descargar información de Internet. La API consulta las tablas resultantes, no el PDF ni servicios externos. Las pruebas comparan todos los códigos y nombres cargados con este CSV. El catálogo no depende de Firebase ni de la computadora de un desarrollador.

Una actualización territorial futura requiere una revisión de fuentes y una migración posterior. Los perfiles fiscales guardan los nombres y códigos de dirección de su versión para conservar el historial aunque el catálogo cambie.
