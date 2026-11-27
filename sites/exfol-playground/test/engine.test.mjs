import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {execute} from '../engine.mjs';
const module = await WebAssembly.compile(await readFile(new URL('../dist/exfol.wasm', import.meta.url)));
const examples = JSON.parse(await readFile(new URL('../examples.json', import.meta.url)));
const inspect = (source, query) => execute(module, {source, query});
for(const example of examples) {
  test(`${example.id}: required definitions and assertions`, () => assert.equal(execute(module, {...example,mode:'check'}).kind,'checked'));
  for(const query of example.queries) test(`${example.id}: ${query}`, () => {
    const result = inspect(example.source, query);
    assert.notEqual(result.kind, 'error', result.output);
  });
}
const source=examples[0].source;
test('unrestricted output is complete and successful',()=>{const r=inspect(source,'x');assert.equal(r.kind,'complete');assert.equal(r.existence,'certainly nonempty');assert.match(r.values[0].display,/\?v0/);});
test('out-of-domain lookup proves failure',()=>{const r=inspect(source,'accept(2)');assert.equal(r.kind,'failure');assert.equal(r.existence,'certainly empty');assert.deepEqual(r.values,[]);});
test('unknown target retains residual and scope',()=>{const r=inspect(source,'x(1)');assert.equal(r.kind,'incomplete');assert.equal(r.existence,'undetermined');assert.equal(r.values.length,0);assert.match(r.residuals[0].context,/Unrestricted: \?v0/);});
test('mixed branches preserve unconditional and constrained success',()=>{const r=inspect(source,'accept(choices(0))');assert.equal(r.kind,'constrained');assert.equal(r.existence,'certainly nonempty');assert.equal(r.values[0].display,'true');assert.equal(r.constrained.length,1);assert.equal(r.residuals.length,0);});
test('empty relation is a successful value',()=>{const r=inspect('','{}');assert.equal(r.kind,'complete');assert.equal(r.values[0].display,'{}');});
test('false is a successful value',()=>{const r=inspect('','false');assert.equal(r.kind,'complete');assert.equal(r.values[0].display,'false');});
test('strict bindings reject residual computations',()=>{const r=inspect(source+'\nbad = accept(x)','true');assert.equal(r.kind,'error');assert.match(r.output,/Unsupported/);});
test('literal assertions compare representations',()=>{const r=inspect('assert true == false','true');assert.equal(r.kind,'error');assert.match(r.output,/representations differ/);});
test('parse errors preserve source locations',()=>{const r=inspect('broken = {','true');assert.equal(r.kind,'error');assert.match(r.output,/playground.exfol/);});
test('lookup rejects nonrelations',()=>{const r=inspect('','5(1)');assert.equal(r.kind,'error');assert.match(r.output,/Expected a relation/);});
test('Unicode and control characters round-trip JSON',()=>{const r=inspect('','"λ 😀 \\n"');assert.equal(r.kind,'complete');assert.match(r.values[0].display,/\\955 \\128512/);});
test('fresh identities are distinct and have UUIDv4 bits',()=>{const r=inspect('a = new\nb = new\nassert a == a','[a,b]');assert.equal(r.kind,'complete');const ids=[...r.values[0].display.matchAll(/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/g)].map(m=>m[0]);assert.equal(ids.length,2);assert.notEqual(ids[0],ids[1]);});
test('source limits are host errors, never fabricated failure',()=>assert.throws(()=>inspect(' '.repeat(32769),'true'),/Source limit/));
test('sessions do not share logical allocation counters',()=>assert.equal(inspect(source,'x').values[0].display,inspect(source,'x').values[0].display));

const conditional = examples.find(example => example.id === 'partial-evaluation').source;
test('partial evaluation retains a selected free component', () => {
  const result = inspect(conditional, 'cond([true, [5, unknown], 0])');
  assert.equal(result.kind, 'complete');
  assert.equal(result.values[0].display, '[5, ?v0 (unrestricted)]');
});
test('unused free branch is irrelevant to both membership and result', () => {
  const result = inspect(conditional, 'cond([true, 5, unknown])');
  assert.equal(result.kind, 'complete'); assert.equal(result.values[0].display, '5');
  assert.deepEqual(result.residuals, []);
});
test('unknown selector does not fabricate successful branch values', () => {
  const result = inspect(conditional, 'cond([unknown, 5, 9])');
  assert.equal(result.kind, 'constrained'); assert.equal(result.existence, 'certainly nonempty');
  assert.deepEqual(result.values, []);
  assert.ok(result.constrained.every(item => item.constraints.length > 0));
});

