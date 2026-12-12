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
    const result = execute(module, {...example, query});
    assert.notEqual(result.kind, 'error', result.output);
  });
}
const source=examples.find(example => example.id === 'residuals').source;
test('unrestricted output is complete and successful',()=>{const r=inspect(source,'x');assert.equal(r.kind,'complete');assert.equal(r.existence,'certainly nonempty');assert.match(r.values[0].display,/\?v0/);});
test('out-of-domain lookup proves failure',()=>{const r=inspect(source,'accept(2)');assert.equal(r.kind,'failure');assert.equal(r.existence,'certainly empty');assert.deepEqual(r.values,[]);});
test('unknown target retains residual and scope',()=>{const r=inspect(source,'x(1)');assert.equal(r.kind,'incomplete');assert.equal(r.existence,'undetermined');assert.equal(r.values.length,0);assert.match(r.residuals[0].context,/\?v0.*RelationKind/);});
test('mixed branches preserve unconditional and constrained success',()=>{const r=inspect(source,'accept(choices(0))');assert.equal(r.kind,'constrained');assert.equal(r.existence,'certainly nonempty');assert.equal(r.values[0].display,'true');assert.equal(r.constrained.length,1);assert.equal(r.residuals.length,0);});
test('empty relation is a successful value',()=>{const r=inspect('','{}');assert.equal(r.kind,'complete');assert.equal(r.values[0].display,'{}');});
test('false is a successful value',()=>{const r=inspect('','false');assert.equal(r.kind,'complete');assert.equal(r.values[0].display,'false');});
test('required source bindings reject stopped computations',()=>{const r=inspect(source+'\nbad = x(1)','true');assert.equal(r.kind,'error');assert.match(r.output,/Unsupported/);});
test('literal assertions compare representations',()=>{const r=inspect('assert true == false','true');assert.equal(r.kind,'error');assert.match(r.output,/representations differ/);});
test('parse errors preserve source locations',()=>{const r=inspect('broken = {','true');assert.equal(r.kind,'error');assert.match(r.output,/playground.exfol/);});
test('lookup rejects nonrelations',()=>{const r=inspect('','5(1)');assert.equal(r.kind,'error');assert.match(r.output,/Expected a relation/);});
test('Unicode and control characters round-trip JSON',()=>{const r=inspect('','"λ 😀 \\n"');assert.equal(r.kind,'complete');assert.match(r.values[0].display,/λ 😀/);});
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
  const result = inspect('seed = { 0 => ?x } x = seed(0) f = { [true, ?a, ?a] => 5 }', 'f([true, 5, x])');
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
  const result = execute(module, {source:'seed = { 0 => ?x } x = seed(0) eq = { [?a, ?a] => true } assert empty eq([x, 5])', mode:'check'});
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
  const result = inspect('seed = {0 => ?x} x = seed(0) f = {1 => 10; 2 => 20} g = {10 => true; 20 => false}', 'g(f(x))');
  assert.equal(result.kind, 'constrained');
  assert.deepEqual(result.constrained.map(item => [item.value.display, item.constraints]).sort((a,b) => a[1].localeCompare(b[1])), [['true','?v0 = 1'],['false','?v0 = 2']]);
});
test('correlated alternatives do not form an unconstrained Cartesian product', () => {
  const result = inspect('seed = {0 => ?x} x = seed(0) f = {1 => 10; 2 => 20}', '[f(x), f(x), x]');
  assert.deepEqual(result.constrained.map(item => item.value.display), ['[10, 10, 1]', '[20, 20, 2]']);
});

const exclusionsDemo = examples.find(example => example.id === 'domain-exclusions').source;
test('unless preserves all inputs outside a finite domain without selecting one', () => {
  const result = inspect(exclusionsDemo, '(unless primary)(unknown)');
  assert.equal(result.kind, 'constrained');
  assert.equal(result.constrained[0].value.display, '?v0');
  assert.equal(result.constrained[0].constraints, '?v0 != 1, ?v0 != 2');
});
test('overlay retains returned false and empty values and complementary fallback', () => {
  const result = inspect(exclusionsDemo, 'fallback(unknown)');
  const actual = result.constrained.map(item => [item.value.display, item.constraints]);
  const expected = [['false','?v0 = 1'],['{}','?v0 = 2'],['?v0','?v0 != 1, ?v0 != 2']];
  assert.deepEqual(actual.sort(), expected.sort());
});
test('positive and complementary guards cannot both match the same input', () => {
  assert.equal(inspect(exclusionsDemo, '[(if primary)(unknown), (unless primary)(unknown)]').kind, 'failure');
});
test('a satisfying refinement discharges an exclusion without losing its equality', () => {
  const result = inspect(exclusionsDemo, '[eq([unknown, 3]), (unless primary)(unknown)]');
  assert.equal(result.constrained[0].value.display, '[{ ?x => ?x }, 3]');
  assert.equal(result.constrained[0].constraints, '?v0 = 3');
});

const inferred = examples.find(example => example.id === 'binding-inference').source;
test('named bindings propagate later constraints back through aliases',()=>{
  const result=inspect(inferred,'main'); assert.notEqual(result.kind,'error',result.output);
  const displays=[...result.values,...result.constrained.map(item=>item.value)].map(value=>value.display);
  assert.deepEqual([...new Set(displays)],['[2, 2, "two", true, true]']);
});
test('failed calls produce no outputs while empty returns a value',()=>{
  assert.equal(inspect(inferred,'onlyTwo(1)').kind,'failure');
  const result=inspect(inferred,'no');
  assert.deepEqual([...result.values,...result.constrained.map(item=>item.value)].map(value=>value.display),['{}']);
});
test('incompatible required uses are a source error',()=>{
  const result=inspect('f = {0 => ?x} x = f(0) one = {1 => true} two = {2 => true} a = one(x) b = two(x)','x');
  assert.equal(result.kind,'error'); assert.match(result.output,/incompatible binding constraints/);
});
test('fresh call-local arguments can satisfy strict assertions',()=>{
  assert.equal(execute(module,{source:'one = {1 => true} assert one(?local) == true',mode:'check'}).kind,'checked');
});
test('absence checks reject returned empty relation values',()=>{
  const result=inspect('assert empty {}','true');
  assert.equal(result.kind,'error'); assert.match(result.output,/Emptiness assertion failed/);
});

const refactorSource = 'seed = {0 => ?v} x = seed(0) alias = x choices = {1 => 10; 2 => 20} selected = choices(alias) ';
const resultDisplays = result => {
  assert.notEqual(result.kind, 'error', result.output);
  return [...result.values, ...result.constrained.map(item => item.value)].map(value => value.display);
};
test('module refinement stays correlated across extracted evaluator layers', () => {
  const result = inspect(refactorSource + 'one = {1 => true} outside = (unless one)(x)', '[x, selected, outside]');
  assert.deepEqual(resultDisplays(result), ['[2, 20, 2]']);
});
test('final checks reject assertions invalidated by later required uses', () => {
  const result = execute(module, {source:refactorSource + 'both = {0 => 10; 0 => 20} assert selected == both(0) two = {2 => true} ok = two(x)',mode:'check'});
  assert.equal(result.kind, 'error');
  assert.match(result.output, /Equality assertion failed after binding refinement/);
});
test('structural effect occurrences are distinct but reused across contexts', () => {
  const result = inspect(refactorSource + 'payload = [new, new]', 'payload');
  const pairs = resultDisplays(result).map(display => [...display.matchAll(/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/g)].map(match => match[0]));
  assert.equal(pairs.length, 2);
  for (const pair of pairs) { assert.equal(pair.length, 2); assert.notEqual(pair[0],pair[1]); }
  assert.deepEqual(pairs[0],pairs[1]);
});

test('symbolic overlay keeps domain precedence', () => {
  const source = examples.find(example => example.id === 'symbolic-domains').source;
  assert.equal(inspect(source,'combined([1,1])').values[0].display,'{}');
  assert.equal(inspect(source,'combined([1,2])').values[0].display,'"different"');
});
test('symbolic exclusion retains unresolved absence and complete scope', () => {
  const source = examples.find(example => example.id === 'symbolic-domains').source;
  const result = inspect(source,'outsidePrimary(unknown)');
  assert.equal(result.kind,'incomplete');
  assert.match(result.residuals[0].computation,/OutsideComputation/);
  assert.match(result.residuals[0].context,/v0/);
});
test('eliminated guard records do not manufacture results', () => {
  const source = examples.find(example => example.id === 'symbolic-domains').source;
  const result = inspect(source,'outsidePrimary([1,1])');
  assert.equal(result.kind,'failure');
  assert.deepEqual(result.values,[]);
  assert.ok(result.eliminated.length > 0);
});

