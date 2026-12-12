"""Integración Docker/Caddy/ASP.NET/SQL reales. Solo datos sintéticos de HotelLaboratorio."""
import concurrent.futures, datetime, hashlib, importlib.util, json, os, pathlib, socket, ssl, subprocess, sys, time
import http.client as http_client

BASE=pathlib.Path('/opt/hotel-lab/integracion')
ROOT=pathlib.Path('/var/lib/hotel-api/cd')
DATA=pathlib.Path('/var/lib/hotel-api/data')
ADMIN='/usr/local/sbin/hotel-api-mantenimiento'
CD='/usr/local/sbin/hotel-api-cd'
OLD='a'*40;NEW='b'*40;BAD='c'*40
DOMAIN='hotel-api-cr.duckdns.org'
RESULTS=BASE/'matriz-resultados.json'
report=json.loads(RESULTS.read_text()) if RESULTS.exists() else {
    'laboratorio':'HotelLaboratorio','AzureUtilizado':False,'OracleUtilizado':False,'casos':{},'eventos':[]}
spec=importlib.util.spec_from_file_location('fixture',BASE/'preparar.py')
fixture=importlib.util.module_from_spec(spec);spec.loader.exec_module(fixture)

def save():
    report['fechaUtc']=datetime.datetime.now(datetime.timezone.utc).isoformat()
    fixture.put(RESULTS,json.dumps(report,indent=2))

def call(args,ok=True,input_file=None,env=None,timeout=210):
    with open(input_file,'rb') if input_file else open(os.devnull,'rb') as stream:
        p=subprocess.run(args,stdin=stream,capture_output=True,text=True,env=env,timeout=timeout)
    for line in (p.stdout+'\n'+p.stderr).splitlines():
        try:
            event=json.loads(line)
            if isinstance(event,dict):report['eventos'].append(event)
        except ValueError:pass
    if (p.returncode==0)!=ok:
        fixture.put(BASE/'fallo-herramienta-local.log',p.stdout+'\n'+p.stderr)
        raise AssertionError('Salida inesperada de herramienta; codigo='+str(p.returncode))
    return p

def docker(*args):return fixture.run('docker',*args)
def inspect(name='hotel-api'):return json.loads(docker('inspect',name))[0]
def state():return json.loads((ROOT/'mantenimiento.json').read_text())
def scalar(text):return int(fixture.sql('SET NOCOUNT ON; USE HotelDB; '+text).splitlines()[-1])
def sql(text):return fixture.sql('SET NOCOUNT ON; USE HotelDB; '+text)

def http(path,method='GET',tls=True,internal=False):
    connection=(http_client.HTTPConnection('127.0.0.1',8080,timeout=15) if internal else
                http_client.HTTPSConnection(DOMAIN,443,context=ssl.create_default_context(),timeout=15) if tls else
                http_client.HTTPConnection(DOMAIN,80,timeout=15))
    try:
        connection.request(method,path)
        response=connection.getresponse()
        body=response.read()
        return response.status,dict((k.lower(),v) for k,v in response.getheaders()),body
    finally:connection.close()

def ready():
    for _ in range(45):
        try:
            if http('/health/ready')[0]==200:return
        except (OSError,http_client.HTTPException):pass
        time.sleep(1)
    raise AssertionError('Readiness no disponible en laboratorio')

def closed(internal=False):
    paths=['/api/reservas','/api/reservas/1/cancelacion','/api/reservas/1/devolucion-cancelacion',
           '/api/reservas/1/pagos','/api/recepcion/reservas/1/checkin','/api/recepcion/reservas/1/checkout',
           '/api/auth/login','/api/notificaciones','/api/reportes/resumen','/lab/lento','/health/ready/../api/reservas']
    for path in paths:
        for verb in ('GET','POST','PUT','PATCH','DELETE','HEAD','OPTIONS'):
            status,headers,body=http(path,verb,internal=internal)
            assert status==503,(path,verb,status)
            assert headers.get('cache-control')=='no-store' and headers.get('retry-after')=='60'
    for path,method in [('/health','HEAD'),('/health/ready','POST'),('/health/otra','GET')]:
        assert http(path,method,internal=internal)[0]==503

