# Packaging Contour updates

Use a fresh, isolated checkout on Apple silicon. The build scripts write Contour.app in that checkout. Keep the bundle ID stable, increment CFBundleVersion on every release and keep the version ahead of all distributed builds. Version 1.5.0 reserves build 7, leaving 6 for 1.4. Check the actual release sequence before signing.

## Development

Run `./build.sh && ./test.sh && ./qa.sh`. The first build fetches [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0), checks the pinned SHA-256 and verifies the framework. The SDK is cached in .build. Unconfigured builds offer **View Releases…** and never start the updater. Configured builds start with scheduling and downloads off. The standard Sparkle UI supplies release notes, skip and reminder actions. Checking automatically and downloading for installation on quit are independent opt-ins. Turning checks off clears the download preference. Live EQ vetoes relaunch.

Run `python3 Tools/test-updates.py` after building 1.5.0. This uses a temporary key, random preferences domain, local HTTP server and disposable build 6 probe. Sparkle installs build 7 over the probe on quit. The test checks settings bytes, error paths, code signatures and DSP. The probe simulates the Live EQ flag. It does not test audio hardware, Gatekeeper, internet hosting or the actual older editor.

## Configure a distribution build

1. Secure a stable HTTPS endpoint ending in /appcast.xml under project control. Serve the exact XML bytes without rewriting. Keep the previous verified feed available for rollback. The assets use versioned GitHub Releases URLs. Avoid prereleases on this feed.
2. Follow [Sparkle signing guidance](https://sparkle-project.org/documentation/). Provision one production Ed25519 key in Keychain with `.build/Sparkle-2.11.0/bin/generate_keys --account Contour` on the signing machine after running `zsh Tools/sparkle.sh`. Back up the key securely outside the checkout. Use the same account for future releases. For isolated automation, CONTOUR_KEY_FILE may point to a restricted Sparkle private key file outside the repository. Never use fixture keys for distribution.
3. Set CONTOUR_FEED to the confirmed HTTPS endpoint. For Keychain builds run the following in the same shell.

```sh
export CONTOUR_PUBLIC_KEY="$(.build/Sparkle-2.11.0/bin/generate_keys --account Contour -p)"
./build.sh && ./test.sh && ./qa.sh
python3 Tools/test-updates.py
```

4. The build script uses ad hoc signing. Before public rollout evaluate Developer ID Application signing with hardened runtime, nested Sparkle helpers and timestamping per [Sparkle’s distribution guide](https://sparkle-project.org/documentation/). For notarized delivery, submit the signed app to Apple, staple and validate it, then package the final app and sign, notarize and staple the DMG. Verify both with Gatekeeper on a clean Mac. Apple credentials, a valid identity and a signing pipeline are external requirements. Ed25519 signing alone does not establish Apple trust.
5. Follow [DMG packaging](../README.md#package-a-disk-image) and inspect the read-only image. Confirm the guide, Applications shortcut and app signature. Use [.github/RELEASE_TEMPLATE.md](../.github/RELEASE_TEMPLATE.md), replace VERSION and supply actual hashes, signing status, known issues and changes. Prepare a short self-contained notes.html with the same changes for Sparkle.

## Verify before publishing

Run `zsh Tools/update.zsh prepare` on the final app. It creates the ZIP and detached signature in .build/updates/VERSION and checks the embedded public key. Run `zsh Tools/update.zsh stage notes.html` to preview a signed HTTPS appcast under unverified. Never deploy this preview. Start with a fresh output directory for a changed artifact.

After release approval, upload the exact ZIP and DMG to the versioned GitHub release. Check that the public URLs work and verify the DMG hash. Run `zsh Tools/update.zsh verify notes.html` to download the public ZIP over HTTPS, compare bytes and verify its signature before generating and verifying the signed feed with embedded notes. Only deploy the resulting verified/appcast.xml to the configured URL, as a separate approved action. Re-download the feed and compare bytes, then check from a previous build. These scripts never upload files.

Before rollout, test browser download, Finder copy, first launch and system audio permission on a clean Mac. Exercise manual checks, reminder, skip, automatic checks, failed downloads and a voluntary restart during a controlled listening session. Compare presets, calibration, A/B slots, device assignments, volume and mute before and after. Keep older downloads available for the [manual upgrade](INSTALL.md#update-or-remove).
