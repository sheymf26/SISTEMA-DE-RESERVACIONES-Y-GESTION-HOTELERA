"""Fixture Linux real, sin secretos/datos productivos. Ejecutar solo en HotelLaboratorio."""
import hashlib, json, os, pathlib, secrets, shutil, subprocess, time

BASE=pathlib.Path('/opt/hotel-lab/integracion')
SRC=BASE/'fuentes'
OLD='a'*40
NEW='b'*40
BAD='c'*40
API='hotel-api-cr.duckdns.org'
FRONT='sistema-del-hotel.web.app'
SQL='hotel-sql-progra-2026.database.windows.net'

def run(*args,input=None,timeout=180):
    p=subprocess.run(args,input=input,capture_output=True,timeout=timeout)
    if p.returncode:
        (BASE/'ultimo-error-local.log').write_bytes(p.stderr+p.stdout)
        raise RuntimeError(f'Etapa {args[0]} rechazada, salida {p.returncode}; revisar registro privado local')
    return p.stdout.decode().strip()

def put(path,text,mode=0o600):
    path=pathlib.Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(text);path.chmod(mode)

def sql(text):
    password=json.loads((BASE/'privado.json').read_text())['sql_admin']
    # Contraseña generada exclusivamente para esta fixture; nunca escribir argv/salida en informes.
    return run('docker','exec','-i','--env','SQLCMDPASSWORD='+password,'hotel-lab-sql',
               '/opt/mssql-tools18/bin/sqlcmd','-S','localhost','-U','sa','-N','-b','-h','-1','-W',input=text.encode())