def case(name,ids,action):
    previous=report['casos'].get(name,{})
    if previous.get('resultado')=='aprobado':
        print('CONSERVADO '+name,flush=True);return
    print('EJECUTANDO '+name,flush=True);start=time.monotonic()
    try:
        detail=action()
        report['casos'][name]={'resultado':'aprobado','requisitos':ids,'duracionMs':round((time.monotonic()-start)*1000),'evidencia':detail}
        save();print('APROBADO '+name,flush=True)
    except Exception as e:
        report['casos'][name]={'resultado':'fallo','requisitos':ids,'tipo':type(e).__name__,'duracionMs':round((time.monotonic()-start)*1000)}
        save();raise

def initial():
    key=BASE/'identidad-ficticia'
    if not key.exists():fixture.run('ssh-keygen','-q','-t','ed25519','-N','','-f',str(key))
    install=BASE/'fuentes'/'cd'/'instalar.sh'
    call(['/bin/sh',str(install),str(key)+'.pub'])
    call(['/bin/sh',str(BASE/'fuentes'/'oracle'/'cd'/'instalar-mantenimiento.sh')])
    for name,path in [('hotel-api-cd.py',CD),('hotel-api-mantenimiento.py',ADMIN)]:
        assert (BASE/'fuentes'/'cd'/name).read_bytes()==pathlib.Path(path).read_bytes()
        assert pathlib.Path(path).stat().st_uid==0 and pathlib.Path(path).stat().st_mode&0o777==0o755
    spec=importlib.util.spec_from_loader('real_cd',__import__('importlib.machinery').machinery.SourceFileLoader('real_cd',CD))
    cd=importlib.util.module_from_spec(spec);spec.loader.exec_module(cd)
    if 'hotel-api' not in docker('ps','-a','--format','{{.Names}}').splitlines():
        fixture.run('docker',*cd.run_args('hotel-api:'+OLD,maintenance=False))
    else:
        assert inspect()['Config']['Labels']['org.opencontainers.image.revision']==OLD and not (ROOT/'mantenimiento.json').exists()
    ready()
    assert http('/api/reservas')[0]==401
    observation=json.loads((DATA/'inicio-a.json').read_text())
    workers=[t for t in observation['serviciosRegistrados'] if t.startswith('Hotel.Api.Servicios.')]
    assert len(workers)==4,workers
    assert scalar('SELECT Version FROM lab.Control')==12
    return {'instaladorReal':True,'scriptsSinAlterar':True,'serviciosHotelRegistrados':workers,'apiReal':True,'esquemaSoloFixture':12}

def activation():
    with concurrent.futures.ThreadPoolExecutor() as pool:
        pending=pool.submit(http,'/lab/lento')
        for _ in range(40):
            if scalar("SELECT COUNT(*) FROM lab.Solicitudes WHERE Estado='EN_CURSO'")==1:break
            time.sleep(.1)
        else:raise AssertionError('No se admitio la solicitud lenta')
        start=time.monotonic();call([ADMIN,'activar']);elapsed=time.monotonic()-start
        response=pending.result(timeout=15)
    assert response[0]==200 and json.loads(response[2])['finalizada']
    assert scalar("SELECT COUNT(*) FROM lab.Solicitudes WHERE Estado='FINALIZADA'")==1
    assert scalar("SELECT COUNT(*) FROM lab.Solicitudes WHERE Estado='EN_CURSO'")==0
    c=inspect();assert not c['State']['Running'] and c['State']['ExitCode']==0
    assert c['HostConfig']['RestartPolicy']['Name']=='no'
    assert state()['fase']=='detenido_pendiente_sql'
    assert (ROOT/'mantenimiento.json').stat().st_mode&0o777==0o600
    return {'solicitudAdmitidaFinalizada':True,'salidaContenedor':0,'duracionCierreSegundos':round(elapsed,2),'reinicioAnterior':'no'}

def redirects():
    closed()
    for path in ('/health','/health/ready','/api/reservas'):
        code,headers,_=http(path,tls=False)
        assert code==308 and headers['location']=='https://'+DOMAIN+path
    # Sin backend no hay sondas 200 artificiales.
    assert http('/health')[0]==502 and http('/health/ready')[0]==502
    return {'rutasPorVerbos':80,'redireccion':308,'sondasSinBackend':502,'tlsValidado':True}