const knightsAndKnaves = examples.find(example => example.id === 'knights-and-knaves').source;
test('logic puzzle infers roles and refines earlier role bindings', () => {
  const result = inspect(knightsAndKnaves,'main');
  assert.equal(result.kind,'constrained');
  assert.equal(result.existence,'certainly nonempty');
  assert.deepEqual(result.residuals,[]);
  assert.deepEqual(result.constrained.map(v=>v.value.display),['[["Alice", "knave"], ["Bob", "knight"], ["Carol", "knave"]]']);
});
test('logic puzzle keeps both correlated solutions before the last clue', () => {
  const beforeCarol = knightsAndKnaves.split('carolStatement = alice')[0];
  const result = inspect(beforeCarol,'[alice,bob,carol]');
  assert.equal(result.kind,'constrained');
  assert.equal(result.existence,'certainly nonempty');
  assert.deepEqual(result.residuals,[]);
  assert.deepEqual(result.constrained.map(v=>v.value.display),['[false, true, false]','[true, false, false]']);
});
test('logic puzzle rejects an incompatible required use', () => {
  const result = inspect(knightsAndKnaves+'\nknight = {true=>true} contradiction = knight(alice)','main');
  assert.equal(result.kind,'error');
  assert.match(result.output,/Definition has no result/);
});

test('free allocates independent unknowns without nominal entropy', () => {
  const result = inspect('','[free,free]');
  assert.equal(result.kind,'complete');
  assert.equal(result.values[0].display,'[?v0 (unrestricted), ?v1 (unrestricted)]');
});
test('free is allocated once across module alternatives', () => {
  const result = inspect('x=free choices={1=>true;2=>false} selected=choices(x) y=free','y');
  assert.equal(result.kind,'constrained');
  assert.deepEqual(result.constrained.map(v=>v.value.display),['?v1','?v1']);
});
test('anonymous association parameters do not accidentally share', () => {
  const result = inspect('f={[free,free]=>true}','f([1,2])');
  assert.equal(result.kind,'complete');
  assert.equal(result.values[0].display,'true');
});

test('attached constraints and reusable source retain restrictions',()=>{
  const original=inspect('x=free where x!=0','x');
  assert.equal(original.kind,'constrained');assert.equal(typeof original.source,'string');
  const rebuilt=inspect(`main=${original.source}`,'main');
  assert.equal(rebuilt.kind,'constrained');assert.match(rebuilt.constrained[0].constraints,/!= 0/);
  assert.equal(inspect(`main=${original.source}`,'{0=>true}(main)').kind,'failure');
  assert.equal(inspect(`main=${original.source}`,'{1=>true}(main)').existence,'certainly nonempty');
  assert.equal(inspect(`main=${rebuilt.source}`,'main').source,rebuilt.source);
});
test('source reconstructs stopped work and preserves restored tags',()=>{
  const stopped=inspect('x=free','x(1)');
  assert.equal(typeof stopped.source,'string');
  const restored=inspect('',stopped.source);
  assert.equal(restored.kind,'incomplete');
  assert.equal(inspect('',restored.source).source,restored.source);
  const original=inspect('x=new','[x,x]');
  const rebuilt=inspect('',original.source);
  assert.equal(rebuilt.kind,'complete');assert.equal(rebuilt.values[0].display,original.values[0].display);
});

test('nested exclusion relations cannot silently capture or rebind outer parameters',()=>{
  const result=inspect('f={?x=>?x where outside({1=>?x},?x)}','f');
  assert.equal(result.kind,'error');assert.match(result.output,/outside requires a closed relation value/);
});

test('symbolic relation keys compare literal canonical data',()=>{
  const source='dup={?x=>[?x,?x]} registry={dup=>true}';
  assert.equal(inspect(source,'registry({?y=>[?y,?y]})').values[0].display,'true');
  assert.equal(inspect(source,'registry({?x=>[?x,?x];1=>[1,1]})').kind,'failure');
  assert.equal(inspect(source,'{?v=>?v}(dup)(3)').values[0].display,'[3, 3]');
});
test('symbolic keys retain caller refinement and source round trips',()=>{
  const source='dup={?x=>[?x,?x]} registry={dup=>true} key=free found=registry(key)';
  const selected=inspect(source,'key(4)');
  assert.equal(selected.kind,'constrained');
  assert.equal(selected.constrained[0].value.display,'[4, 4]');
  const original=inspect(source,'registry');
  const restored=inspect(`registry=${original.source}`,'registry({?y=>[?y,?y]})');
  assert.equal(restored.kind,'constrained');
  assert.equal(restored.constrained[0].value.display,'true');
  assert.match(restored.constrained[0].constraints,/=>/);
});

test('captured values specialize independently', () => {
  const result = inspect('constant={?x=>{?ignored=>?x}} a=constant(5) b=constant(7)', '[a(0),b(0)]');
  assert.equal(result.kind, 'complete');
  assert.equal(result.values[0].display, '[5, 7]');
});
test('capture occurs check rejects cycles hidden in relations', () => {
  const result = inspect('x=free f={0=>x} eq={[?a,?a]=>true} bad=eq([x,f])', 'x');
  assert.equal(result.kind, 'error');
  assert.match(result.output, /Definition has no result/);
});

test('reconstructed captures preserve correlations across later calls',()=>{
  const original=inspect('x=free selected={1=>true;2=>true}(x) main={0=>x;1=>x}','main');
  assert.equal(typeof original.source,'string');
  const restored=`main=${original.source}`;
  const consistent=inspect(restored,'{[1,1]=>true}([main(0),main(1)])');
  assert.equal(consistent.existence,'certainly nonempty');
  const inconsistent=inspect(restored,'{[1,2]=>true}([main(0),main(1)])');
  assert.equal(inconsistent.kind,'failure');
});

test('mixed outcomes expose reusable expressions for every alternative',()=>{
  const original=inspect('choices={0=>1;0=>?x} primary={[?a,?a]=>true}','(unless primary)(choices(0))');
  assert.equal(original.kind,'incomplete');
  assert.equal(original.sources.length,2);
  const restored=original.sources.map(source=>inspect('',source));
  assert.ok(restored.some(result=>result.kind==='complete'));
  assert.ok(restored.some(result=>result.kind==='incomplete'));
  for(const result of restored) assert.equal(inspect('',result.source).source,result.source);
});

const synthesis=examples.find(example=>example.id==='relation-synthesis').source;
test('behavioral constraints fill relation output holes without listing candidate functions',()=>{
  const result=inspect(synthesis,'[a,b,c,d]');
  const values=[...result.values,...result.constrained.map(item=>item.value)];
  assert.deepEqual(values.map(value=>value.display),['["C", "D", "A", "B"]']);
});
test('removing the encoding clue retains all four rotations',()=>{
  const source=synthesis.split('# Without this clue')[0]+'main=encode';
  const result=inspect(source,'encode');
  assert.equal(result.kind,'constrained');
  assert.equal(result.constrained.length,4);
  assert.equal(new Set(result.constrained.map(item=>item.value.display)).size,4);
});
test('contradictory encoding clues produce failure rather than a guessed function',()=>{
  const result=inspect(synthesis+' conflict=eq([encode("B"),"A"])','encode');
  assert.equal(result.kind,'error');
  assert.match(result.output,/Definition has no result/);
});

