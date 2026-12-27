#!/usr/bin/env node
import assert from 'node:assert/strict';
import {mkdtemp, writeFile, rm} from 'node:fs/promises';
import {spawnSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const [wasm, native] = process.argv.slice(2);
assert.ok(wasm, 'Supply the packaged WASM path; optionally supply native exfol-next.');
const adapter = fileURLToPath(new URL('./wasi-probe.mjs', import.meta.url));
const directory = await mkdtemp(join(tmpdir(), 'exfol-wasi-check-'));
const source = join(directory, 'source.exfol');
function run(command, args) {
  const result = spawnSync(command,args,{encoding:'utf8',timeout:30000,maxBuffer:2**20});
  assert.ifError(result.error);
  assert.equal(result.status,0,result.stderr);
  return JSON.parse(result.stdout);
}
try {
  await writeFile(source,'');
  for (const query of ['5','(3,5)','(3=>9) 3','free 5']) {
    const actual = run(process.execPath,[adapter,wasm,source,query]);
    assert.ok(['success','constrained','stopped'].includes(actual.status),JSON.stringify(actual));
    if (query === 'free 5') assert.equal(actual.status,'stopped');
    else assert.equal(actual.status,'success');
    if (native) {
      const expected=run(native,['probe',source,query]);
      assert.equal(actual.status,expected.status);
      assert.deepEqual(actual.values,expected.values);
      assert.deepEqual(actual.residual,expected.residual);
    }
    console.log(`verified ${JSON.stringify(query)}: ${actual.status}`);
  }
  const original=run(process.execPath,[adapter,wasm,source,'5','inspect']);
  assert.equal(original.kind,'complete');
  assert.equal(original.values[0].display,'5');
  console.log('verified Original mode');
} finally { await rm(directory,{recursive:true,force:true}); }
