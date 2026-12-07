import importlib.util,pathlib,tempfile,unittest,sys,os,io,hashlib
from unittest.mock import patch,MagicMock

if os.name=='nt':sys.modules['fcntl']=MagicMock() # el servidor real es Linux

ROOT=pathlib.Path(__file__).resolve().parents[3]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,ROOT/path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
cd=load('cd','deploy/oracle/cd/hotel-api-cd.py')
changes=load('changes','deploy/ci/cambios.py')

class DeployTests(unittest.TestCase):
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