def report_drain():
    return {'laboratorio':True,'fecha_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'nonce':state()['nonce'],'servidor':'hotel-sql-progra-2026','base':'HotelDB','visibilidad_completa':True,
        'sesiones_ajenas':scalar("SELECT COUNT(*) FROM sys.dm_exec_sessions WHERE is_user_process=1 AND database_id=DB_ID('HotelDB') AND session_id<>@@SPID"),
        'solicitudes_ajenas':scalar("SELECT COUNT(*) FROM sys.dm_exec_requests WHERE database_id=DB_ID('HotelDB') AND session_id<>@@SPID"),
        'transacciones_ajenas':scalar("SELECT COUNT(*) FROM sys.dm_tran_session_transactions t JOIN sys.dm_exec_sessions s ON s.session_id=t.session_id WHERE s.is_user_process=1 AND s.database_id=DB_ID('HotelDB') AND s.session_id<>@@SPID"),
        'version_esquema':scalar('SELECT Version FROM lab.Control')}

def drain():
    report0=report_drain()
    for bad in ({'nonce':'0'*32},{'sesiones_ajenas':1},{'transacciones_ajenas':1},{'visibilidad_completa':False},{'fecha_utc':'2020-01-01T00:00:00Z'}):
        fixture.put(ROOT/'drenaje.json',json.dumps(report0|bad))
        call([ADMIN,'confirmar-drenaje','--escritores-externos-controlados'],ok=False)
        assert state()['fase']=='detenido_pendiente_sql'
    fixture.put(ROOT/'drenaje.json',json.dumps(report_drain()))
    call([ADMIN,'confirmar-drenaje'],ok=False)
    call([ADMIN,'confirmar-drenaje','--escritores-externos-controlados'])
    assert state()['fase']=='drenado'
    # Cambia solo el contrato SQL de la fixture; no se ejecutan migraciones reales.
    sql('UPDATE lab.Control SET Version=18')
    return {'drenajeSQLSinteticoVerificado':True,'evidenciasInvalidasRechazadas':5,'requiereConfirmacionExplicita':True}

def publish(commit,ok=True):
    path=BASE/(commit[0]+'.tar.gz');digest=hashlib.file_digest(open(path,'rb'),'sha256').hexdigest()
    return call([CD,'deploy',commit,digest],ok=ok,input_file=path)

def failed_publication():
    publish(BAD,ok=False)
    assert not inspect()['State']['Running'] and inspect()['Config']['Labels']['org.opencontainers.image.revision']==OLD
    assert state()['activo'] and not (ROOT/'active.json').exists()
    assert any(e.get('resultado')=='recuperacion_contenida' for e in report['eventos'])
    assert all(not x['State']['Running'] for x in json.loads(docker('inspect',*docker('ps','-a','--filter','name=hotel-api','--format','{{.Names}}').splitlines())))
    closed()
    return {'falloReadinessInyectado':True,'imagenAnteriorConservadaDetenida':True,'recuperacionContenidaReal':True}

def successful_publication():
    publish(NEW)
    c=inspect();assert c['State']['Running'] and state()['backend_verificado']==NEW
    assert 'Despliegue__SoloSondas=true' in c['Config']['Env']
    assert c['HostConfig']['PortBindings']=={'8080/tcp':[{'HostIp':'127.0.0.1','HostPort':'8080'}]}
    assert c['HostConfig']['Memory']==384*1024*1024
    return {'archivoDockerCargado':True,'imagenSustituida':True,'soloSondas':True,'memoriaApiMiB':384,'memoriaSondaMiB':192}

def probes_workers():
    ready();closed();closed(internal=True)
    assert http('/health')[0]==200
    observation=json.loads((DATA/'inicio-b.json').read_text())
    workers=[t for t in observation['serviciosRegistrados'] if t.startswith('Hotel.Api.Servicios.')]
    assert observation['soloSondas'] and workers==[]
    baseline=scalar('SELECT COUNT(*) FROM lab.Solicitudes')
    time.sleep(31) # Atraviesa el intervalo del programador de notificaciones.
    assert scalar('SELECT COUNT(*) FROM lab.Solicitudes')==baseline==1
    docker('pause','hotel-lab-sql')
    try:
        assert http('/health')[0]==200
        start=time.monotonic()
        assert http('/health/ready')[0]==503
        assert time.monotonic()-start<6
        start=time.monotonic()
        assert http('/health/ready')[0]==503
        assert time.monotonic()-start<2
    finally:docker('unpause','hotel-lab-sql')
    ready()
    return {'trabajosHotelRegistrados':0,'comparacionConModoAbierto':4,'sinEscriturasDurante31s':True,'health':200,'readySQLDisponible':200,'readySQLInterrumpido':503,'esperaMaximaSegundos':6,'sondaConcurrenteFallaSinAcumular':True}

