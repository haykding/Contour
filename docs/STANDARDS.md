# Contour audio reference tests

Run from the repository root on macOS with Xcode command-line tools and Python 3 with NumPy and SciPy. No DAC or audio playback is required.

```sh
python3 Tools/standards.py
mkdir -p .build/standards
curl -fL https://distfiles.gentoo.org/distfiles/de/ebu-loudness-test-setv05.zip -o .build/standards/ebu.zip
python3 Tools/standards.py --ebu
```

Use the [EBU Loudness Test Set v05](https://tech.ebu.ch/publications/ebu_loudness_test_set) or its Gentoo mirror above. The script pins the [Gentoo Manifest](https://github.com/gentoo/gentoo/blob/master/media-libs/libebur128/Manifest) SHA-512 digest and verifies the archive before extraction. Keep the signals local for technical testing only. No audio is included in the app or reports.

The standalone command checks the reference calculations. The extended command checks those calculations and all 70 WAV files. Both exit with an error on a failed check. Markdown and JSON results are written under Reports/Standards as Core or EBU. Run `CONTOUR_STANDARDS=ebu ./qa.sh` for release testing with the cached archive. The default app QA remains available without Python dependencies.

## What the checks cover

- [IEC 60268-1](https://webstore.iec.ch/en/publication/1204) [Table 2 reference](https://meganorm.ru/Data2/1/4293759/4293759039.pdf) supplies the 31 programme levels. Test the exact base-10 third-octave grid, 30 log midpoints and two clamped outer points. The 0.001 dB limit tests interpolation. Contour chooses to combine this spectrum with K-weighting.
- [ITU-R BS.1770-5](https://www.itu.int/dms_pubrec/itu-r/rec/bs/R-REC-BS.1770-5-202311-I!!PDF-E.pdf) Tables 1 and 2 supply ten independent 48 kHz coefficients. Compare the production filter and transformed reference weights at 100 Hz, 1 kHz and 10 kHz at five rates from 32 to 192 kHz. The other rates test Contour's prewarping choices. The coefficient and transformed response tolerances are internal regression limits.
- [EBU Tech 3341](https://tech.ebu.ch/docs/tech/tech3341.pdf) sequences 1–8 exercise level and gating, 9–14 exercise timed windows and maxima, and 15–23 exercise the production 8× detector including its delayed tail. Use ±0.1 LU for loudness and −0.4 to +0.2 dB for peak. The supplementary sine and mono calibration signals use an internal ±0.1 LU check against their nominal levels.
- [EBU Tech 3342](https://tech.ebu.ch/docs/tech/tech3342.pdf) supplies six loudness range checks at ±1 LU. Two programme clips also serve as integrated loudness checks.

## Interpretation

The native probe uses Contour's K filters, stereo rolling meter and true peak detector. The live meter is sampled after complete three-second windows at its 100 ms cadence for sequences 1, 2 and 9. The separate file analyzer accumulates power in 10 ms blocks. It evaluates momentary and short-term maxima at 10 ms resolution. Integrated loudness uses 400 ms blocks with 100 ms hops, an absolute −70 LUFS gate and a second gate 10 LU below the first gated mean. Loudness range uses three-second windows, a −20 LU relative gate and the 10th and 95th percentiles.

The offline adapter accounts for mono and 5.0/5.1 files, including surround weighting and LFE exclusion. Contour playback remains stereo. Offline momentary, integrated and range results do not imply a live inspector. The peak tests exercise detection, separate from limiter behavior. These checks provide regression evidence only. They establish neither formal certification nor acoustic loudness at the ear.
