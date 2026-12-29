<p align="center"><img src="Assets/Contour.png" width="108" alt="Contour app icon"></p>

# Contour 1.11.0 Studio Edition

**System-wide headphone EQ for macOS.** Start with a preset for your headphones, adjust it by ear, then compare the result at matched loudness. Your tuning follows audio from music players, browsers and other apps.

[**Download Contour 1.11.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.11.0/Contour-1.11.0-arm64.dmg) · [Installation](https://github.com/haykding/Contour/blob/v1.11.0/docs/INSTALL.md) · [Release notes](https://github.com/haykding/Contour/releases/tag/v1.11.0) · [Stable 1.5.0](https://github.com/haykding/Contour/releases/tag/v1.5.0)

**Public preview for macOS 14.4 or later.** Back up your tunings before upgrading. This preview shares settings with 1.10.0. Stable 1.5.0 uses separate preferences. Quit other copies before starting Live EQ. The download is ad hoc signed and has no Apple notarization.

![Personal EQ with five rotary controls and tone inspector](docs/images/1.11.0/studio.png)

## New in 1.11.0 Studio Edition

**Tune by ear.** In Parametric EQ, choose **Listen on graph** and move horizontally to hear the frequency under the pointer. Click to pin it. Pick Peak or Dip to add a small correction, or choose a broad version for a wider change. Undo removes it.

**Lower your listening level first.** The generator plays real audio. Try a tone or noise, loop a sweep and compare one filter with all enabled filters or bypass. Choose the left ear, right ear or both. Press Escape to stop.

| Listen on graph | Generator and filter controls |
| --- | --- |
| ![Pinned frequency on the light EQ graph](docs/images/1.11.0/listen.png) | ![Graphite EQ editor and generator](docs/images/1.11.0/generator.png) |

**Choose which apps use EQ.** In **Devices → EQ by app**, select **Skip EQ** for a call or music app. Contour remembers the choice after the app closes. Select **Use EQ** to clear it. Restart Live EQ when prompted. **Skipped apps also bypass limiter protection.**

![Per-app choices for music, calls and browsers](docs/images/1.11.0/apps.png)

**See how the sound changes over time.** Open Audio Analyzer with **⌘2**. Split shows frequencies and stereo balance together. Spectrogram shows when a frequency appears. Waterfall shows how long it lasts.

| Split | Waterfall |
| --- | --- |
| ![Spectrum history and stereo field](docs/images/1.11.0/split.png) | ![Frequency peaks over time](docs/images/1.11.0/waterfall.png) |

**Compare without losing your edits.** Click **Matched bypass** to switch between tuned and original sound. Hold it for a quick check and release to return. Your headphone preview stays in place.

**Shape the sound from one editor.** Hybrid Studio replaces Classic. Personal EQ puts Tilt, Pivot, Contrast and three crossfeed controls beside the graph. Adjust the overall brightness or blend a little sound between ears while keeping the curve visible.

![Graphite Personal EQ with six tone and crossfeed controls](docs/images/1.11.0/tone.png)

Screenshots show native offline examples. Analyzer levels use test signals.

## Find a sound you like

1. **Choose your headphones.** Search 8,850 offline presets in **Headphones**. During a preview, hold **Matched bypass** to hear the original signal. Release it to hear the preset again.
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

## Before you try it

- **Live EQ** requires macOS system audio access. Audio processing happens locally.
- **64-frame audio buffers** can miss deadlines under heavy CPU load, including during 96 kHz blind comparisons. Hardware validation is still open. Use [1.5.0](https://github.com/haykding/Contour/releases/tag/v1.5.0) if you prefer the stable release.
- [Read the guide](https://github.com/haykding/Contour/blob/v1.11.0/docs/GUIDE.md) or [report a problem](https://github.com/haykding/Contour/issues). Include the macOS version, output device, sample rate and steps to reproduce it.

## Build from source

The main branch keeps the stable source. To build the preview, use the [1.11.0 source](https://github.com/haykding/Contour/tree/v1.11.0) on macOS with Swift and the Command Line Tools. Run `zsh build.sh` to create `Contour 1.11.0.app`, then `zsh test.sh` for DSP and packaging checks. The first build fetches checksum-pinned [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0). The preview has no automatic update feed.

Run `zsh qa.sh` in a macOS desktop session for offline regression and UI checks. See [audio reference tests](https://github.com/haykding/Contour/blob/v1.11.0/docs/STANDARDS.md) for the optional standards suite.

## Credits and licensing

The headphone catalog, measurements and Harman reference come from [AutoEq](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7), including measurements by oratory1990 and other contributors. See the [AutoEq MIT license](Assets/AutoEq-LICENSE.txt) and [catalog notes](https://github.com/haykding/Contour/blob/v1.11.0/docs/GUIDE.md#headphone-presets). The AutoEq license covers the upstream material. No separate license has been granted for Contour's own code.
