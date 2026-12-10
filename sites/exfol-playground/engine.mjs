import { WASI, File, OpenFile, PreopenDirectory } from '@bjorn3/browser_wasi_shim';

export class EngineError extends Error { constructor(code,message){super(message);this.name='EngineError';this.code=code;} }

/** One independent session per request. A fresh WASI instance prevents accidental
 * sharing of logical IDs or mutable runtime state between editor evaluations. */
export function execute(module, { source, query = '', mode = 'inspect', modules = {}, reductionLimit = 20000000 }) {
  if (typeof source !== 'string' || source.length > 32768) throw new EngineError('host_source_limit','Source limit: 32,768 characters.');
  if (typeof query !== 'string' || query.length > 4096) throw new EngineError('host_query_limit','Query limit: 4,096 characters.');
  if (!['inspect', 'check', 'next-probe'].includes(mode)) throw new Error('Unknown evaluation mode.');
  if (!modules || typeof modules !== 'object' || Array.isArray(modules)) throw new Error('Modules must be an artifact map.');
  const dependencies = Object.entries(modules);
  if (dependencies.length > 16 || dependencies.reduce((n,[name,text]) => n + name.length + (typeof text === 'string' ? text.length : 1048577),0) > 1048576) throw new Error('Module artifact limit: 16 modules and 1 MiB.');
  if (!Number.isSafeInteger(reductionLimit) || reductionLimit < 0 || reductionLimit > 2000000000) throw new Error('Reduction limit must be an integer from 0 to 2,000,000,000.');
  const files = new Map([['program.exfol', new File(new TextEncoder().encode(source))]]);
  const dependencyArguments = [];
  dependencies.forEach(([name,text], index) => {
    if (typeof text !== 'string') throw new Error('Module artifact must be text.');
    const file = `dependency${index}.exfolm`;
    files.set(file, new File(new TextEncoder().encode(text)));
    dependencyArguments.push(name, `/${file}`);
  });
  const stdout = new File([]), stderr = new File([]);
  const wasi = new WASI(['exfol-browser', ...(mode === 'next-probe' ? ['next-probe-limit', String(reductionLimit), query] : [mode, query]), ...dependencyArguments, '+RTS', '-M96m', '-RTS'], ['LANG=C.UTF-8'], [
    new OpenFile(new File([])), new OpenFile(stdout), new OpenFile(stderr),
    new PreopenDirectory('/', files),
  ], {debug: false});
  // The adapter's 0.4.2 argv sizing counts UTF-16 units. WASI requires UTF-8
  // bytes; override sizing so Unicode queries cannot overwrite adjacent argv.
  const args = wasi.args;
  wasi.wasiImport.args_sizes_get = (argc, size) => {
    const memory = new DataView(wasi.inst.exports.memory.buffer);
    memory.setUint32(argc, args.length, true);
    memory.setUint32(size, args.reduce((n, arg) => n + new TextEncoder().encode(arg).length + 1, 0), true);
    return 0;
  };
  wasi.wasiImport.args_get = (argv, buffer) => {
    const memory = new DataView(wasi.inst.exports.memory.buffer);
    const bytes = new Uint8Array(wasi.inst.exports.memory.buffer);
    for (const arg of args) {
      const encoded = new TextEncoder().encode(arg);
      memory.setUint32(argv, buffer, true); argv += 4;
      bytes.set(encoded, buffer); bytes[buffer + encoded.length] = 0; buffer += encoded.length + 1;
    }
    return 0;
  };
  // Never permit the shim's Math.random fallback for nominal fresh identities.
  wasi.wasiImport.random_get = (pointer, size) => {
    if (!globalThis.crypto?.getRandomValues) return 29; // WASI EIO
    const bytes = new Uint8Array(wasi.inst.exports.memory.buffer, pointer, size);
    for (let offset = 0; offset < size; offset += 65536) crypto.getRandomValues(bytes.subarray(offset, offset + 65536));
    return 0;
  };
  const instance = new WebAssembly.Instance(module, { wasi_snapshot_preview1: wasi.wasiImport });
  const status = wasi.start(instance);
  const output = new TextDecoder().decode(stdout.data);
  if (status !== 0) throw new EngineError('host_runtime_exit',new TextDecoder().decode(stderr.data) || `Runtime exited with status ${status}.`);
  if (output.length > 1048576) throw new EngineError('host_output_limit','Output exceeded the playground display limit.');
  return JSON.parse(output);
}
