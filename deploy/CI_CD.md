# Publicación automática desde Pruebas

> Estado vigente: [preparación consolidada y condiciones de publicación](PREPARACION_FINAL_PUBLICACION.md). El contrato base se corrigió a **12**, igual que Azure comprobado; el backend preparado necesita 018 y su publicación continúa bloqueada hasta verificarla realmente.

> Preparación de la transición 013–018: [mantenimiento persistente y recuperación](oracle/MANTENIMIENTO_013_018.md). Sus cambios están preparados localmente; no se reinstaló el desplegador en Oracle. Durante el mantenimiento el workflow debe publicar ambos componentes en modo cerrado y nunca reabrir por sí solo.

Cada push a `Pruebas` publicará los componentes afectados que superen las pruebas.
Esta rama es pública en el sentido de despliegue: un cambio aprobado por CI llega
al entorno público, tanto si lo sube Jafet como su compañero. Revisar el código
antes de hacer push. No hay runners en computadoras personales.

## Workflow y comportamiento

`.github/workflows/publicar-pruebas.yml` coordina tres trabajos:

1. `cambios`: compara HEAD con el SHA real del contenedor de Oracle y con el
   marcador de Firebase. Esto incluye cambios pendientes de ejecuciones fallidas
   o sustituidas en la cola. Si aún no hay marcador/versiones, publica ambos.
2. `backend`: compila .NET 10, ejecuta las pruebas existentes Nube y Habitaciones
   sin SQL real, valida el contrato de esquema y prueba los scripts de CI/CD.
   Construye el Dockerfile existente para linux/amd64 en GitHub, lo etiqueta con
   el SHA y transmite un archivo comprimido por SSH con verificación SHA-256.
   No necesita Docker Hub, GHCR, PAT ni contraseña de Azure en GitHub.
3. `frontend`: espera a que termine bien el backend si ambos cambiaron; ejecuta
   `npm ci`, `npm test`, `npm run build:hosting` (build predeterminado production),
   validación de API y PWA. Publica solo Hosting de `sistema-del-hotel` mediante
   Firebase CLI 15.34.1 y verifica el SHA y la configuración desde Internet.

Solo frontend: no construye Docker. Solo backend: no publica Hosting. Archivos
compartidos de CI/CD afectan ambos. Documentación sin cambios relevantes no
publica componentes. Manual: Actions → Publicar Pruebas → Run workflow, rama
`Pruebas`, componente `automatico`, `backend`, `frontend` o `ambos`.

La concurrencia global no cancela un despliegue en marcha. Un push más reciente
puede reemplazar una ejecución pendiente; la siguiente compara contra lo realmente
publicado. Se rechazan SHAs antiguos antes de publicar. Oracle además utiliza un
bloqueo exclusivo. Si ambos cambian y el backend falla, Firebase no se publica.
No hay transacción atómica entre proveedores: el frontend anterior debe seguir
siendo compatible durante el reemplazo. Si falla Firebase después de actualizar
el backend, se conserva el backend saludable y el siguiente push reintenta lo pendiente.

## Preparación inicial: secretos (una vez)

