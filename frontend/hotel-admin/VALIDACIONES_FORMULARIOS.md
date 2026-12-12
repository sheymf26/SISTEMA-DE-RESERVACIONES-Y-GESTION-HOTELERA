# Fase 8 — Validaciones de interfaz y formularios

Preparado localmente el 11 de diciembre de 2026. Se conservaron los cambios 013–018 y el trabajo previo del repositorio. **Sin commit, push, cambio de rama, staging, despliegues ni escrituras en bases reales.** No se inició LocalDB para esta fase ni se consultó nuevamente Azure.

## Implementado

Se reutilizaron los componentes, servicios HTTP, permisos, diálogos y estilos actuales. Las validaciones de entrada se comparten mediante `src/app/shared/validation.ts`; los importes reutilizan `shared/money.ts`, la presentación monetaria `CrcPipe` y los IBAN las funciones existentes. No se crearon módulos paralelos ni se cambiaron políticas económicas.

| Área revisada | Cambios o comportamiento conservado |
| --- | --- |
| Clientes, empleados y perfil | Nombres personales Unicode, tildes/ñ, espacios, iniciales, guiones y apóstrofes; rechazo de números en esos campos. Límites de 60/100 caracteres del modelo. Correo y teléfono validados antes de enviar. Normalización al guardar, conservando los demás identificadores/campos. |
| Identificación personal | Cédula: nueve dígitos sin cero inicial, incluido prefijo 8. DIMEX: once/doce dígitos sin cero inicial. Pasaporte: cinco a veinte caracteres alfanuméricos, conforme al almacenamiento existente. Se admiten separadores de entrada y se guarda el valor normalizado. No se afirma verificar la identidad ni consultar padrones. |
| Huéspedes | Nombre personal hasta 120 caracteres y documento validado si se proporciona. Se conserva que el documento sea opcional en este contrato. Aplicado al módulo y al diálogo del detalle de reserva. |
| Compatibilidad del Jefe | No se ofrece `PENDIENTE` para registros nuevos. La excepción histórica acotada al usuario inicial 12 permanece en SQL. Guardar su contacto no exige cambiar su identificación. No se consultaron ni alteraron usuario, contraseña o permisos. |
| Reservaciones y disponibilidad | Fechas reales y salida posterior a entrada, cantidades enteras, límites y capacidad conocida del tipo. Si se editan fechas después de consultar disponibilidad, se exige consultarla otra vez antes de guardar. El día inicial usa Costa Rica. Se conservan aceptación de política y elección fiscal preparadas. SQL continúa resolviendo disponibilidad y concurrencia. |
| Pagos, devoluciones y descuentos extraordinarios | Se conserva la validación preparada de dinero y se amplía a valor extraordinario, porcentajes, ocupación, motivos y referencias. Los errores por límite, cero y precisión son distintos. Se mantiene el resumen financiero y la autoridad SQL de las fases anteriores. |
| Tarifas y catálogo | Precio positivo, precio adicional no negativo, límite y dos decimales. API valida también capacidad máxima frente a base y área compatible con `DECIMAL(6,2)`. No se modifica ningún precio existente por formatearlo. |
| Menú y existencias | Nombres comerciales pueden contener números. Límites de nombre/descripción, CABYS, minutos enteros de 1–180 y stock entero no negativo. Se eliminó el truncamiento silencioso con `Math.floor`; el formulario conserva el valor inválido para corregirlo. |
| Cocina y Bar | Cantidades enteras de 1–50 por producto, acumulación máxima de 50 y máximo de 30 productos. Se rechaza el exceso en lugar de recortarlo silenciosamente. Notas y ubicación acotadas. Un error al cargar habitaciones conserva su explicación de API, sin atribuir siempre el fallo a permisos. |
| Empleados, salarios y planilla | Salarios y ajustes monetarios acotados a dos decimales; el cero continúa permitido en ajustes. Fechas válidas, periodos ordenados y fecha de pago igual/posterior al cierre, coherente con la restricción existente. Horas con límites 0–12/0–4 y hasta dos decimales. Puesto e identificadores enteros. Sugerencia de quincena/año según Costa Rica. Se conservan aprobaciones e IBAN normalizado con control MOD97. |
| Configuración, temporadas y promociones | Contacto comercial, longitudes, parámetros finitos con hasta cuatro decimales y límites recibidos de API. Campo vacío no se convierte en cero. Temporadas con fechas ordenadas y ajuste positivo en alta/negativo en baja, en el rango SQL existente -90 a 200. Descuentos porcentuales hasta 100 %, noches/usos enteros; cero usos no pasa a ilimitado. |
| Cotizaciones | Se validan todas las filas elegidas, no se descartan silenciosamente habitaciones incompletas o servicios negativos. Fechas, cantidades, capacidad conocida y contacto de prospecto. Prospecto admite nombre de empresa con números. Ediciones invalidan una vista de cálculo anterior. Cálculo y guardado conservan sus endpoints existentes. |
| Mantenimiento y limpieza | Límites de descripción, ubicación, observaciones y motivos; bloqueos inclusivos con fechas válidas. No se cambia el flujo operativo ni la autorización. |
| Parqueo | Longitudes correspondientes al contrato, código de espacio de letras/números/guiones, notas e incidentes acotados. La placa sigue admitiendo formatos del contrato existente; no se impone una placa nacional a vehículos extranjeros. Ocupación y compatibilidad del espacio siguen en SQL. |
| Aprobaciones | Resumen y motivos acotados; se conserva motivo obligatorio de decisión y motivo opcional al retirar. Se mantienen jerarquía, permisos y ejecución existente. |
| Reportes y Dashboard | Reportes comprueban fechas reales, intervalo y cantidad entera de resultados. Se conservan formato monetario y las pruebas de Dashboard que distinguen cero legítimo de fallo de carga. |
| Acceso, recuperación y usuarios | Campos de login presentes/acotados, sin cambiar ni recortar contraseñas. Cambios de contraseña usan la política existente de 8–128 caracteres con letras y dígitos, también Unicode. Comprobación local de enlace presente y confirmación. No se generaron credenciales reales ni se modificaron cuentas. |
| Facturación y notificaciones | Se conservaron los formularios fiscales, territorio dependiente, historial, prioridades y recordatorios preparados. Sus pruebas existentes se ejecutaron junto a la suite. Se mantienen validación de IBAN/fiscal y protección de datos de versiones anteriores. No se conecta ningún evento del hotel con `SwUpdate`. |

