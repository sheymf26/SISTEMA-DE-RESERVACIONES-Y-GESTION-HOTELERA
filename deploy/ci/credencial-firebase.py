import json, os

credential=json.loads(os.environ['FIREBASE_CREDENTIAL'])
assert credential.get('project_id')=='sistema-del-hotel', 'Credencial de otro proyecto'
assert credential.get('type')=='service_account', 'Se requiere una cuenta de servicio'
assert credential.get('private_key') and credential.get('client_email'), 'Credencial incompleta'
fd=os.open(os.environ['GOOGLE_APPLICATION_CREDENTIALS'],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
with os.fdopen(fd,'w') as f:json.dump(credential,f)
print('Credencial temporal de Hosting preparada; contenido omitido.')