test('parameterized composition eagerly constructs multivalued results',()=>{
  const source='compose={[?f,?g]=>?f then ?g} h=compose([{0=>1;0=>2},{1=>3;2=>3;2=>4}])';
  const result=inspect(source,'h(0)');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(value=>value.display),['3','4']);
});
test('parameterized overlay preserves successful empty outputs',()=>{
  const result=inspect('overlay={[?f,?g]=>?f else ?g} h=overlay([{1=>{}},{1=>9;2=>9}])','[h(1),h(2)]');
  assert.equal(result.kind,'complete');
  assert.equal(result.values[0].display,'[{}, 9]');
});
test('curried composition preserves lexical operand captures',()=>{
  const result=inspect('compose={?f=>{?g=>?f then ?g}} h=compose({0=>1})({1=>2})','h(0)');
  assert.equal(result.kind,'complete');
  assert.equal(result.values[0].display,'2');
});
test('undetermined output-only combination retains scope in reusable source',()=>{
  const original=inspect('builder={0=>?f then ?g}','builder(0)');
  assert.equal(original.kind,'incomplete');
  assert.match(original.residuals[0].context,/RelationKind/);
  const first=inspect('',original.source);
  assert.equal(first.kind,'incomplete');
  assert.equal(inspect('',first.source).source,first.source);
});
test('combination templates are reusable relation values and literal keys',()=>{
  const source='compose={[?f,?g]=>?f then ?g} registry={compose=>true}';
  assert.equal(inspect(source,'registry({[?x,?y]=>?x then ?y})').values[0].display,'true');
  const original=inspect(source,'compose');
  const rebuilt=inspect('',original.source);
  assert.equal(rebuilt.kind,'complete');
  assert.equal(inspect('',rebuilt.source).source,rebuilt.source);
});

test('specializing a curried builder with a tuple eliminates its impossible row',()=>{
  const result=inspect('curried={?f=>{?g=>?f then ?g}}','curried([])');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(value=>value.display),['{}']);
});
test('refuted primitive calls remain distinct from returned empty relations',()=>{
  const source='compose={[?f,?g]=>?f then ?g}';
  const failed=inspect(source,'compose([[],{}])');
  assert.equal(failed.kind,'failure');
  assert.deepEqual(failed.values,[]);
  const empty=inspect(source,'compose([{0=>1},{2=>3}])');
  assert.equal(empty.kind,'complete');
  assert.deepEqual(empty.values.map(value=>value.display),['{}']);
});
test('bounded application supports mapping outputs',()=>{
  const result=inspect('mapOutputs={[?f,?g]=>{?x=>?g(?f(?x))}} mapped=mapOutputs([{0=>1;0=>2},{1=>true;2=>false}])','mapped(0)');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(value=>value.display),['false','true']);
});

test('relation-kind membership stays symbolic and reconstructible',()=>{
  const result=inspect('x=free','kinds [relation](x)');
  assert.equal(result.kind,'constrained');
  assert.equal(result.constrained.length,1);
  assert.match(result.constrained[0].constraints,/RelationKind/);
  const first=inspect('',result.source);
  assert.equal(first.kind,'constrained');
  assert.equal(inspect('',first.source).source,first.source);
});
test('incompatible kind requirements refute the shared variable',()=>{
  const result=inspect('x=free','[kinds [relation](x),kinds [integer](x)]');
  assert.equal(result.kind,'failure');
});

test('saved enclosing-call refusal survives reconstruction',()=>{
  const source='builder={[?f,?x]=>{?ignored=>^(?f(?x))}}';
  const original=inspect(source,'builder([{0=>1},0])');
  assert.equal(original.kind,'incomplete');
  const first=inspect('',original.source);
  assert.equal(first.kind,'incomplete');
  assert.equal(inspect('',first.source).source,first.source);
});

test('curried builders print positive relation constraints directly',()=>{
  const result=inspect('curried={?first=>{?second=>?first then ?second}}','curried');
  assert.equal(result.kind,'complete');
  assert.match(result.values[0].display,/in kinds \[relation\]/);
  assert.doesNotMatch(result.values[0].display,/outside|unless/);
  const rebuilt=inspect('',result.source);
  assert.equal(inspect('',rebuilt.source).source,rebuilt.source);
});
test('direct membership works inside a local declaration',()=>{
  const result=inspect('','let r=free where r in kinds [relation] in r');
  assert.equal(result.kind,'constrained');
  assert.match(result.source,/in kinds \[relation\]/);
  assert.doesNotMatch(result.source,/outside|unless/);
});
test('membership tests existence without returning or multiplying predicate outputs',()=>{
  const result=inspect('','(9 where 1 in {1=>{};1=>true})');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(value=>value.display),['9']);
});

test('positive membership preserves unresolved captured domain keys',()=>{
  const result=inspect('x=free domain={x=>true}','(7 where 1 in domain)');
  assert.equal(result.kind,'incomplete');
  const first=inspect('',result.source);
  assert.equal(first.kind,'incomplete');
  assert.equal(inspect('',first.source).source,first.source);
});

test('function literals select the first matching source row',()=>{
  const result=inspect('f=function {1=>2;1=>3;?x=>?x}','[f(1),f(5)]');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(value=>value.display),['[2, 5]']);
});
test('property-constrained free relations retain positive source and identity',()=>{
  const result=inspect('r=free where r in functions,r in injections','[r,r]');
  assert.equal(result.kind,'constrained');
  assert.match(result.source,/in functions/);
  assert.match(result.source,/in injections/);
  const first=inspect('',result.source);
  assert.equal(first.kind,'constrained');
  assert.equal(inspect('',first.source).source,first.source);
});
test('function checks refuse an existing multivalued relation',()=>{
  const result=inspect('r={0=>1;0=>2}','functions(r)');
  assert.equal(result.kind,'failure');
});
test('injective checks retain no colliding output pair',()=>{
  const result=inspect('','injections({0=>1;2=>1})');
  assert.equal(result.kind,'failure');
});
test('unproved functionality remains a reusable stopped computation',()=>{
  const result=inspect('f={?x=>?x(?x)}','(f where f in functions)');
  assert.equal(result.kind,'incomplete');
  const first=inspect('',result.source);
  assert.equal(first.kind,'incomplete');
  assert.equal(inspect('',first.source).source,first.source);
});
test('converse exchanges constraints without completing its unknown operand',()=>{
  const result=inspect('r=free','((converse r) where (converse r) in injections)');
  assert.equal(result.kind,'incomplete');
  assert.match(result.source,/in functions/);
  const first=inspect('',result.source);
  assert.equal(first.kind,'incomplete');
  assert.equal(inspect('',first.source).source,first.source);
});
test('later assignments must satisfy stored function constraints',()=>{
  const result=inspect('r=free where r in functions accept={?x=>[] where ?x=r} use=accept({0=>1;0=>2})','r');
  assert.equal(result.kind,'error');
});

test('injective literals exclude previously covered outputs',()=>{
  const result=inspect('r=injective {1=>7;2=>7;3=>8}','[r(1),r(3)]');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(v=>v.display),['[7, 8]']);
  assert.equal(inspect('r=injective {1=>7;2=>7;3=>8}','r(2)').kind,'failure');
});
test('function literals preserve within-row multiplicity without certifying it',()=>{
  const source='r=function {0=>({1=>2;1=>3})(1);0=>4}';
  const result=inspect(source,'r(0)');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(v=>v.display),['2','3']);
  assert.equal(inspect(source,'functions(r)').kind,'failure');
  const first=inspect('',inspect(source,'r').source);
  assert.equal(inspect('',first.source).source,first.source);
});


const symbolicFoldBase='nil={?v=>?v([false])} cons={[?h,?t]=>{?v=>?v([true,?h,?t])}} pack={[?h,?t]=>[2,[?h,?t]]} foldList={[?f,?z,?xs]=>[0,{[false]=>[2,?z];[true,?h,?t]=>[0,?f,[[2,?h],[1,[?f,[2,?z],?t]]]]},[0,?xs,{?x=>?x}]]}';
test('generic symbolic reduction executes an Exfol-defined fold',()=>{
  const result=inspect(symbolicFoldBase,'reduce([0,1,2,foldList,[pack,[],cons([1,cons([2,nil])])]])');
  assert.equal(result.kind,'complete');
  assert.deepEqual(result.values.map(v=>v.display),['[1, [2, []]]']);
});
test('refused recursive reduction returns successful reusable request data',()=>{
  const result=inspect('loop={?x=>[1,?x]}','reduce([0,1,2,loop,5])');
  assert.equal(result.kind,'complete');
  const first=inspect('',result.source);
  assert.equal(first.kind,'complete');
  assert.equal(inspect('',first.source).source,first.source);
});
test('malformed lists fail through the Exfol relation rather than a host fold',()=>{
  assert.equal(inspect(symbolicFoldBase,'reduce([0,1,2,foldList,[pack,[],cons([1,5])]])').kind,'failure');
});
test('application recursion is bounded independently of self requests',()=>{
  const result=inspect('loop={?f=>[0,?f,?f]}','reduce([0,1,2,loop,loop])');
  assert.equal(result.kind,'complete');
});

