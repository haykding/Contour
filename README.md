<img align="right" width="96" src="docs/images/icon.png" alt="Contour app icon">

# Contour

**Contour is a system-wide parametric headphone equalizer for macOS.** Choose your headphones, fit a target curve with Auto Flat and fine-tune the bass, mids and treble. Switch between two tunings with A/B or compare against the original with loudness-matched bypass. Contour processes the default stereo output locally through Core Audio.

[**Download Contour 1.5.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.5.0/Contour-1.5.0-arm64.dmg) · [Installation guide](docs/INSTALL.md) · [User guide](docs/GUIDE.md) · [Releases](https://github.com/haykding/Contour/releases/latest) · [Report an issue](https://github.com/haykding/Contour/issues)

**Install with Finder** · On Apple silicon with macOS 14.4 or later, open the DMG, drag Contour to Applications, eject the disk image and open Contour from Applications. Turn on Live EQ and allow system audio access.

The current download is locally signed and unnotarized. Only for a trusted download with an unverified developer alert, choose Done, then **System Settings → Privacy & Security → Open Anyway**. Stop if macOS reports damage or malware. [See example alerts](docs/INSTALL.md#first-launch-alerts).

[Buy me a coffee](https://buymeacoffee.com/haykding)

![Contour with the Warm target, five Personal EQ bands and stereo meters](docs/images/stereo-meters.png)

*The dashed purple line shows the Warm target for the HD 660S2. The yellow line predicts the response after Auto Flat and Personal EQ. The spectrum and stereo meters use simulated audio.*

## New in Contour 1.5.0

This release combines the 1.4 listening tools with the 1.5 installer and software updates.

- **Frequency Inspect.** With Live EQ on, hover over a Personal EQ band or select a parametric filter and hold **I**. Release to hear the full mix again.
- **[Edit curves](docs/GUIDE.md#personal-eq-20).** Drag a letter to change gain and frequency. Shift locks frequency. In Five bands, Option-drag vertically for Q. Press Escape to cancel a drag.
- **Band controls.** Right-click a handle to audition it for four seconds, enter precise values, reset or disable it. Open **Help → Keyboard Shortcuts** with **⌘/**.
- **[Software updates](docs/INSTALL.md#update-or-remove).** Upgrade once using the DMG. The First Launch Guide is inside. Check for signed updates from the Contour menu or opt into checks and downloads for installation on quit.

## Contour 1.3.1 features

- **Interactive graph.** Click a curve name to toggle it. Option-click to isolate it and repeat to restore the previous view. Target and Predicted start visible alongside stereo meters.
- **Layers and preamp.** Open Layers for spectrum, meters and filter controls. Click the preamp value to inspect gain and headroom.
- **Inline Personal EQ.** Adjust tone while keeping the graph visible. Collapse Parametric EQ when you only need the tone controls.
- **Auto Flat.** Open Advanced for boost and cut limits. Refit highlights when changes need a new fit.

## Contour 1.3 features

- **[Stereo meters](docs/GUIDE.md#stereo-level-meters)**. Use the meters to see left and right RMS, sample peaks and 8× true peaks. Check levels before or after limiting and click the meters to clear overload warnings.
- **[Personal EQ 2.0](docs/GUIDE.md#personal-eq-20)**. Choose three simple controls or five adjustable bands from sub-bass to air. Each layout remembers its settings independently of the headphone correction.
- **[Match A/B](docs/GUIDE.md#compare-two-tunings)**. Turn down the louder tuning automatically to compare tone at a similar listening level. Switch slots with **⇧⌘X**.
- **[Audio reference tests](docs/STANDARDS.md)**. Run the optional offline checks for IEC programme weighting, ITU loudness and true peak, and EBU reference signals.

## Headphone calibration and comparison

### Auto Flat 2.0

Pick a measured headphone preset with **⇧⌘H**, then click **Calibrate**. Preview a fit without interrupting playback. **Apply fit** replaces the numbered filters and enables automatic preamp while preserving your personal tone settings. Existing calibrations stay as saved until you apply a new fit.

- **Fixture references.** Contour uses nine AutoEq reference shapes to account for differences between measurement setups. Start with the selected source’s reference, or give it a Neutral or Warm tilt.
- **Source comparison.** Overlay measurements of the same model. Hover to compare measured, target and predicted levels and see how much correction applies at each frequency.
- **Optional consensus.** Combine closely matching sources that share a specific measurement rig and reference. Check the model revision, pads or tips before including a source. You can still compare incompatible sources visually.
- **Adaptive smoothing.** Smooth more broadly in the treble and where measurements disagree. Use manual smoothing for finer control.
- **Narrow dip protection.** Reduce boosts into deep, narrow dips. White ticks show where protection intervenes.
- **Reliability weighting.** Ease back on correction in less certain frequency regions. The estimate uses frequency and agreement between comparable measurements.
- **Filter budget and Smart stop.** Choose a maximum of 2–20 filters. Smart stop skips another peak filter when it would improve the fit by less than 0.02 dB RMS.
- **Target designer.** Drag points, double-click to add one, or type exact Hz and dB values. Edit 2–32 points with undo and redo.
- **Deviation report.** Compare predicted error before and after fitting, both overall and by frequency region. See the effect of personal tone separately.

### Fixed loudness matching

**Matched bypass** now defaults to a fixed offset calculated from the IEC 60268-1 programme spectrum, K-weighting, your stereo filters and preamp. The gain stays steady as the music changes. Contour plays no reference noise. The offset estimates a match, so individual recordings may still differ in perceived loudness.

Prefer the previous behavior? Choose **Audio → Bypass matching → Adaptive · Short-term LUFS**. Contour remembers your choice. Both modes only attenuate the bypass signal. A and B retain their own preamp settings.

| Compare measurement sources | Design a personal target |
| --- | --- |
| ![Four HD 660S2 measurement sources](docs/images/calibration-sources.png) | ![Editable target with frequency and gain controls](docs/images/calibration-design.png) |

[Explore calibration controls and examples](docs/GUIDE.md#calibrate--auto-flat-20)

## Output protection and playback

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
- **Listen and compare** with A/B slots and matched bypass using a fixed IEC 60268-1 programme reference or adaptive short-term LUFS. Use the spectrum analyzer, hover readout and filter solo to investigate a specific frequency.
- **Keep your setup** with per-output presets, menu bar controls, optional global shortcuts and launch at login. Exchange presets in Equalizer APO and AutoEq text formats.

| Individual filter shapes | Advanced Auto Flat |
| --- | --- |
| ![Ten parametric filters and the measured response](docs/images/default.png) | ![Natural mode correcting bass more strongly than treble](docs/images/advanced.png) |

The predicted curve uses a reference measurement. Your fit, ear pads and individual headphones can change what you hear. The original Auto Flat workflow uses an over-ear reference for Harman 2018, Neutral and Warm. Choose **Calibrate** to use the selected source’s reference.

## Install on macOS

[**Download Contour 1.5.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.5.0/Contour-1.5.0-arm64.dmg) · macOS 14.4 or later

Open the DMG, drag **Contour** to **Applications**, then eject the disk and open Contour from Applications. The app and DMG are ad hoc signed and have not been notarized by Apple. Read the [first-launch instructions](docs/INSTALL.md#install-with-finder) if macOS cannot verify the developer.

![Drag Contour to Applications](docs/images/installer.png)

Live EQ starts off. Choose your headphones before enabling it. Allow system audio access when prompted. Closing the window leaves the utility in the menu bar.

See the [installation manual](docs/INSTALL.md) for audio requirements, troubleshooting, source builds and removal.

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
