#!/usr/bin/python3
"""Entrada privilegiada limitada. No acepta comandos shell ni rutas del cliente."""
import datetime, fcntl, hashlib, json, os, pathlib, re, signal, subprocess, sys, time, urllib.request, uuid

ROOT=pathlib.Path('/var/lib/hotel-api/cd')
ENV=pathlib.Path('/etc/hotel-api/backend.env')
PUBLIC='https://hotel-api-cr.duckdns.org'
SQL_CERT=pathlib.Path('/etc/hotel-api/sql-hetzner.crt')
SQL_PROBE=pathlib.Path('/usr/local/lib/hotel-api-cd/VerificarDespliegue.Hetzner.dll')

class DeployError(Exception):
    def __init__(self,detail,*,stage=None,exit_code=None,error_type=None,sql_number=None,duration_ms=None,probe_ms=None):
        super().__init__(detail)
        self.stage=stage;self.exit_code=exit_code;self.error_type=error_type
        self.sql_number=sql_number;self.duration_ms=duration_ms;self.probe_ms=probe_ms

def probe_result(stderr):
    # Solo aceptar campos tipados de la sonda; nunca reenviar la salida de Docker.
    for line in stderr.splitlines():
        if not line.startswith('HOTEL_PREFLIGHT_RESULT='):continue
        try:data=json.loads(line.split('=',1)[1])
        except (ValueError,TypeError):continue
        if not isinstance(data,dict):continue
        stage=data.get('etapa')
        if stage not in ('configuracion','conexion','esquema','lectura_habitaciones'):stage='sonda_docker'
        kind=data.get('tipo')
        if not isinstance(kind,str) or not re.fullmatch('[A-Za-z][A-Za-z0-9.]{0,79}',kind):kind=None
        sql=data.get('numero_sql')
        if type(sql) is not int or not -2147483648<=sql<=2147483647:sql=None
        duration=data.get('duracion_ms')
        if type(duration) is not int or not 0<=duration<=600000:duration=None
        return {'stage':stage,'error_type':kind,'sql_number':sql,'probe_ms':duration}
    return {'stage':'sonda_docker','error_type':None,'sql_number':None,'probe_ms':None}

def docker(*args,timeout=90,probe=False):
    start=time.monotonic()
    try:p=subprocess.run(['docker',*args],capture_output=True,text=True,timeout=timeout)
    except subprocess.TimeoutExpired:
        raise DeployError('Operación Docker agotó el tiempo',stage='sonda_docker' if probe else 'docker.'+args[0],
                          error_type='TimeoutExpired',duration_ms=round((time.monotonic()-start)*1000)) from None
    elapsed=round((time.monotonic()-start)*1000)
    if p.returncode:
        fields=probe_result(p.stderr) if probe else {'stage':'docker.'+args[0],'error_type':None,'sql_number':None,'probe_ms':None}
        raise DeployError('Sonda de lectura previa falló' if probe else 'Operación Docker rechazada: '+args[0],
                          exit_code=p.returncode,duration_ms=elapsed,**fields)
    if probe:print(json.dumps({'resultado':'sonda_ok','duracion_ms':elapsed}),flush=True)
    return p.stdout.strip()

def error_record(error):
    # Solo campos explícitos y tipados; ni stdout/stderr, ni mensajes SQL.
    payload={'resultado':'error','tipo':type(error).__name__,
             'detalle':str(error) if isinstance(error,DeployError) else 'Consultar estado privado en servidor'}
    if isinstance(error,DeployError):
        payload.update(etapa=error.stage,codigo_salida=error.exit_code,tipo_excepcion=error.error_type,
                       numero_sql=error.sql_number,duracion_ms=error.duration_ms,duracion_sonda_ms=error.probe_ms)
    return payload

def inspect(name):return json.loads(docker('inspect',name))[0]

def sha(c):return c['Config'].get('Labels',{}).get('org.opencontainers.image.revision') if c['Config'].get('Labels') else None

def record(path,data):
    temp=path.with_suffix('.tmp')
    fd=os.open(temp,os.O_WRONLY|os.O_CREAT|os.O_TRUNC,0o600)
    with os.fdopen(fd,'w') as f:json.dump(data,f);f.flush();os.fsync(f.fileno())
    os.replace(temp,path)