const sealedModules = examples.find(example => example.id === 'sealed-modules');
test('sealed module imports refine independently and specialize captured calls', () => {
  const result = execute(module, {...sealedModules, query:'main'});
  assert.equal(result.kind, 'constrained', result.output);
  assert.equal(result.existence, 'certainly nonempty');
  assert.equal(result.constrained[0].value.display, '[[5, 5], [6, 6]]');
  assert.match(result.constrained[0].constraints,/= 5/);
  assert.match(result.constrained[0].constraints,/= 6/);
  const restored=inspect('',result.source);
  assert.notEqual(restored.kind,'error',restored.output);
  assert.equal(restored.source,result.source);
});
test('module dependency source is unnecessary and ordinary tags are preserved', () => {
  const result = execute(module, {...sealedModules, query:'[Left.family,Right.family]'});
  assert.equal(result.kind,'constrained',result.output);
  const identities = [...result.constrained[0].value.display.matchAll(/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/g)].map(match=>match[0]);
  assert.equal(identities.length,2); assert.equal(identities[0],identities[1]);
});
test('missing artifacts are errors rather than failed lookup',()=>{
  const result=inspect(sealedModules.source,'main');
  assert.equal(result.kind,'error'); assert.match(result.output,/Missing compiled dependency/);
});
test('untrusted malformed module artifacts are rejected',()=>{
  const result=execute(module,{source:'import A from "bad"',query:'true',modules:{bad:'not an artifact'}});
  assert.equal(result.kind,'error'); assert.match(result.output,/Malformed module artifact/);
});

// Internal artifact fixture: ownership is metadata, not programmer-facing UUID
// allocation syntax. The shared Haskell decoder/interpreter owns all semantics.
const ownedTag = '00000000-0000-0000-0000-000000000001';
const ownedExpression = `[tag "${ownedTag}", {?x=>[tag "${ownedTag}",?x]}, {[tag "${ownedTag}",?x]=>?x}]`;
const ownedArtifact = `(2,"",[["family"],["ctor"],["recognize"]],${JSON.stringify(ownedExpression)},Just ["${ownedTag}"])\n`;
test('generative imports replace local tags consistently and preserve ordinary imports',()=>{
  const result=execute(module,{
    source:'import Original from "owned" import new A from "owned" import new B from "owned" assert A.ctor(5)==[A.family,5] assert A.recognize(A.ctor(5))==5 assert empty B.recognize(A.ctor(5))',
    query:'[Original.family,A.family,B.family]', modules:{owned:ownedArtifact}
  });
  assert.equal(result.kind,'complete',result.output);
  const identities=[...result.values[0].display.matchAll(/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/g)].map(match=>match[0]);
  assert.equal(identities[0],ownedTag); assert.equal(new Set(identities).size,3);
  const restored=inspect('',result.source);
  assert.notEqual(restored.kind,'error',restored.output); assert.equal(restored.source,result.source);
});
test('legacy artifacts cannot silently guess generative ownership',()=>{
  const result=execute(module,{source:'import new A from "config.exfolm"',query:'true',modules:sealedModules.modules});
  assert.equal(result.kind,'error'); assert.match(result.output,/ownership metadata/);
});

// Pure next-version protocol runs through the exact same shipped Wasm adapter.
const nextProbe = (source, query, modules={}) => execute(module, {source,query,mode:'next-probe',modules});
for (const [name,source,query,status] of [
  ['ground success','value = 3;','value','success'],
  ['empty cloud succeeds','','{}','success'],
  ['precipitated empty cloud has no outputs','','...{}','no_outputs'],
  ['source syntax error','value = {;','value','parse_error'],
  ['unknown name is an input error','','missingName','input_error'],
]) test(`next probe: ${name}`,()=>{const r=nextProbe(source,query);assert.equal(r.protocol,'exfol.probe');assert.equal(r.version,1);assert.equal(r.status,status,JSON.stringify(r));assert.equal(r.annotations,'unexecuted');});
test('next spreads accumulate exports without changing lexical scope',()=>{
  const source='M=module Example{local=1;...{"local"=>3;"forwarded"=>2};observed=local;};';
  for(const [query,expected] of [['M.local',['1','3']],['M.observed',['1']],['M.forwarded',['2']]]){
    const result=nextProbe(source,query);
    assert.equal(result.status,'success',JSON.stringify(result));
    assert.deepEqual(result.values.map(value=>value.source).sort(),expected);
  }
  const invalid=nextProbe('M=module Example{...{"forwarded"=>2};observed=forwarded;};','M');
  assert.equal(invalid.status,'input_error',JSON.stringify(invalid));
  assert.match(invalid.message,/unresolved name: forwarded/);
});
test('next re-exports preserve arbitrary association keys',()=>{
  const result=nextProbe('M=module Example{...{5=>9;"proof of foo"=>7};};','M(5)');
  assert.equal(result.status,'success',JSON.stringify(result));
  assert.deepEqual(result.values.map(value=>value.source),['9']);
});
test('next pending module projections keep established pair refinements',()=>{
  const source='T=module Template{x=free;...{"pair"=>(x,x)};target=free;later=target(0);};' +
    'App=module Application{A=import T;required=({3=>{}})(A.x);};';
  const pair=nextProbe(source,'App.A.pair');
  assert.equal(pair.status,'success',JSON.stringify(pair));
  assert.equal(pair.values[0].reconstruction,'available');
  for(const key of ['{}','{0=>3}','{1=>3}']){
    assert.equal(nextProbe(source,`({${key}=>7})(App.A.pair)`).status,'no_outputs');
    assert.equal(nextProbe(`pair=${pair.values[0].source};`,`({${key}=>7})(pair)`).status,'no_outputs');
  }
});
test('next unfinished re-export contexts resume after import refinement',()=>{
  const source='Base=module BaseModule{target=free;result=target(1);};T=module Template{...Base;};' +
    'App=module Application{A=import T;required=({{1=>9}=>{}})(A.target);};';
  const result=nextProbe(source,'App.A.result');
  assert.equal(result.status,'success',JSON.stringify(result));
  assert.deepEqual(result.values.map(value=>value.source),['9']);
});
test('next constraint chains retain association parameter scope',()=>{
  const source='r=(?x=>x):({1=>{}})(x):({1=>{}})(x);';
  const answer=nextProbe(source,'r(1)');
  assert.equal(answer.status,'success',JSON.stringify(answer));
  assert.deepEqual(answer.values.map(v=>v.source),['1']);
  assert.equal(nextProbe(source,'r(2)').status,'no_outputs');
  const rendered=nextProbe(source,'r');
  assert.ok(['success','constrained'].includes(rendered.status),JSON.stringify(rendered));
  const restored=nextProbe('',rendered.values[0].source);
  assert.ok(['success','constrained'].includes(restored.status),JSON.stringify(restored));
  assert.equal(restored.values[0].source,rendered.values[0].source);
});
test('next probe refuses legacy artifact arguments',()=>{const r=nextProbe('','{}',{old:'not an artifact'});assert.equal(r.status,'input_error');});
test('next indexed relations match unordered tuple patterns',()=>{const r=nextProbe('pick = (?a, ?b) => a;','pick({1 => 9; 0 => 5})');assert.equal(r.status,'success',JSON.stringify(r));assert.equal(r.values[0].source,'5');});
const nextExamples=JSON.parse(await readFile(new URL('../dist/next-examples.json',import.meta.url)));
test('next Exfol-written constraint parser associates left and preserves explicit right grouping',()=>{
  const source=nextExamples.find(example=>example.id==='next-parser').source;
  const parse=text=>nextProbe(source,`parseExpression(${JSON.stringify(text)})`);
  const chained=parse('a:b:c');
  const left=parse('(a:b):c');
  const right=parse('a:(b:c)');
  for(const answer of [chained,left,right]) assert.equal(answer.status,'success',JSON.stringify(answer));
  assert.equal(chained.values[0].source,left.values[0].source);
  assert.notEqual(chained.values[0].source,right.values[0].source);
});
for(const example of nextExamples) test(`next catalog: ${example.id} parses through actual engine`,()=>{const r=nextProbe(example.source,'{}');assert.notEqual(r.status,'parse_error',JSON.stringify(r));});
for (const [id,query,expected] of [
  ['next-composition','Case.composed(1)',['20','30']],
  ['next-composition','Case.overlaid(1)',['2','3']],
  ['next-composition','Case.overlaid(4)',['40']],
  ['next-converse','Case.backward(9)',['1','2']],
  ['next-converse','Case.backward(8)',['3']],
]) test(`next library: ${query}`,()=>{const example=nextExamples.find(e=>e.id===id),r=nextProbe(example.source,query);assert.equal(r.status,'success',JSON.stringify(r));assert.deepEqual(r.values.map(v=>v.source).sort(),expected.sort());});
test('next nominal I/O remains inspectable request data',()=>{const example=nextExamples.find(e=>e.id==='next-io-requests'),r=nextProbe(example.source,'App.request');assert.equal(r.status,'success',JSON.stringify(r));assert.equal(r.values[0].reconstruction,'available');assert.match(r.values[0].source,/Hello from Exfol/);assert.match(r.values[0].source,/writeLineTag/);});
test('next nominal inspection uses source bindings rather than invented identities',()=>{const example=nextExamples.find(e=>e.id==='next-io-requests'),r=nextProbe(example.source,'App.IO.writeTag');assert.equal(r.status,'success',JSON.stringify(r));assert.equal(r.values[0].reconstruction,'available');assert.match(r.values[0].source,/writeTag/);assert.doesNotMatch(r.values[0].source,/[0-9a-f]{8}-[0-9a-f]{4}/);});
test('next Exfol-written parser executes in Wasm',()=>{const example=nextExamples.find(e=>e.id==='next-parser'),r=nextProbe(example.source,'parseExpression("?x => x")');assert.equal(r.status,'success',JSON.stringify(r));assert.equal(r.values[0].reconstruction,'available');assert.match(r.values[0].source,/associate/);});

