# Preset storage integration

Contour 1.5.1 keeps the existing UserDefaults domain, keys and JSON formats. There is no migration. `saved` holds UTF-8 JSON data for an array of profiles. `outputPresets` holds a JSON object keyed by output UID, with a device label and profile snapshot per entry. Working edits, A/B slots, calibration preferences and audio settings keep their existing keys.

## Adding features

- Route collection changes through `Model.storeProfiles`, `Model.assign` or the protected collection setters. Check success before selecting an import or applying an assignment. Direct `save` or `UserDefaults.set` calls bypass recovery. Include `PresetStorage.swift` and `Recovery.swift` in app and QA source lists.
- Keep new fields optional or supply defaults for old records. Update the validation in `Profile.usable` and add a mixed-version fixture to `storageQA`. New fields ignored by a decoder can cause a record to be retained as unsupported until a compatible version reads it. Builds before 1.5.1 lack this protection. Use separate disposable preferences for parallel development.
- The first readable preset per name is editable. The store appends unsupported entries and later duplicates as raw JSON on save. A protected UID cannot be reassigned. A sample-rate refit updates the in-memory library until the next explicit edit.
- A partially readable collection gets a byte-verified copy under `~/Library/Application Support/Contour/Recovery`, named by key and content digest. Identical bytes reuse the same file. Backups can contain private identifiers. Exclude them from diagnostics, packaging and source control.
- A malformed document, ambiguous keys, failed backup or changed source blocks writes. Reopen after fixing the cause. The stale-data check protects against observed intervening changes and does not provide transactional multi-process editing.

Run `zsh qa.sh` to build the isolated QA app. Repeat the storage and synthetic fault checks with `.build/QA.app/Contents/MacOS/Contour --qa --recovery`.
