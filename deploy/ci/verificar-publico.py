import json, os, sys, time, urllib.request

def verify(component):
    urls=['https://hotel-api-cr.duckdns.org/health','https://hotel-api-cr.duckdns.org/health/ready'] if component=='backend' else ['https://sistema-del-hotel.web.app/deploy-version.json','https://sistema-del-hotel.web.app/assets/configuracion-publica.json']
    for url in urls:
        last=None
        for attempt in range(6):
            try:
                request=urllib.request.Request(url,headers={'Cache-Control':'no-cache'})
                with urllib.request.urlopen(request,timeout=15) as r:
                    assert r.status==200
                    data=json.load(r)
                if component=='backend':assert data.get('estado')=='ok'
                elif url.endswith('deploy-version.json'):assert data.get('sha')==os.environ['GITHUB_SHA']
                else:assert data=={'apiBaseUrl':'https://hotel-api-cr.duckdns.org/api'}
                print(url+' HTTP 200 verificado');break
            except Exception as e:last=type(e).__name__;time.sleep(3)
        else:raise SystemExit('No se verificó '+url+' ('+str(last)+')')

if __name__=='__main__':verify(sys.argv[1])