// Joint contexts must survive the actual Wasm protocol and source round trip.
test('next constrained variables preserve shared identity on reconstruction',()=>{
  const r=nextProbe('x=free; alias=x;','(x,alias)');
  assert.equal(r.status,'constrained',JSON.stringify(r));
  assert.equal(r.values.length,1);assert.equal(r.values[0].reconstruction,'available');
  const source=`restored = ${r.values[0].source};`;
  const yes=nextProbe(source,'({(3,3)=>7})(restored)');
  assert.equal(yes.status,'success',JSON.stringify(yes));assert.equal(yes.values[0].source,'7');
  assert.equal(nextProbe(source,'({(3,5)=>7})(restored)').status,'no_outputs');
  const again=nextProbe(source,'restored');
  assert.equal(again.status,'constrained',JSON.stringify(again));assert.equal(again.values[0].source,r.values[0].source);
});
test('next negative constraints exclude a value after reconstruction',()=>{
  const r=nextProbe('x=free;','x : not ({3=>{}})(x)');
  assert.equal(r.status,'constrained',JSON.stringify(r));
  const source=`restored = ${r.values[0].source};`;
  assert.equal(nextProbe(source,'({3=>7})(restored)').status,'no_outputs');
  assert.equal(nextProbe(source,'({5=>7})(restored)').values[0].source,'7');
});
test('next required declarations refine previous aliases',()=>{
  const r=nextProbe('x=free; alias=x; same=(?a,a)=>a; required=same((x,3));','alias');
  assert.equal(r.status,'success',JSON.stringify(r));assert.equal(r.values[0].source,'3');
});
const contradictoryComponent='x=free; alias=x; seven=7; same=(?a,a)=>a; first=same((x,3)); second=same((alias,5));';
for(const [query,status,outputs] of [
  ['x','no_outputs',[]],
  ['alias','no_outputs',[]],
  ['seven','success',['7']],
  ['(x,seven)','success',['{(1 => 7)}']],
  ['[x,seven]','no_outputs',[]],
  ['{0=>x;1=>seven}','success',['{(1 => 7)}']],
]) test(`next contradiction is dependency-scoped: ${query}`,()=>{
  const r=nextProbe(contradictoryComponent,query);
  assert.equal(r.status,status,JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),outputs);
});
test('next cloud membership constraints intersect all alternatives',()=>{
  const source='unknown=free; equalTo=?expected=>(expected=>expected); belongingTo=?cloud=>(?input=>equalTo(input)(...cloud));';
  const r=nextProbe(source,'unknown:belongingTo({1;2;3;4})(unknown):belongingTo({3;4;5})(unknown)');
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source).sort(),['3','4']);
});
test('next query-local variables share references and retain constraints',()=>{
  const r=nextProbe('same=(?a,a)=>a;','(?x,x):same((x,3))');
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['{(0 => 3); (1 => 3)}']);
  assert.equal(nextProbe('same=(?a,a)=>a;','?x:same((x,3)):same((x,5))').status,'no_outputs');
});
test('next query-local scope is fresh between probes and rejects collisions',()=>{
  const first=nextProbe('','?x');
  assert.equal(first.status,'constrained',JSON.stringify(first));
  assert.equal(nextProbe('','x').status,'input_error');
  assert.equal(nextProbe('x=7;','?x').status,'input_error');
  assert.equal(nextProbe('','(?x,?x)').status,'input_error');
});
test('next query introductions round-trip independent variable identities',()=>{
  const r=nextProbe('','(?x,?y)');
  assert.equal(r.status,'constrained',JSON.stringify(r));
  const source=`restored=${r.values[0].source};`;
  const matched=nextProbe(source,'({(3,5)=>7})(restored)');
  assert.equal(matched.status,'success',JSON.stringify(matched));
  assert.equal(matched.values[0].source,'7');
  assert.equal(nextProbe(source,'restored').values[0].source,r.values[0].source);
});
test('next query introductions survive stopped source reconstruction',()=>{
  const r=nextProbe('','?f(3)');
  assert.equal(r.status,'stopped',JSON.stringify(r));
  assert.equal(r.residual.reconstruction,'available');
  const again=nextProbe('',r.residual.source);
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,r.residual.source);
});
test('next query scope respects association and inert annotation boundaries',()=>{
  const scoped=nextProbe('','((?inner=>inner)(3),?outer):({5=>{}})(outer)');
  assert.equal(scoped.status,'success',JSON.stringify(scoped));
  assert.equal(scoped.values[0].source,'{(0 => 3); (1 => 5)}');
  const annotated=nextProbe('x=7;','(7:((@hint() (?a=>a)):?x))');
  assert.equal(annotated.status,'success',JSON.stringify(annotated));
  assert.equal(annotated.values[0].source,'7');
});
for(const query of ['{7;f(1)}','(f(1),7)','[f(1),7]','{f(1)=>7;2=>8}','9:f(1)','9:not f(1)'])
  test(`next structural stop round-trips: ${query}`,()=>{
    const r=nextProbe('f=free;',query);
    assert.equal(r.status,'stopped',JSON.stringify(r));
    assert.deepEqual(r.values,[]);
    assert.equal(r.residual.reconstruction,'available',JSON.stringify(r));
    const again=nextProbe('',r.residual.source);
    assert.equal(again.status,'stopped',JSON.stringify(again));
    assert.equal(again.residual.source,r.residual.source);
  });
test('next precipitation preserves known outputs and pending alternatives jointly',()=>{
  const r=nextProbe('f=free;','...{7;f(1)}');
  assert.equal(r.status,'partial',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['7']);
  assert.equal(r.residual.reconstruction,'available');
  const again=nextProbe('',r.residual.source);
  assert.equal(again.status,'partial',JSON.stringify(again));
  assert.deepEqual(again.values.map(value=>value.source),['7']);
  assert.equal(again.residual.source,r.residual.source);
});
test('next multiple pending alternatives preserve one shared callable',()=>{
  const r=nextProbe('f=free;','...{f(1);f(2)}');
  assert.equal(r.status,'stopped',JSON.stringify(r));
  assert.equal(r.residual.reconstruction,'available');
  assert.equal((r.residual.source.match(/\bfree\b/g)||[]).length,1);
  assert.equal(nextProbe('',r.residual.source).residual.source,r.residual.source);
});
test('next lookup ignores a pending result at a provably incompatible key',()=>{
  const r=nextProbe('f=free;','({0=>7;1=>f(1)})(0)');
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['7']);
});
test('next complete product absence is independent of pending-field order',()=>{
  for(const query of ['[f(1),...{}]','[...{},f(1)]']) {
    const r=nextProbe('f=free;',query);
    assert.equal(r.status,'no_outputs',JSON.stringify(r));
  }
});
test('next complete fields cannot combine incompatible witnesses',()=>{
  assert.equal(nextProbe('x=free; f={1=>10}; g={2=>20};','[f(x),g(x)]').status,'no_outputs');
});

