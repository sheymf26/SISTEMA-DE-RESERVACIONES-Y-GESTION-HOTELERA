# Recuperación Azure → Hetzner: esquema 018 operativo

> Informe histórico de la recuperación inicial. La actualización posterior a 020 se documenta en [ACTUALIZACION_019_020.md](ACTUALIZACION_019_020.md).

14 de diciembre de 2026, Costa Rica. [Evidencia agregada](RECUPERACION_AZURE_018.json).

## Resultado comprobado

Oracle utiliza **HotelDB de Hetzner**, mediante un túnel SSH persistente y SQL con TLS y certificado fijado. La imagen de la API continúa siendo **135d2f79d72b439186230478785cf9e2f5399eb1**; Firebase publica el mismo SHA y mantiene la URL https://hotel-api-cr.duckdns.org/api. No se reconstruyó funcionalmente la API ni se publicó Firebase.

- Esquema **001–018**. Se aplicaron solamente **013, 014, 015, 016, 017 y 018** sobre la copia recuperada.
- **82 tablas, 178 procedimientos, 240 habitaciones**. Al validar: 2 usuarios, 11 roles, 2 empleados, 1 reservación y 1 pago.
- Las columnas y filas originales de **65 tablas / 568 registros** coincidieron por SHA-256 con el respaldo. Se conservaron identificadores, hashes de contraseña del Jefe, roles y relaciones. ROWVERSION se excluyó de la comparación, como en el manifiesto original.
- CHECKDB y CHECKCONSTRAINTS aprobados; sin restricciones deshabilitadas o no confiables. Política V2 **desactivada**.
- /health y /health/ready: **200** localmente y por HTTPS público.
- Nueve GET autenticados: **200** en identidad, perfil, habitaciones, reportes, Recepción, categorías, productos, reservaciones y facturas. Sin token: **401**. CORS de Firebase correcto.
- El propietario confirmó personalmente que pudo iniciar sesión y abrir Dashboard, Recepción y Facturación.
- Se cerró el túnel SQL temporal de Windows y ready siguió respondiendo **200**. El tráfico SQL del backend circula entre los servidores, independientemente del PC.

Las consultas automatizadas usaron un JWT efímero generado en memoria en Oracle. No se imprimieron tokens ni se crearon sesiones persistentes, reservaciones, pagos o facturas ficticias. El ingreso manual del propietario sí constituye una sesión normal del sistema.

## Punto de recuperación y límite de los datos

Azure rechazó la lectura con **SQL 42119**: cuota gratuita mensual agotada. No se modificaron Azure, su modalidad ni su facturación.

Se eligió el BACPAC local más reciente verificable:

- Archivo: HotelDB-antes-013-a1ec4f4f44324530bb2fc6a06df608bf.bacpac.
- Punto de recuperación disponible: **11 de diciembre de 2026, 23:03:49, Costa Rica**.
- SHA-256: A5D47C82B63D0DC6D7569DA64C29B0F3CC39A0945A9E55CED7AAC01AB18A8B14.
- Incluye versiones **001–012**, 65 tablas, 154 procedimientos y 568 registros, con 240 habitaciones. Su recuperación aislada ya estaba documentada; ahora también se recuperó realmente en Hetzner.

**No puede afirmarse que esta copia contenga cambios posteriores a ese respaldo.** Azure permanece intacto para conciliarlos cuando permita lecturas o se aporte una exportación posterior. El último estado histórico comprobado de Azure era 018; no se pudo consultar su estado actual.

Las migraciones **019 y 020 y el script final del compañero no están disponibles en el repositorio local**. La versión verificable y publicada funcionalmente es 018.

## Accesos e infraestructura

Ambos servidores tienen hostname hotel-api; se identificaron por IP y clave de host SSH:

- Oracle: 129.213.78.248, ubuntu. La clave administrativa existente funcionó.
- Hetzner: 5.222.126.106, hoteladmin. La clave anterior estaba autorizada pero requería una frase de paso desconocida. Se conservó y se agregó una clave de recuperación; la conexión efectiva con ella fue comprobada. Archivo local: $env:USERPROFILE\.ssh\hetzner_hotel_recuperacion_20261213. Nunca copiarlo al repositorio.

