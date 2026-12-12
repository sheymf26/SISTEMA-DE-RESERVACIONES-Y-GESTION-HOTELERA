"""Simulación aislada del host. No ejecuta Docker, Caddy, SSH, Azure ni despliegues."""
import copy, datetime, hashlib, importlib.util, io, json, os, pathlib, sys, tempfile, unittest
from unittest.mock import MagicMock, patch

if os.name=='nt':sys.modules['fcntl']=MagicMock()
ROOT=pathlib.Path(__file__).resolve().parents[3]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,ROOT/path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
cd=load('cd_maintenance_tests','deploy/oracle/cd/hotel-api-cd.py')
admin=load('admin_maintenance_tests','deploy/oracle/cd/hotel-api-mantenimiento.py');admin.cd=cd
changes=load('changes_maintenance_tests','deploy/ci/cambios.py')

class MaintenanceTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.root=pathlib.Path(self.tmp.name);self.calls=[];self.new='b'*40;self.old='a'*40
        self.containers={'hotel-api':self.container(self.old,False,11)}
        self.data={'reservas':1,'pagos':1,'habitaciones':240};self.original=copy.deepcopy(self.data)
        self.startpatch(patch.object(cd,'ROOT',self.root))
        self.startpatch(patch.object(cd,'docker',side_effect=self.docker))
        self.startpatch(patch.object(cd,'inspect',side_effect=lambda name:copy.deepcopy(self.containers[name])))
        self.startpatch(patch.object(cd,'safe_env',return_value='huella-simulada'))
        self.health=self.startpatch(patch.object(cd,'healthy',return_value=True))
        self.probe=self.startpatch(patch.object(cd,'preflight'))
        self.startpatch(patch.object(admin,'CADDY',self.root/'Caddyfile'))
        self.startpatch(patch.object(admin,'CONFIGS',self.root))
        self.startpatch(patch.object(admin,'caddy',side_effect=lambda closed:admin.CADDY.write_text('cerrado' if closed else 'abierto')))
        admin.CADDY.write_text('abierto');(self.root/'Caddyfile.abierto').write_text('abierto');(self.root/'Caddyfile.mantenimiento').write_text('cerrado')
        (self.root/'esquema-verificado.txt').write_text('18')
        self.front=self.startpatch(patch.object(admin,'frontend_verified'))
    def startpatch(self,p):
        value=p.start();self.addCleanup(p.stop);return value
    def container(self,commit,quiet,version=18):
        return {'Config':{'Image':'hotel-api:'+commit,'Env':['Despliegue__SoloSondas='+str(quiet).lower()],
                         'Labels':{'org.opencontainers.image.revision':commit,'hotel.esquema.minimo':str(version),'hotel.mantenimiento.protocolo':'1'}},
                'State':{'Running':True,'Restarting':False,'Pid':123,'ExitCode':0},
                'HostConfig':{'PortBindings':{'8080/tcp':[{'HostIp':'127.0.0.1','HostPort':'8080'}]}}}
    def docker(self,*args,**kwargs):
        self.calls.append(args)
        if args[0]=='ps':return '\n'.join(self.containers)
        if args[0]=='image':return json.dumps([{'Architecture':'amd64','Config':self.container(self.new,True)['Config']}])
        if args[0]=='stop':self.containers[args[-1]]['State'].update(Running=False,Restarting=False,Pid=0)
        if args[0]=='start':self.containers[args[-1]]['State'].update(Running=True,Pid=123)
        if args[0]=='rename':self.containers[args[2]]=self.containers.pop(args[1])
        if args[0] in ('run','create'):
            quiet='Despliegue__SoloSondas=true' in args
            c=self.container(args[-1].split(':')[-1],quiet)
            if args[0]=='create':c['State'].update(Running=False,Pid=0)
            self.containers[args[args.index('--name')+1]]=c
        return ''
    def enable(self):return admin.enable()
    def report(self,**changes):
        value={'fecha_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'nonce':cd.maintenance_state()['nonce'],
               'servidor':'hotel-sql-progra-2026','base':'HotelDB','visibilidad_completa':True,
               'sesiones_ajenas':0,'solicitudes_ajenas':0,'transacciones_ajenas':0,'version_esquema':12}
        value.update(changes);return value
    def drained(self):
        self.enable()
        with patch.object(admin,'drain_report',return_value=self.report()):admin.confirm_drain()
    def deployed(self):
        self.drained();payload=b'IMAGEN_SIMULADA'
        with patch.object(cd.sys,'stdin',type('Input',(),{'buffer':io.BytesIO(payload)})()):
            cd.deploy(self.new,hashlib.sha256(payload).hexdigest())
    def tearDown(self):
        self.assertEqual(self.data,self.original)
        self.assertFalse(any(a[0] in ('rm','rmi','prune') for a in self.calls))
    def test_activacion_persistente_no_equivale_a_drenaje(self):
        state=self.enable()
        self.assertFalse(state['running']);self.assertEqual(state['fase'],'detenido_pendiente_sql')
        self.assertIn(('stop','--time','120','hotel-api'),self.calls)
        self.assertIn(('update','--restart','no','hotel-api'),self.calls)
        self.assertEqual(admin.CADDY.read_text(),'cerrado')
        self.assertTrue(cd.maintenance_state()['activo'])
    def test_activar_repetido_conserva_nonce_y_no_reabre(self):
        first=self.enable();second=self.enable()
        self.assertEqual(first['nonce'],second['nonce']);self.assertFalse(second['running'])
    def test_fallo_caddy_detiene_backend_sin_perder_estado_cerrado(self):
        with patch.object(admin,'caddy',side_effect=cd.DeployError('Recarga falló')),self.assertRaises(cd.DeployError):self.enable()
        self.assertFalse(self.containers['hotel-api']['State']['Running']);self.assertTrue(cd.maintenance_state()['activo'])
    def test_estado_corrupto_no_se_interpreta_como_abierto(self):
        (self.root/'mantenimiento.json').write_text('{}')
        with self.assertRaises(cd.DeployError):cd.run_args('hotel-api:'+self.new)
    def test_no_drenar_con_contenedor_en_ejecucion(self):
        self.enable();self.containers['hotel-api']['State']['Running']=True
        with self.assertRaises(cd.DeployError):admin.confirm_drain()
    def test_informe_drenaje_exige_todos_los_controles(self):
        self.enable();m=cd.maintenance_state()
        for changes in ({'sesiones_ajenas':1},{'solicitudes_ajenas':1},{'transacciones_ajenas':1},
                        {'visibilidad_completa':False},{'nonce':'0'*32},{'base':'Otra'},
                        {'fecha_utc':'2020-01-01T00:00:00Z'},{'sesiones_ajenas':False}):
            with self.subTest(changes=changes),self.assertRaises(cd.DeployError):admin.validate_report(m,self.report(**changes))
        self.assertEqual(admin.validate_report(m,self.report())['version_esquema'],12)
    def test_despliegue_cerrado_con_tareas_deshabilitadas(self):
        self.deployed();self.assertTrue(cd.quiet(self.containers['hotel-api']))
        run=next(a for a in self.calls if a[0]=='run')
        for worker in ('Mantenimiento','Hacienda','Correo','Notificaciones'):self.assertIn(worker+'__Habilitado=false',run)
        self.assertEqual(admin.CADDY.read_text(),'cerrado');self.probe.assert_called_with('hotel-api:'+self.new,18)
    def test_despliegue_sin_drenaje_no_detiene_ni_inicia(self):
        self.enable();before=len(self.calls);payload=b'IMAGEN_SIMULADA'
        with patch.object(cd.sys,'stdin',type('Input',(),{'buffer':io.BytesIO(payload)})()),self.assertRaises(cd.DeployError):
            cd.deploy(self.new,hashlib.sha256(payload).hexdigest())
        self.assertFalse(any(a[0] in ('run','stop') for a in self.calls[before:]))
    def test_imagen_sin_protocolo_cerrado_no_se_inicia(self):
        self.drained();payload=b'IMAGEN_SIMULADA';real=self.docker
        def legacy(*args,**kwargs):
            if args[:2]==('image','inspect'):
                value=json.loads(real(*args,**kwargs));value[0]['Config']['Labels'].pop('hotel.mantenimiento.protocolo');return json.dumps(value)
            return real(*args,**kwargs)
        before=len(self.calls)
        with patch.object(cd,'docker',side_effect=legacy),patch.object(cd.sys,'stdin',type('Input',(),{'buffer':io.BytesIO(payload)})()),self.assertRaises(cd.DeployError):
            cd.deploy(self.new,hashlib.sha256(payload).hexdigest())
        self.assertFalse(any(a[0]=='run' for a in self.calls[before:]))
    def test_rollback_durante_transicion_no_inicia_imagen_antigua(self):
        self.drained();self.containers['anterior']=self.containers.pop('hotel-api')
        self.containers['hotel-api']=self.container(self.new,True)
        cd.restore({'old':'anterior'})
        self.assertFalse(self.containers['hotel-api']['State']['Running'])
        self.assertFalse(any(a[0]=='start' for a in self.calls));self.assertTrue(cd.maintenance_state()['activo'])
    def test_fallo_health_recupera_con_cierre(self):
        self.health.return_value=False
        with self.assertRaises(cd.DeployError):self.deployed()
        self.assertFalse(self.containers['hotel-api']['State']['Running']);self.assertTrue(cd.maintenance_state()['activo'])
    def test_frontend_incorrecto_no_reabre(self):
        self.deployed();self.front.side_effect=cd.DeployError('SHA incorrecto')
        with self.assertRaises(cd.DeployError):admin.disable(self.new)
        self.assertTrue(cd.quiet(self.containers['hotel-api']));self.assertEqual(admin.CADDY.read_text(),'cerrado')
    def test_reapertura_explicita_prepara_rollback_compatible(self):
        self.deployed();result=admin.disable(self.new)
        self.assertFalse(result['mantenimiento']);self.assertFalse(result['solo_sondas'])
        self.assertEqual(admin.CADDY.read_text(),'abierto')
        previous=json.loads((self.root/'previous.json').read_text())
        backup=self.containers[previous['old']]
        self.assertFalse(backup['State']['Running']);self.assertFalse(cd.quiet(backup));self.assertEqual(cd.sha(backup),self.new)
        count=len(self.calls);admin.disable(self.new);self.assertEqual(len(self.calls),count)
    def test_reapertura_fallida_recupera_modo_quieto(self):
        self.deployed();self.health.side_effect=[True,False]
        with self.assertRaises(cd.DeployError):admin.disable(self.new)
        self.assertTrue(cd.quiet(self.containers['hotel-api']));self.assertTrue(cd.maintenance_state()['activo'])
        self.assertEqual(admin.CADDY.read_text(),'cerrado')
    def test_no_restaurar_imagen_012_despues_de_reabrir_018(self):
        self.deployed();legacy=next(k for k in self.containers if k.startswith('hotel-api-cd-anterior-'))
        admin.disable(self.new);before=len(self.calls)
        with self.assertRaises(cd.DeployError):cd.restore({'old':legacy})
        self.assertFalse(any(a[0] in ('stop','start') for a in self.calls[before:]))
    def test_recuperacion_normal_usa_imagen_018_operativa(self):
        self.deployed();admin.disable(self.new)
        journal=json.loads((self.root/'previous.json').read_text());cd.restore(journal)
        self.assertTrue(self.containers['hotel-api']['State']['Running']);self.assertFalse(cd.quiet(self.containers['hotel-api']))
    def test_no_cancelar_cierre_si_esquema_avanzo(self):
        self.enable()
        with patch.object(admin,'drain_report',return_value=self.report(version_esquema=18)),self.assertRaises(cd.DeployError):admin.abort_before_migrations()
        self.assertFalse(self.containers['hotel-api']['State']['Running'])
    def test_aborto_explicito_solo_012_recupera_original(self):
        self.enable()
        with patch.object(admin,'drain_report',return_value=self.report()):result=admin.abort_before_migrations()
        self.assertFalse(result['mantenimiento']);self.assertEqual(result['sha'],self.old)
    def test_administracion_solo_root_y_argumentos_cerrados(self):
        with patch.object(admin.os,'getuid',return_value=1000,create=True),self.assertRaises(PermissionError):admin.main(['activar'])
        with patch.object(admin.os,'getuid',return_value=0,create=True),self.assertRaises(cd.DeployError):admin.main(['desactivar',self.new])
    def test_ssh_actions_no_puede_desactivar(self):
        with patch.dict(os.environ,{'SSH_ORIGINAL_COMMAND':'desactivar '+self.new}),patch('os.execv') as execute:
            with self.assertRaises(SystemExit):load('entry_no_reopen','deploy/oracle/cd/ssh-entry.py')
            execute.assert_not_called()
    def test_detector_fuerza_ambos_con_backend_detenido_drenado(self):
        status=json.dumps({'running':False,'mantenimiento':True,'drenado':True,'sha':self.old})
        module=MagicMock();module.actual.return_value=True
        response=MagicMock();response.__enter__.return_value.read.return_value=json.dumps({'sha':self.old}).encode()
        for selected in ('automatico','frontend'):
            (self.root/'outputs').write_text('')
            with self.subTest(selected=selected),patch.dict(os.environ,{'HOTEL_SSH_DIR':str(self.root),'GITHUB_OUTPUT':str(self.root/'outputs'),'COMPONENTE':selected}),\
                 patch.object(changes.importlib.util,'spec_from_file_location'),patch.object(changes.importlib.util,'module_from_spec',return_value=module),\
                 patch.object(changes.subprocess,'check_output',return_value=status),patch.object(changes.urllib.request,'urlopen',return_value=response),patch.object(changes,'diff',return_value=[]):
                changes.main()
            self.assertEqual((self.root/'outputs').read_text(),'backend=true\nfrontend=true\n')

if __name__=='__main__':unittest.main()