Las reglas de identificación se contrastaron con los [anexos de Hacienda versión 4.4](https://www.hacienda.go.cr/docs/ANEXOS_Y_ESTRUCTURAS_V4.4.pdf): cédula física de nueve dígitos sin cero inicial y DIMEX de once/doce sin cero inicial. El formato de pasaporte se limita a lo admitido por el esquema existente; no se considera una comprobación oficial de documentos internacionales. El formulario fiscal conserva su contrato propio, con identificación física/jurídica y código de país telefónico separado.

## Errores, presentación y conservación

- Se muestran errores específicos antes de enviar. Las pruebas comprueban que no se hace una escritura HTTP cuando el formulario es inválido y que un 409 por duplicación conserva el formulario y no muestra éxito.
- Configuración solo trata el 404 de información hotelera como ausencia de configuración. Un fallo de conexión en catálogos autorizados no se convierte en una colección vacía exitosa. Se preservan las secciones sin permiso como no consultadas. Cotizaciones tampoco convierte fallos del menú/cliente en datos vacíos válidos.
- El teléfono se normaliza quitando separadores de presentación, conservando `+` cuando se proporciona. El contrato personal admite 8–15 dígitos, con código de país opcional. Los datos de contacto admiten hasta 30 caracteres de entrada para permitir separadores; el valor normalizado cabe en los 20 caracteres del almacenamiento existente.
- La lista de clientes presenta teléfonos costarricenses con separaciones legibles mediante `PhonePipe`, sin usar ese formato para guardar. Se añadieron ayudas públicas de formato en los registros de cliente, empleado y reserva presencial.
- Se conserva `Intl.NumberFormat('es-CR')` para dinero, sin alterar valores por presentación. Un valor no finito no se presenta como un importe legítimo ni como cero. Los campos monetarios se envían como números JSON y la API los recibe como `decimal`, nunca `float`/`double` para cálculos financieros.
- No se actualizaron en masa nombres, documentos o contactos legados. Se normalizan únicamente entradas nuevas o expresamente editadas. La unicidad y reutilización de personas continúan usando los mecanismos SQL existentes.
- No se modificaron rutas, autenticación, permisos, arquitectura, Android, PWA, workflows, URL de API ni configuración de Oracle/Firebase/Azure.

## Archivos de esta fase

Frontend (rutas relativas a `src/app`):

- Nuevos: `shared/validation.ts`, `shared/validation.spec.ts`, `features/forms-validation.spec.ts`.
- Compartidos: `shared/money.ts`, `shared/format.ts`.
- Componentes: Clientes, Huéspedes, Perfil, Login/recuperación, Usuarios, Empleados/Planilla, Menú, tablero de Cocina, Bar, Configuración, Cotizaciones, Reportes, Parqueo, Mantenimiento, Limpieza, tarifas, creación/detalle de Reservaciones.
- Plantillas: registro/contacto de Clientes, registro/contacto de Empleados, creación presencial de Reservaciones y estados vacíos de Configuración/Puestos.

Backend (rutas relativas al repositorio):

- Nuevo `Hotel.LogicaNegocio/Validaciones/DatosEntrada.cs`: atributos compartidos de nombres, identificación por tipo, correo, teléfono y fechas; normalización Unicode/contacto.
- Ampliado `Hotel.LogicaNegocio/Validaciones/MontoPositivoAttribute.cs` para los contratos donde cero es válido, con los mismos límites de dinero.
- Contratos existentes de Seguridad/Perfil, Clientes/Descuentos, Reservas, Planilla, Cocina, Habitaciones, Cotizaciones, Configuración, Aprobaciones y Reportes. Validación sobre parámetros de records, compatible con MVC.
- Normalizadores existentes: `Hotel.AccesoDatos/Procedimientos/ParametrosSp.cs`; repositorios de Clientes, Planilla, Reservas y Cotizaciones; servicios de Perfil y Configuración. La normalización de las actualizaciones de EF ocurre antes de componer la expresión SQL.
- Nuevo `Hotel.Pruebas.Nube/ValidacionesFormularios.cs` e integración en su `Program.cs`.
- Este informe y enlace desde README del frontend.

Algunos de esos archivos ya tenían cambios de fases anteriores; se integraron las validaciones sobre ese contenido sin reemplazarlo. El estado de Git incluye también el trabajo previo que no pertenece a esta fase y no debe publicarse sin revisión.

## Probado

- **177 pruebas Angular en 27 archivos** aprobadas antes de la última comprobación de estados vacíos, incluidas las anteriores de PWA, notificaciones, Cocina, estados operativos, datos fiscales e IBAN. Nuevos casos de nombres Unicode/inválidos, cédulas incompletas, DIMEX, pasaportes, correos, teléfonos, fechas imposibles, montos negativos/excesivos, decimales de dinero y cantidades, normalización, presentación de moneda/teléfono y política de contraseña.
- Formularios reales bajo TestBed y HTTP simulado: no enviar entradas inválidas, conservar diálogo/valor incorrecto, distinguir fallos de carga, no truncar stock ni pedidos, invalidar una reserva con fechas editadas y conservar un formulario después de un rechazo de API.
- Después de la revisión de plantillas pasaron las **19 pruebas focalizadas de formularios**, incluida una adicional que comprueba que Configuración no anuncia ausencia de datos tras un 503. Los puestos tampoco muestran un estado vacío durante error/carga. No se suman esas 19 de nuevo a la suite anterior, pues 18 ya formaban parte de ella.
- **112 comprobaciones locales de API**, incluidas 52 de validación/normalización de formularios mediante el validador MVC real y las 60 comprobaciones anteriores. Se verifican también reglas entre campos, mensajes de exceso, roles/rutas protegidas y errores de SQL no disponible. **No se conectó con HotelDB.**
- Compilación de backend correcta. `npm run typecheck` correcto durante la integración y compilación final `npm run build` correcta.
- Se conserva la advertencia previa del presupuesto inicial Angular: **530,13 kB frente a 500 kB**. No se aumentó el presupuesto para ocultarla ni se modificaron dependencias.
- `git diff --check` correcto; solo avisos de normalización de fin de línea LF/CRLF. Se corrigió durante la preparación una lectura con codificación de Windows que había alterado acentos en siete archivos editados; las pruebas finales se ejecutaron después de repararlos.

Comandos ejecutables localmente, sin publicar:

```powershell
dotnet build Hotel.Api -c Release --no-restore
dotnet run --project Hotel.Pruebas.Nube -c Release --no-restore
# Desde frontend/hotel-admin:
npm.cmd run typecheck
npm.cmd test -- --watch=false
npm.cmd run build
```

## No probado y pendiente

No se verificó visualmente esta fase en un navegador real de escritorio/móvil; las pruebas Angular utilizan DOM simulado. Se conservaron rejillas, estilos adaptables, navegación e identidad existentes, pero falta comprobar teclado, foco, mensajes largos, selectores y entrada numérica de Brave/Chrome/PWA en dispositivos reales. Tampoco se probó una transición entre versiones PWA ni sonido físico en esta fase.

No se consultaron ni compararon nuevamente las 240 habitaciones o los registros reales de Azure. La comprobación de 240 de la fase anterior corresponde a su copia aislada y **no se presenta como una nueva auditoría de producción**. Esta fase no abrió conexiones a esas bases ni cambió sus datos o credenciales.

No hay tablas, procedimientos ni migraciones nuevas por estas validaciones. **La versión preparada sigue siendo 018.** No se aplicaron 013–018 en Azure ni se actualizó el marcador de esquema en Oracle. El último esquema real previamente documentado era 012; no se volvió a confirmar aquí. Antes de una publicación futura deberán coordinarse y autorizarse las migraciones pendientes de las fases anteriores, la versión compatible de API y la revisión autenticada de los formularios.

Git continúa en `Pruebas`, HEAD `7391890`, sin nuevos commits ni archivos en staging. La publicación y las verificaciones de producción siguen pendientes.
