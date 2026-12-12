#!/usr/bin/python3
"""Administración local root. Nunca se expone en ssh-entry ni en sudoers de Actions."""
import datetime, fcntl, importlib.machinery, importlib.util, json, os, pathlib, re, subprocess, sys, urllib.request, uuid

cd=None
CADDY=pathlib.Path('/etc/caddy/Caddyfile')
CONFIGS=pathlib.Path('/usr/local/lib/hotel-api-cd')
FRONT='https://sistema-del-hotel.web.app'

def fail(message):raise cd.DeployError(message)

def caddy(closed):
    source=CONFIGS/('Caddyfile.mantenimiento' if closed else 'Caddyfile.abierto')
    # Configuraciones aprobadas y propiedad de root, no una ruta recibida del cliente.
    if source.is_symlink() or source.stat().st_uid!=0 or source.stat().st_mode&0o022:
        fail('Configuración Caddy no protegida')
    for command in (['caddy','validate','--config',str(source),'--adapter','caddyfile'],):
        if subprocess.run(command,capture_output=True,timeout=30).returncode:fail('Validación Caddy rechazada')
    backup=cd.ROOT/('Caddyfile-antes-'+uuid.uuid4().hex)
    backup.write_bytes(CADDY.read_bytes());backup.chmod(0o600)
    temporary=CADDY.with_name('Caddyfile.hotel-'+uuid.uuid4().hex)
    with open(temporary,'xb') as file:file.write(source.read_bytes());file.flush();os.fsync(file.fileno())
    temporary.chmod(0o644);os.replace(temporary,CADDY)
    if subprocess.run(['caddy','reload','--config',str(CADDY),'--adapter','caddyfile'],capture_output=True,timeout=30).returncode:
        fail('Recarga Caddy falló; conservar cierre y revisar')

def status():
    m=cd.maintenance_state();c=cd.inspect('hotel-api')
    return {'mantenimiento':bool(m),'fase':m.get('fase') if m else 'abierto',
            'nonce':m.get('nonce') if m else None,'running':c['State']['Running'],
            'solo_sondas':cd.quiet(c),'sha':cd.sha(c)}

def stop():
    cd.docker('update','--restart','no','hotel-api')
    cd.docker('stop','--time','120','hotel-api',timeout=150)
    c=cd.inspect('hotel-api')
    if c['State']['Running'] or c['State'].get('Restarting') or c['State'].get('Pid',0):
        fail('El contenedor no confirmó su detención')
    return c['State'].get('ExitCode')

def enable():
    m=cd.maintenance_state()
    if m and m.get('fase')=='drenado':
        c=cd.inspect('hotel-api')
        if (not c['State']['Running'] or cd.quiet(c)) and CADDY.read_bytes()==(CONFIGS/'Caddyfile.mantenimiento').read_bytes():return status()
    if (cd.ROOT/'active.json').exists():fail('Resolver primero el despliegue interrumpido')
    if not m:
        # No sustituir una configuración ajena: requiere aprobación previa del baseline.
        if CADDY.read_bytes()!=(CONFIGS/'Caddyfile.abierto').read_bytes():fail('Caddy difiere del baseline aprobado')
        c=cd.inspect('hotel-api')
        if not re.fullmatch('[0-9a-f]{40}',cd.sha(c) or ''):fail('No se conoce SHA del contenedor original')
        m={'activo':True,'objetivo':18,'fase':'cerrando','nonce':uuid.uuid4().hex,'original_sha':cd.sha(c)}
    m['fase']='cerrando';cd.record(cd.ROOT/'mantenimiento.json',m)
    try:caddy(True)
    except BaseException:
        # Si Caddy no cerró, impedir escrituras igualmente deteniendo la API.
        stop();raise
    exit_code=stop()
    m.update(fase='detenido_pendiente_sql',codigo_salida=exit_code)
    cd.record(cd.ROOT/'mantenimiento.json',m)
    return status()

def drain_report(m):
    path=cd.ROOT/'drenaje.json'
    if path.is_symlink() or path.stat().st_uid!=0 or path.stat().st_mode&0o777!=0o600 or path.stat().st_size>16384:
        fail('Informe de drenaje no protegido')
    return validate_report(m,json.loads(path.read_text()))

def validate_report(m,r):
    date=datetime.datetime.fromisoformat(r['fecha_utc'].replace('Z','+00:00'))
    age=(datetime.datetime.now(datetime.timezone.utc)-date).total_seconds()
    if not -5<=age<=120 or r.get('nonce')!=m['nonce'] or r.get('servidor')!='hotel-sql-progra-2026' or r.get('base')!='HotelDB':
        fail('Informe de drenaje caducado o de otro destino/intervención')
    if r.get('visibilidad_completa') is not True or any(type(r.get(k)) is not int or r[k]!=0 for k in ('sesiones_ajenas','solicitudes_ajenas','transacciones_ajenas')):
        fail('Hay conexiones/operaciones ajenas o no se puede acreditar visibilidad SQL')
    return r

def confirm_drain():
    m=cd.maintenance_state()
    if not m:fail('Primero activar mantenimiento')
    c=cd.inspect('hotel-api')
    if c['State']['Running']:fail('Detener el contenedor antes de confirmar drenaje')
    r=drain_report(m)
    if r.get('version_esquema')!=12:fail('Revisar manualmente el estado parcial del esquema')
    m.update(fase='drenado',backend_verificado=None)
    cd.record(cd.ROOT/'mantenimiento.json',m)
    return status()