def event(data):
    data['utc']=datetime.datetime.now(datetime.timezone.utc).isoformat()
    with open(ROOT/'historial.jsonl','a') as f:f.write(json.dumps(data)+'\n')
    print(json.dumps(data),flush=True)

def maintenance_state():
    path=ROOT/'mantenimiento.json'
    if not path.exists():return None
    try:
        value=json.loads(path.read_text())
        if value.get('activo') is not True or value.get('objetivo')!=18:raise ValueError()
        return value
    except Exception:raise DeployError('Estado de mantenimiento inválido; conservar cierre y revisar') from None

def quiet(container):
    return 'Despliegue__SoloSondas=true' in container['Config'].get('Env',[])

def healthy(public=True,attempts=30):
    urls=['http://127.0.0.1:8080/health','http://127.0.0.1:8080/health/ready']
    if public:urls += [PUBLIC+'/health',PUBLIC+'/health/ready']
    for _ in range(attempts):
        try:
            for url in urls:
                with urllib.request.urlopen(url,timeout=7) as r:
                    if r.status!=200 or json.load(r).get('estado')!='ok':raise DeployError('Sonda no saludable')
            return True
        except Exception:time.sleep(3)
    return False

def safe_env():
    if ENV.stat().st_uid!=0 or ENV.stat().st_mode&0o777!=0o600:raise DeployError('Permisos del secreto incorrectos')
    pairs=dict(line.split('=',1) for line in ENV.read_text().splitlines() if line and not line.startswith('#') and '=' in line)
    if not pairs.get('ConnectionStrings__HotelDB'):raise DeployError('Falta conexión SQL privada')
    for name in ['Mantenimiento','Hacienda','Correo']:
        if pairs.get(name+'__Habilitado','').lower()!='false':raise DeployError('Conservar tareas automáticas deshabilitadas hasta autorización separada')
    return hashlib.sha256(ENV.read_bytes()).hexdigest()

def sql_mounts(probe=False):
    # Solo el destino privado aprobado; los archivos son administrados por root.
    if not ENV.exists():return []  # safe_env() rechaza un secreto ausente antes de publicar.
    pairs=dict(line.split('=',1) for line in ENV.read_text().splitlines() if line and not line.startswith('#') and '=' in line)
    target=pairs.get('HOTEL_SQL_DESTINO','azure')
    if target=='azure':return []
    if target!='hetzner':raise DeployError('Destino SQL no aprobado')
    files=[(SQL_CERT,'/run/hotel/sql-hetzner.crt')]
    if probe:files.append((SQL_PROBE,'/app/comprobacion/VerificarDespliegue.dll'))
    args=[]
    for source,destination in files:
        try:
            if source.is_symlink() or not source.is_file():raise ValueError()
            info=source.stat()
            if info.st_uid!=0 or info.st_mode&0o022:raise ValueError()
        except (OSError,ValueError):
            raise DeployError('Falta archivo SQL privado de confianza o sus permisos son incorrectos') from None
        args+=['--mount','type=bind,src='+str(source)+',dst='+destination+',readonly']
    return args

def run_args(image,name='hotel-api',maintenance=None):
    closed=bool(maintenance_state()) if maintenance is None else maintenance
    args=['run','-d','--name',name,'--restart','unless-stopped','--publish','127.0.0.1:8080:8080',
            '--memory','384m','--memory-swap','384m','--cpus','0.5','--pids-limit','128',
            '--user','1654:1654','--read-only','--cap-drop','ALL','--security-opt','no-new-privileges:true',
            '--tmpfs','/tmp:rw,noexec,nosuid,size=64m','--mount','type=bind,src=/var/lib/hotel-api/data,dst=/data',
            '--env-file',str(ENV),'--log-driver','local','--log-opt','max-size=5m','--log-opt','max-file=3',
            '--env','Despliegue__SoloSondas='+str(closed).lower()]
    if closed:
        args+=['--env','HOTEL_ESQUEMA_REQUERIDO=18']
        for worker in ('Mantenimiento','Hacienda','Correo','Notificaciones'):
            args+=['--env',worker+'__Habilitado=false']
    return args+sql_mounts()+[image]

