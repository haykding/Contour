"""Build a test-only alternative to the production callback. No audio devices opened."""
from pathlib import Path
import subprocess
import sys
from decimal import Decimal, getcontext

root = Path(__file__).resolve().parents[1]
build = root / ".build" / "biquads"
build.mkdir(parents=True, exist_ok=True)
source = (root / "Audio.mm").read_text()
start = source.index("static OSStatus render(")
callback = source[start:source.index("#ifdef CONTOUR_QA", start)]
for old, new in [
    ("static OSStatus render(", "static OSStatus appleRender("),
    ("    float high=0;", """    apple.process(static_cast<const float*>(src.mData),src.mDataByteSize/8,current.gain);
    float high=0;"""),
    ("const auto filtered=current.run(l,r,wet ? &eq:nullptr);",
     "const auto filtered=simd_double2{apple.out[0][i/2],apple.out[1][i/2]}; eq=filtered;"),
]:
    if callback.count(old) != 1:
        raise RuntimeError("Audio callback changed. Review the benchmark adapter.")
    callback = callback.replace(old, new)
(build / "AppleRender.inc").write_text(callback)
binary = build / "compare-biquads"
subprocess.run(["clang++","-std=c++17","-O2","-fobjc-arc","-iquote",str(build),
                "Tools/BiquadComparison.mm","-framework","CoreAudio","-framework","Foundation",
                "-framework","Accelerate","-o",str(binary)],cwd=root,check=True)
args = sys.argv[1:]
if args not in ([], ["--precise"]):
    raise SystemExit("Usage: python3 Tools/compare-biquads.py [--precise]")
subprocess.run([str(binary), *args], cwd=root, check=True)

# Direct form I with 60 decimal digits. Use the exact stored coefficients
# and preamplified inputs so we measure filtering error alone.
getcontext().prec = 60
for rate in ((44100,) if args else (44100,48000,96000,192000)):
    lines = (build / f"{rate}.hex").read_text().splitlines()
    def decode(line):
        return [Decimal.from_float(float.fromhex(x)) for x in line.split()]
    coeff = [decode(line) for line in lines[:20]]
    state = [(Decimal(0),)*4 for _ in coeff]
    errors = [[], []]
    for line in lines[20:]:
        x, contour, apple = decode(line)
        for i, (b0,b1,b2,a1,a2) in enumerate(coeff):
            x1,x2,y1,y2 = state[i]
            y = b0*x+b1*x1+b2*x2-a1*y1-a2*y2
            state[i] = (x,x1,y,y1)
            x = y
        errors[0].append(float(abs(x-contour)))
        errors[1].append(float(abs(x-apple)))
    for name, samples in zip(("Contour","vDSP"),errors):
        rms = (sum(e*e for e in samples)/len(samples))**0.5
        print(f"{rate} {name} impulse vs decimal peak {max(samples):.5g} RMS {rms:.5g}")
        assert len(samples)==8192 and max(samples)<1e-7
