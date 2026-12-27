"""Optional Python/WASI smoke checks; run with wasmtime==51.0.0."""
import json, sys, tempfile
from pathlib import Path
from wasmtime import Config, Engine, Module, Store, WasiConfig, Linker, ExitTrap
cfg = Config()
cfg.consume_fuel = True
engine = Engine(cfg)
if len(sys.argv) != 2:
    raise SystemExit('Usage: python verify-wasmtime.py EXFOL.wasm')
module = Module.from_file(engine, sys.argv[1])
for mode, query in [('next-probe', '5'), ('next-probe', '(3,5)'), ('next-probe', '(3=>9) 3'), ('next-probe', 'free 5'), ('inspect', '5')]:
    with tempfile.TemporaryDirectory(prefix='exfol-python-wasi-') as tmp:
        root = Path(tmp)
        (root / 'program.exfol').write_text('')
        wasi = WasiConfig()
        wasi.argv = ['exfol-browser', mode, query, '+RTS', '-M96m', '-RTS']
        wasi.env = [('LANG', 'C.UTF-8')]
        wasi.preopen_dir(tmp, '/')
        wasi.stdout_file = str(root / 'stdout')
        wasi.stderr_file = str(root / 'stderr')
        store = Store(engine)
        store.set_fuel(500_000_000)
        store.set_limits(memory_size=256 * 1024 * 1024)
        store.set_wasi(wasi)
        linker = Linker(engine)
        linker.define_wasi()
        instance = linker.instantiate(store, module)
        try:
            instance.exports(store)['_start'](store)
        except ExitTrap as exc:
            assert exc.code == 0, (exc.code, (root / 'stderr').read_text())
        result = json.loads((root / 'stdout').read_text())
        if mode == 'inspect':
            assert result['kind'] == 'complete' and result['values'][0]['display'] == '5', result
            print('Original mode: complete')
        else:
            expected = 'stopped' if query == 'free 5' else 'success'
            assert result['status'] == expected, result
            print(f'{query}: {result["status"]}')
print('Python Wasmtime: all five downloaded-artifact checks passed')