const pendingModule='Template=module Pending{target=free;result=target(1);seven=7;};';
test('next module exports reusable stopped work before importer refinement',()=>{
  const r=nextProbe(pendingModule,'Template.result');
  assert.equal(r.status,'stopped',JSON.stringify(r));
  assert.equal(r.residual.reconstruction,'available',JSON.stringify(r));
  const again=nextProbe('',r.residual.source);
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,r.residual.source);
});
test('next importer refinement resumes a dependent stopped export',()=>{
  const source=pendingModule+'App=module Application{A=import Template;required=({{1=>9}=>{}})(A.target);result=A.result;};';
  const r=nextProbe(source,'App.result');
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['9']);
});
test('next absent imported lookup preserves independent exports',()=>{
  const source=pendingModule+'App=module Application{A=import Template;required=({{}=>{}})(A.target);result=A.result;};';
  assert.equal(nextProbe(source,'App.result').status,'no_outputs');
  const independent=nextProbe(source,'App.A.seven');
  assert.equal(independent.status,'success',JSON.stringify(independent));
  assert.deepEqual(independent.values.map(value=>value.source),['7']);
});
test('next ordinary imports freshen the entire stopped export context independently',()=>{
  const source=pendingModule+'App=module Application{A=import Template;B=import Template;first=({{1=>9}=>{}})(A.target);second=({{1=>16}=>{}})(B.target);result=[A.result,B.result];};';
  const r=nextProbe(source,'App.result');
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['{(0 => 9); (1 => 16)}']);
});
test('next query refinement shares a resumed allocation with a captured reader',()=>{
  const source='Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};';
  const query='({Template.result=>7})(Template.read(0)):({{1=>9}=>{}})(Template.target)';
  const r=nextProbe(source,query);
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(value=>value.source),['7']);
});
test('next pending repeated-key source preserves lazy allocation on a second round trip',()=>{
  const source='Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;result=7;read2=read;};';
  const result=nextProbe(source,'Template');
  assert.equal(result.status,'stopped',JSON.stringify(result));
  assert.equal(result.residual.reconstruction,'available',JSON.stringify(result));
  const again=nextProbe('',result.residual.source);
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,result.residual.source,JSON.stringify(again));
});
test('next separate imports retain distinct suspended allocation occurrences',()=>{
  const source='Template=module Pending{target=free;result=new:target(1);};'+
    'App=module Application{A=import Template;B=import Template;'+
    'first=({{1=>9}=>{}})(A.target);second=({{1=>9}=>{}})(B.target);'+
    'output=not({A.result=>{}}(B.result));};';
  const result=nextProbe(source,'App.output');
  assert.equal(result.status,'success',JSON.stringify(result));
  assert.deepEqual(result.values.map(value=>value.source),['{}']);
});
test('next qualified pending captures round trip and retain incompatible worlds',()=>{
  const source='Template=module Pending{target=free;result=target(1);};'+
    'M=module Cases{gate=free;choices=...{'+
    'Template.result:(gate(0):({{1=>9}=>{}})(Template.target));'+
    'Template.result:(gate(0):({{1=>16}=>{}})(Template.target))};};';
  const result=nextProbe(source,'M');
  assert.equal(result.status,'stopped',JSON.stringify(result));
  assert.equal(result.residual.reconstruction,'available',JSON.stringify(result));
  const restored=source+`Restored=${result.residual.source};`;
  const again=nextProbe(restored,'Restored');
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,result.residual.source);
  const resumed=nextProbe(restored,'Restored.choices:({{0=>{}}=>{}})(Restored.gate)');
  assert.equal(resumed.status,'success',JSON.stringify(resumed));
  assert.deepEqual(resumed.values.map(value=>value.source).sort(),['16','9']);
});
test('next qualified allocation helpers remain distinct from product binders',()=>{
  const source='Template=module Pending{target=free;result=new:target(1);};'+
    'M=module Captured{target=Template.target;result=Template.result;read=?ignored=>[7,Template.result];};';
  const result=nextProbe(source,'M');
  assert.equal(result.status,'stopped',JSON.stringify(result));
  assert.equal(result.residual.reconstruction,'available',JSON.stringify(result));
  const restored=source+`Restored=${result.residual.source};`;
  const again=nextProbe(restored,'Restored');
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,result.residual.source);
  const resumed=nextProbe(restored,'({(7,Restored.result)=>9})(Restored.read(0)):({{1=>9}=>{}})(Restored.target)');
  assert.equal(resumed.status,'success',JSON.stringify(resumed));
  assert.deepEqual(resumed.values.map(value=>value.source),['9']);
});

// Ported prototype examples execute through the same Wasm engine as the sandbox.
const portedExpectations = JSON.parse(await readFile(new URL('./ported-expectations.json', import.meta.url)));
for (const expected of portedExpectations) test(`ported example: ${expected.id}: ${expected.query}`, () => {
  const example = nextExamples.find(item => item.id === expected.id);
  assert.ok(example, `missing sandbox example ${expected.id}`);
  const result = nextProbe(example.source, expected.query);
  assert.equal(result.status, expected.status, JSON.stringify(result));
  assert.deepEqual((result.values ?? []).map(value => {
    assert.equal(value.reconstruction, 'available', JSON.stringify(value));
    return value.source;
  }).sort(), expected.sources);
  if (expected.status === 'stopped') {
    assert.equal(result.residual.reconstruction, 'available', JSON.stringify(result));
    assert.equal(result.residual.source, expected.residual);
    const again = nextProbe(example.source, result.residual.source);
    assert.equal(again.status, 'stopped', JSON.stringify(again));
    assert.equal(again.residual.source, result.residual.source);
  } else if (expected.status === 'constrained') {
    assert.equal(result.values.length, 1, JSON.stringify(result));
    const again = nextProbe(example.source, result.values[0].source);
    assert.equal(again.status, 'constrained', JSON.stringify(again));
    assert.equal(again.values[0].source, result.values[0].source);
  }
});
test('every displayed port query has an executable expectation', () => {
  const displayed = nextExamples.filter(example => example.id.startsWith('ported-'))
    .flatMap(example => example.queries.map(query => JSON.stringify([example.id, query]))).sort();
  const checked = portedExpectations.map(expected => JSON.stringify([expected.id, expected.query])).sort();
  assert.deepEqual(checked, displayed);
});
for (const query of ['(same((x,3)),same((x,5)))', 'same(((x,),(x,f(x))))']) {
  test(`next conditional source is canonically stable: ${query}`, () => {
    const original = nextProbe('x=free; same=(?a,a)=>a; f={1=>10};', query);
    assert.equal(original.status, 'constrained', JSON.stringify(original));
    const source = original.values[0].source;
    const restored = nextProbe(`restored=${source};`, 'restored');
    assert.equal(restored.status, 'constrained', JSON.stringify(restored));
    assert.equal(restored.values[0].source, source);
  });
}
test('next precipitation retains restrictions on its cloud', () => {
  const result = nextProbe('x=free; f={1=>10}; c={3;5}:not f(x);', '(x,...c)');
  assert.equal(result.status, 'constrained', JSON.stringify(result));
  const restored = `restored=${result.values[0].source};`;
  assert.equal(nextProbe(restored, '({{0=>1;1=>3;1=>5}=>7})(restored)').status, 'no_outputs');
  const allowed = nextProbe(restored, '({{0=>2;1=>3;1=>5}=>7})(restored)');
  assert.equal(allowed.status, 'success', JSON.stringify(allowed));
  assert.equal(allowed.values[0].source, '7');
});
for (const [source, query] of [
  ['f=free;', 'f(5)'],
  ['f=free;', 'f(f)'],
  ['f=free; x=free; restricted=x:not ({3=>{}})(x);', 'f(restricted)'],
]) test(`next reusable stopped lookup: ${query}`, () => {
  const result = nextProbe(source, query);
  assert.equal(result.status, 'stopped', JSON.stringify(result));
  assert.equal(result.residual.reconstruction, 'available', JSON.stringify(result));
  const restored = nextProbe('', result.residual.source);
  assert.equal(restored.status, 'stopped', JSON.stringify(restored));
  assert.equal(restored.residual.source, result.residual.source);
});
for (const [query, replacement, expected] of [
  ['(?ignored=>7)(f(1))', '{1=>{}}', '7'],
  ['({3=>9})(f(1))', '{1=>3}', '9'],
  ['(f(1))(5)', '{1=>{5=>9}}', '9'],
  ['f(f(1))', '{1=>2;2=>3}', '3'],
]) test(`next pending application continuation: ${query}`, () => {
  const result = nextProbe('f=free;', query);
  assert.equal(result.status, 'stopped', JSON.stringify(result));
  assert.equal(result.residual.reconstruction, 'available', JSON.stringify(result));
  const source = result.residual.source;
  const again = nextProbe('', source);
  assert.equal(again.status, 'stopped', JSON.stringify(again));
  assert.equal(again.residual.source, source);
  // Narrow the single saved unknown in source, rather than simulate evaluation.
  const resumed = nextProbe('', source.replace(/\bfree\b/g, replacement));
  assert.equal(resumed.status, 'success', JSON.stringify(resumed));
  assert.deepEqual(resumed.values.map(value => value.source), [expected]);
});
test('next generated binders do not shadow a named nominal argument', () => {
  const source = 'free0=new; f=free;';
  const result = nextProbe(source, 'f(free0)');
  assert.equal(result.status, 'stopped', JSON.stringify(result));
  assert.equal(result.residual.reconstruction, 'available', JSON.stringify(result));
  const again = nextProbe(source, result.residual.source);
  assert.equal(again.status, 'stopped', JSON.stringify(again));
  assert.equal(again.residual.source, result.residual.source);
});
for (const [query, expected] of [
  ['(f(1))(3:same((f,{1=>{3=>9}})))', ['9']],
  ['(f(1))(3:same((f,{})))', []],
  ['(({3=>9}):same((f,{1=>3})))(f(1))', ['9']],
]) test(`next later refinement resolves saved work: ${query}`, () => {
  const result = nextProbe('f=free; same=(?a,a)=>a;', query);
  assert.equal(result.status, expected.length ? 'success' : 'no_outputs', JSON.stringify(result));
  assert.deepEqual((result.values ?? []).map(value => value.source), expected);
});