Hetzner ejecuta SQL Server 2025 Express (motor 17, EngineEdition 4). La HotelDB del intento anterior estaba ONLINE pero **sin tablas, objetos de usuario ni historial de versiones**. Se conservaron una copia en frío verificada y un respaldo SQL nativo antes de importar. Se habilitó contained database authentication y la base recuperada tiene contención PARTIAL.

La cuenta SQL contenida de la API y rol_api se conservaron. Fue necesario restablecer en la copia recuperada **el mismo valor de contraseña SQL que ya utilizaba Oracle**, tomado del secreto existente; no se generó una credencial nueva ni se cambió el secreto original de Oracle. La cuenta conecta con rol_api y sin sysadmin ni db_owner. Los usuarios del hotel y sus contraseñas protegidas permanecieron intactos.

### Red privada y TLS

- Túnel de Oracle: hotel-sql-tunel.service, habilitado. Usuario de sistema sin privilegios; clave privada generada y conservada únicamente en Oracle.
- Escucha Oracle: **172.17.0.1:11433**, accesible solo desde docker0 / 172.17.0.0/16 mediante hotel-sql-red-privada.service.
- Destino SSH: hotel-sql-tunel@5.222.126.106, restringido a la IP de Oracle y a reenvío local hacia **127.0.0.1:1433**. Sin consola, contraseña, PTY, agente, X11 ni reenvío remoto. Se respaldó y validó sshd_config antes de recargarlo.
- El propietario autorizó en el firewall de Hetzner **TCP 22 desde 129.213.78.248/32**. No se abrió 1433.
- SQL escucha en sus direcciones predeterminadas, pero **hotel-sql-privado.service bloquea 1433 en toda interfaz distinta de lo, para IPv4 e IPv6**. SQL requiere ese servicio de protección antes de arrancar. Ambos servicios están habilitados y activos. La prueba externa IPv4 no accedió a 1433; no se realizó una conexión externa IPv6.
- Se intentó enlazar SQL explícitamente a loopback, pero produjo error 26023 al iniciar. Se repuso la configuración original, se recuperó el servicio y se aplicó el bloqueo específico con nftables; no se deshabilitaron otros controles.
- SQL fuerza TLS 1.2. Oracle conserva Encrypt=Mandatory y TrustServerCertificate=False, nombre esperado hotel-sql.hetzner.internal y coincidencia exacta con el certificado público montado en **/run/hotel/sql-hetzner.crt** como solo lectura.
- Certificado público en Oracle: /etc/hotel-api/sql-hetzner.crt. Vence el **14 de diciembre de 2027**. Renovar de forma coordinada certificado SQL y copia pública fijada en Oracle antes de esa fecha; ejecutar la sonda antes de sustituir la API.
- Backend: /etc/hotel-api/backend.env, root:600. Se conserva una copia privada de la configuración anterior. API únicamente en **127.0.0.1:8080**; Caddy y HTTPS permanecieron con su configuración previa.

No se reiniciaron los servidores completos para ensayar el arranque. Se verificaron las unidades habilitadas y las dependencias persistentes.

## Respaldos conservados

Copias locales privadas bajo **%LOCALAPPDATA%\HotelDB-Migracion-Hetzner**, con ACL para el propietario, SYSTEM y administradores. Ningún respaldo ni secreto se incorporó a Git.

| Archivo | Verificación |
|---|---|
| HotelDB_recuperada_018_002d214f6382420384fa7d41f701cdd5.bak | 13.855.232 bytes; BACKUP COPY_ONLY/CHECKSUM y RESTORE VERIFYONLY/CHECKSUM; SHA-256 51D03E8069B92A78304A9DCBC94F903EB1C436147D4EF4EF9C60EDA01A92A3CD |
| mssql-anterior.tar.gz | 7.385.704 bytes; copia con SQL detenido, 53 archivos comparados contra el archivo comprimido; SHA-256 0F3CD182FCF866AE471F60FA9DFA3AE2F0B9EDFA693D3ECB7A1A3783433D95D1 |

Las copias de Windows se compararon con sus SHA-256 de Hetzner. También se conserva el respaldo nativo de la base vacía anterior.

Ubicaciones de Hetzner:

- Respaldo final nativo: /var/opt/mssql/backup/hotel-recuperacion-20261214-31cf2a3a/.
- Estado previo en frío y copias de configuración: /var/backups/hotel/hotel-recuperacion-20261214-31cf2a3a/.
- Copias privadas de transferencia y BACPAC: /home/hoteladmin/hotel-recuperacion-20261214-31cf2a3a/.