def preflight(image,required):
    # Solo SELECT: comprueba también el historial REAL, no solo el marcador administrativo.
    docker('run','--rm','--memory','192m','--memory-swap','192m','--cpus','0.5','--pids-limit','128',
           '--user','1654:1654','--read-only','--cap-drop','ALL','--security-opt','no-new-privileges:true',
           '--tmpfs','/tmp:rw,noexec,nosuid,size=32m','--env-file',str(ENV),*sql_mounts(probe=True),
           '--env','HOTEL_ESQUEMA_REQUERIDO='+str(required),'--entrypoint','dotnet',image,
           '/app/comprobacion/VerificarDespliegue.dll',timeout=150,probe=True)

def restore(journal):
    names=docker('ps','-a','--format','{{.Names}}').splitlines()
    old=journal['old']
    if maintenance_state():
        # El esquema puede haber avanzado: una imagen antigua NO puede volver a escribir.
        if 'hotel-api' in names:
            docker('update','--restart','no','hotel-api')
            docker('stop','--time','120','hotel-api',timeout=150)
            if old in names:docker('rename','hotel-api','hotel-api-cd-fallido-'+uuid.uuid4().hex[:12])
        if old in names:
            docker('update','--restart','no',old)
            docker('stop','--time','120',old,timeout=150)
            docker('rename',old,'hotel-api')
        elif 'hotel-api' not in names:raise DeployError('Falta contenedor de recuperación; mantenimiento conservado')
        (ROOT/'active.json').unlink(missing_ok=True)
        event({'resultado':'recuperacion_contenida','mantenimiento':True,'running':False})
        return
    floor=ROOT/'recuperacion-minima.json'
    if floor.exists():
        minimum=json.loads(floor.read_text())
        candidate=inspect(old if old in names else 'hotel-api')
        labels=candidate['Config'].get('Labels') or {}
        if (not str(labels.get('hotel.esquema.minimo','')).isdigit() or
            int(labels['hotel.esquema.minimo'])<minimum['esquema'] or
            labels.get('hotel.mantenimiento.protocolo')!=minimum['protocolo'] or quiet(candidate)):
            raise DeployError('Imagen de recuperación incompatible; no se inició ni se detuvo la versión actual')
    # Si todavía no se renombró, el contenedor original sigue siendo hotel-api.
    if old not in names:
        if 'hotel-api' not in names:raise DeployError('Falta contenedor de restauración')
        docker('update','--restart','unless-stopped','hotel-api');docker('start','hotel-api')
        if not healthy():raise DeployError('Contenedor original no está saludable')
        (ROOT/'active.json').unlink(missing_ok=True)
        event({'resultado':'original_conservado','sha':sha(inspect('hotel-api'))});return
    if 'hotel-api' in names:
        docker('stop','--time','20','hotel-api')
        docker('rename','hotel-api','hotel-api-cd-fallido-'+uuid.uuid4().hex[:12])
    docker('rename',old,'hotel-api');docker('update','--restart','unless-stopped','hotel-api');docker('start','hotel-api')
    if not healthy():raise DeployError('Contenedor anterior restaurado pero sondas no disponibles')
    (ROOT/'active.json').unlink(missing_ok=True)
    event({'resultado':'restaurado','sha':sha(inspect('hotel-api'))})