def main():
    assert os.getuid()==0 and os.environ.get('WSL_DISTRO_NAME')=='HotelLaboratorio'
    assert 'policy drop' in run('nft','list','table','inet','hotel_lab')
    BASE.mkdir(parents=True,exist_ok=True);BASE.chmod(0o700)
    if (BASE/'preparado.json').exists():raise RuntimeError('Fixture ya preparada; continuar pruebas sin reinicializar')
    names=run('docker','ps','-a','--format','{{.Names}}').splitlines()
    if 'hotel-api' in names:raise RuntimeError('No sobrescribir un contenedor hotel-api existente')
    private=BASE/'privado.json'
    if not private.exists():
        put(private,json.dumps({'sql_admin':secrets.token_urlsafe(36)+'Aa!9',
                                'sql_api':secrets.token_urlsafe(36)+'Ab!8','jwt':secrets.token_urlsafe(64)}))
    credentials=json.loads(private.read_text())
    tls=BASE/'tls';tls.mkdir(exist_ok=True)
    if not (tls/'ca.crt').exists():
        run('openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','30','-subj','/CN=Hotel Laboratorio SQL CA',
            '-keyout',str(tls/'ca.key'),'-out',str(tls/'ca.crt'))
        run('openssl','req','-newkey','rsa:2048','-nodes','-subj','/CN='+SQL,'-keyout',str(tls/'sql.key'),'-out',str(tls/'sql.csr'))
        put(tls/'san.cnf',f'subjectAltName=DNS:{SQL},DNS:localhost,DNS:sql.hotel-lab.test\nextendedKeyUsage=serverAuth\n')
        run('openssl','x509','-req','-in',str(tls/'sql.csr'),'-CA',str(tls/'ca.crt'),'-CAkey',str(tls/'ca.key'),
            '-CAcreateserial','-out',str(tls/'sql.crt'),'-days','30','-extfile',str(tls/'san.cnf'))
        (tls/'ca.key').chmod(0o600)
    for name in ('sql.key','sql.crt'):
        os.chown(tls/name,10001,0);(tls/name).chmod(0o600)
    # Solo certificados públicos viajan en imágenes; la clave SQL se monta desde esta fixture privada.
    put(BASE/'mssql.conf','[network]\ntlscert=/var/opt/mssql/secrets/sql.crt\ntlskey=/var/opt/mssql/secrets/sql.key\ntlsprotocols=1.2\nforceencryption=1\n')
    os.chown(BASE/'mssql.conf',10001,0)
    sqlcontext=BASE/'sql-imagen';sqlcontext.mkdir(exist_ok=True)
    shutil.copyfile(tls/'ca.crt',sqlcontext/'lab-ca.crt')
    put(sqlcontext/'Dockerfile','FROM mcr.microsoft.com/mssql/server:2022-latest\nUSER root\nCOPY lab-ca.crt /usr/local/share/ca-certificates/hotel-lab.crt\nRUN update-ca-certificates\nUSER mssql\n')
    run('docker','build','--network','none','-t','hotel-lab-sql:tls',str(sqlcontext))
    put(BASE/'sql.env','ACCEPT_EULA=Y\nMSSQL_PID=Developer\nMSSQL_SA_PASSWORD='+credentials['sql_admin']+'\n')
    data=pathlib.Path('/var/lib/hotel-lab/sql-data');data.mkdir(exist_ok=True);os.chown(data,10001,0)
    if 'hotel-lab-sql' not in names:
        run('docker','run','-d','--name','hotel-lab-sql','--network','hotel-lab-puertos','--ip','10.254.78.20',
            '--restart','unless-stopped','--memory','2g','--cpus','2','--env-file',str(BASE/'sql.env'),
            '--mount',f'type=bind,src={data},dst=/var/opt/mssql',
            '--mount',f'type=bind,src={BASE}/mssql.conf,dst=/var/opt/mssql/mssql.conf,readonly',
            '--mount',f'type=bind,src={tls}/sql.crt,dst=/var/opt/mssql/secrets/sql.crt,readonly',
            '--mount',f'type=bind,src={tls}/sql.key,dst=/var/opt/mssql/secrets/sql.key,readonly','hotel-lab-sql:tls')
    for attempt in range(50):
        try:sql('SELECT 1');break
        except RuntimeError:
            if attempt==49:raise
            time.sleep(1)
    schema=f"""
IF DB_ID('HotelDB') IS NULL CREATE DATABASE HotelDB;
GO
USE HotelDB;
GO
IF SCHEMA_ID('hab') IS NULL EXEC('CREATE SCHEMA hab');
IF SCHEMA_ID('res') IS NULL EXEC('CREATE SCHEMA res');
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
IF OBJECT_ID('lab.Control') IS NULL BEGIN CREATE TABLE lab.Control(Version int NOT NULL); INSERT lab.Control VALUES(12); END;
IF OBJECT_ID('lab.Solicitudes') IS NULL CREATE TABLE lab.Solicitudes(Id int IDENTITY PRIMARY KEY,Estado varchar(20) NOT NULL);
IF OBJECT_ID('hab.Habitacion') IS NULL BEGIN
 CREATE TABLE hab.Habitacion(IdHabitacion int PRIMARY KEY,IdPiso int NOT NULL,NumeroEnPiso tinyint NOT NULL,Codigo varchar(10) NOT NULL,IdTipoHabitacion int NOT NULL,Estado varchar(15) NOT NULL,Activa bit NOT NULL,RowVer rowversion);
END;
IF NOT EXISTS(SELECT 1 FROM hab.Habitacion) BEGIN
 WITH n AS(SELECT TOP(240) ROW_NUMBER() OVER(ORDER BY (SELECT NULL)) n FROM sys.all_objects)
 INSERT hab.Habitacion(IdHabitacion,IdPiso,NumeroEnPiso,Codigo,IdTipoHabitacion,Estado,Activa)
 SELECT n,1,CONVERT(tinyint,n),CONCAT('LAB',n),1,'DISPONIBLE',1 FROM n;
END;
GO
CREATE OR ALTER PROCEDURE res.sp_VerificarEsquemaAplicacion @VersionRequerida int AS
 BEGIN SET NOCOUNT ON; SELECT @VersionRequerida AS Value FROM lab.Control WHERE Version>=@VersionRequerida; END;
GO
IF SUSER_ID('lab_api') IS NULL CREATE LOGIN lab_api WITH PASSWORD='{credentials['sql_api']}',CHECK_POLICY=OFF;
IF USER_ID('lab_api') IS NULL CREATE USER lab_api FOR LOGIN lab_api;
GRANT SELECT ON hab.Habitacion TO lab_api;
GRANT EXECUTE ON res.sp_VerificarEsquemaAplicacion TO lab_api;
GRANT SELECT,INSERT,UPDATE ON lab.Solicitudes TO lab_api;
GRANT SELECT ON lab.Control TO lab_api;
"""
    sql(schema)
    dns='''import socket,struct
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.bind(('0.0.0.0',53))
while True:
 data,addr=s.recvfrom(4096);i=12;parts=[]
 while data[i]: n=data[i];parts.append(data[i+1:i+1+n].decode());i+=n+1
 name='.'.join(parts);question=data[12:i+5];kind=struct.unpack('!H',data[i+1:i+3])[0]
 valid=name=='hotel-sql-progra-2026.database.windows.net' and kind==1
 answer=b'\\xc0\\x0c'+struct.pack('!HHIH',1,1,30,4)+socket.inet_aton('10.254.78.20') if valid else b''
 s.sendto(data[:2]+struct.pack('!HHHHH',0x8180,1,int(valid),0,0)+question+answer,addr)
'''
    put(BASE/'dns.py',dns)
    if 'hotel-lab-dns' not in names:
        run('docker','run','-d','--name','hotel-lab-dns','--network','hotel-lab-puertos','--ip','10.254.78.53',
            '--restart','unless-stopped','--memory','32m','--read-only','--cap-drop','ALL',
            '--mount',f'type=bind,src={BASE}/dns.py,dst=/dns.py,readonly','python:3.12-alpine','python','/dns.py')
    daemon=pathlib.Path('/etc/docker/daemon.json')
    options=json.loads(daemon.read_text()) if daemon.exists() else {}
    options['dns']=['10.254.78.53'];put(daemon,json.dumps(options))
    nft=pathlib.Path('/etc/hotel-lab-firewall.nft');rules=nft.read_text()
    if 'lab-fixture-sql-dns' not in rules:
        rules=rules.replace('add rule inet hotel_lab output counter',
                            'add rule inet hotel_lab output ip daddr 172.17.0.0/16 accept\nadd rule inet hotel_lab output counter')
        rules=rules.replace('add rule inet hotel_lab forward counter',
          'add rule inet hotel_lab forward iifname "docker0" oifname "br-hotel-ports" ip daddr 10.254.78.20 tcp dport 1433 accept comment "lab-fixture-sql-dns"\n'
          'add rule inet hotel_lab forward iifname "docker0" oifname "br-hotel-ports" ip daddr 10.254.78.53 udp dport 53 accept\n'
          'add rule inet hotel_lab forward iifname "br-hotel-ports" oifname "docker0" ip saddr { 10.254.78.20, 10.254.78.53 } ct state established,related accept\n'
          'add rule inet hotel_lab forward counter')
        put(nft,rules)
    put('/usr/local/sbin/hotel-lab-docker-red', '''#!/bin/sh
set -eu
iptables -t raw -C PREROUTING -i docker0 -d 10.254.78.20 -p tcp --dport 1433 -j ACCEPT 2>/dev/null || iptables -t raw -I PREROUTING 1 -i docker0 -d 10.254.78.20 -p tcp --dport 1433 -j ACCEPT
iptables -t raw -C PREROUTING -i docker0 -d 10.254.78.53 -p udp --dport 53 -j ACCEPT 2>/dev/null || iptables -t raw -I PREROUTING 1 -i docker0 -d 10.254.78.53 -p udp --dport 53 -j ACCEPT
iptables -I DOCKER-USER 1 -i docker0 -o br-hotel-ports -d 10.254.78.20 -p tcp --dport 1433 -j ACCEPT
iptables -I DOCKER-USER 1 -i docker0 -o br-hotel-ports -d 10.254.78.53 -p udp --dport 53 -j ACCEPT
iptables -I DOCKER-USER 1 -i br-hotel-ports -o docker0 -s 10.254.78.20 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -I DOCKER-USER 1 -i br-hotel-ports -o docker0 -s 10.254.78.53 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
''',0o755)
    put('/etc/systemd/system/docker.service.d/fixture-sql.conf','[Service]\nExecStartPost=/usr/local/sbin/hotel-lab-docker-red\n',0o644)
    run('systemctl','daemon-reload')
    run('systemctl','restart','hotel-lab-firewall');run('systemctl','restart','docker')
    # Alias exclusivamente locales; nunca consultar los dominios productivos en DNS externo.
    wsl=pathlib.Path('/etc/wsl.conf')
    settings=wsl.read_text()
    if 'generateHosts=false' not in settings:
        if '[network]' in settings:raise RuntimeError('Revisar configuracion WSL de red antes de modificarla')
        wsl.write_text(settings+'\n[network]\ngenerateHosts=false\n')
    hosts=pathlib.Path('/etc/hosts');text=hosts.read_text()
    if '# hotel-lab-mantenimiento' not in text:
        hosts.write_text(text+f'\n127.0.0.1 {API} {FRONT} # hotel-lab-mantenimiento\n')
    fixture=SRC/'oracle';fixture.mkdir(exist_ok=True)
    additions='\n    local_certs\n    skip_install_trust\n    admin 127.0.0.1:2019\n    default_bind 127.0.0.1'
    front=f'\n{FRONT} {{\n    root * /srv/hotel-lab-front\n    file_server\n}}\n'
    for source,target in [(SRC/'Caddyfile',fixture/'Caddyfile'),(SRC/'cd'/'Caddyfile.mantenimiento',fixture/'cd'/'Caddyfile.mantenimiento')]:
        put(target,source.read_text().replace('{','{'+additions,1)+front)
    for name in ('instalar-mantenimiento.sh','hotel-api-cd.py','hotel-api-mantenimiento.py','ssh-entry.py'):
        put(fixture/'cd'/name,(SRC/'cd'/name).read_text(),0o755)
    root=pathlib.Path('/var/lib/hotel-api/cd');root.mkdir(parents=True,exist_ok=True);root.chmod(0o700)
    put('/usr/local/sbin/hotel-api-cd',(SRC/'cd'/'hotel-api-cd.py').read_text(),0o755)
    put('/etc/caddy/Caddyfile',(fixture/'Caddyfile').read_text(),0o644)
    run('systemctl','restart','caddy')
    # No es el marcador Oracle: se crea una fixture local 18, sin tocar el contrato del repositorio.
    put(root/'esquema-verificado.txt','18\n')
    frontdir=pathlib.Path('/srv/hotel-lab-front/assets');frontdir.mkdir(parents=True,exist_ok=True)
    put(frontdir.parent/'deploy-version.json',json.dumps({'sha':NEW}),0o644)
    put(frontdir/'configuracion-publica.json',json.dumps({'apiBaseUrl':f'https://{API}/api'}),0o644)
    # CA de Caddy confiable solo dentro del laboratorio y de sus imágenes.
    ca=pathlib.Path('/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt')
    for source,name in [(ca,'hotel-lab-caddy.crt'),(tls/'ca.crt','hotel-lab-sql.crt')]:
        shutil.copyfile(source,pathlib.Path('/usr/local/share/ca-certificates')/name)
    run('update-ca-certificates')
    context=BASE/'api-imagen';context.mkdir(exist_ok=True)
    shutil.copytree(BASE/'api',context/'app',dirs_exist_ok=True)
    shutil.copytree(BASE/'sonda',context/'app'/'comprobacion',dirs_exist_ok=True)
    for name in ('Hotel.Laboratorio.Observador.dll','Hotel.Laboratorio.Observador.deps.json'):
        shutil.copyfile(BASE/'observador'/name,context/'app'/name)
        # AdditionalDeps también se evalúa al lanzar la sonda desde su subdirectorio.
        shutil.copyfile(BASE/'observador'/name,context/'app'/'comprobacion'/name)
    shutil.copyfile(tls/'ca.crt',context/'lab-sql.crt');shutil.copyfile(ca,context/'lab-caddy.crt')
    for commit,version,fault in [(OLD,12,False),(NEW,18,False),(BAD,18,True)]:
        dockerfile=f'''FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY app/ ./
COPY lab-sql.crt lab-caddy.crt /usr/local/share/ca-certificates/
RUN update-ca-certificates && printf '{version}\\n' > /app/esquema-minimo.txt
ENV ASPNETCORE_ENVIRONMENT=Production ASPNETCORE_HTTP_PORTS=8080 HOTEL_LABORATORIO=aislado ASPNETCORE_HOSTINGSTARTUPASSEMBLIES=Hotel.Laboratorio.Observador DOTNET_ADDITIONAL_DEPS=/app/Hotel.Laboratorio.Observador.deps.json LAB_VERSION={commit[0]} LAB_FAIL_READY={str(fault).lower()}
LABEL org.opencontainers.image.revision={commit} hotel.esquema.minimo={version} hotel.mantenimiento.protocolo=1 hotel.laboratorio=true
USER 1654:1654
ENTRYPOINT ["dotnet","Hotel.Api.dll"]
'''
        put(context/'Dockerfile',dockerfile);run('docker','build','--network','none','-t','hotel-api:'+commit,str(context))
        archive=BASE/(commit[0]+'.tar.gz')
        with open(archive,'wb') as output:
            save=subprocess.Popen(['docker','save','hotel-api:'+commit],stdout=subprocess.PIPE)
            gzip=subprocess.run(['gzip','-c'],stdin=save.stdout,stdout=output,check=True)
            save.stdout.close();assert save.wait()==0
    env=f'''ConnectionStrings__HotelDB=Server=tcp:{SQL},1433;Database=HotelDB;User ID=lab_api;Password={credentials['sql_api']};Encrypt=True;TrustServerCertificate=False;Connect Timeout=3
Jwt__Clave={credentials['jwt']}
Jwt__Emisor=HotelLaboratorio
Jwt__Audiencia=HotelLaboratorio
AllowedHosts=127.0.0.1;localhost;{API}
Mantenimiento__Habilitado=false
Hacienda__Habilitado=false
Correo__Habilitado=false
Notificaciones__Habilitado=false
Proxy__Habilitado=true
Proxy__RedesConocidas__0=172.17.0.0/16
'''
    put('/etc/hotel-api/backend.env',env)
    data=pathlib.Path('/var/lib/hotel-api/data');data.mkdir(parents=True,exist_ok=True);os.chown(data,1654,1654)
    put(BASE/'preparado.json',json.dumps({'laboratorio':True,'imagenes':[OLD,NEW,BAD],
        'herramientas':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in (SRC/'cd').glob('*.py')},
        'sqlSintetico':True,'AzureUtilizado':False}))
    print('Fixture preparada: SQL TLS sintetico, imagenes reales, red sin egreso y herramientas originales.',flush=True)

if __name__=='__main__':main()