test('unused output does not erase an unproved input equality', () => {
  const result = inspect('free = { 0 => ?x } x = free(0) f = { [true, ?a, ?a] => 5 }', 'f([true, 5, x])');
  assert.equal(result.kind, 'constrained'); assert.equal(result.existence, 'certainly nonempty');
  assert.deepEqual(result.values, []);
  assert.ok(result.constrained.every(item => item.constraints.length > 0));
});

const equalityDemo = examples.find(example => example.id === 'equality-relation').source;
test('eq returns the identity relation on concrete equality', () => {
  const result = inspect(equalityDemo, 'eq([5, 5])');
  assert.equal(result.kind, 'complete'); assert.equal(result.values[0].display, '{ ?x => ?x }');
});
test('eq proves shared-unknown equality without choosing an assignment', () => {
  const result = inspect(equalityDemo, 'eq([unknown, unknown])');
  assert.equal(result.kind, 'complete'); assert.equal(result.values[0].display, '{ ?x => ?x }');
});
test('eq returns yes while retaining the inferred restriction', () => {
  const result = inspect(equalityDemo, 'eq([unknown, 5])');
  assert.equal(result.kind, 'constrained'); assert.equal(result.existence, 'certainly nonempty');
  assert.deepEqual(result.values, []);
  assert.ok(result.constrained.every(item => item.constraints.length > 0));
});
test('eq on unequal concrete values fails rather than returning no', () => {
  const result = inspect(equalityDemo, 'eq([5, 6])');
  assert.equal(result.kind, 'failure'); assert.deepEqual(result.values, []);
});

test('assert empty checks proved absence of outputs without defining a name', () => {
  const result = execute(module, {source:'yes = { ?v => ?v } eq = { [?x, ?x] => yes } assert empty eq([3, 5])', mode:'check'});
  assert.equal(result.kind, 'checked');
});
test('assert empty rejects a returned empty relation value', () => {
  const result = execute(module, {source:'assert empty {}', mode:'check'});
  assert.equal(result.kind, 'error'); assert.match(result.output, /Emptiness assertion failed/);
});
test('assert empty does not mistake unresolved work for failure', () => {
  const result = execute(module, {source:'free = { 0 => ?x } x = free(0) eq = { [?a, ?a] => true } assert empty eq([x, 5])', mode:'check'});
  assert.equal(result.kind, 'error'); assert.match(result.output, /symbolic input/);
});

const structuralSolver = examples.find(example => example.id === 'structural-solver').source;
test('occurs check proves symbolic input impossible over finite tuples', () => {
  const result = inspect(structuralSolver, 'same([unknown, [unknown]])');
  assert.equal(result.kind, 'failure');
  assert.equal(result.existence, 'certainly empty');
  assert.deepEqual(result.residuals, []);
});
test('contradiction elimination preserves an independent matching branch', () => {
  const result = inspect(structuralSolver, 'withFallback([unknown, [unknown]])');
  assert.equal(result.kind, 'complete');
  assert.equal(result.values[0].display, '2');
  assert.deepEqual(result.residuals, []);
});
test('satisfiability does not assign the caller unknown', () => {
  const result = inspect(structuralSolver, 'same([unknown, 5])');
  assert.equal(result.kind, 'constrained');
  assert.equal(result.existence, 'certainly nonempty');
  assert.deepEqual(result.values, []);
  assert.equal(result.constrained[0].constraints, '?v0 = 5');
});

test('joint refinements specialize sibling values without losing restrictions', () => {
  const result = inspect(equalityDemo, '[eq([unknown, 5]), unknown]');
  assert.equal(result.kind, 'constrained');
  assert.equal(result.constrained[0].value.display, '[{ ?x => ?x }, 5]');
  assert.equal(result.constrained[0].constraints, '?v0 = 5');
});
test('contradictory refinements eliminate the whole tuple', () => {
  const result = inspect(equalityDemo, '[eq([unknown, 5]), eq([unknown, 6])]');
  assert.equal(result.kind, 'failure');
});
test('later lookup consumes the specialized result and preserves caller conditions', () => {
  const result = inspect('free = {0 => ?x} x = free(0) f = {1 => 10; 2 => 20} g = {10 => true; 20 => false}', 'g(f(x))');
  assert.equal(result.kind, 'constrained');
  assert.deepEqual(result.constrained.map(item => [item.value.display, item.constraints]).sort((a,b) => a[1].localeCompare(b[1])), [['true','?v0 = 1'],['false','?v0 = 2']]);
});
test('correlated alternatives do not form an unconstrained Cartesian product', () => {
  const result = inspect('free = {0 => ?x} x = free(0) f = {1 => 10; 2 => 20}', '[f(x), f(x), x]');
  assert.deepEqual(result.constrained.map(item => item.value.display), ['[10, 10, 1]', '[20, 20, 2]']);
});
