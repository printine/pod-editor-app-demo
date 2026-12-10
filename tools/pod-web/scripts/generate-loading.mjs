import assert from 'node:assert/strict';
import { readFile, readdir, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { jsx, jsxs } from 'react/jsx-runtime';
import { renderToStaticMarkup } from 'react-dom/server';

// Extract the installed, pinned SDK's pure SVG components. Generated assets stay
// in the ignored POD bundle; updating the SDK must revalidate this contract.
export async function sdkLoadingIllustrations() {
  const dist = resolve(import.meta.dirname, '../node_modules/@printine/pod-editor/dist');
  const pkg = JSON.parse(await readFile(resolve(dist, '../package.json'), 'utf8'));
  assert.equal(pkg.version, '0.1.19');
  const filename = (await readdir(dist)).find(name => /^design-.*\.js$/.test(name));
  assert.ok(filename);
  const code = await readFile(resolve(dist, filename), 'utf8');
  const group = /const \w+ = \[([\w$, ]+)\], \w+ = 0\.8;/.exec(code);
  assert.ok(group, 'SDK loading illustrations changed');
  const names = group[1].split(',').map(name => name.trim());
  assert.equal(names.length, 3);
  const start = code.indexOf(`function ${names[0]}(`);
  assert.ok(start >= 0 && start < group.index);
  const functions = code.slice(start, group.index);
  assert.equal((functions.match(/function /g) || []).length, 3);
  const components = new Function('D', 'l', `${functions}\nreturn [${names.join(',')}];`)(jsxs, jsx);
  const result = components.map(Component => renderToStaticMarkup(jsx(Component, {})));
  assert.ok(result.every(svg => svg.startsWith('<svg') && svg.includes('viewBox=') && !svg.includes('<image')));
  const css = await readFile(resolve(dist, 'style.css'), 'utf8');
  assert.ok(css.includes('animation:2.4s linear infinite printine-designer-step-fade-3'));
  assert.ok(css.includes('0%,30%{opacity:1}33.33%,to{opacity:0}'));
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const svgs = await sdkLoadingIllustrations();
  const output = resolve(import.meta.dirname, '../../../assets/pod');
  await Promise.all(svgs.map((svg, index) => writeFile(resolve(output, `editor-loading-${index}.svg`), svg)));
  console.log('Generated 3 SDK loading illustrations.');
}
