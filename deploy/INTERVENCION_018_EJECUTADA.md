# Intervención 018 ejecutada — pendiente del push del propietario

11 de diciembre de 2026, Costa Rica. [Evidencia agregada](INTERVENCION_018_EJECUTADA.json).

- **Oracle:** herramientas aprobadas instaladas con copia del desplegador anterior; mantenimiento HTTPS activo y drenado. Backend `f6fd9d6` conservado, detenido con salida 0 y `restart=no`. Se conservaron las credenciales existentes.
- **Azure:** 013 → 014 → 015 → 016 → 017 → 018 aplicadas una vez y verificadas individualmente. Esquema final **018**; integridad válida y política V2 **desactivada**.
- **Datos:** comparación de las columnas y filas originales mediante SHA-256: **65 tablas / 568 registros conservados**, incluidas 240 habitaciones, usuarios, credenciales protegidas, roles, empleados, reservaciones y pagos. El historial previo 001–012 también se conserva. Los nuevos catálogos y objetos se añaden al conjunto original.
- **Recuperación vigente:** BACPAC nuevo restaurado y comparado en una LocalDB nueva, luego detenida. Archivo y manifiesto privados bajo `%LOCALAPPDATA%\HotelDB-Migracion-Azure\Intervencion-20261212-045847-0928e375`; no incluirlos en Git. No se modificó HotelDB de SQLEXPRESS ni se sobrescribieron copias previas.
- **Contrato/marcador:** ambos **18**; validador local aprobado. Marcador anterior 12 preservado en una copia única de Oracle. El mantenimiento continúa en fase `drenado`.

El drenaje real se confirmó con cero sesiones, solicitudes y transacciones ajenas y suspensión de escritores confirmada por el propietario. Se corrigió el conteo de la transacción implícita `JSON SELECT` del propio observador, comprobando igualdad exacta con `CURRENT_TRANSACTION_ID()`. Una segunda conexión con transacción exclusivamente de lectura fue detectada; al cerrarla, el informe volvió a cero. No se ignoraron transacciones ajenas sin sesión ni se crearon operaciones ficticias del hotel.

Se añadieron un modo manual y su operador seguro a la herramienta existente de migración para obtener/verificar recuperación y ejecutar solamente los scripts aprobados. No se añadieron migraciones a Actions. No se hicieron commit, push, merge, rebase, cambio de rama, publicación de imágenes/Firebase, cambio comercial de Azure o activación V2.

## Acción inmediata del propietario

Desde la raíz del repositorio, utilizar los comandos entregados en el chat y el listado explícito `deploy/ARCHIVOS_PUBLICACION.txt`. El índice sigue vacío. El listado incluye las eliminaciones de los tres archivos apartados del árbol; no incorpora BACPAC ni archivos privados. Esa eliminación futura no retira el respaldo del historial público; su tratamiento autorizado permanece separado.

El push a `Pruebas` activará el workflow existente. Durante mantenimiento, el detector fuerza backend y frontend y el nuevo contenedor debe permanecer en solo sondas. **No reabrir porque termine Actions:** verificar ambos SHA, sondas, Hosting y compatibilidad antes de la reapertura administrativa explícita. No iniciar la imagen 012 detenida sobre Azure 018. Ante fallo, conservar cierre y recuperación compatible. V2 sigue desactivada.
