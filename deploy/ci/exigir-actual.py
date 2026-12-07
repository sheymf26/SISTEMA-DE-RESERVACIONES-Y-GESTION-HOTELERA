"""Evita publicar un SHA antiguo después de un push más reciente."""
import json, os, urllib.request

def actual():
    request=urllib.request.Request(
        'https://api.github.com/repos/'+os.environ['GITHUB_REPOSITORY']+'/git/ref/heads/Pruebas',
        headers={'Authorization':'Bearer '+os.environ['GH_TOKEN'],'Accept':'application/vnd.github+json'})
    with urllib.request.urlopen(request,timeout=20) as response:
        return json.load(response)['object']['sha']==os.environ['GITHUB_SHA']

if __name__=='__main__' and not actual():
    raise SystemExit('Hay un push más reciente en Pruebas; esta ejecución no publicará una versión antigua.')