En [Settings → Secrets and variables → Actions → New repository secret](https://github.com/sheymf26/SISTEMA-DE-RESERVACIONES-Y-GESTION-HOTELERA/settings/secrets/actions)
crear exactamente estos secretos. No pegarlos en chats ni archivos del repositorio:

| Nombre | Valor y generación segura | Uso |
| --- | --- | --- |
| `ORACLE_DEPLOY_KEY` | Contenido completo de la clave privada dedicada `C:\Users\jafet\AppData\Local\HotelDB-CICD\oracle-actions-ed25519`, generada con ssh-keygen ed25519 sin frase de paso y ACL privada. No es la clave personal. | SSH automatizado como `hotel-deploy`. |
| `ORACLE_KNOWN_HOSTS` | Contenido de `C:\Users\jafet\AppData\Local\HotelDB-CICD\oracle-known-hosts`, copiado del host previamente verificado. | Exigir la identidad de Oracle con StrictHostKeyChecking=yes. No sustituir por ssh-keyscan sin verificar la huella. |
| `FIREBASE_SERVICE_ACCOUNT_SISTEMA_DEL_HOTEL` | JSON de una cuenta de servicio exclusiva del proyecto `sistema-del-hotel`, generada en Google Cloud IAM → Service Accounts → Keys → Add key → JSON. Guardar la descarga en carpeta local privada fuera de Git. | Publicar exclusivamente Firebase Hosting. |

Para Firebase: seleccionar el proyecto **sistema-del-hotel**, crear la cuenta
`hotel-github-hosting` y asignarle **Firebase Hosting Admin**
(`roles/firebasehosting.admin`) y **API Keys Viewer**
(`roles/serviceusage.apiKeysViewer`). No conceder Owner/Editor, administración
de Authentication ni Cloud Run: este flujo no crea previews ni usa esos servicios.
No cambiar la facturación ni habilitar servicios nuevos. Si una política impide
crear claves, usar Workload Identity Federation en una configuración posterior;
no inventar credenciales ni recurrir a tokens personales antiguos.

El JSON se valida contra el proyecto exacto y se escribe solo en un archivo
temporal 600 del runner, eliminado al terminar. La clave SSH también es temporal.
Las acciones están fijadas por SHA y el token de GitHub tiene contents:read;
solo los trabajos de despliegue declaran deployments:write para sus registros.

En Settings → Actions → General, habilitar Actions y permitir las tres acciones
oficiales usadas. El workflow crea/utiliza los entornos `hotel-oracle` y
`hotel-firebase`; limitar sus deployment branches a `Pruebas`. No añadir aprobación
manual obligatoria si se requiere operación desatendida. Los secretos se definen
a nivel repositorio porque la detección también necesita consultar Oracle.

Comprobar que la regla SSH de OCI permite conexiones de runners hospedados en
GitHub. Si solo admite la IP personal, el workflow no podrá entrar. No se amplió
ninguna regla OCI en esta preparación. Una clave forzada no sustituye al firewall.
No abrir 8080, 1433 ni la API administrativa de Docker.

## Preparación inicial: Oracle

El acceso dedicado se instala una vez con la cuenta administrativa, sin detener
la API: copiar `deploy/oracle/cd/` y únicamente la clave **pública** dedicada a un
directorio temporal de Oracle y ejecutar:

```sh
sudo sh instalar.sh /ruta/segura/oracle-actions-ed25519.pub
```

El instalador deja `/usr/local/sbin/hotel-api-cd`, un forced command SSH y una
regla sudo limitada a esa entrada. `hotel-deploy` no pertenece al grupo docker;
no obtiene shell, SCP, túneles ni lectura del .env. No se copia la clave privada
personal ni la dedicada a Oracle. Los archivos privilegiados solo los cambia root.
Cambiar este código de infraestructura requiere reinstalación administrativa
explícita; no se permite a un push reemplazar el programa privilegiado del host.

El servidor conserva `/etc/hotel-api/backend.env` (root:root, 600), JWT, conexión
Azure, proxy, carpetas de fotos y opciones de tareas automáticas. **No activar**
Mantenimiento, Hacienda o Correo como parte de esta automatización. La imagen
nueva recibe el mismo entorno, con usuario 1654, 384 MiB, rootfs solo lectura,
datos `/data` persistentes, puerto 127.0.0.1:8080 y reinicio unless-stopped.
Caddy no se modifica. Construcción y compilación ocurren únicamente en GitHub.

## Esquema y restauración

`deploy/VerificarDespliegue/esquema-minimo.txt` declara la versión mínima (12, desde la migración 012).
El servidor compara la etiqueta `hotel.esquema.minimo` de la imagen con
`/var/lib/hotel-api/cd/esquema-verificado.txt`, protegido por root. El valor inicial
11 corresponde a la migración ya validada antes de este trabajo; el despliegue
nunca lo incrementa. Para una futura migración, verificarla administrativamente
y actualizar ese archivo solo después de aprobarla. La cuenta API no tiene SELECT
sobre VersionEsquema (error 229 comprobado). La 018 preparada añade únicamente ejecución de `res.sp_VerificarEsquemaAplicacion`: devuelve un conteo de versiones con contexto del propietario, sin conceder SELECT directo a la tabla. La sonda y readiness nuevos usan ese procedimiento; no se cambió la cuenta ni sus permisos en Azure durante esta preparación.
El Dockerfile incluye una sonda de lectura compilada con el modelo actual.
Antes de parar la versión funcional, un contenedor temporal limitado a 192 MiB
materializa una habitación mediante EF y comprueba el inventario de 240.
Si la versión/lectura falla, la API anterior sigue funcionando. No se ejecutan
migraciones, instalación inicial, EnsureCreated ni aprovisionamiento del Jefe.

Quien introduzca SQL incompatible debe declarar la versión necesaria y revisarlo
manualmente antes del despliegue; agregar un script numerado superior al contrato
bloquea CI. La sonda no pretende auditar las 51 tablas ni garantizar todos los
módulos: cambios de contrato requieren pruebas específicas sin escrituras reales.

El reemplazo detiene y renombra el contenedor anterior, nunca lo elimina. Exige
200 y `estado:ok` en health y ready, locales y HTTPS, y verifica la identidad de
la imagen y que el archivo de secretos no cambió. Ante fallo restaura el anterior.
El registro privado está en `/var/lib/hotel-api/cd/historial.jsonl`, con SHA y
resultado, sin contraseñas. Un despliegue interrumpido conserva `active.json`
para recuperación. SIGKILL o apagado abrupto pueden requerir el siguiente comando.

Restauración administrativa de la última versión conservada:

```sh
sudo /usr/local/sbin/hotel-api-cd rollback
sudo /usr/local/sbin/hotel-api-cd status
```

También puede ejecutarse `rollback` por SSH con la clave restringida. Verificar
los dos endpoints después. La próxima ejecución compara con la versión efectiva
restaurada. `workflow_dispatch` permite forzar backend/ambos para volver a publicar
HEAD sin necesitar cambios artificiales. No ejecutar `docker system prune` como
parte del flujo; las versiones se conservan para restauración. Vigilar disco y
retirar versiones antiguas solo mediante mantenimiento revisado que conserve un
respaldo funcional. Puede haber unos segundos de indisponibilidad durante el cambio;
no se ejecutan simultáneamente dos APIs de 384 MiB en la VM de 1 GiB.

## Activación y verificación real

1. Completar instalación única de Oracle y configurar los tres secretos.
2. Revisar `git diff` y los archivos nuevos; incluir los cambios locales previos
   requeridos (modelo compatible con Persona, migración 011 como documentación y
   configuración pública de la API). No incluir respaldos, claves o .env.
3. Tras autorizar el primer despliegue, hacer commit y push a `Pruebas`.
   El push inicia automáticamente el workflow. Si el contenedor previo carece
   de marcador SHA, la detección selecciona backend aunque el commit anterior
   de Oracle no aparezca en la comparación Git.
4. Ver Actions → Publicar Pruebas: `backend` y `frontend` verdes, sus resúmenes con
   SHA, los registros de Environments y los endpoints públicos. El marcador
   `https://sistema-del-hotel.web.app/deploy-version.json` identifica el frontend.
5. Si falla un paso, consultar el job fallido; no ejecutar SQL para intentar
   solucionar automáticamente una incompatibilidad. Usar Run workflow para reintentar.

**No está demostrada una publicación mediante Actions hasta una ejecución real
exitosa después de subir el commit y configurar secretos.** Las comprobaciones
locales no sustituyen esa evidencia. No se configuró facturación ni un registro
de imágenes de pago; aplican los límites propios de Actions del repositorio.

Referencias: [concurrencia de Actions](https://docs.github.com/en/actions/concepts/workflows-and-actions/concurrency),
[autenticación de Firebase CLI](https://firebase.google.com/docs/cli),
[permisos de la cuenta de Hosting](https://github.com/FirebaseExtended/action-hosting-deploy/blob/main/docs/service-account.md).
