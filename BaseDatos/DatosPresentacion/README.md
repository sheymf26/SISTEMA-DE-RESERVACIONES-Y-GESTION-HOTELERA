# Datos de presentación — 15 de diciembre de 2026

**Aplicado en Hetzner. HotelDB continúa en 020, con 83 tablas y 185 procedimientos. No se ejecutaron migraciones.**

| Dato | Antes | Después |
|---|---:|---:|
| Habitaciones | 240 | 240 |
| Habitaciones con fotografía | 0 | 240 |
| Usuarios | 4 | 11 |
| Empleados | 3 | 10 |
| Productos del menú | 6 | 37 |
| Categorías del menú | 4 | 5 |
| Reservaciones | 5 | 5 |

La transacción comparó y conservó los 1.381 registros anteriores mediante huellas calculadas en SQL, excluyendo únicamente las columnas `rowversion`. Los seis productos anteriores mantienen sus precios, descripciones y existencias; las habitaciones mantienen todos sus datos operativos y tarifas. El procedimiento oficial de fotografías actualiza su `rowversion`.

## Cuentas

Se conservaron, sin cambiar contraseña, datos ni permisos, las cuentas originales `Jafet_Camp1119` (JEFE), `Sheymar.Sheymar` (RECEPCIONISTA), `DanielCampos` (CLIENTE, APP) y `CocinaParaiso` (COCINERO). El empleado de Recepción tiene puesto Administrador; se conservó esa relación existente y su rol efectivo. No se duplicó Cocina.

Se crearon exactamente siete cuentas: `Administrador.admin` (ADMIN adicional autorizado), `Mesero.admin`, `Contador.admin`, `Parqueo.admin`, `Camarista.admin`, `Mantenimiento.admin` y `Bartender.admin`, cada una con su único rol homónimo existente. Los once roles quedaron cubiertos por una cuenta cada uno.

Se utilizaron `rh.sp_RegistrarEmpleado`, `seg.sp_CrearUsuario`, la política de contraseñas y el hasher Identity del backend. Contraseñas aleatorias distintas de 22 caracteres. Los empleados están identificados como **Prueba / Demostracion**, con identificadores sintéticos `DEMO2026…`, correos `.invalid`, modalidad POR_HORA y tarifa nominal de ₡1. No tienen IBAN, horas trabajadas ni pagos de planilla; no representan personas reales.

**Credenciales:** están cifradas con Windows DPAPI, fuera del repositorio, para la cuenta Windows que las generó. Abrir desde PowerShell:

```powershell
powershell.exe -NoProfile -STA -File "$env:LOCALAPPDATA\HotelDB-Presentacion-20261215\Ver-Credenciales.ps1"
```

El visor enmascara las contraseñas y permite copiarlas individualmente; limpia su copia del portapapeles tras 30 segundos o al cerrar. No exportar el archivo protegido ni las contraseñas a Git, chats o informes. El propietario verificará personalmente el inicio de sesión de las cuatro cuentas anteriores; no se intentaron sus accesos.

## Fotografías y restaurante

