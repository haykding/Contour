<p align="center"><img src="Assets/Contour.png" width="108" alt="Contour app icon"></p>

# Contour 1.10.0

**System-wide headphone EQ for macOS.** Start with a preset for your headphones, adjust it by ear, then compare the result at matched loudness. Your tuning follows audio from music players, browsers and other apps.

[**Download Contour 1.10.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.10.0/Contour-1.10.0-arm64.dmg) · [Installation](https://github.com/haykding/Contour/blob/v1.10.0/docs/INSTALL.md) · [Release notes](https://github.com/haykding/Contour/releases/tag/v1.10.0) · [Stable 1.5.0](https://github.com/haykding/Contour/releases/tag/v1.5.0)

Requires macOS 14.4 or later. **1.10.0 is a public preview.** It installs alongside 1.5.0 and uses separate preferences. Quit one copy before opening the other. The app is ad hoc signed and has no Apple notarization.

![Personal EQ in Porcelain, with five controls linked to a response curve](docs/images/1.10/Porcelain-930x870.png)

## Find a sound you like

1. **Choose your headphones.** Search 8,850 offline presets in **Headphones**. During a preview, hold **O** to hear the original signal. Release it to hear the preset again.
2. **Adjust the sound.** Drag a point on the graph or turn its matching dial. Try a little more bass, then adjust the presence band to bring vocals forward or back.
3. **Compare two versions.** Copy A to B, change one setting in B and turn on **Match A/B**. Switch between the two to hear which you prefer at similar loudness.

## What you can do

| Feature | How it helps |
| --- | --- |
| Auto Flat | Choose a target and see how closely your headphones could follow it. Preview the correction before applying it. |
| Personal EQ | Use three or five tone controls to shape the sound without rebuilding the headphone correction. |
| Parametric EQ | Edit frequency, gain and width for up to 32 filters. Hold **I** to listen closely to the selected band. |
| Listening Lab | Hear two tunings and try to identify a hidden sample in a blind ABX test. |
| Audio Analyzer | See which frequencies are active and how closely the left and right channels track each other. |
| Signal path | Select a processing step to inspect its settings. Check levels before and after limiting. |
| Output protection | Automatic preamp lowers gain to leave room for boosts. The true-peak limiter catches peaks between samples. |
| Devices | Recall a different preset when you switch between outputs, such as a USB DAC and Bluetooth headphones. |
| Measurement import | Compare a compatible measurement file with the library curve. Choose explicitly whether to use it for a fit. |
| Hardware export | Preview how a tuning translates to a simpler EQ and save a text copy. Contour never writes to the device. |

## Inside Hybrid Studio

| Personal EQ in Graphite | Auto Flat in Porcelain |
| --- | --- |
| ![Graphite editor with frequency controls](docs/images/1.10/Graphite-930x870.png) | ![Measured, target and predicted curves](docs/images/1.10/Porcelain-Flat-930x870.png) |
| **Blind comparison** | **Parametric EQ** |
| ![Listening Lab with A, B and X](docs/images/1.10/Graphite-Trial-930.png) | ![Filter table and selected band editor](docs/images/1.10/Graphite-Parametric-930x870.png) |

Screenshots use offline examples. The predicted curve estimates the result from a measurement and the selected filters. It cannot measure the fit of your own headphones.

## Before you try it

- **Live EQ** requires macOS system audio access. Audio processing happens locally.
- **Small audio buffers** can miss deadlines under heavy CPU load, including during 96 kHz blind comparisons. Hardware validation is still open. Use [1.5.0](https://github.com/haykding/Contour/releases/tag/v1.5.0) if you prefer the stable release.
- [Read the guide](https://github.com/haykding/Contour/blob/v1.10.0/docs/GUIDE.md) or [report a problem](https://github.com/haykding/Contour/issues). Include the macOS version, output device, sample rate and steps to reproduce it.

## Build from source

The main branch keeps the stable source. To build the preview, use the [1.10.0 source](https://github.com/haykding/Contour/tree/v1.10.0) on macOS with Swift and the Command Line Tools. Run `zsh build.sh` to create `Contour 1.10.0.app`, then `zsh test.sh` for DSP and packaging checks. The first build fetches checksum-pinned [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0). The preview has no automatic update feed.

Run `zsh qa.sh` in a macOS desktop session for offline regression and UI checks. See [audio reference tests](https://github.com/haykding/Contour/blob/v1.10.0/docs/STANDARDS.md) for the optional standards suite.

## Credits and licensing

The headphone catalog, measurements and Harman reference come from [AutoEq](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7), including measurements by oratory1990 and other contributors. See the [AutoEq MIT license](Assets/AutoEq-LICENSE.txt) and [catalog notes](https://github.com/haykding/Contour/blob/v1.10.0/docs/GUIDE.md#headphone-presets). The AutoEq license covers the upstream material. No separate license has been granted for Contour's own code.
