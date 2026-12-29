# Callback timing

## Offline

Run `zsh Tools/check-callback-trace.zsh` to test ring overflow, wraparound, concurrent delivery, trace validation, sample preservation and heap events. The fixture supplies synthetic timestamps. Its throughput and CPU values are test data.

Use `python3 Tools/timing-qa.py --controls` and repeat with `--original` for the alternate timer. Run these sequentially on an idle machine. Keep live audio measurements separate. Each benchmark covers 20 and 32 filters at 44.1, 48 and 96 kHz on a normal thread. Exit 2 retains the timing hold. Raw logs are under `.build/timing` and `.build/timing-original`. Subsequent runs in the same checkout replace those logs.

- Wake late means the timer returned after the deadline.
- Setup late means it returned in time and the deadline passed before render began. This includes counter reads and possible preemption.
- During render means render started within the period and finished late.
- These three counts sum to late finishes. Render duration and thread CPU are independent budget checks. Context switches can occur anywhere in the instrumented interval.
- Timer-only retains scheduling and measurement calls without DSP. Continuous runs 10,000 blocks per case without sleeps. Their results are controls and cannot clear a native timing hold.

## Native

Run `zsh Tools/build-callback-trace.zsh` in the integration checkout. This creates a new directory, isolated app and launcher. It does not start playback. The normal build omits the probe.

With approval for the intended route and safe hardware listening level, run `zsh launch.zsh` inside that diagnostic directory. Leave other Contour sessions off. Use Live EQ to start and stop a capture. Stop Live EQ before closing the app so the file gets its footer. Run `python3 Tools/callback-report.py /path/to/traces/callback-XXXXXX` from the source checkout on the completed file.

A private file per session contains host ticks, output timestamps and flags, frame counts, stereo peaks, process CPU checkpoints, clip totals and record loss. No PCM or trial assignments are written. Timing includes the peak scan. The 4,096-row single-producer queue rejects new entries if the control thread falls behind. The report treats dropped rows, incomplete captures, invalid timestamps, block count mismatches, discontinuities and missed deadlines as failures. A source pause can still produce valid silent callbacks. Check source activity separately.

The normal diagnostic writer covers Live EQ startup through stop, including silence. The automated endurance harness uses a separate steady playback phase, monitors device overloads and samples RSS. Output timestamps do not measure Bluetooth delivery or acoustic latency.
