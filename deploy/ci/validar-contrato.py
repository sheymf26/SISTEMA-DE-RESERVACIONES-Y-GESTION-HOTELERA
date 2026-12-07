"""No ejecuta SQL: obliga a declarar la versión requerida por la imagen."""
import pathlib,re

root=pathlib.Path(__file__).resolve().parents[2]
required=int((root/'deploy/VerificarDespliegue/esquema-minimo.txt').read_text().strip())
versions=[int(p.name.split('_')[0]) for p in (root/'BaseDatos/Migraciones').glob('*.sql') if re.match(r'^\d+_',p.name)]
assert required>=max(versions), 'Nueva migración detectada: actualizar el contrato y aplicar/revisar SQL manualmente antes del despliegue. Actions no ejecuta migraciones.'
assert required>=11
print('Contrato de esquema mínimo:',required)