def frontend_verified(commit):
    for path,expected in [('/deploy-version.json',{'sha':commit}),('/assets/configuracion-publica.json',{'apiBaseUrl':cd.PUBLIC+'/api'})]:
        request=urllib.request.Request(FRONT+path,headers={'Cache-Control':'no-cache'})
        with urllib.request.urlopen(request,timeout=15) as response:
            data=json.load(response)
            if response.status!=200 or data!=expected:fail('Frontend o URL de API no coinciden')

def disable(commit):
    m=cd.maintenance_state()
    if not m:return status() # idempotente, nunca sustituye un contenedor ya abierto
    if m.get('fase')!='drenado' or m.get('backend_verificado')!=commit or (cd.ROOT/'active.json').exists():
        fail('Faltan backend verificado o recuperación del despliegue')
    current=cd.inspect('hotel-api')
    if not current['State']['Running'] or not cd.quiet(current) or cd.sha(current)!=commit:
        fail('El backend esperado no está ejecutándose en modo solo sondas')
    if int((cd.ROOT/'esquema-verificado.txt').read_text().strip())!=18:fail('Esquema verificado no es 18')
    secret_hash=cd.safe_env();frontend_verified(commit)
    image=current['Config']['Image']
    cd.preflight(image,18)
    if not cd.healthy():fail('Sondas reales no disponibles; mantenimiento conservado')
    backup='hotel-api-mantenimiento-'+uuid.uuid4().hex[:12]
    m.update(fase='reabriendo',contenedor_solo_sondas=backup)
    cd.record(cd.ROOT/'mantenimiento.json',m)
    try:
        stop();cd.docker('rename','hotel-api',backup)
        cd.docker(*cd.run_args(image,maintenance=False))
        if not cd.healthy() or cd.sha(cd.inspect('hotel-api'))!=commit or cd.safe_env()!=secret_hash:
            fail('Reapertura no saludable; conservar mantenimiento')
        # Base de recuperación compatible, detenida y sin tareas: no conservar la imagen antigua como rollback operativo.
        recovery='hotel-api-recuperacion-'+uuid.uuid4().hex[:12]
        create=cd.run_args(image,name=recovery,maintenance=False)
        create[create.index('unless-stopped')]='no'
        cd.docker('create',*create[2:])
        cd.record(cd.ROOT/'recuperacion-minima.json',{'esquema':18,'protocolo':'1'})
        cd.record(cd.ROOT/'previous.json',{'old':recovery,'sha_anterior':commit,'sha_nuevo':commit,'env_sha256':secret_hash})
        caddy(False)
        (cd.ROOT/'mantenimiento.json').unlink()
        cd.event({'resultado':'mantenimiento_finalizado','sha':commit})
    except BaseException:
        # No reutilizar restore(): recuperamos explícitamente la imagen quieta, no la antigua.
        names=cd.docker('ps','-a','--format','{{.Names}}').splitlines()
        if backup in names:
            if 'hotel-api' in names:
                stop();cd.docker('rename','hotel-api','hotel-api-reapertura-fallida-'+uuid.uuid4().hex[:12])
            cd.docker('rename',backup,'hotel-api');cd.docker('start','hotel-api')
        m['fase']='drenado';cd.record(cd.ROOT/'mantenimiento.json',m)
        caddy(True)
        raise
    return status()

def abort_before_migrations():
    m=cd.maintenance_state()
    if not m:return status()
    if (cd.ROOT/'active.json').exists():fail('Resolver primero el despliegue interrumpido')
    if drain_report(m).get('version_esquema')!=12:fail('No volver a la imagen antigua después de migrar')
    current=cd.inspect('hotel-api')
    if cd.sha(current)!=m['original_sha'] or current['State']['Running']:fail('El contenedor original no está detenido')
    try:
        cd.docker('update','--restart','unless-stopped','hotel-api');cd.docker('start','hotel-api')
        if not cd.healthy():fail('El contenedor original no está saludable')
        caddy(False);(cd.ROOT/'mantenimiento.json').unlink()
    except BaseException:
        stop();caddy(True);raise
    return status()

def main(args):
    if not hasattr(os,'getuid') or os.getuid()!=0:raise PermissionError('Solo administración local root')
    os.umask(0o077)
    with open(cd.ROOT/'lock','a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        if args==['estado']:return status()
        if args==['activar']:return enable()
        if args==['confirmar-drenaje','--escritores-externos-controlados']:return confirm_drain()
        if args==['cancelar-antes-de-migrar','--confirmo-esquema-012']:return abort_before_migrations()
        if len(args)==3 and args[0]=='desactivar' and re.fullmatch('[0-9a-f]{40}',args[1]) and args[2]=='--publicaciones-verificadas':return disable(args[1])
        fail('Comando administrativo no permitido')

if __name__=='__main__':
    loader=importlib.machinery.SourceFileLoader('hotel_cd','/usr/local/sbin/hotel-api-cd')
    spec=importlib.util.spec_from_loader(loader.name,loader);cd=importlib.util.module_from_spec(spec);loader.exec_module(cd)
    try:print(json.dumps(main(sys.argv[1:])))
    except Exception as error:
        print(json.dumps(cd.error_record(error)),file=sys.stderr);sys.exit(1)
