#!/usr/bin/env python3
"""Issue #233 acceptance run: eager, per-need copied and per-need mapped fonts.

Run from anywhere inside an Alicorn checkout:

    python3 run.py                  # build Hello both ways, measure, capture
    python3 run.py --cold           # drop the file cache before cold launches
    python3 run.py --config X.json  # measure binaries that are already built

`copied` is commit 455f1caf (per-need loading, every font file copied) and
`eager` is the same build with --eager-system-fonts, which reads every fallback
face at startup; on Windows that is what v0.2.6 does. `mapped` is the checkout.
The probe cannot be combined with eager, so first-use rows cover only `copied`
and `mapped`. --cold needs sudo on macOS (purge) and Linux (drop_caches) and is
not available on Windows, where only a reboot gives a cold start. Windows open and close while it runs.
"""
import argparse, ctypes, hashlib, json, os, re, shutil, statistics, subprocess, sys, tarfile, tempfile, time, zlib, struct

COPIED_REVISION = '455f1caf'
WINDOWS = sys.platform == 'win32'
MACOS = sys.platform == 'darwin'
LINUX = sys.platform.startswith('linux')
KEYS = ['fonts_ns', 'fonts_requested_bytes', 'first_application_submit_ns', 'first_input_ready_ns',
        'deferred_system_font_faces', 'deferred_system_font_ns', 'deferred_system_fonts_enabled',
        'fallback_probe_build_ns', 'fallback_probe_unresolved', 'primary_gpu_submissions']

CAPTURE_SOURCE = '''// Draws every fallback script once, for a rendered-glyph correctness capture.
package main

import "core:os"
import alicorn "alicorn:runtime"
import emoji "alicorn:emoji"
import ui "alicorn:ui"

App :: struct {}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=10) {
		ui.text(ctx, "Latin: Sphinx of black quartz", size=24)
		ui.text(ctx, "ja: 日本語のかな・漢字 直角骨", size=24)
		ui.text(ctx, "zh-Hans: 简体中文 门说骨直角", size=24)
		ui.text(ctx, "zh-Hant: 繁體中文 門說骨直角", size=24)
		ui.text(ctx, "ko: 한국어 텍스트 입력", size=24)
		ui.text(ctx, "ar: مرحبا بالعالم", size=24)
		ui.text(ctx, "symbols: → ← ✓ ★ ∑", size=24)
		ui.text(ctx, "emoji: 🎉 😀 🚀", size=24)
	}
}

main :: proc() {
	app := App{}
	twemoji := false
	for argument in os.args {
		if argument == "--twemoji" { twemoji = true }
	}
	on_initialize: proc(^App, ^alicorn.Runtime)
	if twemoji {
		on_initialize = proc(app: ^App, rt: ^alicorn.Runtime) { emoji.load_twemoji_fallback(rt) }
	}
	ui.run(&app, render, title="Fallback capture", width=560, height=420, on_initialize=on_initialize)
}
'''


def build(root, target, output):
    if WINDOWS:
        command = ['pwsh', '-NoProfile', '-File', os.path.join(root, 'tools', 'build.ps1'), target, '-Release', '-Output', output]
    else:
        command = ['bash', os.path.join(root, 'tools', 'build.sh'), target, '--release', '--output', output]
    subprocess.run(command, check=True, cwd=root, stdout=subprocess.DEVNULL)


def prepare(out):
    """Build Hello and the capture app at both revisions."""
    root = subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], text=True).strip()
    scratch = tempfile.mkdtemp(prefix='alicorn-233-')
    old = os.path.join(scratch, 'copied')
    archive = os.path.join(scratch, 'copied.tar')
    subprocess.run(['git', '-C', root, 'archive', '--output', archive, COPIED_REVISION], check=True)
    with tarfile.open(archive) as tar:
        tar.extractall(old)
    accesskit = os.path.join(root, '.deps', 'accesskit')
    if os.path.isdir(accesskit):
        shutil.copytree(accesskit, os.path.join(old, '.deps', 'accesskit'), symlinks=True)
    suffix = '.exe' if WINDOWS else ''
    binaries = {}
    for name, source_root in (('copied', old), ('mapped', root)):
        source = os.path.join(scratch, 'capture-' + name)
        os.makedirs(source, exist_ok=True)
        with open(os.path.join(source, 'main.odin'), 'w', encoding='utf-8') as f:
            f.write(CAPTURE_SOURCE)
        for app, target in (('hello', os.path.join(source_root, 'examples', '01_hello')), ('capture', source)):
            output = os.path.join(scratch, 'bin', name, app + suffix)
            print(f'building {app} {name}', flush=True)
            build(source_root, target, output)
            binaries[app, name] = output
    config = {'hello': {'cwd': scratch, 'env': {}, 'arms': {
        'eager': [binaries['hello', 'copied'], '--eager-system-fonts'],
        'copied': [binaries['hello', 'copied']],
        'mapped': [binaries['hello', 'mapped']],
    }}}
    capture(out, scratch, {name: binaries['capture', name] for name in ('copied', 'mapped')})
    return config


