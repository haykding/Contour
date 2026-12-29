"""Validate and summarize a completed native callback trace. No audio access."""
import argparse
import math
import statistics
from pathlib import Path


def summarize(path, rate=None):
    timeline = []
    phases = []
    dropped = overloads = scale = None
    gap = invalid = late = over = signal = records = 0
    min_slack = math.inf
    peak_l = peak_r = 0
    previous = None
    sizes = set()
    # Clock metadata can be emitted at shutdown by the endurance harness.
    with path.open() as f:
        for line in f:
            fields = line.split()
            if not fields:
                continue
            if fields[0] == 'phase':
                phases.append(tuple(map(float, fields[1:])))
            elif fields[0] == 'clock':
                scale = int(fields[1]) / int(fields[2]) / 1e6
                if fields[3] == 'rate':
                    rate = float(fields[4])
                elif fields[3] == 'overload':
                    overloads = int(fields[4])
            elif fields[0] == 'dropped':
                dropped = int(fields[1])
    if not (scale and rate and rate > 0 and dropped is not None and phases):
        raise ValueError('Missing trace footer, timebase or sample rate')
    if [p[0] for p in phases] not in ([2, 0], [1, 2, 3, 0]):
        raise ValueError('Missing or out-of-order phase markers')
    start, end = phases[0:2] if len(phases) == 2 else phases[1:3]
    seconds = (end[1]-start[1])*scale/1000
    if seconds <= 0:
        raise ValueError('Invalid duration')
    with path.open() as f:
        for line in f:
            fields = line.split()
            if not fields or fields[0] in ('phase', 'clock', 'dropped', 'listener'):
                continue
            a, b, deadline, sample, frames, phase, flags, left, right = fields
            a, b, deadline, frames, flags = map(int, (a, b, deadline, frames, flags))
            sample, left, right = map(float, (sample, left, right))
            records += 1
            if flags & 3 != 3 or frames <= 0 or b < a or not all(map(math.isfinite, (sample, left, right))):
                invalid += 1
                previous = None
                continue
            if previous is not None and abs(sample-previous) > 1e-4:
                gap += 1
            previous = sample+frames
            if phase != '2':
                continue
            sizes.add(frames)
            ms = (b-a)*scale
            timeline.append(ms)
            late += b >= deadline
            over += ms >= frames*1000/rate
            min_slack = min(min_slack, (deadline-b)*scale)
            signal += min(left, right) > 1e-7
            peak_l, peak_r = max(peak_l, left), max(peak_r, right)
    n = len(timeline)
    if not n:
        raise ValueError('No valid playback rows')
    timeline.sort()
    mismatch = records != phases[-1][4]-phases[0][4]
    clips = int(phases[-1][3]-phases[0][3])
    print(f'{rate:g} Hz, frames {sorted(sizes)}, {seconds:.3f} s, {n} playback rows, {signal} with both channels active')
    print(f'Process CPU {(end[2]-start[2])*100/seconds:.3f}% of a core')
    print(f'Mean {statistics.mean(timeline):.6f} ms, p99 {timeline[math.ceil(n*.99)-1]:.6f} ms, max {timeline[-1]:.6f} ms, minimum host slack {min_slack:.6f} ms')
    print(f'Output peak L/R {peak_l:g} {peak_r:g} (linear), clipped frames {clips}')
    print(f'Late {late}, over period {over}, gaps {gap}, invalid {invalid}, dropped {dropped}, block count mismatch {mismatch}, overloads {overloads if overloads is not None else "unmonitored"}')
    return 2 if any((late, over, gap, invalid, dropped, mismatch, clips, overloads)) else 0


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('trace', type=Path)
    parser.add_argument('--rate', type=float, help='For separate endurance harness logs without embedded rate')
    opts = parser.parse_args()
    raise SystemExit(summarize(opts.trace, opts.rate))