def restart_docker():
    nonce=state()['nonce'];fixture.run('systemctl','restart','docker');ready();closed()
    assert state()['nonce']==nonce and state()['activo']
    assert not inspect(next(n for n in docker('ps','-a','--format','{{.Names}}').splitlines() if n.startswith('hotel-api-cd-anterior-')))['State']['Running']
    assert 'Despliegue__SoloSondas=true' in inspect()['Config']['Env']
    return {'mantenimientoPersistente':True,'anteriorDetenido':True,'nuevoSoloSondas':True}

def restart_caddy():
    fixture.run('systemctl','restart','caddy');ready();closed()
    assert pathlib.Path('/etc/caddy/Caddyfile').read_bytes()==pathlib.Path('/usr/local/lib/hotel-api-cd/Caddyfile.mantenimiento').read_bytes()
    return {'cierreDesdeArchivoPersistente':True,'health':200,'ready':200}

def actions():
    environment=os.environ|{'SSH_ORIGINAL_COMMAND':'desactivar '+NEW+' --publicaciones-verificadas'}
    call(['runuser','-u','hotel-deploy','--','/usr/local/lib/hotel-api-cd/ssh-entry'],ok=False,env=environment)
    call(['runuser','-u','hotel-deploy','--','sudo','-n',ADMIN,'desactivar',NEW,'--publicaciones-verificadas'],ok=False)
    call(['runuser','-u','hotel-deploy','--',ADMIN,'desactivar',NEW,'--publicaciones-verificadas'],ok=False)
    assert 'docker' not in fixture.run('id','-nG','hotel-deploy').split()
    call(['runuser','-u','hotel-deploy','--','test','-w',str(ROOT)],ok=False)
    call(['runuser','-u','hotel-deploy','--','test','-r','/etc/hotel-api/backend.env'],ok=False)
    # Incluso el rollback permitido a Actions debe conservar el cierre y no iniciar la imagen antigua.
    entry=['runuser','-u','hotel-deploy','--','/usr/local/lib/hotel-api-cd/ssh-entry']
    call(entry,env=os.environ|{'SSH_ORIGINAL_COMMAND':'status'})
    call(entry,env=os.environ|{'SSH_ORIGINAL_COMMAND':'rollback'})
    assert state()['activo'] and not inspect()['State']['Running']
    closed()
    publish(NEW)
    assert state()['activo'] and inspect()['State']['Running']
    assert 'Despliegue__SoloSondas=true' in inspect()['Config']['Env']
    return {'forcedCommandRechazaDesactivar':True,'sudoersRechazaAdministrador':True,'rootObligatorio':True,
            'sinAccesoDockerEstadoOSecretos':True,'rollbackPermitidoNoReabreNiIniciaAntigua':True}

def invalid_reopening():
    identity=inspect()['Id']
    call([ADMIN,'desactivar',NEW],ok=False)
    call([ADMIN,'desactivar','d'*40,'--publicaciones-verificadas'],ok=False)
    frontend=pathlib.Path('/srv/hotel-lab-front/deploy-version.json');original=frontend.read_text()
    try:
        frontend.write_text(json.dumps({'sha':'d'*40}))
        call([ADMIN,'desactivar',NEW,'--publicaciones-verificadas'],ok=False)
    finally:frontend.write_text(original)
    sql('UPDATE lab.Control SET Version=17')
    try:call([ADMIN,'desactivar',NEW,'--publicaciones-verificadas'],ok=False)
    finally:sql('UPDATE lab.Control SET Version=18')
    assert inspect()['Id']==identity and state()['activo']
    assert (ROOT/'esquema-verificado.txt').read_text().strip()=='18'
    ready();closed()
    return {'sinConfirmacionRechazado':True,'shaIncorrectoRechazado':True,'hostingIncorrectoRechazado':True,'sqlInsuficienteRechazadoAunqueMarcador18':True,'contenedorNoReemplazado':True}

def authorized_reopening():
    call([ADMIN,'desactivar',NEW,'--publicaciones-verificadas'])
    assert not (ROOT/'mantenimiento.json').exists()
    assert 'Despliegue__SoloSondas=false' in inspect()['Config']['Env']
    assert http('/api/reservas')[0]==401
    ready()
    recovery=json.loads((ROOT/'previous.json').read_text())
    candidate=inspect(recovery['old'])
    assert not candidate['State']['Running'] and candidate['HostConfig']['RestartPolicy']['Name']=='no'
    assert candidate['Config']['Labels']['hotel.esquema.minimo']=='18'
    assert 'Despliegue__SoloSondas=false' in candidate['Config']['Env']
    previous_id=inspect()['Id'];call([ADMIN,'desactivar',NEW,'--publicaciones-verificadas']);assert inspect()['Id']==previous_id
    return {'reaperturaRootConEvidencia':True,'autenticacionConservada':401,'recuperacion018Detenida':True,'idempotente':True}

