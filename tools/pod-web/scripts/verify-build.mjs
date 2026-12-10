import { readdir, readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { createHash } from 'node:crypto';
const root = resolve(import.meta.dirname, '../../../assets/pod');
async function files(dir) {
  return (await Promise.all((await readdir(dir, { withFileTypes: true })).map(item =>
    item.isDirectory() ? files(resolve(dir, item.name)) : resolve(dir, item.name)))).flat();
}
const paths = (await files(root)).filter(path => !path.endsWith('/build.json')).sort();
for (const name of ['full-editor.html', 'semi-preview.html']) {
  const html = await readFile(resolve(root, name), 'utf8');
  if (!html.includes('./assets/') || /(?:src|href)="\/assets\//.test(html)) throw new Error(`Non-local entry: ${name}`);
}
// 0.1.19 embeds Worker sources as Blob constructors inside SDK chunks.
const scripts = await Promise.all(paths.filter(path => path.endsWith('.js')).map(path => readFile(path, 'utf8')));
if (!scripts.some(script => script.includes('new Worker') && script.includes('new Blob'))) throw new Error('Inline Worker bundle is missing');
const hash = createHash('sha256');
for (const path of paths) { hash.update(path.slice(root.length + 1)); hash.update(await readFile(path)); }
await writeFile(resolve(root, 'build.json'), JSON.stringify({ sdkVersion: '0.1.19', schemaVersion: 1, bundleSha256: hash.digest('hex'),
  files: paths.map(path => path.slice(root.length + 1)).sort() }, null, 2) + '\n');
console.log(`Verified ${paths.length} packaged POD files.`);