def png(ppm, path):
    with open(ppm, 'rb') as f:
        magic, size, maximum, pixels = f.read().split(b'\n', 3)
    width, height = map(int, size.split())
    rows = b''.join(b'\0' + pixels[y * width * 3:(y + 1) * width * 3] for y in range(height))
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)) +
                chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))


def capture(out, scratch, binaries):
    """Screenshot the multilingual text and compare the two storage modes."""
    for variant, extra in (('system', []), ('twemoji', ['--twemoji'])):
        digests = {}
        for name, binary in binaries.items():
            directory = os.path.join(scratch, f'shot-{variant}-{name}')
            subprocess.run([binary, '--diagnostics', '--capture-after=0', f'--capture-dir={directory}',
                            '--idle-validation-seconds=4'] + extra, check=True, timeout=120, capture_output=True, cwd=scratch)
            shots = [os.path.join(r, f) for r, _, files in os.walk(directory) for f in files if f == 'screenshot.ppm']
            if not shots:
                print(f'capture {variant} {name}: NO SCREENSHOT', flush=True)
                continue
            with open(shots[0], 'rb') as f:
                digests[name] = hashlib.sha256(f.read()).hexdigest()
            png(shots[0], os.path.join(out, f'capture-{variant}-{name}.png'))
        same = len(digests) == 2 and len(set(digests.values())) == 1
        print(f'capture {variant}: copied and mapped pixels {"identical" if same else "DIFFER"} {digests}', flush=True)


if MACOS:
    libproc = ctypes.CDLL('/usr/lib/libproc.dylib')
    class Rusage(ctypes.Structure):
        _fields_ = [('uuid', ctypes.c_uint8 * 16), ('f', ctypes.c_uint64 * 18)]
    class Timebase(ctypes.Structure):
        _fields_ = [('numer', ctypes.c_uint32), ('denom', ctypes.c_uint32)]
    timebase = Timebase()
    ctypes.CDLL('/usr/lib/libSystem.dylib').mach_timebase_info(ctypes.byref(timebase))

if WINDOWS:
    from ctypes import wintypes
    kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel32.OpenProcess.restype = wintypes.HANDLE
    class Counters(ctypes.Structure):
        _fields_ = [('cb', wintypes.DWORD), ('faults', wintypes.DWORD)] + [(n, ctypes.c_size_t) for n in (
            'peak_working_set', 'working_set', 'peak_paged', 'paged', 'peak_nonpaged', 'nonpaged', 'pagefile',
            'peak_pagefile', 'private')]


def sample(pid):
    """Memory in bytes and CPU time in milliseconds for one live process."""
    if MACOS:
        r = Rusage()
        if libproc.proc_pid_rusage(pid, 2, ctypes.byref(r)) != 0:
            raise RuntimeError('process exited before it could be sampled')
        row = {'private': r.f[7], 'resident': r.f[6], 'wakeups': r.f[2] + r.f[3],
               'cpu_ms': (r.f[0] + r.f[1]) * timebase.numer / timebase.denom / 1e6}
        units = {'B': 1, 'KB': 1024, 'MB': 1048576, 'GB': 1073741824}
        gpu = 0
        for line in subprocess.run(['footprint', '-p', str(pid)], capture_output=True, text=True).stdout.splitlines():
            match = re.match(r'\s*(\d+) (B|KB|MB|GB)\s+\d+ \w+\s+\d+ \w+\s+\d+\s+(.+?)\s*$', line)
            if match and re.search(r'IOSurface|IOAccelerator|\(graphics\)|^IOKit$', match.group(3)):
                gpu += int(match.group(1)) * units[match.group(2)]
        row['gpu'] = gpu
        return row
    if LINUX:
        with open(f'/proc/{pid}/smaps_rollup') as f:
            fields = {l.split(':')[0]: int(l.split()[1]) * 1024 for l in f if l.rstrip().endswith('kB')}
        with open(f'/proc/{pid}/stat') as f:
            stat = f.read().rsplit(')', 1)[1].split()
        return {'private': fields['Private_Dirty'] + fields['Private_Clean'], 'resident': fields['Rss'],
                'pss': fields['Pss'], 'cpu_ms': (int(stat[11]) + int(stat[12])) * 1000 / os.sysconf('SC_CLK_TCK')}
    handle = kernel32.OpenProcess(0x0400 | 0x0010, False, pid)
    if not handle:
        raise RuntimeError('process exited before it could be sampled')
    counters = Counters()
    counters.cb = ctypes.sizeof(counters)
    kernel32.K32GetProcessMemoryInfo(wintypes.HANDLE(handle), ctypes.byref(counters), counters.cb)
    times = [wintypes.FILETIME() for _ in range(4)]
    kernel32.GetProcessTimes(wintypes.HANDLE(handle), *[ctypes.byref(t) for t in times])
    kernel32.CloseHandle(wintypes.HANDLE(handle))
    cpu = sum((t.dwHighDateTime << 32 | t.dwLowDateTime) for t in times[2:])
    return {'private': counters.private, 'resident': counters.working_set, 'cpu_ms': cpu / 1e4}


