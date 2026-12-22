# Install Contour on macOS

[**Download Contour 1.5.0 for Apple silicon**](https://github.com/haykding/Contour/releases/download/v1.5.0/Contour-1.5.0-arm64.dmg) · macOS 14.4 or later · No Terminal or Xcode required

Check **Apple menu → About This Mac** for an Apple M-series chip. The DMG runs on Apple silicon only. Contour was tested on macOS 27.3. Earlier versions and Intel source builds are unverified.

## Install with Finder

If upgrading, turn off Live EQ and quit Contour from the menu bar. Open `Contour-1.5.0-arm64.dmg` from Downloads. If the installer opens, skip to [Copy Contour to Applications](#copy-contour-to-applications).

## First launch alerts

<img align="right" width="205" src="images/dmg-warning.png" alt="Contour-1.5.0-arm64.dmg Not Opened alert with Done below Move to Trash">

**“Contour-1.5.0-arm64.dmg” Not Opened**

Contour is ad hoc signed and has not been notarized by Apple. macOS may block the disk image before you can see the installer.

1. Click **Done**. If you trust this download, open **System Settings → Privacy & Security**.
2. Scroll to **Security**, find **Contour-1.5.0-arm64.dmg** and click **Open Anyway**. Confirm when prompted.
3. If the disk image stays closed, open it again from Downloads. If **Open Anyway** is missing, retry opening the file and check Privacy & Security again.

**Stop if macOS reports malware or a damaged file.** [Apple’s guidance](https://support.apple.com/en-us/102445)

<br clear="right">

Apple’s example below shows where to find **Open Anyway**. The blocked item on your Mac should be the Contour disk image or app.

<img width="570" alt="Privacy and Security with the Open Anyway button highlighted" src="https://cdsassets.apple.com/live/7WUAS350/images/macos/sequoia/macos-sequoia-system-settings-privacy-and-security-open-app-anyway.png">

## Copy Contour to Applications

![Contour 1.5.0 disk image with the app, Applications shortcut and First Launch Guide](images/installer.png)

1. Drag **Contour** onto **Applications**. Choose **Replace** if upgrading.
2. Wait for the copy to finish, then eject **Contour 1.5.0** in Finder.
3. Open **Applications** and double-click **Contour**. If macOS shows the same verification warning for the app, follow the [steps above](#first-launch-alerts) for **Contour.app**.

## Listen for the first time

Use a stereo output that supports interleaved 32-bit float audio at 32 kHz or higher.

1. Quit any other system equalizer. Under **System Settings → Sound → Output**, choose the headphones or DAC you want to use. Start at low volume.
2. Open Contour. **Live EQ** starts off. The initial preset is for the Sennheiser HD 660S2. Press **⇧⌘H**, search for your model, select the matching variant and click **Apply preset**.
3. Turn on **Live EQ**. Your player can be paused. Allow system audio access when macOS asks. Contour processes playback locally and saves no recordings.
4. Play music through the default output and look for meter activity. Press **⇧⌘B** to compare with loudness-matched bypass. Turn off **Live EQ** to stop processing.

For optional [output protection](GUIDE.md#output-protection), turn off Live EQ, open **Protection**, choose your headroom and limiter settings, then turn Live EQ back on. The limiter is off by default.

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

Quit Contour from the menu bar before updating. Drag the new version into the same Applications folder as your existing copy and choose **Replace**. Your saved tunings remain on your Mac. If you previously built from source, check `~/Applications` in your home folder to avoid keeping two versions. macOS may request audio permission again.

**Moving to 1.5.0** requires one manual upgrade from versions without the updater. New disk images include an offline **First Launch Guide**. In an updater-enabled build choose **Contour → Check for Updates…** for release notes, **Remind Me Later** or **Skip This Version**. Under **Software Update**, see the last check and opt into automatic checks, then optionally **Download and Install on Quit**. Quit from the menu bar when ready. Turn off Live EQ before restarting. After a network or verification failure keep using your current copy and retry later. Builds showing **View Releases…** need manual upgrades.

To uninstall, turn off **Audio → Launch at Login** if enabled, quit Contour and move the app to the Trash. Your preferences remain on your Mac.

## Optional build from source

Use recent Apple Command Line Tools with Swift and the macOS SDK, or full Xcode. The script installs into your home Applications folder and will stop if the app already exists there. Move any previous copy aside first.

Open **Terminal** with Spotlight. If you already have the tools, skip this step. Otherwise run the following command and finish the [Apple installation dialog](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/) before continuing.

```sh
xcode-select --install
```

Choose one of these methods. You only need to do this once per version.

### With Git

In Terminal, run the following commands in order.

```sh
git clone --depth 1 --branch v1.5.0 https://github.com/haykding/Contour.git
cd Contour
./install.sh
```

### With a ZIP download

1. Open [Contour 1.5.0](https://github.com/haykding/Contour/releases/tag/v1.5.0) and click **Source code (zip)** under Assets.
2. Double-click the ZIP in Finder to extract it if necessary.
3. In Terminal type `cd` followed by a space. Drag the extracted folder into Terminal and press Return.
4. Run `zsh ./install.sh`.

Wait for **Installed** and the app path. The installer leaves a build copy in the source folder. Open the installed copy with this command.

```sh
open "$HOME/Applications/Contour.app"
```

You can also press **⇧⌘G** in Finder and enter `~/Applications`. The installed app includes the headphone library and works offline.

[User guide](GUIDE.md) · [Project home](../README.md)