const preimagePrelude = await readFile(new URL('../../../library/next/relations.exfol', import.meta.url), 'utf8');
for (const [name, upstream, downstream, expected] of [
  ['repeated structural input', '?x=>(x,x)', '{(3,3)=>9}', '{(3 => 9)}'],
  ['inconsistent structural input', '?x=>(x,x)', '{(3,4)=>9}', '{}'],
]) test(`next finite composition preimage: ${name}`, () => {
  const result = nextProbe(preimagePrelude + `Case=module C{P=import Standard.Prelude;subject=P.then(${upstream},${downstream});};`, 'Case.subject');
  assert.equal(result.status, 'success', JSON.stringify(result));
  assert.deepEqual(result.values.map(value => value.source), [expected]);
});
test('next finite inverse discovery retains infinite constant preimages', () => {
  const source = preimagePrelude + 'Case=module C{P=import Standard.Prelude;subject=P.then(?x=>3,{3=>9});};';
  for (const argument of ['0', '999']) {
    const result = nextProbe(source, `Case.subject(${argument})`);
    assert.equal(result.status, 'success', JSON.stringify(result));
    assert.deepEqual(result.values.map(value => value.source), ['9']);
  }
});

for (const [name, definitions, equal] of [
  ['alpha-renaming', 'f=?x=>x;g=?y=>y;', true],
  ['unordered variable clouds', 'f={?x;?y}=>(x,y);g={?b;?a}=>(a,b);', true],
  ['closed captures', 'a=3;f=?x=>(x,a);b=3;g=?y=>(y,b);', true],
  ['nested pattern scope', 'f=((?x=>x),(?y=>y))=>(x,y);g=((?a=>a),(?b=>b))=>(b,a);', false],
  ['shared complete products', 'f=?x=>[x,x];g=?y=>[y,y];', true],
  ['captured alternatives', 'choices=...{1;2};f=?x=>choices;g=?y=>...{1;2};', true],
  ['captured callable scope', 'identity=?x=>x;f=?outer=>identity;g=?outer=>(?inner=>inner);', true],
  ['curried callable sharing', 'chooseFirst=?a=>(?b=>a);f=?unused=>chooseFirst;g=?ignored=>(?x=>(?y=>x));', true],
  ['module diagnostic labels', 'f=?x=>module Left{value=x;};g=?y=>module Right{value=y;};', true],
  ['no application reductions', 'h=?z=>z;f=?x=>h(x);g=?y=>y;', false],
]) test(`next canonical literal equality: ${name}`, () => {
  const expected = equal ? 'success' : 'no_outputs';
  const original = nextProbe(definitions, '({f=>7})(g)');
  assert.equal(original.status, expected, JSON.stringify(original));
  for (const [target, other] of [['f', 'g'], ['g', 'f']]) {
    const inspected = nextProbe(definitions, target);
    assert.equal(inspected.status, 'success', JSON.stringify(inspected));
    const source = inspected.values[0].source;
    const restored = definitions + `restored=${source};`;
    assert.equal(nextProbe(restored, `({restored=>7})(${other})`).status, expected);
    assert.equal(nextProbe(restored, 'restored').values[0].source, source);
  }
});

test('next canonical callable alternatives retain independent importer refinements', () => {
  const source = 'T=module Template{c=free;d=free;left=({3=>{}})(c);right=({3=>{}})(d);f={?x=>c;?y=>d};};' +
    'App=module Application{A=import T;conflict=({4=>{}})(A.c);};';
  const result = nextProbe(source, 'App.A.f(0)');
  assert.equal(result.status, 'success', JSON.stringify(result));
  assert.deepEqual(result.values.map(value => value.source), ['3']);
});

const guardedInclusion = await readFile(new URL('../../../test/next-constraints/guarded-cloud-inclusion.exfol', import.meta.url), 'utf8');
for (const [query, expected] of [
  ['select((3,5,7))', ['5']],
  ['select({0=>3;1=>5;1=>7;2=>9})', ['5', '7']],
  ['select((4,5,7))', []],
  ['select({0=>3})', []],
]) test(`next guarded inclusion: ${query}`, () => {
  const result = nextProbe(guardedInclusion, query);
  assert.equal(result.status, expected.length ? 'success' : 'no_outputs', JSON.stringify(result));
  assert.deepEqual(result.values.map(value => value.source).sort(), expected);
});
for (const query of ['select', 'select({0=>3;1=>free;2=>9})']) {
  test(`next guarded inclusion reusable source: ${query}`, () => {
    const result = nextProbe(guardedInclusion, query);
    assert.ok(['success', 'constrained'].includes(result.status), JSON.stringify(result));
    const source = result.values[0].source;
    assert.equal(typeof source, 'string', JSON.stringify(result));
    const restored = nextProbe(`restored=${source};`, 'restored');
    assert.equal(restored.values[0].source, source, JSON.stringify(restored));
    if (query === 'select') {
      const applied = nextProbe(`restored=${source};`, 'restored((3,5,7))');
      assert.equal(applied.status, 'success', JSON.stringify(applied));
      assert.deepEqual(applied.values.map(value => value.source), ['5']);
    }
  });
}
test('next nested guarded callable reconstruction preserves literal identity', () => {
  const source = 'eq=(?a,a)=>{};r=?outer=>((?item=>item):eq(item,outer));';
  const original = nextProbe(source, 'r');
  assert.equal(original.status, 'success', JSON.stringify(original));
  const restored = `${source}restored=${original.values[0].source};`;
  const key = nextProbe(restored, '({r=>7})(restored)');
  assert.equal(key.status, 'success', JSON.stringify(key));
  assert.deepEqual(key.values.map(value => value.source), ['7']);
});

