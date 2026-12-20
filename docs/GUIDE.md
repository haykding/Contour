# Contour user guide

Open Contour.app on this Mac. The app starts with live processing off. Edits to the working curve persist across launches. Use Save as before switching presets to keep your own versions.

## macOS controls

The sliders icon in the macOS menu bar keeps Contour accessible when the editor is closed. **Show Contour** reopens it. Closing the window leaves a running audio session active. **Quit Contour** stops processing. Live EQ, matched bypass, A/B, preset selection, import and export are available from the menu bar.

**Audio → Launch at Login** uses [Apple's login item service](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). Keep the app in a stable location. If macOS requests approval, allow Contour in System Settings → General → Login Items. Launching Contour does not automatically start live processing.

### Device profiles

With your output selected in macOS, open **Audio → Automatic preset** or the menu bar equivalent. **Use current tuning** stores a snapshot for that device. **Assign a preset** stores and selects one of the listed profiles. Repeat for each device. Assignments use the Core Audio device UID and are independent of the preset library. To update a snapshot after editing, use **Use current tuning** again. The removal submenu also lists disconnected devices.

When the app starts or the default output changes, a matching assignment loads into the current slot. Live EQ only resumes on a supported assigned output if it was running before the switch. Unassigned outputs leave processing off. A change of sample rate refits eligible Auto Flat filters.

### Keyboard shortcuts

| Action | In Contour | Optional global shortcut |
|---|---|---|
| Show editor | ⌘1 | |
| Headphone presets | ⇧⌘H | |
| Live EQ | ⇧⌘L | ⌃⌥⌘L |
| Matched bypass | ⇧⌘B | ⌃⌥⌘B |
| Switch A/B | ⇧⌘X | ⌃⌥⌘X |
| Spectrum | ⌥⌘S | |
| Import EQ preset | ⇧⌘I | |
| Export Equalizer APO | ⇧⌘E | |

Enable system-wide controls in **Audio → Global shortcuts**. If one is already reserved, Contour releases the others and keeps its app shortcuts. Launch at login and global shortcuts are opt-in.

### Exchange presets

Use **File → Import EQ Preset…** for UTF-8 text. **Save** adds a unique name to the library without changing playback. **Save and Select** also replaces the active tuning. **File → Export EQ Preset** exports the applied filters, active tone adjustments and current preamp. End solo first. These text formats store the sound settings, not Auto Flat editing options or A/B session state.

- [Equalizer APO](https://sourceforge.net/p/equalizerapo/wiki/Configuration%20reference/) supports stereo preamp, on/off filters, left/right routing, peaks, notches and low/high shelves. Only EQ data is read. Includes, executable expressions, convolution and other processing commands are rejected.
- [AutoEq ParametricEQ](https://github.com/jaakkopasanen/AutoEq/blob/master/results/oratory1990/over-ear/Sennheiser%20HD%20660S2/Sennheiser%20HD%20660S2%20ParametricEQ.txt) and FixedBandEQ text with standard PK, LSC and HSC filters can be imported. Parametric export uses enabled stereo filters. Choose Equalizer APO for split channels and notches.
- **GraphicEQ** represents a stereo response curve. Export includes preamp in the sampled values. Import approximates the curve with up to 20 parametric filters at the current rate. Check the result before listening, especially for narrow notches.

## Compare two tunings

Your current tuning starts in **A**. Select **B** to start with a copy, then adjust a slider or choose another preset. Click A or B, or press **⌘⇧X**, to switch between them. Each side retains its filters, tone, correction and preamp across launches. Apply pending Auto Flat changes before quitting to keep them. Use the arrow beside A/B to copy the active tuning over the other side. Contour asks before replacing an existing tuning.

With **Live EQ** on, press **Matched bypass** or **⌘⇧B** to hear unfiltered audio. Press again to return. The graph continues to show your tuning. Switching sides or choosing a preset also returns to filtered audio. Bypass is temporary and starts off at launch. Turning Live EQ off removes the tap and returns to normal system playback without attenuation.

Matched bypass continuously measures the original stereo audio and the active EQ output including preamp, even while listening to the original. It compares K-weighted short-term loudness over a rolling three seconds, using [ITU-R BS.1770](https://www.itu.int/rec/R-REC-BS.1770/en) and the [EBU short-term window](https://tech.ebu.ch/files/live/sites/tech/files/shared/tech/tech3341.pdf). Only energy totals are stored. The match updates every 100 ms and ramps between values. A and B keep their separate preamps.

- **Measuring** appears during warm-up after starting or editing EQ. A pink-noise estimate supplies the initial gain, then live measurements take over from 400 ms.
- **LUFS match** shows the applied dry gain in dB once the full three-second window is available. The gain never exceeds 0 dB, so a louder EQ may not be fully matched.
- **Hold** keeps the current gain through silence or very quiet input. Matching follows the music, so abrupt changes can briefly differ in level. Switching between dry and filtered audio crossfades over 512 frames.

## Listening

1. Quit any other system equalizer and choose your headphones or DAC under System Settings → Sound → Output. Start at low volume.
2. Turn on Live EQ. Playback can be paused when you start or restart it. Allow system audio access when macOS prompts you. If necessary, check Privacy & Security → Screen & System Audio Recording, then reopen Contour.
3. Play music on the default output. The meter should move. Turn off Live EQ to return to normal playback. If audio drops out, switch off Live EQ or quit Contour. Output or sample-rate changes stop the old audio session. Assigned devices can resume as described above.

The app processes the default stereo output through a private Core Audio tap. It expects interleaved stereo Float32 at 32 kHz or higher. It stores no recordings. Apps routed to other devices are outside this path.

## Tuning

Drag a numbered handle for frequency and gain, or type values and press Return. Click Q factor to switch to octaves. Higher Q narrows a peak. A notch rejects its center frequency and has no gain setting. Left and right curves appear in mint and orange when using single-channel filters. The plot shows the summed filter response before preamp. Handles show individual settings.

Auto preamp estimates the maximum combined boost across both channels and subtracts it. It cannot guarantee transient peaks never clip.

## Output protection

<img src="images/protection.png" width="340" alt="Output protection with 1 dB of headroom and the 8× true-peak limiter set to −0.5 dBTP">

Open **Protection** in the bottom bar. These settings apply to every preset and both A/B slots. Start with 1 dB of headroom and a −0.5 dBFS ceiling. The initial settings of 0 dB and limiter off preserve earlier playback.

- **Auto preamp headroom** adds 0–6 dB of margin above the estimated maximum combined boost across both channels. With the limiter enabled, Auto reserves at least the ceiling margin. For a +6 dB peak, 1 dB of headroom and a −0.5 dBFS ceiling, Auto sets −7 dB. Manual preamps stay unchanged. The panel shows the recommended value.
- **Stereo lookahead limiter** applies the same gain to both channels, including matched bypass and transitions. Stop Live EQ before enabling or disabling the limiter or changing the detection mode or ceiling (−3 to 0 dB). Both modes use 2 ms of lookahead and a 100 ms release time constant.
- **Sample** is the original mode. It limits sample values in dBFS. A reconstructed waveform can peak between those samples.
- **True Peak 8×** checks eight positions per sample interval. It delays the original audio by another 69 frames for detection, giving about 3.56 ms total limiter delay at 44.1 kHz. Auto preamp and the limiter include a 0.3 dB safety margin. For example, −1 dBTP requests an internal threshold of −1.3 dB. Auto uses the larger of this 1.3 dB reserve and your headroom slider setting.
- **Session peak** shows the highest estimated true peak of the final digital output since enabling Live EQ. It resets at the next start. This estimate can differ from other meters or DAC reconstruction. It does not measure headphone loudness.
- **Reduction** shows the strongest attenuation in the most recent meter interval. **Clipped frames** counts stereo frames exceeding full scale immediately before the final output clamp. The count resets for each Live EQ session. If you see frequent reduction, increase headroom or lower the manual preamp.

The frequency graph shows static filters before preamp. The LUFS comparison analyzes the signal upstream of output protection. Text preset exports include the effective preamp, while limiter settings stay in Contour.

## Headphone presets

Click the headphones icon above the graph, choose **Audio → Headphone presets…**, or press **⇧⌘H**. Browse all 660 brands or search by model, source or fixture. For example, **wh1000xm5** finds Sony WH-1000XM5 variants. Each row identifies the source and published preamp. Choosing **Apply preset** replaces the active slot with that entry’s ten parametric filters and preamp. Use A/B to preserve a tuning for comparison. To recall the selection automatically, use **Automatic preset → Use current tuning** for the connected output.

The bundled [AutoEq results snapshot](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7/results) contains 8,850 presets for 6,033 distinct model names and variants from 23 sources. This is an offline snapshot and coverage varies by manufacturer. The waveform icon marks 6,814 entries with raw measurement data. Select **Auto Flat available** to restrict the list to these entries. The remaining 2,036 presets offer published EQ settings and manual tone adjustment. Measured response, prediction and Auto Flat require the original curve for that specific entry.

Existing HD 660S2 profiles retain their original measurement. Auto Flat uses the selected raw measurement and the chosen target. Harman 2018, Neutral and Warm are based on the existing over-ear reference, including when an in-ear preset is selected. The published AutoEq filters are available without refitting.

The source commit and license are included in [AutoEq-LICENSE.txt](../Assets/AutoEq-LICENSE.txt). To regenerate the catalog from that checkout, run `python3 Tools/build_catalog.py /path/to/AutoEq` before building Contour. The generator validates the common 695-point frequency grid and stores response levels at 0.01 dB precision.

## Sennheiser HD 660S2

The default profile uses the [AutoEq parametric settings based on oratory1990 measurements](https://github.com/jaakkopasanen/AutoEq/blob/master/results/oratory1990/over-ear/Sennheiser%20HD%20660S2/Sennheiser%20HD%20660S2%20ParametricEQ.txt). The ten stereo filters are sorted by frequency as in eqMac Expert. Leave Auto off to retain the published −6.4 dB preamp. Select the preset again to restore the original values.

## Development

Run `./build.sh` with Apple Command Line Tools to build and ad hoc sign the local app. Run `./test.sh` for synthetic signal and callback tests. Quit Contour before rebuilding. macOS may request permission again after a rebuild.

## Reading the graph

The horizontal axis is logarithmic. Each decade has grid lines at multiples 1 through 9. In Auto mode the relative dB scale on the left fits all visible EQ and headphone response curves. The scale stays fixed while dragging a filter handle and refits on release. The graph checkboxes change only what is drawn.

- **Spectrum** overlays the final stereo output behind the curves while Live EQ is running. It uses a separate right-hand scale from −90 to 0 dBFS. The 8,192-frame Hann-windowed FFT displays peak bins with a brief decay. It measures digital output, not acoustic sound pressure or LUFS. It starts off, pauses when hidden and keeps only a rolling buffer in memory.
- **Hover** over the graph to read the frequency and cursor gain. With Combined EQ enabled the second line shows the exact filter response there. Taller graphs include interpolated values for visible measurement, target and prediction curves.
- **Y scale** switches between Auto and fixed zoom levels from ±3 to ±48 dB. Portions beyond the range are clipped. Choose Auto to bring every handle back into view.
- **Expand** using the diagonal arrows to focus on the graph in full screen. Click again to restore the editor. If already in native full screen, expanding keeps the current space.
- **Solo filter** or the **S** button beside an enabled band temporarily auditions just that filter, including its channel assignment. Other filters and tone controls are excluded. Its response drives the graph and headroom calculation. **End solo** restores the full chain. Choosing a preset, switching A/B, bypassing, stopping live processing, disabling or removing the soloed band also clears solo. Solo does not overwrite the preset.

- **Filters** shows the response of each enabled filter, shaded to zero. The numbers mark the frequency and programmed gain. A shelf reaches half its gain at the marked frequency.
- **Combined EQ** shows the summed filter response before preamp in mint, with orange for the right channel when channels differ.
- **HD 660S2 · Measured** shows the original uncorrected model measurement in white, independent of preset edits. It uses all 695 points of the [oratory1990 measurement published by AutoEq](https://github.com/jaakkopasanen/AutoEq/blob/master/measurements/oratory1990/data/over-ear/Sennheiser%20HD%20660S2.csv), from 20 to 19,955.54 Hz. Values are relative to approximately 0 dB at 1 kHz. Library presets with raw data use their own measurement.

## Auto Flat

Choose **Auto Flat** to fit the selected measurement. The first new fit uses Flat, 100% strength and a 6 dB maximum boost. Older Auto Flat curves keep their original filters and show 15 dB as the available ceiling until refitted. **Restore previous** returns to the prior tuning.

Choose a target and change the controls under the graph. **Apply** replaces the numbered filters, keeps personal tone settings and enables automatic preamp. **Refit** repeats that calculation after manual edits. Save changes you want to keep before refitting. Use **Save as…** after applying to store a target and tuning together.

| Target | Reference |
|---|---|
| Flat | 0 dB at every frequency |
| Harman 2018 | [AutoEq Harman over-ear 2018](https://github.com/jaakkopasanen/AutoEq/blob/master/targets/Harman%20over-ear%202018.csv), included offline on the measurement grid |
| Neutral | Contour variation of Harman with up to 4 dB less bass below 130 Hz |
| Warm | Contour variation of Neutral with +4, +2, 0, −1 and −2 dB offsets at the five custom frequencies |
| Custom | Click the pencil to set absolute target levels at 50, 250, 1000, 4000 and 12000 Hz. Levels interpolate on the logarithmic frequency scale and hold constant outside the anchors. |

**Strength** scales the difference in dB between the target and the measurement. At 0% the measured headphone response is left alone, with personal tone still available. At 100% the full regional strength settings apply.

Open **Limits** to set **Max boost** and **Max cut** independently. Both accept magnitudes from 0 to 15 dB. Max cut is optional and starts at 10 dB when enabled. Leave it unchecked to preserve the previous behavior. Click **Done**, then **Apply** to refit.

- A boost limit of 6 and a cut limit of 10 constrain the combined automatic response to −10 through +6 dB.
- Set boost to 0 for cuts only, or enable Max cut and set it to 0 for boosts only. Setting both to 0 removes automatic correction.
- The fitter checks overlapping filters across the whole digital frequency range. Preamp, manual edits and personal tone settings are separate. Keep Auto preamp enabled for headroom.

The dashed lavender line shows the applied full-strength target. The yellow prediction includes the correction and tone before preamp. With split channels, yellow shows left and pink shows right. RMS is deviation from that target across the available measured points and both channels. Lower strength, a tighter ceiling or personal tone can intentionally increase this number.

The fitter uses up to 20 filters at the current output rate. Unedited generated bands can be refitted when the rate changes. The graph predicts the response of the measured model, not an individual listener’s headphones.

### Advanced Auto Flat

Click the mode button next to **Target**. Start with **Precise**, **Natural** or **Conservative**, then adjust the lower and upper limits in Hz, smoothing and six strength sliders. A changed combination displays **Custom**. **Cancel** leaves the current fit alone. **Apply** refits the active A/B slot using the selected target, global strength and both limits.

| Mode | Correction range | Measurement smoothing | Strength at 30 / 120 / 600 / 2500 / 6000 / 12000 Hz |
|---|---|---|---|
| Precise | 20–20,000 Hz | None | 100 / 100 / 100 / 100 / 100 / 100% |
| Natural | 20–12,000 Hz | Variable | 100 / 100 / 90 / 80 / 50 / 20% |
| Conservative | 30–8,000 Hz | 1/3 octave | 80 / 80 / 65 / 50 / 25 / 0% |

Precise preserves the original fitting behavior. Variable smoothing increases from 1/24 octave at 500 Hz to 1/3 octave at 8 kHz. Fixed widths use a Gaussian average of measured dB over log frequency. The graph and predicted response always use the original measurement.

Regional strength interpolates on a log frequency scale. At 80% global strength and 50% regional strength, the fitter requests 40% of the difference before the boost and cut limits. Correction tapers toward zero over up to one third of an octave inside restricted edges. Filter centers stay in range, but the response of a physical filter can extend outside it. The reference target and RMS continue to cover the full measurement. Save a preset to recall the applied options.

## Personal tuning

Select **Auto Flat** for the selected headphone correction, then adjust Bass, Mid and Treble under the graph. All three start at 0 dB. The controls work with any preset and leave its numbered filters unchanged. Bass and Treble use 120 Hz and 4 kHz shelves with Q 0.707. Mid uses a broad peaking filter with Q 0.8. Type a center frequency from 200 to 4000 Hz into the Mid field or use its 10 Hz stepper. The default is 1000 Hz. Each gain spans ±9 dB in 0.1 dB increments. The yellow predicted curve includes all three controls. Leave Auto preamp enabled to account for boosts.

**Bypass tone** temporarily removes all three tone adjustments. **Enable tone** brings them back. Editing a control also re-enables tone. **Reset** returns all three to 0 dB and Mid to 1000 Hz. Choose **Save as…** while tone is enabled to save the correction and your preferences together. The preset also remembers the bypass setting if you save while bypassed.

## Quality checks

Run `./qa.sh` for the isolated regression suite. Numeric fields accept either a period or comma as the decimal separator. The orange clipping warning suggests a preamp value without changing the manual setting. New presets saved from Auto Flat retain the fitting sample rate so unedited correction bands can be recalculated for another output rate. Presets that predate this metadata keep their stored bands.
