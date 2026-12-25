# Contour user guide

[Install Contour](INSTALL.md) and open it from Applications. The app starts with live processing off. Edits to the working curve persist across launches. Use Save As before switching presets to keep your own versions.

## Hybrid Studio · Contour 1.10.0

Open **Contour 1.10.0** in Applications. The preview has separate preferences. Quit any other copy before enabling Live EQ.

Choose Porcelain or Graphite in the header. Use **Headphones** to find a source, then **Use & calibrate** to open Auto Flat. Apply the fit before comparing. **Personal EQ** shapes the result and **Parametric EQ** edits the numbered filters. **Presets** manages saved copies. **Devices** stores a separate copy for each output. Selecting a device does not switch macOS audio.

Select a signal block to open the inspector. At smaller window sizes use **Audio → Signal Path Inspector…**. For the blind comparison use **Blind test**. Choosing **Classic** in the footer keeps your current slots and saved data. Return with **Use Hybrid Studio** in the View menu. The following Listen, Calibrate and Expert instructions describe Classic.

### Compare, inspect and export

In **Headphones**, preview a preset and hold **O** or **Hold Original** to compare. Release to return to the preview. Choose **Keep** to use the tuning or **Cancel** to restore the previous one.

Choose **Audio → Audio Analyzer** to see the spectrum and stereo correlation. **Compact view** switches to a smaller display. The analyzer needs processed audio for live readings.

Choose **Presets → Files → Export slot A for hardware** (or slot B) to preview a generic EQ layout. Check the error curve before saving a text copy. Enter the values into your hardware separately.

## Everyday listening in Classic

Classic offers Listen, Calibrate and Expert views. Contour remembers the last view. Reopen **Help → Getting Started** whenever you need setup or permission guidance. Live EQ stays off until you enable it.

- **Listen** keeps Personal EQ, meters, output, protection and comparisons together. Turn on Graph to see the response.
- **Calibrate** adds measurement sources, target design, Auto Flat and fit previews. Compare predictions with measurements before applying.
- **Expert** includes parametric filters, graph layers, solo and diagnostics.

<img width="800" src="images/listen.png" alt="Listen view showing the headphone picker, Personal EQ and meters">

Open **Headphones** and pin a model to find it in **Favorites**. With Live EQ already enabled, choose **Audition** to hear its catalog tuning. **Cancel** returns to the original sound. **Keep** replaces the active slot in one undoable edit. Changing outputs ends the preview. Your assigned preset stays unchanged.

A dot and **Working copy** mean this tuning differs from the saved version. Use **Save As** (⇧⌘S) to keep a separate copy. Replacing a saved name changes the library. Undo reverses tuning edits only.

### Edit history and precision

Use **Edit → Undo** (⌘Z), **Redo** (⇧⌘Z), or **Edit History** (⇧⌥⌘H) to review changes. History lasts for this session and keeps up to 100 edits per output, sample rate and A/B slot. Drag continuously for one edit. Escape cancels the drag. If an output recalls a different tuning, Contour discards incompatible history for that slot. Text editing and calibration target points have their own undo.

Double-click a handle or choose **Edit → Reset Selected Gain** to reset gain to 0 dB while keeping frequency and Q. Double-click a number or open its reset menu for the field default. Hold Option while scrolling over a number, or use the up and down arrows while typing. Add Shift for a tenth of a step. Press Return to commit typed changes or Escape to discard them. Higher Q narrows a bell filter.

Use Tab and Shift-Tab between fields. Press Space on the stereo meter to reset its peak history. With Differentiate Without Color enabled, the graph uses different line patterns and underlines active layers. Increase Contrast brightens scale labels. Reduce Transparency makes graph readouts opaque and Reduce Motion disables editor transitions.

### Back up and restore

Use **File → Backup and Restore**. Store the backup locally. It includes both tunings, pending drafts, presets, output identifiers and assignments, favorites, view, meter, matching and protection preferences. It excludes edit history, external files, login, updates and global shortcuts. Manual DAC notes stay on this Mac through restore and reset. If a library or assignment contains protected records, use Preset Recovery to export the original data before attempting repair. Keep the file private.

Turn off Live EQ before restoring or resetting. Review the affected data, confirm and choose a new, unused filename for a safety backup. Contour reads it back before replacing data. If validation or writing fails, the operation stops. To reverse a reset, restore that backup. Apply any restored drafts before quitting.

**About Contour** and the menu bar utility identify the running build. Use **Reveal Running Copy in Finder** to locate it.

## macOS controls

The sliders icon in the macOS menu bar keeps Contour accessible when the editor is closed. **Show Contour** reopens it. Closing the window leaves a running audio session active. **Quit Contour** stops processing. Live EQ, matched bypass, A/B, preset selection, import and export are available from the menu bar.

