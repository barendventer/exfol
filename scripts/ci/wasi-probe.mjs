#!/usr/bin/env node
// Run the shipped command reactor with only a temporary, scoped filesystem.
import {WASI} from 'node:wasi';
import {readFile, writeFile, mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

const [wasmPath, sourcePath, query, mode = 'next-probe'] = process.argv.slice(2);
if (!wasmPath || !sourcePath || query === undefined ||
    !['next-probe', 'inspect', 'check'].includes(mode)) {
  console.error('Usage: node wasi-probe.mjs EXFOL.wasm SOURCE.exfol QUERY [next-probe|inspect|check]');
  process.exit(2);
}
const directory = await mkdtemp(join(tmpdir(), 'exfol-wasi-'));
try {
  await writeFile(join(directory, 'program.exfol'), await readFile(sourcePath));
  const wasi = new WASI({version:'preview1',
    args:['exfol-browser', mode, query, '+RTS', '-M96m', '-RTS'],
    env:{LANG:'C.UTF-8'}, preopens:{'/':directory}, returnOnExit:true});
  const module = await WebAssembly.compile(await readFile(wasmPath));
  const instance = await WebAssembly.instantiate(module, wasi.getImportObject());
  process.exitCode = wasi.start(instance);
} finally {
  await rm(directory, {recursive:true, force:true});
}
