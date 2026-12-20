# Install Contour on macOS

Contour 1.0 is a source release. The installer builds a native app on your Mac, checks the audio engine and copies the app into **Applications** inside your home folder. It uses a local ad hoc signature. There is no notarized app download for this release.

## What you need

- macOS 14.4 or newer. The release was tested on Apple silicon running macOS 27.3. Earlier systems and Intel Macs have not been tested.
- Recent Apple Command Line Tools with Swift and the macOS SDK. Full Xcode also works.
- A stereo output for live playback. Contour expects interleaved 32-bit float stereo at 32 kHz or higher.

## 1. Set up Apple's tools

Open **Terminal** with Spotlight. If you already have the tools, skip this step. Otherwise run the following command and finish the [Apple installation dialog](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/) before continuing.

```sh
xcode-select --install
```

## 2. Build and install

Choose one of these methods. You only need to do this once per version.

### With Git

In Terminal, run the following commands in order.

```sh
git clone --depth 1 --branch v1.0.0 https://github.com/haykding/Contour.git
cd Contour
./install.sh
```

### With a ZIP download

1. Open [Contour 1.0](https://github.com/haykding/Contour/releases/tag/v1.0.0) and click **Source code (zip)** under Assets.
2. Double-click the ZIP in Finder to extract it if necessary.
3. In Terminal type `cd` followed by a space. Drag the extracted folder into Terminal and press Return.
4. Run `zsh ./install.sh`.

Wait for **Installed** and the app path. The installer leaves a build copy in the source folder. Open the installed copy with this command.

```sh
open "$HOME/Applications/Contour.app"
```

You can also press **⇧⌘G** in Finder and enter `~/Applications`. The installed app includes the headphone library and works offline.

## 3. Listen for the first time

1. Quit any other system equalizer. Under **System Settings → Sound → Output**, choose the headphones or DAC you want to use. Start at low volume.
2. Open Contour. **Live EQ** starts off. The initial preset is for the Sennheiser HD 660S2. Press **⇧⌘H**, search for your model, select the matching variant and click **Apply preset**.
3. Turn on **Live EQ**. Allow system audio access when macOS asks. Contour processes playback locally and saves no recordings.
4. Play music through the default output and look for meter activity. Press **⇧⌘B** to compare with loudness-matched bypass. Turn off **Live EQ** to stop processing.

Closing the editor keeps the menu bar utility running. Click its sliders icon and choose **Show Contour** to return or **Quit Contour** to exit.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Compiler or SDK error | Check `swiftc --version` and `xcrun --show-sdk-path`. Install available Command Line Tools updates in System Settings → General → Software Update. |
| No audio permission | Check System Settings → Privacy & Security → Screen & System Audio Recording. Allow Contour, quit and reopen it. The wording varies by macOS version. |
| No meter movement | Confirm that the player uses the default stereo output. Check the sample rate and channel count in Audio MIDI Setup. Re-enable Live EQ after changing devices. |
| Distortion or dropouts | Turn off Live EQ. Reduce the preamp or enable automatic preamp before trying again. |
| Auto Flat unavailable | Choose a preset marked with a waveform in the headphone library. Only these entries include a measured response. |

## Update or remove

Quit Contour from the menu bar first. To update, move the installed app aside and follow the installation steps from a fresh source folder. The installer refuses to replace an existing copy. macOS may ask for permission again after rebuilding.

To uninstall, turn off **Audio → Launch at Login** if enabled, quit Contour and move `~/Applications/Contour.app` to the Trash. You can remove the source folder separately. Removing the app leaves your local preferences in place.

[User guide](GUIDE.md) · [Project home](../README.md)