**Audio → Launch at Login** uses [Apple's login item service](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). Keep the app in a stable location. If macOS requests approval, allow Contour in System Settings → General → Login Items. Launching Contour does not automatically start live processing.

### Device profiles

Open **Audio → Devices…** from Contour or choose **Devices…** in the menu bar. The header identifies the current macOS output and shows why Live EQ is off. Select any connected or remembered output, including a disconnected pair of headphones. Check the identifier under its name when two devices look alike. Selecting a row leaves the macOS output alone.

Choose **Assign…** to save the current tuning or a listed preset as a snapshot. For recognized headphone names, **Search headphone presets…** opens a suggested search. Review the model, source and fixture before choosing **Assign snapshot**. A generic DAC cannot identify the headphones plugged into it.

**Replace…** updates the saved snapshot. **Remove…** clears the assignment and keeps the device and its manual settings. Editing a snapshot leaves playback and both working slots alone. **Recall now** loads the current output’s snapshot into the active slot. Save any edits you want to keep first. The **Audio → Automatic preset** shortcuts still let you store the current tuning or assign and immediately load a listed preset.

When Contour starts or the default output changes, a matching assignment loads into the current slot. Changes to the original preset in the library do not update that snapshot. Live EQ only resumes on a supported assigned output if it was running before the switch. Unassigned outputs leave processing off. A change of sample rate refits eligible Auto Flat filters.

### External DAC / Amp

In **Devices**, select an output and choose **Edit settings…**. Enter the volume on the hardware display in dB, such as −18. Leave it blank if unavailable. Choose Low, High, Unknown or a numeric gain in dB. Zero is a reading. Low and High have no assumed dB equivalent. Choose **Save** to keep the values for that output, or **Clear values** and **Save** to remove them.

Update these notes manually whenever you change the physical controls. Contour does not read or adjust the hardware, macOS volume or mute through this panel. The readings have no effect on EQ, A/B matching, limiting, digital peaks or clipped frames. They do not estimate listening loudness.

### Recover presets and output assignments

If Contour finds an unreadable entry, it keeps the readable entries available and saves a private copy of the original collection in `~/Library/Application Support/Contour/Recovery`. Unsupported entries stay in the collection when you edit other entries. If several readable presets have the same name, the first is shown. Deleting it can reveal another copy on the next launch.

If Contour cannot read a collection safely or verify its backup, that collection becomes read-only. Choose **Preset Recovery…** beside the warning to export the original for repair. Keep the file private because it can include output identifiers and preset names. If storage was unavailable, restore access or free space and reopen Contour. An unreadable document needs repair or restoration from a known good copy before editing can resume.

### Recover Live EQ

If startup fails, stereo buffers are invalid, or callbacks stop advancing for more than three seconds, Contour explains what happened. **Playback can get louder when processing stops**, especially with a negative preamp. Check your listening level and the selected output. Choose **Restart Audio** for one attempt on the same output, or **Keep Audio Off** to dismiss the failure. Changing the output or stream rate cancels that restart. A failed retry leaves Live EQ off.

Open **Audio → Audio Diagnostics…** to preview the build, output rate, stream format, callback state and failure reason. **Copy Diagnostics** puts only that preview on the clipboard. Closing it leaves the clipboard alone. The preview excludes device identifiers, names, audio and logs.

### Keyboard shortcuts

Open **Help → Keyboard Shortcuts** with **⌘/**. The **?** button under the graph opens the same reference while editing curves.

<img width="620" src="images/shortcuts.png" alt="Contour keyboard shortcuts grouped by Personal EQ, playback, presets, calibration and optional global controls">

| Action | In Contour | Optional global shortcut |
|---|---|---|
| Undo or redo tuning | ⌘Z or ⇧⌘Z | |
| Edit History | ⇧⌥⌘H | |
| Save As | ⇧⌘S | |
| Show editor | ⌘1 | |
| Headphone presets | ⇧⌘H | |
| Live EQ | ⇧⌘L | ⌃⌥⌘L |
| Matched bypass | ⇧⌘B | ⌃⌥⌘B |
| Switch A/B | ⇧⌘X | ⌃⌥⌘X |
| Spectrum | ⌥⌘S | |
| Frequency Inspect | Hold I with Live EQ on | |
| Import EQ preset | ⇧⌘I | |
| Export Equalizer APO | ⇧⌘E | |

Enable system-wide controls in **Audio → Global shortcuts**. If one is already reserved, Contour releases the others and keeps its app shortcuts. Launch at login and global shortcuts are opt-in.

### Exchange presets

Use **File → Import EQ Preset…** for UTF-8 text or **File → Paste EQ…** to read the clipboard once. Both show the preamp and filter list for review. Cancel leaves both slots, the library and device assignments unchanged. For measurements use **Calibrate → Sources**. **Save** adds a unique name to the library without changing playback. **Save and Select** also replaces the active tuning. **File → Export EQ Preset** exports the applied filters, active tone adjustments and current preamp. End solo first. These text formats store the sound settings, not Auto Flat editing options or A/B session state.

- [Equalizer APO](https://sourceforge.net/p/equalizerapo/wiki/Configuration%20reference/) supports stereo preamp, on/off filters, left/right routing, peaks, notches and low/high shelves. Only EQ data is read. Includes, executable expressions, convolution and other processing commands are rejected.
- [AutoEq ParametricEQ](https://github.com/jaakkopasanen/AutoEq/blob/master/results/oratory1990/over-ear/Sennheiser%20HD%20660S2/Sennheiser%20HD%20660S2%20ParametricEQ.txt) and FixedBandEQ text with standard PK, LSC and HSC filters can be imported. Parametric export uses enabled stereo filters. Choose Equalizer APO for split channels and notches.
- **GraphicEQ** represents a stereo response curve. Export includes preamp in the sampled values. Import approximates the curve with up to 20 parametric filters at the current rate. Check the result before listening, especially for narrow notches.

### Refit a copy at the output rate

Use **File → Refit a Copy at Output Rate…** if you know the original filter design rate. Contour fills it in for generated fits. Leave unknown rates alone. A file’s music sample rate alone cannot tell you how a preset was designed.

**Preview** compares the original EQ shape with the filters at the current output rate. It adjusts the numbered filters while keeping their types, channel routing and personal tone. The graph shows remaining left (teal) and right (orange) errors on a logarithmic scale from 20 Hz to the lower of 20 kHz and the two usable rate limits. The middle line is zero and the vertical scale follows the displayed peak. The RMS figures compare unchanged and refitted filters on this same grid before preamp. Narrow notches and peaks between grid points can differ more.

**Save** creates a separately named copy. **Save and Select** also changes the active slot. The original saved preset stays in the library. Save unsaved edits first if you plan to select the copy. The copy keeps manual trim or automatic preamp mode. Check the resulting headroom. Converted filters stay fixed on subsequent device changes. Unedited Auto Flat fits retain their existing automatic rate adaptation.

## Compare two tunings

Your current tuning starts in **A**. Select **B** to start with a copy, then adjust a slider or choose another preset. Click A or B, or press **⌘⇧X**, to switch between them. Each side retains its filters, tone, correction and preamp across launches. Apply pending Auto Flat changes before quitting to keep them. Use the arrow beside A/B to copy the active tuning over the other side. Contour asks before replacing an existing tuning.

**Match A/B** is optional and starts off. Enable it in the bottom bar, the Audio menu or the menu bar utility. Select the other slot once to initialize it if needed. With Live EQ on, switch between A and B using **⌘⇧X**. The bottom bar shows the selected slot’s playback adjustment. For example, “A −2.50 dB” means Contour is turning A down by 2.50 dB to match B. The quieter slot stays at 0.00 dB adjustment. This preference persists across launches.

Contour estimates both levels using the same fixed IEC programme spectrum and K-weighting, including active filters, personal tone and each slot’s preamp. Edits recalculate the adjustment. The comparison never boosts either slot or changes system volume, saved preamps or exports. Solo suspends matching. Matched bypass follows the adjusted playback level using the existing bypass setting. Individual recordings and limiter activity can still affect perceived loudness.

With **Live EQ** on, press **Matched bypass** or **⌘⇧B** to hear unfiltered audio. Press again to return. The graph continues to show your tuning. Switching sides or choosing a preset also returns to filtered audio. Bypass is temporary and starts off at launch. Turning Live EQ off removes the tap and returns to normal system playback without attenuation.

Choose **Audio → Bypass matching** or **Bypass matching** in the menu bar utility. Contour remembers this choice across launches. Both modes crossfade over 512 frames and attenuate the dry signal only. If matching would require a boost, the gain stops at 0 dB. A and B keep their separate preamps.

- **Fixed · IEC 60268-1** (default) estimates a constant offset using the [simulated programme spectrum, Table 2](https://meganorm.ru/Data2/1/4293759/4293759039.pdf#page=11). No noise is played. Contour interpolates relative third-octave levels in dB on a logarithmic grid from 20 Hz to about 20 kHz, limited by the device rate. It applies BS.1770 K-weighting to the reference and compares the summed stereo power before and after the filters, tone and preamp. **IEC fixed** displays the resulting bypass gain. It stays constant as the music changes. Editing a tuning while bypassed ramps to the new offset over 100 ms. This reference estimate cannot guarantee equal perceived loudness for every recording or headphone.
- **Adaptive · Short-term LUFS** starts from the IEC estimate and follows the actual audio, including during bypass. It compares K-weighted stereo loudness using [ITU-R BS.1770](https://www.itu.int/rec/R-REC-BS.1770/en) and a rolling [EBU short-term window](https://tech.ebu.ch/files/live/sites/tech/files/shared/tech/tech3341.pdf). **Measuring** starts applying live estimates after 400 ms. **LUFS match** appears after three seconds. Compensation updates every 100 ms, which can change bypass dynamics. **Hold** freezes the gain during very quiet passages.

## Precision Listening

### Blind ABX

Set up two tunings in A and B, finish any solo or audition, and start Live EQ on your chosen output. Choose **Blind test** in Hybrid Studio or **Audio → Blind ABX…**. Finish or leave Auto Flat first. Each run has **10 trials**. Contour freezes the applied settings, including tone, preamp and crossfeed. It lowers the louder IEC estimate to the quieter one, even when ordinary Match A/B is off. Matched bypass pauses for the test.

1. Choose **Start 10 trials**. Each trial starts on A. The app independently assigns X to A or B with equal probability before the run. Repeats are possible.
2. Click **A**, **B** or **X**, or press the corresponding letter, as often as you like. Both reference filters keep processing the same input. Each selection uses a 512-frame transition. Wait for the controls to become available again.
3. Listen to X and wait for the transition to finish. Choose **X is A** or **X is B**. Hybrid Studio lets you change your selection with **1** or **2**. Press **Return** or click **Submit** to commit it. Classic submits on selection. The next trial starts without showing the answer. Graphs, levels, preset names and conflicting shortcuts stay hidden or unavailable during the test.

The final score measures **discrimination**. It cannot tell you which tuning you prefer. The one-sided p-value is the probability of at least that many correct answers in ten independent fair guesses. For example, 8/10 gives 0.0546875, 9/10 gives 0.0107421875 and 10/10 gives 0.0009765625. Picking the best of several runs changes the odds. Matching is an estimate and the shared limiter can affect what you hear. A warning appears if the renderer detected limiting or clipping during the run.

Finish, press Escape, choose **Cancel test** or close the editor to return to the previous tuning and bypass setting. Incomplete runs have no score. Test answers are temporary. If the output or sample rate changes, the Mac sleeps or the audio stream fails, the test ends and Live EQ stops. Check the output and listening level before restarting.

### Signal Path Inspector

Open **Audio → Signal Path Inspector…**, the ear menu or **Signal Path…** in Devices. With Live EQ off, the inspector describes the configured path. With it on, the capture format is the validated stereo Float32 tap. The physical stream format is shown separately when the device reports a single readable PCM output stream.

On the wet path, Contour applies the combined preamp and A/B adjustment, numbered correction filters, tone and crossfeed. Matched bypass blends in the gain-adjusted dry input. Frequency Inspect precedes output protection. The final clamp follows the limiter. The measured peak is digital, after protection and before clamping. The inspector also shows gain reduction, clipped frames and true peak when available.

Hybrid Studio shows sample peaks in dBFS before the limiter and after the final clamp. The maximum output true peaks use dBTP. Hold freezes the display while audio continues. Inactive, stale and unavailable readings are separate from silence. The compact meter follows the pre/post position setting. Select **Stereo Meters** to change the meter options. No intermediate stage or physical headphone levels are inferred.

The known delay covers limiter buffering. At 48 kHz it is 0 frames with the limiter off, 96 frames with sample detection or 165 frames with true-peak detection. Matched bypass retains this delay. Crossfeed delays only the mixed component. Capture and converter latency remain unknown. Manual DAC notes are for reference only. These readings cannot establish acoustic loudness or bit-perfect output.

## Listening

1. Quit any other system equalizer and choose your headphones or DAC under System Settings → Sound → Output. Start at low volume.
2. Turn on Live EQ. Playback can be paused when you start or restart it. Allow system audio access when macOS prompts you. If necessary, check Privacy & Security → Screen & System Audio Recording, then reopen Contour.
3. Play music on the default output. The meter should move. Turn off Live EQ to return to normal playback. If audio drops out, switch off Live EQ or quit Contour. Output or sample-rate changes stop the old audio session. Assigned devices can resume as described above.

The app processes the default stereo output through a private Core Audio tap. It expects interleaved stereo Float32 at 32 kHz or higher. It stores no recordings. Apps routed to other devices are outside this path.

## Tuning

Drag a numbered handle for frequency and gain, or type values and press Return. Click Q factor to switch to octaves. Higher Q narrows a peak. A notch rejects its center frequency and has no gain setting. Left and right curves appear in mint and cyan when using single-channel filters. The plot shows the summed filter response before preamp. Handles show individual settings.

Click the **Auto** or **Manual** gain readout at the top right of the graph to open the preamp editor. Effective gain is the applied preamp plus any Match A/B adjustment, before filtering and limiting. If matching is reducing this slot, increasing manual gain can leave effective gain unchanged. Check the manual setting before turning off matching.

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

The frequency graph shows static filters before preamp. Both bypass estimates precede output protection. An active limiter can still change output dynamics. Text preset exports include the effective preamp, while limiter settings stay in Contour.

## Headphone presets

![Headphone search showing three measurement sources for the Sony WH-1000XM5](images/headphones.png)

Click the headphones icon above the graph, choose **Audio → Headphone presets…**, or press **⇧⌘H**. Browse all 660 brands or search by model, source or fixture. For example, **wh1000xm5** finds Sony WH-1000XM5 variants. Each row identifies the source and published preamp. Choosing **Apply preset** replaces the active slot with that entry’s ten parametric filters and preamp. Use A/B to preserve a tuning for comparison. To recall the selection automatically, use **Automatic preset → Use current tuning** for the connected output.

The bundled [AutoEq results snapshot](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7/results) contains 8,850 presets for 6,033 distinct model names and variants from 23 sources. This is an offline snapshot and coverage varies by manufacturer. The waveform icon marks 6,814 entries with raw measurement data. Select **Auto Flat available** to restrict the list to these entries. The remaining 2,036 presets offer published EQ settings and manual tone adjustment. Measured response, prediction and Auto Flat require the original curve for that specific entry.

Existing HD 660S2 profiles retain their original measurement. Auto Flat uses the selected raw measurement and the chosen target. In the original Auto Flat workflow, Harman 2018, Neutral and Warm are based on the existing over-ear reference, including when an in-ear preset is selected. The published AutoEq filters are available without refitting.

The source commit and license are included in [AutoEq-LICENSE.txt](../Assets/AutoEq-LICENSE.txt). To regenerate the catalog from that checkout, run `python3 Tools/build_catalog.py /path/to/AutoEq` before building Contour. The generator validates the common 695-point frequency grid and stores response levels at 0.01 dB precision.

## Sennheiser HD 660S2

The default profile uses the [AutoEq parametric settings based on oratory1990 measurements](https://github.com/jaakkopasanen/AutoEq/blob/master/results/oratory1990/over-ear/Sennheiser%20HD%20660S2/Sennheiser%20HD%20660S2%20ParametricEQ.txt). The ten stereo filters are sorted by frequency. Leave Auto off to retain the published −6.4 dB preamp. Select the preset again to restore the original values.

## Reading the graph

Auto Flat opens with **Target** and **Predicted** visible. Measured presets without a fitted target show **Predicted** alone. EQ-only presets show **Combined EQ** because they lack the measurement needed for a prediction. Click a legend entry to toggle it. Hover to emphasize a visible curve. Option-click to isolate it and Option-click it again to restore your previous curves. Refitting the current calibration keeps your curve choices.

The horizontal axis is logarithmic. Each decade has grid lines at multiples 1 through 9. In Auto mode the relative dB scale on the left fits all visible EQ and headphone response curves. The scale stays fixed while dragging a filter handle and refits on release. The legend changes only what is drawn. **Layers → Reset graph view** restores default curves, automatic scaling and visible meters, and hides the spectrum. It leaves your tuning unchanged.

- **Layers → Spectrum analyzer** overlays the final stereo output behind the curves while Live EQ is running. It uses a separate right-hand scale from −90 to 0 dBFS. The 8,192-frame Hann-windowed FFT displays lightly smoothed bins with a brief decay. It measures digital output, not acoustic sound pressure or LUFS. It starts off, pauses when hidden and keeps only a rolling buffer in memory.
- **Hover** over the graph to read the frequency and cursor gain. With Combined EQ enabled the second line shows the exact filter response there. Taller graphs include interpolated values for visible measurement, target and prediction curves.
- **Y scale** switches between Auto and fixed zoom levels from ±3 to ±48 dB. Portions beyond the range are clipped. Choose Auto to bring every handle back into view.
- **Expand** using the diagonal arrows to focus on the graph in full screen. Click again to restore the editor. If already in native full screen, expanding keeps the current space.
- **Frequency Inspect** lets you hear a narrow or broad frequency range in your music. Turn on Live EQ. Hover over a Personal EQ band or click its name, then hold **I**. Move between bands while holding the key to hear each center frequency and Q, even at zero gain. To inspect a parametric filter, select its number or graph handle and hold **I** away from the Personal EQ rows. Higher Q narrows the range. The preview uses both channels of your current mix, with a −3 dB peak gain before the limiter. Release **I**, press Escape or switch away to return to normal playback. Leave text fields and matched bypass before starting. Inspect preserves the preset and any active Solo selection.
- **Layers → Solo filter** or the **S** button beside an enabled band temporarily auditions just that filter, including its channel assignment. Other filters and tone controls are excluded. Its response drives the graph and headroom calculation. **End solo** restores the full chain. Choosing a preset, switching A/B, bypassing, stopping live processing, disabling or removing the soloed band also clears solo. Solo does not overwrite the preset.

- **Layers → Individual filters** shows the response of each enabled filter, shaded to zero. The numbers mark the frequency and programmed gain. A shelf reaches half its gain at the marked frequency.
- **Combined EQ** shows the summed filter response before preamp in mint, with cyan for the right channel when channels differ.
- **Measured** shows the original uncorrected model measurement in white, independent of preset edits. It uses all 695 points of the [oratory1990 measurement published by AutoEq](https://github.com/jaakkopasanen/AutoEq/blob/master/measurements/oratory1990/data/over-ear/Sennheiser%20HD%20660S2.csv), from 20 to 19,955.54 Hz. Values are relative to approximately 0 dB at 1 kHz. Library presets with raw data use their own measurement.

## Stereo level meters

![Contour with the spectrum, left and right meters and gain reduction visible](images/stereo-meters.png)

*Simulated spectrum and meter readings illustrate the display.*

Meters are visible by default. Toggle **Layers → Stereo meters** to set your preference. **Layers → Meter settings** includes position, gain reduction and peak reset. Open **View → Stereo Meters** or choose **Stereo Meters** from Contour’s menu bar icon. Select **Post-limiter** to watch Contour’s final digital output or **Pre-limiter** to see the signal entering the limiter after EQ, preamp and comparison or bypass adjustments. Switching views leaves the audio unchanged.

Each channel shows 300 ms RMS in solid color and sample peaks in lighter shading. The thin line holds the 8× true peak for two seconds. The numbers below L and R show the highest true peak in dBTP since reset. Red starts at −1 dB as an early warning.

- **OVER** means a sample exceeded full scale before protection. Check Post to see how the limiter handled it.
- **CLIP** means Contour clamped an output sample.
- **TP!** means the estimated peak between samples exceeded 0 dBTP without a sample overload.
- **GR** shows limiter gain reduction in dB. The amber bar grows downward to 12 dB. Hide it with **View → Stereo Meters → Gain reduction**.

Click the meter or choose **Reset peaks** to clear the warnings and history for both views. If you often see CLIP or heavy gain reduction, lower the preamp and check the same passage again. These readings describe the digital signal inside Contour and cannot measure headphone listening volume.

## Auto Flat

Choose **Auto Flat** to fit the selected measurement. The first new fit uses Flat, 100% strength and a 6 dB maximum boost. Older Auto Flat curves keep their original filters and show 15 dB as the available ceiling until refitted. The **Restore previous** arrow beside Calibrate returns to the prior tuning.

Choose a target and change the controls under the graph. **Refit** highlights when edits are pending. It replaces the numbered filters, keeps personal tone settings and enables automatic preamp. **Refit** repeats that calculation after manual edits. Save changes you want to keep before refitting. Use **Save as…** after applying to store a target and tuning together.

| Target | Reference |
|---|---|
| Flat | 0 dB at every frequency |
| Harman 2018 | [AutoEq Harman over-ear 2018](https://github.com/jaakkopasanen/AutoEq/blob/master/targets/Harman%20over-ear%202018.csv), included offline on the measurement grid |
| Neutral | Contour variation of Harman with up to 4 dB less bass below 130 Hz |
| Warm | Contour variation of Neutral with +4, +2, 0, −1 and −2 dB offsets at the five custom frequencies |
| Custom | Click the pencil to set absolute target levels at 50, 250, 1000, 4000 and 12000 Hz. Levels interpolate on the logarithmic frequency scale and hold constant outside the anchors. |

![Harman 2018 target and predicted HD 660S2 response with 20 filters](images/harman.png)

**Strength** scales the difference in dB between the target and the measurement. At 0% the measured headphone response is left alone, with personal tone still available. At 100% the full regional strength settings apply.

Open **Advanced → Limits** to set **Max boost** and **Max cut** independently. Both accept magnitudes from 0 to 15 dB. Max cut is optional and starts at 10 dB when enabled. Leave it unchecked to remove the cut limit. Click **Done**, then **Apply** or **Apply fit** to refit.

- A boost limit of 6 and a cut limit of 10 constrain the combined automatic response to −10 through +6 dB.
- Set boost to 0 for cuts only, or enable Max cut and set it to 0 for boosts only. Setting both to 0 removes automatic correction.
- The fitter checks overlapping filters across the whole digital frequency range. Preamp, manual edits and personal tone settings are separate. Keep Auto preamp enabled for headroom.

The dashed lavender line shows the applied full-strength target. The yellow prediction includes the correction and tone before preamp. With split channels, yellow shows left and pink shows right. RMS is deviation from that target across the available measured points and both channels. Lower strength, a tighter ceiling or personal tone can intentionally increase this number.

The fitter uses up to 20 filters at the current output rate. Unedited generated bands can be refitted when the rate changes. The graph predicts the response of the measured model, not an individual listener’s headphones.

### Calibrate · Auto Flat 2.0

Select a headphone with a measurement using **⇧⌘H**, then choose **Calibrate** above the graph. The sheet previews changes without changing playback. Start with **Fixture reference** for the selected source, or choose **Neutral** or **Warm** to apply Contour’s tone adjustments to that reference. **Flat** and **Custom** are absolute targets. Existing saved fits keep their original target and fitting behavior until you explicitly apply a new calibration.

- **Sources** overlays measurements for the exact model name. The primary measurement stays white. Select a different primary in the headphone browser. Overlay checkboxes only affect visibility. The dashed purple line shows the target and yellow shows the predicted response of the primary measurement with the proposed filters. Hover for frequency, measured level, target, predicted level and effective correction strength.
- **Compare file…** in Sources adds a temporary mint dash-dot trace. Open UTF-8 CSV or text up to 4 MB with at least ten increasing Hz and dB pairs covering 300–1,000 Hz. Use two-column Squiglink exports, REW text with a labeled phase column, or a labeled stereo table in Frequency, Left dB, Right dB order. Separators can be spaces, commas, tabs or semicolons. Use decimal points, or decimal commas with tabs or semicolons. Export ambiguous channels separately. Use raw measurements before compensation.
- **Channel** selects the displayed trace for stereo data. Each trace is aligned to the primary by its average over 300–1,000 Hz. The offset and frequency limits appear beside the filename. Canceling a replacement or opening an invalid file leaves the previous comparison in place. **Remove**, **Primary only** or closing the sheet clears the temporary comparison.
- **Use for fit** requires an explicit channel, the exact known fixture of the selected catalog entry, **Fixture reference** and your confirmation of the measurement conditions. Check the revision, pads or tips, seal and DSP mode. Declared channel, fixture and target comments must agree with your choices. Generic 711 and unknown fixtures are comparison-only. Contour cannot verify the setup from the response itself.
- When you choose **Use for fit**, the file becomes the sole measurement for both ears. Only the overlap of the measurement, target grid and usable output bandwidth is fitted. The selected correction range further restricts filter centers. **Use bundled source** switches back to catalog fitting. **Apply fit** keeps the aligned grid, filename, declared source if present, channel, fixture, normalization and catalog reference with the tuning. The original file can then be moved. Use **Save as** for a named preset.
- **Correction** sets the frequency range, global and regional strengths, filter budget (2–20), smoothing and limits. Adaptive smoothing starts at 1/12 octave, widens to one octave near 20 kHz and widens earlier when sources disagree. Turn it off to choose another smoothing policy.
- **Preserve bass** requests zero correction below 250 Hz. Expand **Regional tolerance and boost** to choose an acceptable deviation in each of five frequency regions. The fitter prioritizes errors beyond your tolerance after applying strength and protective limits. **No boost** suppresses positive requests and penalizes positive combined gain in that region. Filter overlap can still change protected frequencies. Check the achieved minimum and maximum EQ in **Deviation**. Global limits still constrain the combined correction. Tolerance describes your preference, not measurement uncertainty. Leave all values at zero and both options off for the original fit.
- **Protect narrow dips** compares local depressions with a half-octave average. It tapers excess requested boost as dip depth increases from 2 to 4 dB, leaving up to 0.5 dB above the broad correction request for deep dips. White ticks mark affected frequencies. Filter overlap can still change the final level at those points. Use **Limits** for hard bounds on the combined correction.
- **Weight by reliability** multiplies the chosen strength by a frequency-dependent heuristic and reduces it further where different sources with the same form and reference shape disagree. Measurements are aligned over 300–1,000 Hz for comparison. A single-source fit uses only the frequency heuristic. This is an estimate, not a calibrated probability.
- **Smart stop** skips further peaking filters if the next candidate reduces in-range RMS error against the requested correction by less than 0.02 dB, before final refinement and gain limits. Disable it to let the original fitter work up to the budget. The budget is a maximum.
- **Target designer** creates an editable approximation of the current reference. Drag a handle, double-click the graph to add a point, or enter exact Hz and dB values. Select **Remove** to delete the selected point. Use **Undo** or **Redo** for point edits. Custom targets support 2–32 points with straight segments on the log-frequency axis. Original five-point custom curves open with their existing anchors.
- **Deviation** compares unweighted RMS error before and after fitting over identical measured frequencies within the selected range and the usable sample rate. The report uses the raw primary measurement even if the fit uses smoothing or consensus. Personal tone is shown separately. Current editor L/R values reflect the existing filters against the proposed target. All figures are digital predictions before preamp.

Choose **Apply fit** to replace the numbered filters and enable automatic preamp. Personal tone stays separate. The **Restore previous** arrow beside Calibrate returns to the prior tuning. Use **Save as** to store the calibration with a named preset. In the main editor, **2.0** reopens correction settings and the custom target pencil opens the designer. The original **Auto Flat** workflow remains available for uncalibrated profiles.

| Compare sources | Design a target |
| --- | --- |
| ![Overlays for the four HD 660S2 measurements](images/calibration-sources.png) | ![Editing a five-point custom target](images/calibration-design.png) |
| ![Adaptive correction and effective strength](images/calibration-fit.png) | ![Regional RMS error with and without correction](images/calibration-report.png) |

#### When consensus is available

A candidate must have the same model, form, specific rig label and reference family, a different source and a different stored curve. Generic 711 and unknown rigs are excluded. Each pair must agree within 2 dB RMS from 40 Hz to 5 kHz after alignment. Verify the hardware revision and pads or tips before checking **Use in consensus**. Each selected source must pass against all others. The fitter takes the pointwise median after alignment and restores the primary level. Two sources give their mean. A blue dashed line displays the resulting baseline.

These checks cannot establish independent provenance or identical measurement conditions. They screen for candidates. For example, all four HD 660S2 entries can be overlaid but none shares a specific rig with another. The Rtings HMS II.3 entry uses a different reference from oratory1990. Avoid interpreting raw differences between rigs as unit-to-unit variation.

Reference IDs T1–T9 group AutoEq result target shapes after alignment at the grid point nearest 1 kHz. They include rig-specific compensation where supplied by AutoEq. The metadata comes from the pinned [AutoEq snapshot](https://github.com/jaakkopasanen/AutoEq/tree/7ae0f56d53074872b028649617a22bbb4232feb7). To regenerate it after rebuilding the catalog, run `python3 Tools/audit_measurements.py /path/to/AutoEq` and copy the generated `.build/audit-results/Calibration.json` into `Assets`.

### Advanced Auto Flat

Click **Advanced** beside Strength. Hover over it to check your mode and limits. Start with **Precise**, **Natural** or **Conservative**, then adjust the lower and upper limits in Hz, smoothing and six strength sliders. A changed combination displays **Custom**. **Cancel** leaves the current fit alone. **Apply** refits the active A/B slot using the selected target, global strength and both limits.

| Mode | Correction range | Measurement smoothing | Strength at 30 / 120 / 600 / 2500 / 6000 / 12000 Hz |
|---|---|---|---|
| Precise | 20–20,000 Hz | None | 100 / 100 / 100 / 100 / 100 / 100% |
| Natural | 20–12,000 Hz | Variable | 100 / 100 / 90 / 80 / 50 / 20% |
| Conservative | 30–8,000 Hz | 1/3 octave | 80 / 80 / 65 / 50 / 25 / 0% |

Precise preserves the original fitting behavior. Variable smoothing increases from 1/24 octave at 500 Hz to 1/3 octave at 8 kHz. Fixed widths use a Gaussian average of measured dB over log frequency. The graph and predicted response always use the original measurement.

Regional strength interpolates on a log frequency scale. At 80% global strength and 50% regional strength, the fitter requests 40% of the difference before the boost and cut limits. Correction tapers toward zero over up to one third of an octave inside restricted edges. Filter centers stay in range, but the response of a physical filter can extend outside it. The reference target and RMS continue to cover the full measurement. Save a preset to recall the applied options.

## Personal EQ 2.0

Select **Auto Flat** for the selected headphone correction, then adjust Bass, Mid and Treble under the graph. All three start at 0 dB. The controls work with any preset and leave its numbered filters unchanged. Bass and Treble use 120 Hz and 4 kHz shelves with Q 0.707. Mid uses a broad peaking filter with Q 0.8. Type a center frequency from 200 to 4000 Hz into the Mid field or use its 10 Hz stepper. The default is 1000 Hz. Each gain spans ±9 dB in 0.1 dB increments. The yellow predicted curve includes all three controls. Leave Auto preamp enabled to account for boosts.

Click the chevron beside **Personal EQ** to expand the controls below the graph. Choose **Five bands** to edit frequency, gain and Q directly in each row. Collapse the editor to keep only the quick gain sliders. Hover over a band to see its individual response in cyan. The tick below each slider marks 0 dB. Double-click the slider to reset just that gain. **Reset** restores the selected layout’s defaults and clears tilt and contrast. It leaves crossfeed alone.

### Tone & mix

Choose the sliders icon beside **Personal EQ** to open **Tone & mix**. In compact Listen, choose **Show response graph** to see the curves. Simple and Five bands share these adjustments. Each preset and A/B slot remembers its own settings. Applying a new calibration keeps them.

- **Tilt** starts at 0 dB/oct. Try −0.3 for a warmer balance or +0.3 for a brighter one. The range is ±1.5 dB/oct. Ten overlapping octave shelves approximate the slope, which softens near the ends of the audio band.
- **Pivot** selects where tilt adds 0 dB, from 200 to 4,000 Hz. It starts at 1,000 Hz. Other adjustments can still change the level there.
- **Contrast** adjusts bass below 250 Hz and treble above 4 kHz together by up to ±6 dB. Positive values bring out both ends. Negative values bring the midrange forward.
- **Reset tone shape** clears these three settings. **Bypass tone** suspends them along with the selected personal bands. Check Combined EQ to see their effect on the numbered filters.

**Headphone crossfeed** starts off. Try it with a recording that places an instrument entirely in one ear. Feed controls the share of the low-frequency difference sent across (1–30%, initially 15%). Cutoff sets the one-pole low-pass frequency (300–1,500 Hz, initially 700 Hz). Delay adds 0–0.50 ms to that signal, rounded to the nearest sample, initially 0.25 ms. Reset crossfeed also switches it off.

Contour applies the preamp and comparison gain, numbered filters and personal tone, then adds the filtered, delayed difference to one channel and subtracts it from the other. Equal channels stay equal. Stereo peaks can rise, so keep Auto preamp on. The wet signal enters loudness matching and the bypass fade before Inspect and output protection. Solo and matched bypass exclude crossfeed. Fixed matching estimates the power of uncorrelated stereo inputs. The perceived match can vary with the recording.

The graph shows EQ before mixing. Text exports include the EQ and preamp, including any extra headroom, and omit crossfeed. Parametric exports use ordinary shelves for the tone shape. Contour recognizes its comment and matching shelves on reimport to restore the controls once. GraphicEQ samples their combined response.

Choose **Edit curves** in Personal EQ to display the individual bands on the main graph. Each colored letter matches a band in the panel. Click a letter to select it for Frequency Inspect. If two handles overlap, select the band by name first.

- Drag up or down for gain. Shelf handles sit halfway up the shelf at its transition frequency. The readout shows the full shelf gain.
- Drag sideways for frequency, or hold Shift while dragging to keep the frequency fixed. In Simple, only Mid can move sideways.
- In Five bands, hold Option and drag up for higher Q or down for lower Q.

Hover over a letter to see its settings and available gestures. Hold **Shift** before dragging to see the fixed frequency line. Hold **Option** in Five bands to preview the approximate bandwidth. Press **Esc** during a drag to restore its starting values.

With Live EQ active and matched bypass off, hold **I** over a handle to listen to its frequency range. The graph dims frequencies outside the highlighted region. Release **I** to return to normal playback.

Right-click a letter to inspect for four seconds, edit precise values, reset gain, restore the band defaults or disable the band. **Esc** stops the preview early. Disabled bands keep their settings and display a gray handle and a crossed-out name. Right-click again and choose **Enable band** to restore processing.

Drag changes apply immediately. **Done** leaves curve editing and restores the previous graph scale and parametric filter visibility.

![Mid handle showing frequency, gain, Q and available gestures in Personal EQ](images/curve-help.png)

**Parametric EQ** starts collapsed. Its band count stays visible and its filters keep processing audio. Expand it to edit the numbered filters, add a band or zero the gains. Scroll the lower controls to reach more rows while the graph stays in place. Contour remembers both sections independently across launches.

Use the 0.1 dB steppers for small changes. A higher Q narrows a bell or changes the transition of a shelf.

| Band | Shape | Starting frequency from neutral |
|---|---|---:|
| Sub-bass | Low shelf | 55 Hz |
| Bass | Bell | 220 Hz |
| Mid | Bell | 1,000 Hz |
| Presence | Bell | 3,000 Hz |
| Air | High shelf | 9,500 Hz |

The first switch carries over any active bass and treble shelves at 120 Hz and 4 kHz and keeps your current mid frequency. This preserves the sound of existing tunings. Later switches recall each layout independently. Only one plays at a time. All five frequencies are editable from 20 Hz to 20 kHz and Q from 0.1 to 10. The engine limits frequencies near half the output sample rate.

**Bypass tone** temporarily removes the personal filters while keeping the underlying calibration. **Enable tone** brings them back. Editing a gain, frequency or Q also enables tone. The reset arrow restores just the active layout. Choose **Save as…** to keep both layouts and the bypass state in a Contour preset. Save a separate copy before opening older versions. External text exports contain the active filter response and do not preserve both editing layouts.

## Quality checks

Run `./qa.sh` for the isolated regression suite. Numeric fields accept either a period or comma as the decimal separator. The orange clipping warning suggests a preamp value without changing the manual setting. New presets saved from Auto Flat retain the fitting sample rate so unedited correction bands can be recalculated for another output rate. Presets that predate this metadata keep their stored bands.
