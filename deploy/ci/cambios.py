"""Compara con cada componente REALMENTE publicado, no solo con el push anterior.
Así se recuperan cambios de ejecuciones fallidas, canceladas o reemplazadas en cola.
"""
import importlib.util, json, os, pathlib, re, subprocess, urllib.request, urllib.error

BACKEND=('Hotel.Api/','Hotel.AccesoDatos/','Hotel.Dominio/','Hotel.LogicaNegocio/',
         'Hotel.Pruebas.Nube/','Hotel.Pruebas.Habitaciones/','BaseDatos/Migraciones/',
         'deploy/oracle/cd/','deploy/VerificarDespliegue/','deploy/ci/', '.github/workflows/')
FRONTEND=('frontend/hotel-admin/','deploy/ci/','.github/workflows/')
SHARED=('global.json','NuGet.Config','nuget.config','Directory.Build.props','Directory.Build.targets',
        'Directory.Packages.props','Hotel.slnx','.dockerignore')

def changed(paths,component):
    prefixes=BACKEND if component=='backend' else FRONTEND
    return any(p.startswith(prefixes) or (component=='backend' and p in SHARED) for p in paths)

def diff(base):
    if not re.fullmatch('[0-9a-f]{40}',base or ''):return None
    if subprocess.run(['git','merge-base','--is-ancestor',base,'HEAD'],capture_output=True).returncode:return None
    return subprocess.check_output(['git','diff','--name-only',base,'HEAD'],text=True).splitlines()

def main():
    spec=importlib.util.spec_from_file_location('actual',pathlib.Path(__file__).with_name('exigir-actual.py'))
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    results={'backend':False,'frontend':False}
    if module.actual():
        selected=os.environ.get('COMPONENTE','automatico')
        # El script de shell ya ha creado los archivos privados temporales.
        sshdir=pathlib.Path(os.environ['HOTEL_SSH_DIR'])
        args=['ssh','-i',str(sshdir/'key'),'-o','IdentitiesOnly=yes','-o','BatchMode=yes',
              '-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile='+str(sshdir/'known_hosts'),
              '-o','ConnectTimeout=15','hotel-deploy@129.213.78.248','status']
        status=json.loads(subprocess.check_output(args,text=True,timeout=30))
        if status.get('interrumpido'):raise RuntimeError('Hay un despliegue interrumpido; ejecutar recuperación antes de continuar')
        maintenance=status.get('mantenimiento') is True
        if not status.get('running') and not (maintenance and status.get('drenado') is True):
            raise RuntimeError('Backend detenido sin mantenimiento drenado; revisar Oracle')
        if selected!='automatico':
            results={k:selected in [k,'ambos'] for k in results}
        else:
            try:
                with urllib.request.urlopen('https://sistema-del-hotel.web.app/deploy-version.json',timeout=20) as response:
                    body=response.read()
            except urllib.error.HTTPError as e:
                if e.code!=404:raise
                body=b'null'
            try:front=json.loads(body)['sha']
            except (ValueError,KeyError,TypeError):front=None # primera instalación: Hosting devuelve index.html
            for component,base in [('backend',status.get('sha')),('frontend',front)]:
                paths=diff(base)
                results[component]=paths is None or changed(paths,component)
        # La transición fuerza ambos, incluso con una selección manual parcial.
        if maintenance:results={'backend':True,'frontend':True}
    with open(os.environ['GITHUB_OUTPUT'],'a') as output:
        for k,v in results.items():output.write(k+'='+str(v).lower()+'\n')
    print(json.dumps(results))

if __name__=='__main__':main()