DacFx completó la importación, pero la operación notificó una excepción criptográfica al finalizar y quedó pendiente retirar la confianza temporal del certificado en Windows. **No se repitió la importación sobre los datos**: se comprobó la copia existente por huellas e integridad y se retiró el certificado temporal con confirmación del propietario. Su ausencia en el almacén de confianza de Windows quedó verificada.

### Procedimiento de recuperación

1. Preservar el estado vigente y coordinar la suspensión de escritores antes de sustituir una base que ya contiene operaciones. No sobrescribir ni borrar HotelDB.
2. Comprobar la huella del BAK final; copiarlo de forma privada a una ubicación legible por mssql y confirmar el servidor de destino. Habilitar autenticación de bases contenidas únicamente en el SQL Server de recuperación si corresponde.
3. Ejecutar RESTORE VERIFYONLY WITH CHECKSUM y RESTORE FILELISTONLY. Obtener los nombres lógicos reales; no adivinarlos.
4. Ensayar RESTORE en una instancia/base aislada con nombres y archivos físicos nuevos mediante MOVE, sin WITH REPLACE sobre producción. Verificar datos, restricciones, historial 001–018 y usuario de API.
5. El BAK final contiene 018: **no volver a aplicar 013–018**. Si solo se recupera el BACPAC 012, consultar VersionEsquema y aplicar únicamente las versiones faltantes y compatibles.
6. Reponer de forma segura la configuración de TLS/túnel y la credencial original de la API si es necesario. Ejecutar la sonda de lectura y verificar las 240 habitaciones antes del cambio de conexión.

**No se ensayó una restauración completa del BAK final.** Sí se realizó VERIFYONLY con CHECKSUM, la recuperación real del BACPAC y la comparación completa del conjunto original.

## API y restauración del contenedor

El cambio reutilizó la imagen 135d2f7 y preservó el contenedor/configuración Azure anteriores. La recuperación operativa preparada usa **Hetzner**, en hotel-api-recuperacion-hetzner-* (detenido, restart=no). previous.json apunta a esa recuperación compatible con 018.

No usar el contenedor Azure anterior como recuperación operativa mientras Azure esté suspendido por cuota. Su conservación permite una intervención administrativa posterior sin perder la configuración original.

Se adaptó el desplegador existente para montar el certificado de solo lectura y una sonda externa validada para Hetzner. Se conservaron los límites de memoria y la restauración. Se aprobaron **14 pruebas del desplegador**, incluida restauración simulada y rechazo de certificado ausente/destino desconocido. No se forzó un fallo ni una restauración en producción. La sonda Linux real de la imagen en Oracle aprobó antes del cambio.

## Cambios preparados y siguiente paso

Archivos preparados: Program.cs y RecuperacionHetzner.cs de la herramienta manual, Program.cs de VerificarDespliegue, hotel-api-cd.py, test_despliegue.py y este informe/evidencia. No se hicieron commit, push, cambio de rama ni una ejecución nueva de Actions.

La próxima publicación debe incluir esos cambios de soporte a Hetzner en el commit del propietario. El workflow existente continúa siendo el mecanismo de publicación; **una nueva ejecución de Actions con estos cambios queda pendiente del push autorizado del propietario**.

Para completar la versión del compañero:

1. Obtener sus migraciones 019/020 o el script final y revisar diferencias frente a la HotelDB 018 recuperada.
2. Recuperar o conciliar posibles registros posteriores al punto de recuperación cuando haya una fuente disponible.
3. Preparar y ensayar exclusivamente los incrementos necesarios con respaldo nuevo y backend compatible.
4. El procedimiento MANTENIMIENTO_013_018.md es histórico y exige Azure/012 para confirmar drenaje; **no utilizar esa confirmación sobre Hetzner/018**. Adaptar una intervención coordinada para la futura versión antes de migrar.
5. Actualizar el contrato/marcador de esquema de Oracle solamente después de comprobar la nueva versión real y su compatibilidad. El marcador actual **permanece en 18**; no se modificó en esta intervención.
6. El propietario realizará commit y push cuando revise los cambios. Supervisar entonces el workflow existente y las sondas.

No se generaron APK ni datos ficticios; no se modificaron Firebase, la base local de SQLEXPRESS, credenciales del Jefe, la cuota de Azure ni recursos contratados.
