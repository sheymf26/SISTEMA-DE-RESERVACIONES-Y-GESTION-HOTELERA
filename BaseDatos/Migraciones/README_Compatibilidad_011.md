# Compatibilidad incremental del esquema anterior de HotelDB

La migración `011_Compatibilidad_Legado_y_010.sql` está dirigida al esquema local auditado en `Pruebas`, commit `187ef33`: versiones 001–009, sin `dbo.Persona`, una cuenta inicial JEFE con `IdUsuario=12`, un empleado con `IdEmpleado=IdUsuario=12`, 240 habitaciones y sin operaciones históricas de clientes, reservas, cocina o planilla. **Se detiene si esas precondiciones cambian.** No es un conversor genérico para bases con operaciones históricas.

## Orden y ejecución

La migración 011 contiene, en este orden: precondiciones, conversión de esquema, módulos vigentes extraídos del esquema de referencia, contenido de 010, adaptadores de identidades y registro de la versión 11. La 010 se registra primero; ambas versiones y todas las modificaciones se confirman en una única transacción. No ejecutar 010 por separado antes del puente.

El ejecutor comprueba la instancia `Jafet\SQLEXPRESS`, el nombre de la base y un respaldo completo de HotelDB con CHECKSUM registrado en msdb. Ejecuta RESTORE VERIFYONLY y verifica todas las filas originales por SHA256 antes de confirmar. Una falla revierte toda la migración. Si ya constan 10 y 11, no la ejecuta nuevamente.

```powershell
.\Aplicar_Compatibilidad_Local.ps1 -BaseDatos HotelDB_Compat010_Prueba_NOMBRE -Respaldo 'C:\ruta\HotelDB_respaldo_completo.bak'
# Solo después de restaurar una copia, ensayar la migración y aprobar las pruebas:
.\Aplicar_Compatibilidad_Local.ps1 -BaseDatos HotelDB -Respaldo 'C:\ruta\HotelDB_respaldo_completo_reciente.bak'
```

El respaldo debe restaurarse realmente en una copia con archivos propios, sin REPLACE. VERIFYONLY no sustituye ese ensayo. Mantener la copia restaurada y los respaldos; este ejecutor nunca elimina bases ni restaura encima de HotelDB.

## Decisiones de compatibilidad

- **Persona:** se copia el registro existente desde `rh.Empleado`, conservando exactamente Id=12, nombres, correo, teléfono e identificación. Se añaden las FK de Usuario y Empleado hacia Persona. Las contraseñas, sellos de seguridad, roles y permisos del Jefe no se actualizan.
- **Cuenta inicial de prueba:** por indicación del propietario, su tipo es `PENDIENTE`, con `EsCuentaInicialPrueba=1` e `IdentificacionLegado` conservada. Las excepciones CHECK solo aceptan esa combinación para IdPersona=12. Las personas nuevas conservan las reglas originales de CEDULA, DIMEX o PASAPORTE; no pueden usar PENDIENTE. La identificación de legado es inmutable. Para completar datos reales en el futuro se requieren valores confirmados y desactivar la marca de prueba dentro de la misma actualización válida.
- **Tablas antiguas:** se conservan tablas, columnas personales e IDENTITY. Los adaptadores de los tres procedimientos de alta insertan el IdPersona explícito mediante IDENTITY_INSERT y rellenan las columnas históricas. Ejecutan con propietario para no conceder ALTER a rol_api, conservando las comprobaciones de permiso funcional de 010. Su manejo de errores desactiva IDENTITY_INSERT. Un trigger de Persona sincroniza las columnas históricas al editar contactos.
- **EF y el trigger:** la extensión del DbContext desactiva OUTPUT directo para Persona. Permite SaveChanges con el trigger sin cambiar la lógica de los servicios ni el frontend.
- **MontoTotal:** el esquema antiguo lo calcula; el nuevo lo almacena como suma de precios nocturnos. SQL Server rechaza renombrar la columna calculada. Con la tabla expresamente vacía y sin dependencias de esa columna, se conserva íntegramente la fórmula como `MontoTotalLegado`, se retira la definición calculada de `MontoTotal` y se añade la columna almacenada con el mismo nombre esperado por el backend. No se elimina ningún dato ni tabla; una tabla con líneas históricas provoca una detención en vez de reconstruir importes.
- **PK de relaciones de seguridad:** se conservan las PK compuestas históricas y se agregan identificadores IDENTITY con restricciones UNIQUE para los mapeos EF. No cambian las asignaciones ni los permisos existentes.
- **Origen de intentos antiguos:** `LEG` significa desconocido de legado; no se deduce APP o WEB. Solo los intentos previos pueden usar LEG; el procedimiento vigente exige APP o WEB para nuevos registros.
- **Datos faltantes:** las nuevas estructuras de noches y operaciones se crean vacías únicamente porque se verificó que no hay operaciones históricas que convertir. CABYS queda NULL para los productos existentes. No se inventan datos personales, CABYS, temporadas, descuentos ni identificaciones fiscales. Se agregan únicamente parámetros operativos de la referencia y los contadores técnicos de documentos; se omiten los parámetros de ejemplo `FE_*`.
- **Módulos SQL:** se incorporan las definiciones vigentes de funciones, vistas, triggers y procedimientos del compañero. Los objetos adicionales de 001–009 permanecen. El archivo incluye las huellas SHA256 de las referencias utilizadas. No ejecuta el instalador ni sus catálogos de ejemplo.

## Validación

```powershell
dotnet build Hotel.slnx -c Release
dotnet run --project Hotel.Pruebas.Compatibilidad -c Release -- --base=HotelDB_Compat010_Prueba_NOMBRE
dotnet run --project Hotel.Pruebas.Compatibilidad -c Release -- --base=HotelDB --solo-lectura
dotnet run --project Hotel.Pruebas.Habitaciones -c Release
dotnet run --project Hotel.Pruebas.Nube -c Release
```

La suite de compatibilidad materializa todas las entidades y vistas EF, ejecuta los cinco reportes y comprueba habitaciones, Jefe, roles, empleado, perfil, cocina y planilla. En copias realiza altas de empleado/cliente/usuario con identidad compartida, horas, generación/anulación/aprobación/pago de planilla, reserva/noches/pago/check-in, producto CABYS de prueba, pedido hasta ENTREGADO, stock y sincronización de contactos. Usa rol_api en una identidad temporal de prueba. Todo se revierte y se compara SHA256 de todas las filas antes y después. Prueba también que las identificaciones inválidas y las altas sin autorización sean rechazadas.

El modo con fixtures **rechaza HotelDB**; en la base original solo admite `--solo-lectura`. No iniciar la API con tareas de mantenimiento contra datos reales durante estas comprobaciones. Ejecutar además DBCC CHECKDB y CHECKCONSTRAINTS sin reparación y verificar que todas las FK estén habilitadas y confiables.

La emisión fiscal real requiere configurar datos confirmados del emisor y CABYS: estos no se fabrican como parte de una migración de esquema.
