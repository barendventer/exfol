import { execute } from './engine.mjs';
const compiled = fetch('./exfol.wasm').then(async response => {
  if (!response.ok) throw new Error('Could not download the Exfol engine.');
  return WebAssembly.compile(await response.arrayBuffer());
});
compiled.then(() => postMessage({ready: true})).catch(error => postMessage({fatal: error.message}));
onmessage = async ({data}) => {
  try { postMessage({id: data.id, result: execute(await compiled, data)}); }
  catch (error) { postMessage({id: data.id, error: error.message, errorCode: error.code || 'host_implementation_error'}); }
};