def incompatible_rollback():
    legacy=next(n for n in docker('ps','-a','--format','{{.Names}}').splitlines() if n.startswith('hotel-api-cd-anterior-') and inspect(n)['Config']['Labels']['org.opencontainers.image.revision']==OLD)
    before=inspect()['Id'];saved=(ROOT/'previous.json').read_bytes()
    try:
        fixture.put(ROOT/'previous.json',json.dumps({'old':legacy}))
        call([CD,'rollback'],ok=False)
    finally:(ROOT/'previous.json').write_bytes(saved)
    assert inspect()['Id']==before and inspect()['State']['Running'] and not inspect(legacy)['State']['Running']
    call([CD,'rollback']);ready();assert 'Despliegue__SoloSondas=false' in inspect()['Config']['Env']
    assert scalar('SELECT COUNT(*) FROM hab.Habitacion')==240
    assert scalar("SELECT COUNT(*) FROM lab.Solicitudes WHERE Estado='EN_CURSO'")==0
    return {'rollbackAntiguoRechazado':True,'rollbackCompatibleReal':True,'habitacionesSinteticas':240,'solicitudesPendientes':0}

def main():
    assert os.getuid()==0 and os.environ.get('WSL_DISTRO_NAME')=='HotelLaboratorio'
    assert (BASE/'preparado.json').exists()
    if sys.argv[1:]==['antes-reinicio']:
        for args in [('instalacion_y_backend_real',[1],initial),('activacion_y_drenaje',[1,5],activation),
                     ('cierre_caddy_tls_redirecciones',[2,3,4],redirects),('confirmacion_drenaje',[5],drain),
                     ('fallo_publicacion_recuperacion',[13],failed_publication),('sustitucion_real_cerrada',[7,11],successful_publication),
                     ('sondas_y_cuatro_trabajos',[4,6,7],probes_workers),('persistencia_docker',[8],restart_docker),
                     ('persistencia_caddy',[9],restart_caddy)]:case(*args)
        fixture.put(BASE/'checkpoint-wsl.json',json.dumps({'nonce':state()['nonce'],'container':inspect()['Id']}))
        print('LISTO_PARA_REINICIAR_SOLO_HOTELLABORATORIO',flush=True)
    elif sys.argv[1:]==['despues-reinicio']:
        def restart_wsl():
            checkpoint=json.loads((BASE/'checkpoint-wsl.json').read_text());ready();closed()
            assert state()['nonce']==checkpoint['nonce'] and inspect()['Id']==checkpoint['container']
            assert 'Despliegue__SoloSondas=true' in inspect()['Config']['Env']
            assert 'policy drop' in fixture.run('nft','list','table','inet','hotel_lab')
            try:
                outside=socket.create_connection(('203.0.113.1',443),timeout=1);outside.close()
                raise AssertionError('Egreso externo inesperado')
            except OSError:pass
            code="import socket; s=socket.socket(); s.settimeout(1); blocked=False\ntry:s.connect(('203.0.113.1',1433))\nexcept OSError:blocked=True\nassert blocked"
            docker('run','--rm','--network','bridge','--memory','32m','python:3.12-alpine','python','-c',code)
            return {'nonceYContenedorConservados':True,'cierreYRedPersistentes':True,'egresoHostYBridgeBloqueadoTrasCambios':True}
        for args in [('persistencia_wsl',[10],restart_wsl),('actions_no_puede_reabrir',[12],actions),
                     ('reapertura_invalida',[14],invalid_reopening),('reapertura_autorizada',[14],authorized_reopening),
                     ('recuperacion_compatible',[13,14],incompatible_rollback)]:case(*args)
        report['requisitosAprobados']=sorted({i for c in report['casos'].values() if c['resultado']=='aprobado' for i in c['requisitos']})
        report['matrizCompleta']=report['requisitosAprobados']==list(range(1,15)) and all(c['resultado']=='aprobado' for c in report['casos'].values())
        save();assert report['matrizCompleta'];print('MATRIZ_COMPLETA_14_REQUISITOS_APROBADOS',flush=True)
    else:raise SystemExit('Fase esperada: antes-reinicio o despues-reinicio')

if __name__=='__main__':main()
