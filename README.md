<img align="right" width="96" src="docs/images/icon.png" alt="Contour app icon">

# Contour

A native macOS parametric equalizer for headphones. Start with a measured headphone preset, shape the sound to your taste and compare two tunings while you listen. Contour processes the default stereo output locally through Core Audio.

[**Install Contour**](docs/INSTALL.md) · [User guide](docs/GUIDE.md) · [Download source](https://github.com/haykding/Contour/releases/latest) · [Report an issue](https://github.com/haykding/Contour/issues)

![Contour fitting 20 filters to the Harman 2018 target for the Sennheiser HD 660S2](docs/images/harman.png)

*Auto Flat on the HD 660S2. White shows the original measurement, mint shows the EQ applied by the filters, and yellow predicts the result against the purple target.*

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

## Install from source

Contour targets **macOS 14.4 or newer**. Version 1.0 was tested on Apple silicon with macOS 27.3. The installer builds and signs the app locally. If needed, run `xcode-select --install` first and wait for Apple's tools to finish installing.

```sh
git clone --depth 1 --branch v1.0.0 https://github.com/haykding/Contour.git
cd Contour
./install.sh
open "$HOME/Applications/Contour.app"
```

Live EQ starts off. Choose your headphones before enabling it. Allow system audio access when prompted. Contour stores no audio recordings. Closing the window leaves the utility in the menu bar.

See the [installation manual](docs/INSTALL.md) for the ZIP option, audio requirements, troubleshooting, updates and removal.

## Development

Run `./build.sh` to create a local Contour.app, then `./test.sh` for audio and bundle checks. Run `./qa.sh` in a macOS desktop session for offline UI tests, screenshots, benchmarks and sanitizer checks. The implementation uses SwiftUI, AppKit, Core Audio and Accelerate.

## Credits and licensing

The headphone catalog, measurements and Harman reference come from [AutoEq](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7), including measurements by oratory1990 and other contributors. See the [AutoEq MIT license](Assets/AutoEq-LICENSE.txt) and [catalog notes](docs/GUIDE.md#headphone-presets). The AutoEq license covers the upstream material. No separate license has been granted for Contour's own code.
