const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const output = path.join(root, 'dist/hotel-admin/browser');
const json = (name) => JSON.parse(fs.readFileSync(path.join(root, name), 'utf8'));

function verify({ publishing = false } = {}) {
  const hosting = json('firebase.json').hosting;
  assert.equal(hosting.public, 'dist/hotel-admin/browser');
  assert.ok(fs.existsSync(path.join(output, 'index.html')), 'Primero ejecuta npm run build.');
  assert.ok(fs.readFileSync(path.join(root, 'capacitor.config.ts'), 'utf8').includes("webDir: 'dist/hotel-admin/browser'"));
  const manifest = JSON.parse(fs.readFileSync(path.join(output, 'manifest.webmanifest'), 'utf8'));
  assert.equal(manifest.start_url, '/login');
  assert.equal(manifest.display, 'standalone');
  for (const icon of manifest.icons) {
    const png = fs.readFileSync(path.join(output, icon.src));
    const size = Number(icon.sizes.split('x')[0]);
    assert.equal(png.subarray(1, 4).toString(), 'PNG');
    assert.equal(png.readUInt32BE(16), size);
    assert.equal(png.readUInt32BE(20), size);
  }
  const worker = JSON.parse(fs.readFileSync(path.join(output, 'ngsw.json'), 'utf8'));
  assert.equal(worker.dataGroups.length, 0, 'No almacenar respuestas privadas de la API.');
  for (const group of worker.assetGroups) {
    assert.equal(group.patterns.length, 0, 'No permitir caché de URLs dinámicas.');
    for (const url of group.urls) {
      assert.ok(!url.startsWith('/api') && !url.includes('configuracion-publica'), 'No almacenar API ni configuración pública.');
    }
  }
  const config = JSON.parse(fs.readFileSync(path.join(output, 'assets/configuracion-publica.json'), 'utf8'));
  assert.deepEqual(Object.keys(config), ['apiBaseUrl'], 'La configuración pública solo admite apiBaseUrl.');
  if (config.apiBaseUrl !== null && config.apiBaseUrl !== '') {
    const url = new URL(config.apiBaseUrl);
    assert.equal(url.protocol, 'https:');
    assert.ok(!url.username && !url.password && !url.search && !url.hash);
    assert.ok(!/^(localhost|127(?:\.\d+){3}|\[::1\]|0\.0\.0\.0)$/i.test(url.hostname));
    assert.ok(url.pathname.replace(/\/$/, '').endsWith('/api'));
  } else if (publishing) {
    throw new Error('Falta la URL HTTPS real de la API en public/assets/configuracion-publica.json.');
  }
  if (publishing) {
    assert.ok(fs.existsSync(path.join(root, '.firebaserc')), 'Asocia primero el proyecto Firebase exclusivo del hotel con firebase use --add.');
    const id = json('.firebaserc').projects?.default;
    assert.ok(id && !/tetris|^demo-/i.test(id), 'Selecciona un proyecto real exclusivo del hotel.');
    const requested = process.env.GCLOUD_PROJECT || process.env.PROJECT_ID;
    if (requested) assert.equal(requested, id, 'El proyecto solicitado no coincide con .firebaserc.');
  }
  console.log('Publicación estática y PWA verificadas. API: ' + (config.apiBaseUrl ? 'configurada' : 'pendiente; no se puede publicar aún.'));
}

if (require.main === module) {
  try { verify({ publishing: process.argv.includes('--publicar') }); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
module.exports = { verify, root };
