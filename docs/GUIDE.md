# Contour user guide

[Install Contour](INSTALL.md) and open it from Applications. The app starts with live processing off. Edits to the working curve persist across launches. Use Save as before switching presets to keep your own versions.

## macOS controls

The sliders icon in the macOS menu bar keeps Contour accessible when the editor is closed. **Show Contour** reopens it. Closing the window leaves a running audio session active. **Quit Contour** stops processing. Live EQ, matched bypass, A/B, preset selection, import and export are available from the menu bar.

**Audio → Launch at Login** uses [Apple's login item service](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). Keep the app in a stable location. If macOS requests approval, allow Contour in System Settings → General → Login Items. Launching Contour does not automatically start live processing.

### Device profiles

With your output selected in macOS, open **Audio → Automatic preset** or the menu bar equivalent. **Use current tuning** stores a snapshot for that device. **Assign a preset** stores and selects one of the listed profiles. Repeat for each device. Assignments use the Core Audio device UID and are independent of the preset library. To update a snapshot after editing, use **Use current tuning** again. The removal submenu also lists disconnected devices.

When the app starts or the default output changes, a matching assignment loads into the current slot. Live EQ only resumes on a supported assigned output if it was running before the switch. Unassigned outputs leave processing off. A change of sample rate refits eligible Auto Flat filters.

### Keyboard shortcuts

Open **Help → Keyboard Shortcuts** with **⌘/**. The **?** button under the graph opens the same reference while editing curves.

<img width="620" src="images/shortcuts.png" alt="Contour keyboard shortcuts grouped by Personal EQ, playback, presets, calibration and optional global controls">

| Action | In Contour | Optional global shortcut |
|---|---|---|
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

Use **File → Import EQ Preset…** for UTF-8 text. **Save** adds a unique name to the library without changing playback. **Save and Select** also replaces the active tuning. **File → Export EQ Preset** exports the applied filters, active tone adjustments and current preamp. End solo first. These text formats store the sound settings, not Auto Flat editing options or A/B session state.

- [Equalizer APO](https://sourceforge.net/p/equalizerapo/wiki/Configuration%20reference/) supports stereo preamp, on/off filters, left/right routing, peaks, notches and low/high shelves. Only EQ data is read. Includes, executable expressions, convolution and other processing commands are rejected.
- [AutoEq ParametricEQ](https://github.com/jaakkopasanen/AutoEq/blob/master/results/oratory1990/over-ear/Sennheiser%20HD%20660S2/Sennheiser%20HD%20660S2%20ParametricEQ.txt) and FixedBandEQ text with standard PK, LSC and HSC filters can be imported. Parametric export uses enabled stereo filters. Choose Equalizer APO for split channels and notches.
- **GraphicEQ** represents a stereo response curve. Export includes preamp in the sampled values. Import approximates the curve with up to 20 parametric filters at the current rate. Check the result before listening, especially for narrow notches.

## Compare two tunings

Your current tuning starts in **A**. Select **B** to start with a copy, then adjust a slider or choose another preset. Click A or B, or press **⌘⇧X**, to switch between them. Each side retains its filters, tone, correction and preamp across launches. Apply pending Auto Flat changes before quitting to keep them. Use the arrow beside A/B to copy the active tuning over the other side. Contour asks before replacing an existing tuning.

**Match A/B** is optional and starts off. Enable it in the bottom bar, the Audio menu or the menu bar utility. Select the other slot once to initialize it if needed. With Live EQ on, switch between A and B using **⌘⇧X**. The bottom bar shows the selected slot’s playback adjustment. For example, “A −2.50 dB” means Contour is turning A down by 2.50 dB to match B. The quieter slot stays at 0.00 dB adjustment. This preference persists across launches.

Contour estimates both levels using the same fixed IEC programme spectrum and K-weighting, including active filters, personal tone and each slot’s preamp. Edits recalculate the adjustment. The comparison never boosts either slot or changes system volume, saved preamps or exports. Solo suspends matching. Matched bypass follows the adjusted playback level using the existing bypass setting. Individual recordings and limiter activity can still affect perceived loudness.

With **Live EQ** on, press **Matched bypass** or **⌘⇧B** to hear unfiltered audio. Press again to return. The graph continues to show your tuning. Switching sides or choosing a preset also returns to filtered audio. Bypass is temporary and starts off at launch. Turning Live EQ off removes the tap and returns to normal system playback without attenuation.

Choose **Audio → Bypass matching** or **Bypass matching** in the menu bar utility. Contour remembers this choice across launches. Both modes crossfade over 512 frames and attenuate the dry signal only. If matching would require a boost, the gain stops at 0 dB. A and B keep their separate preamps.

- **Fixed · IEC 60268-1** (default) estimates a constant offset using the [simulated programme spectrum, Table 2](https://meganorm.ru/Data2/1/4293759/4293759039.pdf#page=11). No noise is played. Contour interpolates relative third-octave levels in dB on a logarithmic grid from 20 Hz to about 20 kHz, limited by the device rate. It applies BS.1770 K-weighting to the reference and compares the summed stereo power before and after the filters, tone and preamp. **IEC fixed** displays the resulting bypass gain. It stays constant as the music changes. Editing a tuning while bypassed ramps to the new offset over 100 ms. This reference estimate cannot guarantee equal perceived loudness for every recording or headphone.
- **Adaptive · Short-term LUFS** starts from the IEC estimate and follows the actual audio, including during bypass. It compares K-weighted stereo loudness using [ITU-R BS.1770](https://www.itu.int/rec/R-REC-BS.1770/en) and a rolling [EBU short-term window](https://tech.ebu.ch/files/live/sites/tech/files/shared/tech/tech3341.pdf). **Measuring** starts applying live estimates after 400 ms. **LUFS match** appears after three seconds. Compensation updates every 100 ms, which can change bypass dynamics. **Hold** freezes the gain during very quiet passages.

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

- **Sources** overlays measurements for the exact model name. The primary measurement stays white. Select a different primary in the headphone browser. Overlay checkboxes only affect visibility. The dashed mint line shows the target and yellow shows the predicted response of the primary measurement with the proposed filters. Hover for frequency, measured level, target, predicted level and effective correction strength.
- **Correction** sets the frequency range, global and regional strengths, filter budget (2–20), smoothing and limits. Adaptive smoothing starts at 1/12 octave, widens to one octave near 20 kHz and widens earlier when sources disagree. Turn it off to choose another smoothing policy.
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

Click the chevron beside **Personal EQ** to expand the controls below the graph. Choose **Five bands** to edit frequency, gain and Q directly in each row. Collapse the editor to keep only the quick gain sliders. Hover over a band to see its individual response in cyan. The tick below each slider marks 0 dB. Double-click the slider to reset just that gain. **Reset** restores the selected layout’s defaults.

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
