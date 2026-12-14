import importlib.util,pathlib,tempfile,unittest,sys,os,io,hashlib,subprocess,json
from unittest.mock import patch,MagicMock

if os.name=='nt':sys.modules['fcntl']=MagicMock() # el servidor real es Linux

ROOT=pathlib.Path(__file__).resolve().parents[3]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,ROOT/path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
cd=load('cd','deploy/oracle/cd/hotel-api-cd.py')
changes=load('changes','deploy/ci/cambios.py')

class DeployTests(unittest.TestCase):
    def test_hetzner_monta_certificado_y_sonda_solo_lectura(self):
        with tempfile.TemporaryDirectory() as tmp:
            env=pathlib.Path(tmp)/'backend.env';env.write_text('HOTEL_SQL_DESTINO=hetzner\n')
            cert=MagicMock();cert.is_symlink.return_value=False;cert.is_file.return_value=True
            cert.stat.return_value=type('Info',(),{'st_uid':0,'st_mode':0o100644})()
            with patch.object(cd,'ENV',env),patch.object(cd,'SQL_CERT',cert),patch.object(cd,'SQL_PROBE',cert):
                normal=cd.sql_mounts()
                probe=cd.sql_mounts(probe=True)
            self.assertEqual(normal.count('--mount'),1)
            self.assertEqual(probe.count('--mount'),2)
            self.assertTrue(all(x.endswith(',readonly') for x in probe if x.startswith('type=bind')))
            self.assertTrue(any('/app/comprobacion/VerificarDespliegue.dll' in x for x in probe))

    def test_hetzner_rechaza_certificado_ausente_y_destino_desconocido(self):
        with tempfile.TemporaryDirectory() as tmp:
            env=pathlib.Path(tmp)/'backend.env';env.write_text('HOTEL_SQL_DESTINO=hetzner\n')
            with patch.object(cd,'ENV',env),patch.object(cd,'SQL_CERT',pathlib.Path(tmp)/'ausente'):
                with self.assertRaises(cd.DeployError):cd.sql_mounts()
                env.write_text('HOTEL_SQL_DESTINO=otro\n')
                with self.assertRaises(cd.DeployError):cd.sql_mounts()

    def test_frontend_no_docker(self):
        self.assertFalse(changes.changed(['frontend/hotel-admin/src/main.ts'],'backend'))
        self.assertTrue(changes.changed(['frontend/hotel-admin/src/main.ts'],'frontend'))
    def test_backend_no_firebase(self):
        self.assertTrue(changes.changed(['Hotel.Api/Program.cs'],'backend'))
        self.assertFalse(changes.changed(['Hotel.Api/Program.cs'],'frontend'))
    def test_workflow_afecta_ambos(self):
        for component in ['backend','frontend']:self.assertTrue(changes.changed(['.github/workflows/publicar-pruebas.yml'],component))
    def test_restaura_contenedor_anterior_sin_eliminar(self):
        calls=[]
        def docker(*args,**kwargs):
            calls.append(args)
            return 'hotel-api\nanterior' if args[0]=='ps' else ''
        with tempfile.TemporaryDirectory() as tmp,patch.object(cd,'ROOT',pathlib.Path(tmp)),patch.object(cd,'docker',side_effect=docker),patch.object(cd,'healthy',return_value=True),patch.object(cd,'inspect',return_value={'Config':{'Labels':{}}}):
            cd.restore({'old':'anterior'})
        self.assertIn(('rename','anterior','hotel-api'),calls)
        self.assertIn(('start','hotel-api'),calls)
        self.assertFalse(any(x[0] in ['rm','rmi','prune'] for x in calls))
    def test_seguridad_contenedor(self):
        args=cd.run_args('hotel-api:prueba')
        for expected in ['127.0.0.1:8080:8080','--read-only','1654:1654','--env-file','unless-stopped']:self.assertIn(expected,args)
        self.assertFalse(any('Password=' in x for x in args))
    def test_sonda_informa_etapa_codigo_sql_y_tiempo_sin_filtrar_salida(self):
        marker='HOTEL_PREFLIGHT_RESULT={"etapa":"conexion","tipo":"SqlException","numero_sql":-2,"duracion_ms":42000}'
        process=subprocess.CompletedProcess(['docker','run'],1,'','Password=VALOR_PRIVADO\n'+marker+'\n')
        with patch.object(cd.subprocess,'run',return_value=process):
            with self.assertRaises(cd.DeployError) as raised:cd.docker('run','--rm',timeout=150,probe=True)
        error=raised.exception
        self.assertEqual((error.stage,error.exit_code,error.error_type,error.sql_number,error.probe_ms),
                         ('conexion',1,'SqlException',-2,42000))
        self.assertIsInstance(error.duration_ms,int)
        recorded=cd.error_record(error)
        self.assertEqual((recorded['etapa'],recorded['codigo_salida'],recorded['tipo_excepcion'],
                          recorded['numero_sql'],recorded['duracion_sonda_ms']),
                         ('conexion',1,'SqlException',-2,42000))
        self.assertNotIn('VALOR_PRIVADO',json.dumps(recorded))
    def test_sonda_sin_marcador_no_imprime_stderr_de_docker(self):
        process=subprocess.CompletedProcess(['docker','run'],137,'','Password=VALOR_PRIVADO')
        with patch.object(cd.subprocess,'run',return_value=process):
            with self.assertRaises(cd.DeployError) as raised:cd.docker('run','--rm',probe=True)
        error=raised.exception
        self.assertEqual((error.stage,error.exit_code,error.error_type),('sonda_docker',137,None))
        self.assertNotIn('VALOR_PRIVADO',json.dumps(cd.error_record(error)))
    def test_sonda_agotada_informa_tiempo_sin_volcar_salida(self):
        with patch.object(cd.subprocess,'run',side_effect=subprocess.TimeoutExpired(['docker','run'],150,stderr=b'Password=VALOR_PRIVADO')):
            with self.assertRaises(cd.DeployError) as raised:cd.docker('run','--rm',timeout=150,probe=True)
        self.assertEqual((raised.exception.stage,raised.exception.error_type),('sonda_docker','TimeoutExpired'))
        self.assertNotIn('VALOR_PRIVADO',json.dumps(cd.error_record(raised.exception)))
    def test_error_rollback_no_se_oculta(self):
        with patch.object(cd,'docker',return_value='hotel-api\nanterior'),patch.object(cd,'healthy',return_value=False):
            with self.assertRaises(cd.DeployError):cd.restore({'old':'anterior'})
    def simulate_deploy(self,preflight_fails=False,required='11'):
        commit='a'*40;payload=b'imagen simulada';calls=[]
        def docker(*args,**kwargs):
            calls.append(args)
            if args[:2]==('image','inspect'):return '[{"Architecture":"amd64","Config":{"Labels":{"org.opencontainers.image.revision":"'+commit+'","hotel.esquema.minimo":"'+required+'"}}}]'
            if args[:2]==('run','--rm') and preflight_fails:raise cd.DeployError('Esquema incompatible')
            return ''
        current={'Config':{'Labels':{}},'HostConfig':{'PortBindings':{'8080/tcp':[{'HostIp':'127.0.0.1','HostPort':'8080'}]}}}
        with tempfile.TemporaryDirectory() as tmp,patch.object(cd,'ROOT',pathlib.Path(tmp)),patch.object(cd,'docker',side_effect=docker),patch.object(cd,'safe_env',return_value='hash'),patch.object(cd,'inspect',return_value=current),patch.object(cd,'healthy',return_value=False),patch.object(cd,'restore') as restore,patch.object(cd.sys,'stdin',type('Input',(),{'buffer':io.BytesIO(payload)})()):
            (pathlib.Path(tmp)/'esquema-verificado.txt').write_text('11')
            with self.assertRaises(cd.DeployError):cd.deploy(commit,hashlib.sha256(payload).hexdigest())
        return calls,restore
    def test_sonda_incompatible_conserva_backend_activo(self):
        calls,restore=self.simulate_deploy(preflight_fails=True)
        self.assertFalse(any(x[0]=='stop' for x in calls));restore.assert_not_called()
    def test_fallo_health_activa_restauracion(self):
        calls,restore=self.simulate_deploy()
        self.assertTrue(any(x[0]=='stop' for x in calls));restore.assert_called_once()
    def test_esquema_futuro_bloquea_antes_de_detener(self):
        calls,restore=self.simulate_deploy(required='12')
        self.assertFalse(any(x[0] in ['stop','run'] for x in calls));restore.assert_not_called()

if __name__=='__main__':unittest.main()