// Cooperative budget controls use the shared Haskell inspection API, not a
// browser timeout or a second implementation of language failure.
test('next cooperative reduction budget reports a resource stop', () => {
  const result = execute(module, {source:'',query:'{}',mode:'next-probe',reductionLimit:0});
  assert.equal(result.status,'stopped',JSON.stringify(result));
  assert.equal(result.failure_kind,null,JSON.stringify(result));
  assert.equal(result.checkpoint,'in_process_only',JSON.stringify(result));
  assert.ok(result.diagnostics.some(item => item.code.includes('budget')),JSON.stringify(result));
  assert.equal(result.residual.reconstruction,'available',JSON.stringify(result));
  assert.equal(typeof result.residual.source,'string');
});
test('next stopped lookup has structured feedback outside its residual', () => {
  const result = nextProbe('f=free;','f(3)');
  assert.equal(result.status,'stopped',JSON.stringify(result));
  assert.equal(result.residual.reconstruction,'available');
  assert.ok(result.diagnostics.length > 0,JSON.stringify(result));
  assert.ok(result.diagnostics.length <= 32);
  for(const item of result.diagnostics){
    assert.equal(typeof item.code,'string');
    assert.ok(item.path.length <= 8);
    assert.ok(Array.isArray(item.variables));
    assert.ok(Array.isArray(item.obligations));
  }
  assert.equal(nextProbe('',result.residual.source).residual.source,result.residual.source);
});
test('next invalid cooperative limits are host input errors', () => {
  assert.throws(()=>execute(module,{source:'',query:'{}',mode:'next-probe',reductionLimit:-1}),/Reduction limit/);
});
test('next unavailable reconstruction is diagnostic and preserves successful existence', () => {
  const result = nextProbe('', 'new');
  assert.equal(result.status, 'success', JSON.stringify(result));
  assert.equal(result.values[0].reconstruction, 'unavailable');
  assert.ok(result.diagnostics.some(item => item.code === 'reconstruction_unavailable'), JSON.stringify(result));
});

// Actual shared Wasm runtime: successful reconstruction, not a JS evaluator.
test('next local declarations retain refinements and reconstruct their result', () => {
  const result = nextProbe('', 'let { x=free; required=({3=>{}})(x); } in x');
  assert.equal(result.status, 'success', JSON.stringify(result));
  assert.deepEqual(result.values.map(value => value.source), ['3']);
  assert.deepEqual(nextProbe('', result.values[0].source).values, result.values);
});
test('next scalar application checkpoints reconstruct across small budgets', () => {
  for (const query of ['(?x=>x)(3)', '(?f=>f(3))(?x=>x)', '3(5)']) {
    const expected = nextProbe('', query);
    let stopped = 0;
    for (let limit = 0; limit <= 100; limit++) {
      const result = execute(module, {source:'', query, mode:'next-probe', reductionLimit:limit});
      if (result.status !== 'stopped') continue;
      stopped++;
      assert.equal(result.residual.reconstruction, 'available', JSON.stringify({query, limit, result}));
      const restored = nextProbe('', result.residual.source);
      assert.equal(restored.status, expected.status, JSON.stringify({query, limit, restored}));
      assert.deepEqual(restored.values, expected.values);
    }
    assert.ok(stopped > 0, `expected a checkpoint for ${query}`);
  }
});
test('next structural query checkpoints retain constructors and shared variables', () => {
  for (const query of [
    '{}', '{(?x=>x)(3);(?y=>y)(5)}',
    '((?x=>x)(3))=>((?y=>y)(5))',
    '...{(?x=>x)(3);(?y=>y)(5)}', '[3,...{},5]',
    '7:not ((?x,x)=>{})(3,5)',
    '((?x,x)=>x)(?value,value):({3=>{}})(value)',
    '{3;(7:not ({}(5)))}', '(?outside,(?ignored=>outside))',
    '{?x=>7;?x=>8}(3)', '(?x=>x)(...{3;5})',
    '(?v,v):...{({3=>{}})(v);({5=>{}})(v)}',
  ]) {
    const expected = nextProbe('', query);
    let progressed = 0;
    for (let limit = 0; limit <= 100; limit++) {
      const result = execute(module, {source:'', query, mode:'next-probe', reductionLimit:limit});
      if (result.status !== 'stopped') continue;
      if (limit > 0) progressed++;
      assert.equal(result.residual.reconstruction, 'available', JSON.stringify({query, limit, result}));
      const restored = nextProbe('', result.residual.source);
      assert.equal(restored.status, expected.status, JSON.stringify({query, limit, restored}));
      assert.deepEqual(restored.values, expected.values, JSON.stringify({query, limit, restored}));
      for (const value of restored.values ?? []) {
        assert.equal(value.reconstruction, 'available', JSON.stringify(value));
        assert.deepEqual(nextProbe('', value.source).values, [value]);
      }
      if (query === '(?outside,(?ignored=>outside))') {
        const refined = nextProbe('', `(?pair=>pair(1)(0):({3=>{}})(pair(0)))(${result.residual.source})`);
        assert.equal(refined.status, 'success', JSON.stringify({query, limit, refined}));
        assert.deepEqual(refined.values.map(value => value.source), ['3']);
      }
    }
    assert.ok(progressed > 0, `expected a progressed checkpoint for ${query}`);
  }
});
test('next proved mismatch diagnostics stay separate from stopped work', () => {
  const result = nextProbe('accept={3=>7};', 'accept(5)');
  assert.equal(result.status, 'no_outputs', JSON.stringify(result));
  assert.ok(result.diagnostics.some(item => item.code === 'proved_mismatch'), JSON.stringify(result));
});

// Quantified collection uses the shared Haskell implementation in the browser.
for (const [query,expected] of [
  ['collect 3 from {}','{3}'],
  ['collect 3 from { ...{}; }','{}'],
  ['collect ...{} from {}','{}'],
  ['collect {3;5} from {}','{{3; 5}}'],
  ['collect x from { ?x : eq x ...{1;3;5}; x : eq x ...{1;2;3}; }','{1; 3}'],
  ['collect x from { ?x : eq x ...{3;5}; not (eq x 3); }','{5}'],
  ['collect (x => x) from { ?x : eq x ...{3;5}; }','{(3 => 3); (5 => 5)}'],
  ['collect 3 from { ?irrelevant; }','{3}'],
]) test(`next quantified collection: ${query}`,()=>{
  const r=nextProbe('eq=?a=>a=>{};',query);
  assert.equal(r.status,'success',JSON.stringify(r));
  assert.deepEqual(r.values.map(v=>v.source),[expected]);
  const again=nextProbe('',r.values[0].source);
  assert.equal(again.status,'success',JSON.stringify(again));
  assert.deepEqual(again.values.map(v=>v.source),[expected]);
});
test('next universal collection retains quantified reusable source',()=>{
  const r=nextProbe('','collect x from { ?x; }');
  assert.equal(r.status,'stopped',JSON.stringify(r));
  assert.equal(r.residual.reconstruction,'available',JSON.stringify(r));
  assert.match(r.residual.source,/collect/);
  const again=nextProbe('',r.residual.source);
  assert.equal(again.status,'stopped',JSON.stringify(again));
  assert.equal(again.residual.source,r.residual.source);
});
test('next quantified collection checkpoints reconstruct the complete image',()=>{
  const query='collect x from { ?x : ((?a=>a=>{}) x ...{3;5}); }';
  const expected=nextProbe('',query);
  assert.equal(expected.status,'success',JSON.stringify(expected));
  assert.deepEqual(expected.values.map(v=>v.source),['{3; 5}']);
  let stopped=0,completed=0;
  for(let limit=0;limit<=300;limit++){
    const r=execute(module,{source:'',query,mode:'next-probe',reductionLimit:limit});
    if(r.status==='stopped'){
      stopped++;
      assert.equal(r.residual.reconstruction,'available',JSON.stringify({limit,r}));
      const restored=nextProbe('',r.residual.source);
      assert.equal(restored.status,'success',JSON.stringify({limit,restored}));
      assert.deepEqual(restored.values,expected.values,JSON.stringify({limit,restored}));
    }else{
      completed++;
      assert.equal(r.status,'success',JSON.stringify({limit,r}));
      assert.deepEqual(r.values,expected.values);
    }
  }
  assert.ok(stopped>0 && completed>0,JSON.stringify({stopped,completed}));
});
test('next Exfol-written parser handles comprehensions and reserved boundaries',()=>{
  const parser=nextExamples.find(example=>example.id==='next-parser').source;
  for(const [source,tree] of [
    ['collect x from {}','("collect",("name","x"),{})'],
    ['collect x from { ?x; }','("collect",("name","x"),(("parameter","x"),{}))'],
    ['collect let {} in x from {}','("collect",("let",{},("name","x")),{})'],
  ]){
    const actual=nextProbe(parser,`parseExpression(${JSON.stringify(source)})`);
    const expected=nextProbe('',tree);
    assert.equal(actual.status,'success',JSON.stringify({source,actual}));
    assert.deepEqual(actual.values,expected.values,JSON.stringify({source,actual,expected}));
  }
  for(const source of ['collect x from { ?x }','?collect','?from']){
    const actual=nextProbe(parser,`parseExpression(${JSON.stringify(source)})`);
    assert.equal(actual.status,'no_outputs',JSON.stringify({source,actual}));
  }
});
