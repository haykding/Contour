<img align="right" width="96" src="docs/images/icon.png" alt="Contour app icon">

# Contour

**Contour is a system-wide parametric headphone equalizer for macOS.** Choose your headphones, fit a target curve with Auto Flat and fine-tune the bass, mids and treble. Switch between two tunings with A/B or compare against the original with loudness-matched bypass. Contour processes the default stereo output locally through Core Audio.

[**Download Contour 1.1.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.1.0/Contour-1.1.0-arm64.dmg) · [Installation guide](docs/INSTALL.md) · [User guide](docs/GUIDE.md) · [Releases](https://github.com/haykding/Contour/releases/latest) · [Report an issue](https://github.com/haykding/Contour/issues)

[Buy me a coffee](https://buymeacoffee.com/haykding)

![Contour fitting 20 filters to the Harman 2018 target for the Sennheiser HD 660S2](docs/images/harman.png)

*Auto Flat on the HD 660S2. White shows the original measurement, mint shows the EQ applied by the filters, and yellow predicts the result against the purple target.*

## New in Contour 1.1

- **Output protection.** Set extra headroom for Auto preamp and enable a stereo lookahead limiter. Choose sample detection or **8× true peak** to catch peaks between samples. Check gain reduction, clipped frames and session peak in the [Protection panel](docs/GUIDE.md#output-protection).
- **Live EQ starts while music is paused.** Switch it off and back on without starting your player first. The audio engine now passes tuning changes to the render callback without locks.
- **Headphone browser.** Search and scroll through the catalog without the table layout warning seen in earlier builds.

The limiter starts off. To try it, leave Live EQ off, open **Protection** at the bottom of the window, enable the limiter and select **True Peak 8×**. Then turn on Live EQ.

## Find your headphones

Press **⇧⌘H** and search by model. The offline library includes **8,850 presets across 660 brands**. Different measurement sources and headphone variants appear separately. The waveform icon identifies the 6,814 presets that include a measured response for Auto Flat.

![Headphone browser showing three Sony WH-1000XM5 measurement sources](docs/images/headphones.png)

## Shape the sound

- **Auto Flat** fits up to 20 filters to Flat, Harman 2018, Neutral, Warm or a custom target. Adjust the correction range, smoothing, strength and boost or cut limits.
- **Parametric EQ** supports up to 32 bands with independent channel selection. Drag the filter handles or enter frequency, gain and Q. Add bass, midrange and treble adjustments separately.
- **Listen and compare** with A/B slots and real-time LUFS-based matched bypass. Use the spectrum analyzer, hover readout and filter solo to investigate a specific frequency.
- **Keep your setup** with per-output presets, menu bar controls, optional global shortcuts and launch at login. Exchange presets in Equalizer APO and AutoEq text formats.

| Individual filter shapes | Advanced Auto Flat |
| --- | --- |
| ![Ten parametric filters and the measured response](docs/images/default.png) | ![Natural mode correcting bass more strongly than treble](docs/images/advanced.png) |

The predicted curve uses a reference measurement. Your fit, ear pads and individual headphones can change what you hear. Harman 2018, Neutral and Warm use an over-ear reference even when you select an in-ear model.

## Install on macOS

[**Download Contour 1.1.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.1.0/Contour-1.1.0-arm64.dmg) · macOS 14.4 or later

Open the DMG, drag **Contour** to **Applications**, then eject the disk and open Contour from Applications. The app and DMG are ad hoc signed and have not been notarized by Apple. Read the [first-launch instructions](docs/INSTALL.md#install-with-finder) if macOS cannot verify the developer.

![Drag Contour to Applications](docs/images/installer.png)

Live EQ starts off. Choose your headphones before enabling it. Allow system audio access when prompted. Closing the window leaves the utility in the menu bar.

See the [installation manual](docs/INSTALL.md) for audio requirements, troubleshooting, source builds and removal.

## Development

Run `./build.sh` to create a local Contour.app, then `./test.sh` for audio and bundle checks. Run `./qa.sh` in a macOS desktop session for offline UI tests, screenshots, benchmarks and sanitizer checks. The implementation uses SwiftUI, AppKit, Core Audio and Accelerate.

For additional offline checks, run `Tools/check-render.sh` for render stress tests and benchmarks or `python3 Tools/check-true-peak.py` for an independent 32× peak check with NumPy and SciPy.

### Package a disk image

After building, use a Python environment with `dmgbuild==2.0.0` installed. These commands package the local app for its build architecture.

```sh
mkdir -p .build/release
swift Tools/InstallerArt.swift
dmgbuild -s Tools/dmg.py "Contour 1.1.0" ".build/release/Contour-1.1.0-$(uname -m).dmg"
```

## Credits and licensing

The headphone catalog, measurements and Harman reference come from [AutoEq](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7), including measurements by oratory1990 and other contributors. See the [AutoEq MIT license](Assets/AutoEq-LICENSE.txt) and [catalog notes](docs/GUIDE.md#headphone-presets). The AutoEq license covers the upstream material. No separate license has been granted for Contour's own code.