Se incorporaron cuatro fotografías reales de Pexels, una por tipo: sencilla, doble, familiar y suite. Se reutilizaron dentro de su categoría: 80/80/40/40 habitaciones. Fuentes, licencia y huellas en [fotos-habitaciones.json](fotos-habitaciones.json). La [licencia Pexels](https://www.pexels.com/license/) permite este uso. Son fotografías ilustrativas de habitaciones, sin generación por IA.

Los archivos se agregaron al volumen persistente existente `/var/lib/hotel-api/data/habitaciones`, con propietario 1654:1654 y modo 640. Cuatro originales más 240 referencias únicas mediante enlaces físicos satisfacen la restricción de ruta única sin duplicar el contenido en disco. No se sobrescribieron archivos. Se usó `hab.sp_AdministrarFotoHabitacion`; no se cambió la API, el contenedor, Caddy ni la configuración del túnel. Las fotografías de habitaciones ya se sirven mediante la API autenticada al frontend y al APK existentes.

Se agregaron **31 productos y la categoría Entradas**, sin duplicar los seis anteriores. Nombres, ingredientes, composición/preparación, precios en colones y tiempos están en [catalogo-presentacion.json](catalogo-presentacion.json). El modelo 020 no tiene tablas de recetas, ingredientes o insumos: su mecanismo de inventario es `ProductoMenu.Stock`. Los productos nuevos usan `Stock=NULL` («Sin control»), disponible en el sistema actual. No se inventaron existencias ni códigos CABYS. No se creó una migración 021.

Se prepararon 37 imágenes locales del menú: una por producto, incluidas las seis entradas anteriores. El índice público `frontend/hotel-admin/public/assets/presentacion/fotografias-menu.json` conserva autor, fuente, licencia individual y SHA-256. Se muestran enlaces de atribución y licencia junto a cada miniatura. Son fotografías ilustrativas reales de Wikimedia Commons, con licencias CC BY, CC BY-SA, CC0 o dominio público; no son imágenes generadas por IA. Las miniaturas se redimensionan, comprimen y encuadran para presentación; cada archivo conserva la licencia de la fotografía original. Consultar las [condiciones de reutilización de Commons](https://commons.wikimedia.org/wiki/Commons:Reuse) y la ficha individual enlazada en el índice. Las licencias de las fotografías no cambian la licencia del código del sistema.

La interfaz usa una asociación local por nombre normalizado; un producto desconocido o renombrado continúa funcionando sin foto. **Estas imágenes del restaurante requieren publicar los cambios preparados del frontend. Firebase no se publicó durante este trabajo.** El catálogo de 37 productos ya está disponible en la API publicada.

## Respaldo, ensayo y validaciones

- Respaldo completo previo `COPY_ONLY`, `CHECKSUM`, `STOP_ON_ERROR`, `RESTORE VERIFYONLY WITH CHECKSUM` y `DBCC CHECKDB` aprobados. Archivo en Hetzner: `/var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/HotelDB_020_pre_presentacion_862d94cd95c848e19d7f3d716a07b3c7.bak`. Copia verificada en `%LOCALAPPDATA%\HotelDB-Presentacion-20261215`, 20.081.152 bytes, SHA-256 `2E6CC977BBDA387F495CB45F2DC62A19A3F9C6D6B24DBFDF24519014741AFC63`. Se conservaron todos los respaldos anteriores.
- Restauración en `HotelDB_Presentacion_20261215_862d94`, sin reemplazar producción. TRUSTWORTHY y encadenamiento de bases desactivados, sin dependencias externas ni activación de colas. API de ensayo con los cuatro trabajos automáticos suspendidos.
- Ensayo de carga completa, rollback, carga confirmada e idempotencia aprobados. Se corrigieron en la carga los cotejamientos entre nombres y la unicidad de rutas de fotografías; no se alteró el esquema.
- 46 comprobaciones API en el clon y 46 en producción: login/identidad de las siete cuentas nuevas, lecturas autorizadas, negativas 403, validación 400 sin crear pedido y cierre de sesión 204. ADMIN leyó 240 habitaciones, 37 productos y cuatro fotografías verificadas por SHA-256. MESERO tiene permiso de creación; BARTENDER no obtuvo ese permiso.
- Pedido válido con los **31 productos nuevos**, precios y cantidades comprobados, ejecutado exclusivamente en el clon mediante `coc.sp_CrearPedido`, con **rollback completo**. No se generaron pedidos, ventas ni facturas reales.
- Esquema intacto, cero violaciones de restricciones y cero llaves foráneas deshabilitadas/no confiables. El clon quedó **OFFLINE**, conservando sus archivos.
- Navegador: tarjetas de habitaciones con imágenes reales entregadas por Oracle; menú de 37 productos con 74 enlaces de crédito/licencia, filtro y vistas móvil (411 px) y escritorio (1280 px). Se corrigió un desbordamiento móvil del menú. La vista temporal local permitió solamente lecturas y autenticación de la cuenta nueva; excluyó SSE. No constituye una prueba visual del formulario de login, ni de notificaciones, ni una publicación en Firebase.
- 11 pruebas Angular relacionadas aprobadas; compilación de producción y validaciones de archivos/licencias/SHA-256/PWA aprobadas. Advertencia de tamaño inicial: 530,17 kB frente al umbral informativo de 500 kB; no se cambiaron los límites.
- Angular sincronizado con Capacitor y APK debug 1.0.1 (código 2) generado. Gradle, prueba unitaria y Lint: éxito, 0 errores y 24 advertencias existentes de recursos. Firma APK verificada. No hay dispositivo Android conectado: instalación, login y navegación físicos quedan pendientes.

El túnel SQL temporal de Windows se cerró; después `/health`, `/health/ready` y Firebase respondieron HTTP 200. Oracle mantiene su imagen anterior y el túnel persistente Oracle→Hetzner. No depende de la computadora personal. No se modificó Azure ni se abrió el puerto 1433.

## Entrega y publicación posterior

APK nuevo: `outputs/SistemaHotelero-Android-presentacion-debug.apk`, **13.599.048 bytes**, paquete `com.programacionv.hotel.admin`, Android 8.0/API26 mínimo. SHA-256: `85DF2261931E3FF27EC1216B31DF1B0B4A22FA6EFD5480DA39883B698DA62715`. Se conservó el APK anterior. Ambos son artefactos locales excluidos de Git. Para instalar, transferir el APK al teléfono, autorizar su instalador de archivos e instalar; si ya estaba la versión debug anterior con la misma firma, se actualiza. No es una firma de distribución de producción.

Los cambios de datos ya están aplicados: **no volver a cargar ni ejecutar migraciones al publicar**. `CargarDatos020.sql` y `Operador/` documentan la operación manual con parámetros, pruebas y evidencias privadas; no forman parte de la inicialización de la API ni del CI/CD. No se ejecutan solos. No usar sus modos de escritura como una tarea rutinaria de despliegue.

Archivos para revisar/incluir: este directorio (fuentes del operador, carga, catálogo, cuatro imágenes, metadatos e informe agregado), las imágenes e índice públicos del frontend, `menu-photos.ts`, su prueba, los tres archivos `menu.component`, `scripts/verificar-fotografias-menu.cjs`, `package.json`, `tsconfig.json`, `android/app/build.gradle` y las exclusiones puntuales de `.gitignore`. No incluir `bin/`, `obj/`, credenciales, archivos DPAPI, respaldos o APK.

Antes de tu commit/push: comprobar los cuatro accesos originales y revisar el diff; instalar el nuevo APK para la prueba física. El push a `Pruebas` activa el CI/CD existente y publicará el frontend. No necesita desplegar backend ni ejecutar SQL por estos cambios. Revisar GitHub Actions y el marcador público tras esa publicación. No se hizo commit, push ni despliegue durante esta tarea.

Resultados agregados sin credenciales: [VERIFICACION_20261215.json](VERIFICACION_20261215.json).
