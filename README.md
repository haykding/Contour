<img align="right" width="96" src="docs/images/icon.png" alt="Contour app icon">

# Contour

**System-wide headphone EQ for macOS.** Choose a headphone preset, adjust the response directly on the graph and compare two tunings at matched loudness. Contour processes the default stereo output locally.

[**Download Contour 1.5.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.5.0/Contour-1.5.0-arm64.dmg) · [Installation guide](docs/INSTALL.md) · [User guide](docs/GUIDE.md) · [Releases](https://github.com/haykding/Contour/releases/latest) · [Report an issue](https://github.com/haykding/Contour/issues)

macOS 14.4 or later · No Terminal required

Open the DMG and drag **Contour** to **Applications**. If upgrading, quit Contour first.

<img align="right" width="205" src="docs/images/dmg-warning.png" alt="Contour-1.5.0-arm64.dmg Not Opened alert with Done below Move to Trash">

### If macOS says “DMG Not Opened”

Contour is ad hoc signed and has not been notarized by Apple. macOS may block the disk image before you can see the installer.

1. Click **Done**. If you trust this download, open **System Settings → Privacy & Security**.
2. Scroll to **Security**, find **Contour-1.5.0-arm64.dmg** and click **Open Anyway**. Confirm when prompted.
3. Drag **Contour** into **Applications**, eject the disk image and open the app from Applications. If the same verification alert appears for **Contour.app**, repeat the steps for the app.

**Stop if macOS reports malware or a damaged file.** [Apple’s guidance](https://support.apple.com/en-us/102445)

<br clear="right">

## Tune your headphones

![Contour 1.5.0 showing the five Personal EQ handles and their matching gain, frequency and Q controls](docs/images/personal-curves.png)

1. **Find your headphones.** Press **⇧⌘H** to search 8,850 offline presets across 660 brands. The waveform icon marks the 6,814 presets with measurements.
2. **Choose your sound.** For a measured preset, open **Calibrate** to preview a target and fit up to 20 filters. **Apply fit** keeps your Personal EQ settings. The dashed purple curve is the target. Yellow shows the predicted response, which can vary with headphone fit and pads.
3. **Adjust by ear.** In **Personal EQ → Edit curves**, drag a letter vertically for gain or horizontally for frequency. Hold **Shift** to lock frequency or **Option** to adjust Q in Five bands. Press **Esc** to cancel a drag.
4. **Listen.** Enable **Live EQ** and allow system audio access. Hover over a band and hold **I** to hear its frequency range. Release to hear the full mix. Right-click a handle for precise edits or a four-second preview.

[Personal EQ controls](docs/GUIDE.md#personal-eq-20) · [Keyboard shortcuts](docs/GUIDE.md#keyboard-shortcuts) · [Headphone library](docs/GUIDE.md#headphone-presets)

## Compare and refine

| Compare measurements | Design a target |
| --- | --- |
| ![Four HD 660S2 measurement sources overlaid in Auto Flat](docs/images/calibration-sources.png) | ![Custom target with editable frequency and gain points](docs/images/calibration-design.png) |

- **[Auto Flat](docs/GUIDE.md#calibrate--auto-flat-20)** lets you set the correction range, smoothing, strength and boost or cut limits. Compare the predicted error before and after fitting.
- **[A/B and matched bypass](docs/GUIDE.md#compare-two-tunings)** let you compare two tunings or check the original sound. Turn on **Match A/B** to reduce loudness differences.
- **[Parametric EQ](docs/GUIDE.md#tuning)** supports up to 32 filters and separate left and right adjustments. Use **Layers** to show individual filters, the spectrum and stereo meters.
- **[Output protection](docs/GUIDE.md#output-protection)** includes automatic preamp, adjustable headroom and an optional 8× true-peak limiter.
- **[macOS controls](docs/GUIDE.md#macos-controls)** include menu bar access, automatic presets per output, launch at login and Equalizer APO or AutoEq preset exchange.

## Install on macOS

[Install with Finder](docs/INSTALL.md#install-with-finder) or [update an existing installation](docs/INSTALL.md#update-or-remove). Quit Contour before replacing an older copy. In 1.5.0, choose **Contour → Check for Updates…** for manual checks. Automatic checks and downloads are optional.

[Buy me a coffee](https://buymeacoffee.com/haykding)

## Development

The first build fetches checksum-pinned [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0). See [update packaging](docs/UPDATES.md) for signed builds.

Run `./build.sh` to create a local Contour.app, then `./test.sh` for audio and bundle checks. Run `./qa.sh` in a macOS desktop session for offline UI tests, screenshots, benchmarks and sanitizer checks. See [audio reference tests](docs/STANDARDS.md) for the optional IEC, ITU and EBU suite. The implementation uses SwiftUI, AppKit, Core Audio and Accelerate.

For additional offline checks, run `Tools/check-render.sh` for render stress tests and benchmarks or `python3 Tools/check-true-peak.py` for an independent 32× peak check with NumPy and SciPy.

### Package a disk image

After building, use a Python environment with `dmgbuild==2.0.0` installed. These commands package the local app for its build architecture.

```sh
mkdir -p .build/release
swift Tools/InstallerArt.swift
dmgbuild -s Tools/dmg.py "Contour 1.5.0" ".build/release/Contour-1.5.0-$(uname -m).dmg"
```

## Credits and licensing

The headphone catalog, measurements and Harman reference come from [AutoEq](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7), including measurements by oratory1990 and other contributors. See the [AutoEq MIT license](Assets/AutoEq-LICENSE.txt) and [catalog notes](docs/GUIDE.md#headphone-presets). The AutoEq license covers the upstream material. No separate license has been granted for Contour's own code.
