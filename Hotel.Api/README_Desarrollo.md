# Desarrollo local

Las instrucciones vigentes de conexión, JWT, aprovisionamiento, migraciones y ejecución están en [BaseDatos/README_BD.md](../BaseDatos/README_BD.md). Mantener una sola guía para evitar órdenes de migración contradictorios.

La API conserva el contexto, los ejecutores, el worker de Reservas, CORS y UserSecretsId existentes. No se incorporan secretos a appsettings ni se aprovisiona una cuenta al iniciar normalmente.

La preparación de Production, Docker, proxy, CORS y estado sin SQL se documenta en [DESPLIEGUE.md](DESPLIEGUE.md). Las instrucciones de migraciones no forman parte de este despliegue.
