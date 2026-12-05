import { build } from 'esbuild';
import { cp, mkdir, readFile, writeFile } from 'node:fs/promises';
await mkdir('dist', { recursive: true });
await build({ entryPoints: ['app.mjs', 'worker.mjs'], outdir: 'dist', bundle: true, format: 'esm', target: ['es2022'], minify: true });
await Promise.all(['index.html', 'style.css', 'examples.json'].map(file => cp(file, `dist/${file}`)));
// Include license notices for the locally bundled editor and WASI adapter.
const packages = ['@bjorn3/browser_wasi_shim', '@codemirror/autocomplete', '@codemirror/commands', '@codemirror/language', '@codemirror/lint', '@codemirror/search', '@codemirror/state', '@codemirror/view', '@lezer/highlight', '@lezer/common', '@lezer/lr', 'crelt', 'style-mod', 'w3c-keyname'];
const notices = await Promise.all(packages.map(async name => {
  try { return `${name}\n${await readFile(`node_modules/${name}/LICENSE`, 'utf8')}`; }
  catch { return `${name}\nSee package distribution for license.`; }
}));
await writeFile('dist/licenses.txt', notices.join('\n\n----------------\n\n'));

// The visible prelude is the canonical Exfol library, not a JavaScript substitute.
const nextExamples = [
  ...JSON.parse(await readFile('next-examples.json', 'utf8')),
  ...JSON.parse(await readFile('ported-examples.json', 'utf8')),
];
const prelude = await readFile('engine/library/next/relations.exfol', 'utf8');
for (const example of nextExamples) {
  if (example.sourceFile) example.source = await readFile(`engine/examples/next/${example.sourceFile}`, 'utf8');
  if (example.prelude) example.source = prelude + '\n' + example.source;
  if (example.io) example.source = await readFile('engine/library/next/io.exfol', 'utf8') + '\n' + example.source;
  if (example.parser) example.source = await readFile('engine/examples/next/parser/expression.exfol', 'utf8');
}
await writeFile('dist/next-examples.json', JSON.stringify(nextExamples, null, 2));
