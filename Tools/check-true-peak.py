"""Offline 32x Kaiser FIR cross-check. Requires NumPy and SciPy."""
from pathlib import Path
import subprocess
import numpy as np
from scipy.signal import firwin, resample_poly

root = Path(__file__).resolve().parents[1]
binary = root / ".build" / "true-peak-check"
binary.parent.mkdir(exist_ok=True)
subprocess.run(["clang++", "-O2", "-std=c++17", "-fobjc-arc", "Tools/TruePeakCheck.mm",
                "-framework", "Foundation", "-framework", "CoreAudio", "-framework",
                "Accelerate", "-o", str(binary)], cwd=root, check=True)
kernel = firwin(4097, 1/32, window=("kaiser", 9))


def measure(x):
    reconstructed = resample_poly(x.astype("d"), 32, 1, window=kernel)
    return 20*np.log10(np.max(np.abs(reconstructed)))


def check(name, signal, mode="true"):
    x = np.pad(signal, (400, 400))
    stereo = np.column_stack((x, -0.3*x)).astype("f")
    p = subprocess.run([str(binary), mode], input=stereo.tobytes(), capture_output=True, check=True)
    out = np.frombuffer(p.stdout, dtype="f").reshape(-1, 2)
    assert out.shape == stereo.shape and np.isfinite(out).all()
    assert np.max(np.abs(out[:, 1]+0.3*out[:, 0])) < 1e-6
    result = measure(out[:, 0])
    print(f"{name:18} {mode:6} 32x output {result:7.3f} dBTP  8x meter {p.stderr.decode()}")
    if mode == "sample":
        assert result > 1.5
    else:
        assert -1.8 < result <= -1.0
        assert abs(float(p.stderr)-result) < 0.3


t = np.arange(8192)
window = np.minimum(1, np.minimum(t, t[::-1])/512)
quarter = window*0.85*np.sign(np.sin(np.pi/2*t+0.7))
check("quarter rate", quarter, "sample")
check("quarter rate", quarter)
for freq in (0.01, 0.123, 0.321, 0.4, 0.44, 0.45, 0.46, 0.47, 0.48, 0.49):
    check(f"tone {freq} Fs", 1.5*window*np.sin(t*freq*2*np.pi+0.6))
rng = np.random.default_rng(8)
for i in range(3):
    check(f"noise {i+1}", rng.uniform(-1.5, 1.5, len(t)))
check("square", np.sign(np.sin(t/40)))
check("spikes", np.where(t%501 < 3, 3., 0.))
