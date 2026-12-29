"""Offline scheduling diagnostic. A time miss requires review even if DSP assertions pass."""
import argparse
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("render_log", nargs="?", type=Path)
parser.add_argument("--original", action="store_true", help="Use 110107 timer waits on this build")
parser.add_argument("--controls", action="store_true",
                    help="Also run timer-only and continuous 64-frame DSP controls")
args = parser.parse_args()
out = root / '.build' / ('timing-original' if args.original else 'timing')
out.mkdir(parents=True, exist_ok=True)
hold = False
if args.render_log is not None:
    # check-render.sh runs the optimized probe first and ThreadSanitizer second.
    # The sanitizer timings cannot be compared with an audio deadline.
    stress = args.render_log.read_text()
    first = stress.split('Render heap events:', 1)
    counts = re.findall(r'^Callback wall time mean .*?, (\d+) misses$', first[0], re.M)
    if len(first) != 2 or len(counts) != 1:
        raise RuntimeError('Missing optimized stress timing')
    hold = int(counts[0]) > 0
    print(f'Optimized render stress missed {counts[0]} deadlines. Excludes sanitizer timings.\n')
print('| Mode | Hz | Bands | Blocks | Late start | Late finish | Render over budget | CPU over budget | Skipped | Start p50 (µs) | Start p99 (µs) | Wake late | Setup late | During render | Wake p99 (µs) | Setup p99 (µs) |')
print('|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|')
modes = ['normal', 'blind']
if args.controls:
    modes.append('timer-only')
for mode in modes:
    binary = out / mode
    subprocess.run(['clang++', '-O2', '-std=c++17', '-fobjc-arc', '-I.',
                    *(['-DCONTOUR_EMPTY_CONTROL'] if mode == 'timer-only' else []),
                    *(['-DBLIND'] if mode == 'blind' else []), 'Tools/ListeningBench.mm',
                    '-framework', 'Accelerate', '-framework', 'Foundation', '-framework', 'CoreAudio',
                    '-o', binary], cwd=root, check=True)
    raw = subprocess.check_output([binary, '--matrix-original' if args.original else '--matrix'], text=True, cwd=root)
    (out / (mode + '.log')).write_text(raw)
    seen = set()
    for section in raw.split('case ')[1:]:
        header, body = section.split('\n', 1)
        rate, bands = map(int, header.split())
        if (rate,bands) in seen:
            raise RuntimeError('Duplicate timing case')
        seen.add((rate,bands))
        frames = re.findall(r'^trace frames=64 .*?n=(\d+) .*?late=(\d+) cpuOver=(\d+)$', body, re.M)
        paced = re.findall(r'^paced n=(\d+) start50_us=([0-9.]+) start99_us=([0-9.]+) .*?lateStart=(\d+) lateEnd=(\d+) skipped=(\d+)$', body, re.M)
        stages = re.findall(r'^deadline wake=(\d+) setup=(\d+) render=(\d+) cpuOver=(\d+) switched=(\d+) wake99_us=([0-9.]+) setup99_us=([0-9.]+)$', body, re.M)
        if len(paced) != 1 or len(stages) != 1 or not frames:
            raise RuntimeError('Incomplete timing data')
        count, p50, p99, start, end, skipped = paced[0]
        count, start, end, skipped = map(int, (count, start, end, skipped))
        wake, setup, render, over, switched, wake99, setup99 = stages[0]
        if int(wake)+int(setup) != start or start+int(render) != end:
            raise RuntimeError('Inconsistent deadline stages')
        if end != len(re.findall(r'^lateEnd i=', body, re.M)):
            raise RuntimeError('Missing late finish diagnostics')
        total, wall, cpu = [sum(map(int, column)) for column in zip(*frames)]
        if count != 1200 or total != count:
            raise RuntimeError('Inconsistent block count')
        print(f'| {mode} | {rate} | {bands} | {count} | {start} | {end} | {wall} | {cpu} | {skipped} | {float(p50):.1f} | {float(p99):.1f} | {wake} | {setup} | {render} | {wake99} | {setup99} |', flush=True)
        hold |= any((start, end, wall, cpu, skipped))
    if seen != {(r,n) for r in (44100,48000,96000) for n in (20,32)}:
        raise RuntimeError('Missing timing case')
if args.controls:
    print('\nContinuous 64-frame render, no timer waits')
    for mode in ('normal', 'blind'):
        raw = subprocess.check_output([out / mode, '--continuous64'], text=True, cwd=root)
        (out / (mode + '-continuous.log')).write_text(raw)
        seen = set()
        for case in raw.split('case ')[1:]:
            header, body = case.split('\n', 1)
            frames = re.findall(r'^trace frames=64 .*?n=(\d+) .*?late=(\d+) cpuOver=(\d+)$', body, re.M)
            if not frames or header in seen:
                raise RuntimeError('Invalid continuous timing case')
            seen.add(header)
            count, wall, cpu = [sum(map(int, col)) for col in zip(*frames)]
            if count != 10000 or wall != len(re.findall('^miss i=', body, re.M)):
                raise RuntimeError('Incomplete continuous trace')
            print(f'{mode} {header} n={count} wallOver={wall} cpuOver={cpu}')
            hold |= bool(wall or cpu)
        if seen != {f'{r} {n}' for r in (44100,48000,96000) for n in (20,32)}:
            raise RuntimeError('Missing continuous timing case')
print('HOLD for native audio verification' if hold else 'Offline timing clear. Native testing still required.')
sys.exit(2 if hold else 0)