def windows_gpu(pid):
    """Dedicated plus shared GPU memory, where Windows publishes the counters."""
    script = ('$s = (Get-Counter "\\GPU Process Memory(pid_' + str(pid) + '_*)\\Dedicated Usage",'
              '"\\GPU Process Memory(pid_' + str(pid) + '_*)\\Shared Usage" -ErrorAction Stop).CounterSamples;'
              '($s | Measure-Object CookedValue -Sum).Sum')
    result = subprocess.run(['powershell', '-NoProfile', '-Command', script], capture_output=True, text=True)
    text = result.stdout.strip()
    return int(float(text)) if result.returncode == 0 and text else None


def drop_cache():
    if MACOS:
        subprocess.run(['sudo', 'purge'], check=True)
    else:
        subprocess.run(['sudo', 'sh', '-c', 'sync; echo 3 > /proc/sys/vm/drop_caches'], check=True)


def launch(app, arm, seconds, probe, sample_at):
    command = app['arms'][arm] + [f'--idle-validation-seconds={seconds}']
    if probe:
        command.append('--fallback-probe-after-first-frame')
    env = dict(os.environ, **app.get('env', {}))
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=app['cwd'], env=env)
    started = time.monotonic()
    samples = []
    for at in sample_at:
        time.sleep(max(0, at - (time.monotonic() - started)))
        samples.append(sample(process.pid))
        if WINDOWS and at == sample_at[-1]:
            gpu = windows_gpu(process.pid)
            if gpu is not None:
                samples[-1]['gpu'] = gpu
    out, err = process.communicate(timeout=seconds + 90)
    out = out.decode('utf-8', 'replace')
    line = next((l for l in out.splitlines() if l.startswith('SDL application PASS')), None)
    if process.returncode or line is None:
        raise RuntimeError(f'{command} exit {process.returncode}\n{out[-1500:]}\n{err[-1500:]}')
    tokens = line.split()
    row = {k: int(tokens[tokens.index(k) + 1]) for k in KEYS if k in tokens}
    last = samples[-1]
    for key in ('private', 'resident', 'pss', 'gpu'):
        if key in last:
            row[key] = last[key]
    if len(samples) == 2:
        row['idle_cpu_ms'] = last['cpu_ms'] - samples[0]['cpu_ms']
        if 'wakeups' in last:
            row['idle_wakeups'] = last['wakeups'] - samples[0]['wakeups']
    return row


def report(label, rows):
    parts = []
    for key in sorted(rows[0]):
        values = sorted(r[key] for r in rows if key in r)
        if key.endswith('_ns'):
            scale, unit = 1e6, 'ms'
        elif key in ('private', 'resident', 'pss', 'gpu', 'fonts_requested_bytes'):
            scale, unit = 1048576, 'MiB'
        else:
            scale, unit = 1, ''
        p95 = f' p95={values[int(round(0.95 * (len(values) - 1)))] / scale:.2f}' if key == 'fallback_probe_build_ns' else ''
        parts.append(f'{key}={statistics.median(values) / scale:.2f}{unit} [{values[0] / scale:.2f}..{values[-1] / scale:.2f}]{p95}')
    print(label + ' n=' + str(len(rows)) + '\n    ' + '\n    '.join(parts), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--config', help='JSON of prebuilt binaries, instead of building Hello')
    parser.add_argument('--out', default='out/font-acceptance')
    parser.add_argument('--rounds', type=int, default=12)
    parser.add_argument('--idle-rounds', type=int, default=12)
    parser.add_argument('--cold', action='store_true')
    args = parser.parse_args()
    if args.cold and WINDOWS:
        parser.error('--cold is not available on Windows; reboot and use --rounds 1')
    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)
    if args.config:
        with open(args.config, encoding='utf-8') as f:
            apps = json.load(f)
    else:
        apps = prepare(out)
    raw = []
    for name, app in apps.items():
        arms = list(app['arms'])
        need = [a for a in arms if a != 'eager']
        for arm in arms:
            launch(app, arm, 6, False, [4])  # warm the file cache and shader cache
        # kind: rounds, arms, seconds, probe, sample times, cold
        plan = [('startup', args.rounds, arms, 8, False, [6], False),
                ('first-use', args.rounds, need, 8, True, [6], False),
                ('idle-20s', args.idle_rounds, arms, 26, False, [4, 24], False)]
        if args.cold:
            plan += [('cold-startup', args.rounds, arms, 8, False, [6], True),
                     ('cold-first-use', args.rounds, need, 8, True, [6], True)]
        for kind, rounds, kind_arms, seconds, probe, at, cold in plan:
            rows = {arm: [] for arm in kind_arms}
            for i in range(rounds):
                for arm in kind_arms[::1 if i % 2 == 0 else -1]:
                    if cold:
                        drop_cache()
                    row = launch(app, arm, seconds, probe, at)
                    rows[arm].append(row)
                    raw.append(dict(row, app=name, kind=kind, arm=arm, round=i))
            for arm in kind_arms:
                if rows[arm]:
                    report(f'{name} {kind} {arm}', rows[arm])
        with open(os.path.join(out, 'runs.json'), 'w', encoding='utf-8') as f:
            json.dump(raw, f, indent=1)


if __name__ == '__main__':
    main()
