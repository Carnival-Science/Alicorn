"""Paired app-level A/B: startup, first use, peak and settled memory, idle CPU."""
import ctypes, os, statistics, subprocess, sys, time, shutil

S = os.path.dirname(os.path.abspath(__file__))
HELLO = '/out/native-package/macos/Alicorn Hello.app/Contents/MacOS/AlicornHello'
APPS = {
    'hello': (lambda v: [f'{S}/{v}{HELLO}'], f'{S}'),
    'scratchpad': (lambda v: [f'{S}/scratchpad/out/{v}/scratchpad-alicorn'], f'{S}/workspace'),
    'punks': (lambda v: [f'{S}/punks/out-{v}/punks', '--folder', f'{S}/punks/crates/punks-audio/tests/fixtures', '--no-audio'], f'{S}/punks'),
}
KEYS = ['fonts_ns', 'fonts_requested_bytes', 'first_application_submit_ns', 'fallback_probe_build_ns',
        'deferred_system_font_faces', 'primary_gpu_submissions']

lib = ctypes.CDLL('/usr/lib/libproc.dylib')
class Rusage(ctypes.Structure):
    _fields_ = [('uuid', ctypes.c_uint8 * 16), ('f', ctypes.c_uint64 * 18)]
class Timebase(ctypes.Structure):
    _fields_ = [('numer', ctypes.c_uint32), ('denom', ctypes.c_uint32)]
tb = Timebase(); ctypes.CDLL('/usr/lib/libSystem.dylib').mach_timebase_info(ctypes.byref(tb))

def usage(pid):
    r = Rusage()
    if lib.proc_pid_rusage(pid, 2, ctypes.byref(r)) != 0:
        return None
    return dict(footprint=r.f[7], resident=r.f[6], cpu_ns=(r.f[0] + r.f[1]) * tb.numer / tb.denom, wakeups=r.f[2] + r.f[3])

def env():
    e = dict(os.environ)
    e['HOME'] = f'{S}/home'
    e['SCRATCHPAD_ALICORN_WORKSPACE'] = f'{S}/workspace'
    e['SCRATCHPAD_DISABLE_RECOVERY'] = '1'
    e['SCRATCHPAD_DISABLE_SESSION'] = '1'
    return e

def parse(stdout):
    line = next((l for l in stdout.splitlines() if l.startswith('SDL application PASS')), None)
    if line is None:
        raise RuntimeError(stdout[-1500:])
    t = line.split()
    return {k: int(t[t.index(k) + 1]) for k in KEYS if k in t}

def run(app, v, extra):
    command, cwd = APPS[app]
    p = subprocess.run(['/usr/bin/time', '-l'] + command(v) + extra, capture_output=True, text=True, timeout=120, cwd=cwd, env=env())
    if p.returncode:
        raise RuntimeError(f'{app} {v} exit {p.returncode}\n{p.stdout[-1500:]}\n{p.stderr[-1500:]}')
    row = parse(p.stdout)
    row['peak'] = int(next(l for l in p.stderr.splitlines() if 'peak memory footprint' in l).split()[0])
    return row

def idle(app, v):
    command, cwd = APPS[app]
    p = subprocess.Popen(command(v) + ['--idle-validation-seconds=24'], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=cwd, env=env())
    time.sleep(3)
    a = usage(p.pid)
    time.sleep(20)
    b = usage(p.pid)
    out, err = p.communicate(timeout=60)
    if a is None or b is None:
        raise RuntimeError(f'{app} {v} exited early\n{out[-1500:]}\n{err[-1500:]}')
    row = parse(out)
    return dict(footprint=b['footprint'], resident=b['resident'], cpu_ms=(b['cpu_ns'] - a['cpu_ns']) / 1e6,
                wakeups=b['wakeups'] - a['wakeups'], submissions=row.get('primary_gpu_submissions', 0))

def report(label, data):
    for v in data:
        rows = data[v]
        parts = []
        for k in rows[0]:
            values = [r[k] for r in rows]
            scale, unit = (1e6, 'ms') if k.endswith('_ns') and k != 'cpu_ns' else (1048576, 'MiB') if k in ('peak', 'footprint', 'resident', 'fonts_requested_bytes') else (1, '')
            parts.append(f'{k}={statistics.median(values)/scale:.2f}{unit} [{min(values)/scale:.2f}..{max(values)/scale:.2f}]')
        print(f'{label:22s} {v:6s} ' + '  '.join(parts), flush=True)

app, rounds, idle_rounds = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
for v in ('before', 'after'):
    run(app, v, ['--idle-validation-seconds=2'])  # warm the file cache
start = {'before': [], 'after': []}
for i in range(rounds):
    for v in ('before', 'after')[::1 if i % 2 == 0 else -1]:
        start[v].append(run(app, v, ['--idle-validation-seconds=2']))
report(app + ' startup', start)
probe = {'before': [], 'after': []}
for i in range(max(rounds, 20)):
    for v in ('before', 'after')[::1 if i % 2 == 0 else -1]:
        probe[v].append(run(app, v, ['--idle-validation-seconds=2', '--fallback-probe-after-first-frame']))
report(app + ' first use', probe)
for v in probe:
    values = sorted(r['fallback_probe_build_ns'] / 1e6 for r in probe[v])
    print(f"{app} first use {v} p50={statistics.median(values):.2f}ms p95={values[int(round(0.95 * (len(values) - 1)))]:.2f}ms n={len(values)}", flush=True)
settled = {'before': [], 'after': []}
for i in range(idle_rounds):
    for v in ('before', 'after')[::1 if i % 2 == 0 else -1]:
        settled[v].append(idle(app, v))
report(app + ' idle 20s', settled)
