// Exercise the grammar using VS Code's actual TextMate/Oniguruma engines.
// Usage: node test/editor/highlighting.cjs /path/to/vscode/resources/app/node_modules
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const modules = process.argv[2];
const textmate = require(path.join(modules, 'vscode-textmate'));
const oniguruma = require(path.join(modules, 'vscode-oniguruma'));
(async () => {
  const wasm = fs.readFileSync(path.join(modules, 'vscode-oniguruma/release/onig.wasm'));
  await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
  const registry = new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: patterns => new oniguruma.OnigScanner(patterns),
      createOnigString: text => new oniguruma.OnigString(text)
    }),
    loadGrammar: async () => JSON.parse(fs.readFileSync('editor/exfol/syntaxes/exfol.tmLanguage.json', 'utf8'))
  });
  const grammar = await registry.loadGrammar('source.exfol');
  function scopes(source, fragment) {
    const index = source.indexOf(fragment);
    return grammar.tokenizeLine(source).tokens.find(t => t.startIndex <= index && t.endIndex > index).scopes;
  }
  const cases = [
    ['reduce(request)', 'reduce', 'keyword.operator.word.exfol'],
    ['module M {}', 'module', 'keyword.declaration.exfol'],
    ['import M', 'import', 'keyword.declaration.exfol'],
    ['function {1=>2}', 'function', 'keyword.declaration.exfol'],
    ['injective {1=>2}', 'injective', 'keyword.declaration.exfol'],
    ['functions', 'functions', 'keyword.declaration.exfol'],
    ['injections', 'injections', 'keyword.declaration.exfol'],
    ['collect x from { ?x; }', 'collect', 'keyword.declaration.exfol'],
    ['collect x from { ?x; }', 'from', 'keyword.declaration.exfol'],
    ['let x = free in x', 'let', 'keyword.declaration.exfol'],
    ['let x = free in x', 'in', 'keyword.declaration.exfol'],
    ['{^(?x) => true}', '^', 'keyword.operator.association.exfol'],
    ['# unless ?x', '?x', 'comment.line.number-sign.exfol'],
    ['"unless ?x"', '?x', 'string.quoted.double.exfol'],
    ['{ ?x => ?x }', '?x', 'variable.parameter.exfol'],
    ['unless f then g else h', 'then', 'keyword.operator.word.exfol'],
    ['Maybe { some = new }', 'Maybe', 'entity.name.namespace.exfol'],
    ['some = new', 'new', 'keyword.declaration.exfol'],
    ['value = -12', '-12', 'constant.numeric.integer.exfol'],
    ['"a\\n"', '\\n', 'constant.character.escape.exfol'],
    ['"a\\q"', '\\q', 'invalid.illegal.escape.exfol'],
    ['assert x == y', 'assert', 'keyword.declaration.exfol'],
    ['absurd = 1', 'absurd', 'entity.name.function.exfol'],
    ['x = free', 'free', 'keyword.declaration.exfol'],
    ['assert empty eq([3, 5])', 'empty', 'keyword.declaration.exfol'],
    ['assert x == y', '==', 'keyword.operator.association.exfol'],
    ['assertValue = 1', 'assertValue', 'entity.name.function.exfol'],
    ['x = free where x != 0', 'where', 'keyword.operator.word.exfol'],
    ['x = free where x != 0', '!=', 'keyword.operator.association.exfol'],
    ['"\\u{0}"', '\\u{0}', 'constant.character.escape.exfol'],
    ['this', 'this' , 'invalid.illegal.unsupported.exfol'],
    ['thisValue = 1', 'thisValue', 'entity.name.function.exfol'],
    [':old', ':', 'invalid.illegal.symbol.exfol']
  ];
  for (const [source, fragment, expected] of cases) assert(scopes(source, fragment).includes(expected), source);
  for (const filename of fs.readdirSync('examples').filter(f => f.endsWith('.exfol'))) {
    let state = textmate.INITIAL;
    for (const line of fs.readFileSync(path.join('examples', filename), 'utf8').split('\n')) {
      const result = grammar.tokenizeLine(line, state);
      for (const token of result.tokens) assert(!token.scopes.some(s => s.startsWith('invalid.')), filename + ': ' + line);
      state = result.ruleStack;
    }
  }
  registry.dispose();
  console.log(`PASS: ${cases.length} token-scope checks and all .exfol example files`);
})().catch(error => { console.error(error); process.exit(1); });
