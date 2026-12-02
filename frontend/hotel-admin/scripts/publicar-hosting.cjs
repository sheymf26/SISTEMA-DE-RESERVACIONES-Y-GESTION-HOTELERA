const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { verify, root } = require('./verificar-publicacion.cjs');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit', shell: process.platform === 'win32' });
  if (result.error || result.status !== 0) throw new Error('No se completó ' + command + '.');
}

try {
  const args = process.argv.slice(2);
  if (args.length !== 2 || args[0] !== '--project' || !/^[a-z][a-z0-9-]{5,29}$/.test(args[1]) ||
      /tetris|^demo-/i.test(args[1])) {
    throw new Error('Uso: npm run hosting:deploy -- --project ID_REAL_DEL_HOTEL. No se admite el proyecto Tetris.');
  }
  const firebase = JSON.parse(fs.readFileSync(path.join(root, '.firebaserc'), 'utf8'));
  if (firebase.projects?.default !== args[1]) throw new Error('El ID explícito debe coincidir con projects.default en .firebaserc.');
  run('npm', ['run', 'build:hosting']);
  verify({ publishing: true });
  // Solo se alcanza al ejecutar expresamente hosting:deploy con un proyecto validado.
  run('firebase', ['deploy', '--only', 'hosting', '--project', args[1], '--config', 'firebase.json']);
} catch (error) {
  console.error(error.code === 'ENOENT' ? 'Falta .firebaserc o Firebase CLI. Consulta PUBLICACION.md.' : error.message);
  process.exitCode = 1;
}
