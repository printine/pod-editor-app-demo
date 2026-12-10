import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const web = resolve(root, 'tools/pod-web');
const args = process.argv.slice(2);

if (!['run', 'build'].includes(args[0])) {
  console.error('Usage: node tool/flutter_with_pod.mjs <run|build> [Flutter arguments]');
  process.exit(1);
}
if (!existsSync(resolve(web, 'node_modules/vite/package.json'))) {
  console.error('Install the locked POD dependencies first: npm ci --prefix tools/pod-web');
  process.exit(1);
}

function execute(command, args, cwd) {
  const result = spawnSync(command, args, { cwd, stdio: 'inherit' });
  if (result.error) {
    console.error(`Could not start ${command}: ${result.error.message}`);
    process.exit(1);
  }
  if (result.status !== 0) process.exit(result.status ?? 1);
}

execute('npm', ['run', 'build'], web);
execute('flutter', args, root);