def deploy(commit,digest):
    archive=ROOT/('imagen-'+uuid.uuid4().hex+'.tar.gz')
    total=0;hasher=hashlib.sha256()
    try:
        with open(archive,'xb') as f:
            while chunk:=sys.stdin.buffer.read(1024*1024):
                total+=len(chunk)
                if total>500*1024*1024:raise DeployError('Imagen excede 500 MiB comprimidos')
                hasher.update(chunk);f.write(chunk)
        if total==0 or hasher.hexdigest()!=digest:raise DeployError('SHA256 de transferencia incorrecto')
        docker('load','--input',str(archive),timeout=180)
    finally:archive.unlink(missing_ok=True)
    image='hotel-api:'+commit
    info=json.loads(docker('image','inspect',image))[0]
    if info['Architecture']!='amd64' or info['Config'].get('Labels',{}).get('org.opencontainers.image.revision')!=commit:raise DeployError('Imagen/SHA/arquitectura incorrectos')
    required=info['Config'].get('Labels',{}).get('hotel.esquema.minimo','')
    if not re.fullmatch('[0-9]{1,6}',required):raise DeployError('Imagen sin contrato de esquema válido')
    verified=int((ROOT/'esquema-verificado.txt').read_text().strip())
    if int(required)<11 or int(required)>verified:raise DeployError('Imagen requiere un esquema no verificado. Revisar migraciones manualmente; no se ejecutó SQL')
    maintenance=maintenance_state()
    if maintenance and (maintenance.get('fase')!='drenado' or int(required)!=maintenance['objetivo'] or
                        info['Config'].get('Labels',{}).get('hotel.mantenimiento.protocolo')!='1'):
        raise DeployError('Mantenimiento requiere drenaje confirmado, esquema objetivo y protocolo de cierre')
    secret_hash=safe_env()
    # Sonda aislada y acotada: misma conexión privada, solo SELECT, sin ejecutar API.
    preflight(image,int(required))
    if safe_env()!=secret_hash:raise DeployError('Configuración privada cambió durante la comprobación')
    previous=inspect('hotel-api')
    if previous['HostConfig']['PortBindings']!={'8080/tcp':[{'HostIp':'127.0.0.1','HostPort':'8080'}]}:raise DeployError('Puertos del contenedor actual inesperados')
    old='hotel-api-cd-anterior-'+uuid.uuid4().hex[:12]
    journal={'old':old,'sha_anterior':sha(previous),'sha_nuevo':commit,'env_sha256':secret_hash}
    record(ROOT/'active.json',journal)
    # No se guarda ni imprime docker inspect completo: contiene secretos.
    try:
        docker('stop','--time','20','hotel-api');docker('rename','hotel-api',old)
        docker(*run_args(image))
        if not healthy():raise DeployError('Fallaron health/ready locales o públicos')
        current=inspect('hotel-api')
        if sha(current)!=commit or safe_env()!=secret_hash:raise DeployError('No coincide versión o configuración')
        if maintenance:
            if not quiet(current):raise DeployError('El contenedor no confirmó modo solo sondas')
            maintenance['backend_verificado']=commit
            record(ROOT/'mantenimiento.json',maintenance)
        record(ROOT/'previous.json',journal)
        (ROOT/'active.json').unlink()
        event({'resultado':'publicado','sha':commit,'anterior':old,'health':200,'ready':200})
    except BaseException:
        restore(journal)
        raise

def main():
    if os.getuid()!=0:raise DeployError('Requiere entrada privilegiada instalada')
    os.umask(0o077);ROOT.mkdir(mode=0o700,parents=True,exist_ok=True)
    with open(ROOT/'lock','a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        args=sys.argv[1:]
        if args==['status']:
            c=inspect('hotel-api');m=maintenance_state()
            print(json.dumps({'sha':sha(c),'running':c['State']['Running'],'interrumpido':(ROOT/'active.json').exists(),
                              'mantenimiento':bool(m),'drenado':bool(m and m.get('fase')=='drenado')}));return
        if args==['rollback']:
            source=ROOT/('active.json' if (ROOT/'active.json').exists() else 'previous.json')
            restore(json.loads(source.read_text()));source.unlink(missing_ok=True);return
        if len(args)!=3 or args[0]!='deploy' or not re.fullmatch('[0-9a-f]{40}',args[1]) or not re.fullmatch('[0-9a-f]{64}',args[2]):raise DeployError('Comando no permitido')
        if (ROOT/'active.json').exists():restore(json.loads((ROOT/'active.json').read_text()))
        deploy(args[1],args[2])

def interrupted(signum,frame):raise DeployError('Despliegue interrumpido')

if __name__=='__main__':
    for sig in [signal.SIGTERM,signal.SIGHUP]:signal.signal(sig,interrupted)
    try:main()
    except Exception as e:
        # Nunca volcar stdout/stderr de Docker, mensajes SQL, variables ni entorno.
        print(json.dumps(error_record(e)),file=sys.stderr)
        sys.exit(1)
