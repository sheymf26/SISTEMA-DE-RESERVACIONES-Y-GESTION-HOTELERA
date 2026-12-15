const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..', 'public');
const photos = JSON.parse(fs.readFileSync(path.join(root, 'assets/presentacion/fotografias-menu.json'), 'utf8'));
assert.equal(photos.length, 37);
assert.equal(new Set(photos.map(p => p.nombre)).size, photos.length);
for (const photo of photos) {
  assert.match(photo.archivo, /^assets\/presentacion\/menu\/[a-z-]+\.jpg$/);
  assert.equal(new URL(photo.fuente).hostname, 'commons.wikimedia.org');
  assert.equal(new URL(photo.licenciaURL).hostname, 'creativecommons.org');
  assert.ok(photo.autor && photo.licencia && photo.ilustrativa);
  const data = fs.readFileSync(path.join(root, photo.archivo));
  assert.equal(data.length, photo.bytes);
  assert.equal(data.subarray(0, 3).toString('hex'), 'ffd8ff');
  assert.equal(crypto.createHash('sha256').update(data).digest('hex'), photo.sha256);
}
console.log(`Fotografías del menú: ${photos.length} archivos, licencias y SHA-256 correctos.`);
