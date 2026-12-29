import SwiftUI

struct StudioSectionHelp:View {
    let title:String
    let text:String
    let p:StudioPalette
    @CalibrationState private var open=false
    var body:some View {
        Button {open.toggle()} label:{
            Image(systemName:"info.circle").frame(width:22,height:22).foregroundStyle(p.soft)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title+" help")
        .accessibilityHint(text)
        .help(text)
        .popover(isPresented:$open) {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Button("Done"){open=false}.keyboardShortcut(.cancelAction).buttonStyle(StudioKey(p:p,small:true))
                }
                Text(text).lineLimit(nil).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            }.padding(16).frame(width:320).foregroundStyle(p.ink).background(p.panel)
        }
    }
}

extension StudioPalette {
    var measuredBlue:Color {dark ? Color(red:0.51,green:0.75,blue:0.93):Color(red:0.14,green:0.36,blue:0.52)}
}

extension StudioTolerance {
    // Count the same measured points as the plot. Never extrapolate a partial file or
    // treat frequencies above the current rate's prediction limit as successful fits.
    func coverage(hz:[Double],range:ClosedRange<Double>,measured:[Double],predicted:[Double],
                  target:[Double],file:[Double?]?) -> (before:Int,after:Int,total:Int) {
        var before=0,after=0,total=0
        for i in predicted.indices where hz.indices.contains(i) && range.contains(hz[i]) {
            guard measured.indices.contains(i),target.indices.contains(i),
                  measured[i].isFinite,predicted[i].isFinite,target[i].isFinite else {continue}
            if let file, !file.indices.contains(i) || file[i]==nil {continue}
            let span=halfWidth(hz[i])
            if abs(measured[i]-target[i])<=span {before+=1}
            if abs(predicted[i]-target[i])<=span {after+=1}
            total+=1
        }
        return (before,after,total)
    }
}

extension Model {
    /// The same draft and immutable fit used by the graph. Never refit inside the commit.
    @discardableResult
    func applyStudioFit(_ preview:CalibrationPreview, config:Correction, original:Profile,
                        rate:Double, owner:EditKey) -> Bool {
        guard studioPreview, profile==original, self.rate==rate, key(usingB)==owner,
              !listening, audition==nil, transaction==nil, soloID==nil, !samples.isEmpty,
              !preview.stats.isEmpty, preview.profile.correction==config,
              preview.profile.fitRate==rate, preview.profile.headphoneID==profile.headphoneID,
              CalibrationCatalog.shared.entries[profile.headphoneID ?? CalibrationCatalog.starter] != nil,
              config.calibration != nil else {return false}
        if let file=config.calibration?.imported {
            guard file.valid(profile.headphoneID),config.target == .harman,
                  file.coverage.overlaps(config.options.low...config.options.high) else {return false}
        }
        edit("Apply calibration") {
            previous=original
            save("beforeFlat",original)
            draft=config
            applyCorrection(newSession:true,preview:preview.profile)
        }
        studioLayers.goal=nil
        studioLayers.target=true
        studioLayers.predicted=true
        return true
    }
}

struct StudioFlat:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    // Scope every asynchronous load and fit to one exact working profile and route.
    private struct Session:Hashable {
        let owner:EditKey
        let profile:Profile
        func hash(into hasher:inout Hasher) {
            hasher.combine(owner)
            hasher.combine(profile.headphoneID)
        }
    }

    private struct Host:View,Equatable {
        let m:Model
        let session:Session
        let p:StudioPalette
        let reserve:Double
        nonisolated static func ==(lhs:Self,rhs:Self)->Bool {
            lhs.m === rhs.m && lhs.session==rhs.session && lhs.p.dark==rhs.p.dark &&
            lhs.p.contrast==rhs.p.contrast && lhs.reserve==rhs.reserve
        }
        @CalibrationState private var starterConfirmed=false
        var body:some View {
            let profile=session.profile
            // Legacy profiles lack a source ID. Only the bundled bank and
            // established fits carry evidence for the default reference.
            if profile.headphoneID != nil || profile.correction != nil ||
                (profile.bands == Profile.hd.bands && profile.name == Profile.hd.name) || starterConfirmed {
                CalibrationEditor(model:m,studio:p)
            } else {
                VStack(spacing:16) {
                    Image(systemName:"headphones").font(.largeTitle).foregroundStyle(p.soft)
                    Text("Choose a measurement").font(.title2.bold())
                    Text("These filters have no linked measurement. Choose headphones to preview a correction.")
                        .foregroundStyle(p.soft).multilineTextAlignment(.center)
                    HStack {
                        Button("Choose headphones…"){m.openLibrary()}
                        Button("Use HD 660S2 reference"){starterConfirmed=true}
                        Button("Cancel"){m.showStudio(.personal)}
                    }
                }.padding().frame(maxWidth:.infinity,maxHeight:.infinity).studioPanel(p)
            }
        }
    }
    var body:some View {
        let session=Session(owner:m.key(m.usingB),profile:m.profile)
        Host(m:m,session:session,p:p,reserve:m.reservedDB)
            .equatable().id(session)
            .lineLimit(nil)
            .buttonStyle(StudioKey(p:p,small:true))
            .tint(p.accent)
    }
}

extension CalibrationEditor {
    @ViewBuilder func studioContent(_ p:StudioPalette)->some View {
        if let source=sources.first,source.id==(original.headphoneID ?? CalibrationCatalog.starter), !model.samples.isEmpty {
            GeometryReader { frame in
                let wide=frame.size.width>1120
                HStack(spacing:wide ? 18:12) {
                    VStack(alignment:.leading,spacing:10) {
                        studioTitle(source,p)
                        studioLegend(p)
                        CalibrationPlot(sources:sources,visible:visible,overlay:comparison,
                                        imported:prefs.imported,target:target,preview:active,
                                        design:expanded && page == .design,points:points,
                                        selected:$selected,checkpoint:checkpoint,studio:p,traceMode:expanded ? 0:mode,
                                        tolerance:expanded ? nil:tolerance,evaluated:evaluatedRange)
                            .frame(minHeight:90)
                            .background(p.plot,in:RoundedRectangle(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line))
                            .clipped()
                            .accessibilityLabel("Frequency response in decibels from 20 Hz to 20 kHz")
                        summary(p)
                        if !expanded && frame.size.height>510 {filterList(p)}
                    }.padding(wide ? 20:12).studioPanel(p)
                    if !expanded {
                        inspector(p).frame(width:wide ? min(365,frame.size.width*0.26):255).studioPanel(p)
                    }
                }
            }
        } else {
            VStack(spacing:15) {
                Image(systemName:"waveform.slash").font(.largeTitle).foregroundStyle(p.soft)
                Text("No compatible measurement").font(.title2.bold())
                Text("This preset has no supported source and target pair. Prediction and Auto Flat are unavailable.")
                    .foregroundStyle(p.soft).multilineTextAlignment(.center)
                HStack {
                    Button("Change headphones"){model.openLibrary()}
                    Button("Paste EQ…"){model.pasteEQ()}
                    Button("Back to Personal EQ"){model.showStudio(.personal)}
                }
            }.padding().frame(maxWidth:.infinity,maxHeight:.infinity).studioPanel(p)
        }
    }

    private func studioTitle(_ source:SourceCurve,_ p:StudioPalette)->some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Text("Auto Flat").font(.system(size:20,weight:.bold))
                StudioSectionHelp(title:"Auto Flat",text:"Preview a replacement for the numbered filters. RMS compares the primary measurement with the target before personal tone. Apply keeps your tone and opens Parametric EQ.",p:p)
                Spacer()
                if expanded {
                    ForEach(CalPage.allCases.filter{prefs.imported==nil || $0 != .design},id:\.self){item in
                        Button(item.rawValue){
                            if item == .design {design()} else {page=item}
                        }.buttonStyle(StudioKey(p:p,active:item==page,flat:true,small:true))
                    }
                    Button("Done"){expanded=false}
                } else {
                    Menu("Sources") {
                        Button("Measurements and file overlay…"){page = .sources; expanded=true}
                        Button("Paste EQ filters…"){model.pasteEQ()}
                    }.fixedSize()
                    Button("Headphones"){model.openLibrary()}
                }
            }
            HStack(spacing:8) {
                Text(prefs.imported?.rig ?? source.info.rig).font(.caption.bold())
                    .padding(5).foregroundStyle(p.signal).background(p.inset,in:RoundedRectangle(cornerRadius:5))
                Text(prefs.imported?.name ?? source.entry.model).font(.headline).lineLimit(1)
                    .truncationMode(.middle).help(source.entry.model)
            }
            HStack(spacing:5) {
                Text(prefs.imported?.source ?? (prefs.imported == nil ? source.entry.source:"Local file"))
                    .lineLimit(1).truncationMode(.middle)
                Text("· "+source.info.form+" · "+smoothing).lineLimit(1)
                StudioSectionHelp(title:"Measurement history",text:processing(source),p:p)
            }.font(.caption).foregroundStyle(p.soft)
        }
    }

    private var smoothing:String {
        prefs.adaptive ? "Adaptive smoothing":"Smoothing · "+config.options.smoothing.rawValue
    }

    private func processing(_ source:SourceCurve)->String {
        let range=prefs.imported?.coverage ?? 20...20000
        let input=prefs.imported == nil ? "Bundled":"Imported"
        let baseline=prefs.imported != nil || prefs.consensus.isEmpty ? "Single measurement":"Median of \(prefs.consensus.count+1) measurements"
        let limits=studioText("Coverage · %.0f–%.0f Hz",range.lowerBound,range.upperBound)
        let requested=studioText("Requested · %.0f–%.0f Hz",config.options.low,config.options.high)
        let count=active?.stats.first?.count ?? 0
        return [input+" · "+source.info.family,alignment,baseline,limits,"Source smoothing unknown",smoothing,requested,rangeText,"Evaluated points · \(count)"].joined(separator:"\n")
    }

    private var alignment:String {
        if let file=prefs.imported {
            return file.channel+studioText(" · %+.2f dB at 300–1,000 Hz",file.shift)
        }
        return "Bundled levels"
    }

    private func studioLegend(_ p:StudioPalette)->some View {
        HStack(spacing:8) {
            if mode != 2 || expanded {Text("┉ Measured").foregroundStyle(p.measuredBlue)}
            Text("┅ Target").foregroundStyle(p.signal)
            if mode != 1 || expanded {Text("━ Predicted").foregroundStyle(p.accent)}
            Spacer(minLength:2)
            if comparison != nil {Text("File · overlay only")}
            if expanded {
                if !prefs.consensus.isEmpty {Text("┄ Consensus")}
            } else {
                HStack(spacing:0) {
                    ForEach(0..<3,id:\.self){i in
                        Button(["Overlay","Before","After"][i]){mode=i}
                            .buttonStyle(StudioKey(p:p,active:i==mode,flat:true,small:true))
                            .accessibilityAddTraits(i==mode ? .isSelected:[])
                    }
                }.padding(2).background(p.inset,in:RoundedRectangle(cornerRadius:7))
            }
        }.font(.caption.weight(.medium)).lineLimit(1)
    }

    @ViewBuilder private func summary(_ p:StudioPalette)->some View {
        if expanded {
            ScrollView {
                Group {
                    switch page {
                    case .sources:sourcePanel
                    case .fit:controls
                    case .report:report
                    case .design:designer
                    }
                }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(minHeight:115,idealHeight:175,maxHeight:205)
             .background(p.inset,in:RoundedRectangle(cornerRadius:8))
        } else {
            HStack(spacing:9) {
                metric("Before · RMS",active?.stats.first.map{studioText("%.2f dB",$0.before)},p)
                metric("After · RMS",active?.stats.first.map{studioText("%.2f dB",$0.after)},p)
                metric("Used / budget",active.map{String($0.profile.bands.count)+" / "+String(prefs.budget)},p)
                metric("Fit preamp",active.map{fit in
                    var candidate=fit.profile
                    candidate.tone=original.tone
                    candidate.crossfeed=original.crossfeed
                    return studioText("%+.1f dB",model.frozen(candidate).trim)
                },p)
            }.frame(height:42)
            HStack {
                Text(rangeText).font(.caption).monospacedDigit().foregroundStyle(p.soft)
                Spacer()
                Button("Deviation…"){page = .report;expanded=true}
            }
        }
    }

    private var evaluatedRange:ClosedRange<Double>? {
        guard let fit=active else {return nil}
        let hz=CalibrationGrid.hz
        let range=config.options.low...config.options.high
        let coverage=prefs.imported?.coverage ?? range
        func valid(_ i:Int)->Bool {range.contains(hz[i]) && coverage.contains(hz[i])}
        guard let a=fit.predicted.indices.first(where:valid),let b=fit.predicted.indices.last(where:valid) else {return nil}
        return hz[a]...hz[b]
    }

    private var rangeText:String {
        guard let span=evaluatedRange else {return pending ? "Fitting…":"No samples in range"}
        return studioText("Evaluated · %.0f–%.0f Hz  ·  %.1f kHz",span.lowerBound,span.upperBound,rate/1000)
    }

    private func fitRange(_ p:StudioPalette)->some View {
        let options=Binding<FitOptions>(get:{config.options},set:{config.advanced=$0})
        return VStack(alignment:.leading,spacing:4) {
            Text("Fit range · Hz").font(.caption).foregroundStyle(p.soft)
            HStack(spacing:5) {
                NumberBox(value:options.low,limits:20...floor(config.options.high/1.1),step:10,label:"Fit from in Hz",defaultValue:20)
                Text("–")
                NumberBox(value:options.high,limits:ceil(config.options.low*1.1)...20000,step:100,label:"Fit through in Hz",defaultValue:20000)
            }
        }
    }

    @ViewBuilder private func toleranceSummary(_ p:StudioPalette)->some View {
        if let fit=active,let range=evaluatedRange,let raw=prefs.imported?.raw ?? sources.first?.raw {
            let scores=tolerance.coverage(hz:CalibrationGrid.hz,range:range,measured:raw,
                                          predicted:fit.predicted,target:target,file:prefs.imported?.levels)
            if scores.total>0 {
                let before=studioText("%.0f%%",100*Double(scores.before)/Double(scores.total))
                let after=studioText("%.0f%%",100*Double(scores.after)/Double(scores.total))
                HStack {
                    Text("Within range")
                    Spacer()
                    Text(before).foregroundStyle(p.measuredBlue)
                    Image(systemName:"arrow.right")
                    Text(after).foregroundStyle(p.accent)
                }.font(.caption.weight(.semibold)).monospacedDigit()
                .accessibilityElement(children:.ignore)
                .accessibilityLabel("Within target tolerance")
                .accessibilityValue("Before "+before+", after "+after)
                .help("Measured "+String(scores.before)+" and predicted "+String(scores.after)+" of "+String(scores.total)+" evaluated points within tolerance, before personal tone.")
            }
        }
    }

    private func toleranceControls(_ p:StudioPalette)->some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Toggle("Target tolerance",isOn:$tolerance.visible).toggleStyle(StudioSwitch(p:p))
                Spacer(minLength:0)
                StudioSectionHelp(title:"Target tolerance",text:"The shaded range shows your preferred distance from target in dB. Hover over the plot to check a frequency. These values affect only the display. Regional limits change the fit.",p:p)
            }
            if tolerance.visible {
                toleranceField("Below 200 Hz",$tolerance.bass,2)
                toleranceField("200 Hz–2 kHz",$tolerance.middle,1)
                toleranceField("Above 2 kHz",$tolerance.treble,3)
                toleranceSummary(p)
            }
        }
    }
    private func toleranceField(_ label:String,_ value:Binding<Double>,_ initial:Double)->some View {
        HStack(spacing:4) {
            Text(label).font(.caption)
            Spacer(minLength:0)
            Text("±")
            NumberBox(value:value,limits:0...12,step:0.5,label:label+" tolerance in dB",defaultValue:initial).frame(width:78)
            Text("dB").font(.caption)
        }
    }

    private func metric(_ name:String,_ value:String?,_ p:StudioPalette)->some View {
        HStack(spacing:8) {
            Rectangle().fill(p.line).frame(width:1)
            VStack(alignment:.leading,spacing:3){
                Text(name.uppercased()).font(.system(size:10,weight:.semibold)).foregroundStyle(p.soft)
                Text(value ?? "—").font(.system(size:15,weight:.semibold)).monospacedDigit()
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.lineLimit(1)
    }

    private func filterList(_ p:StudioPalette)->some View {
        ScrollView(.horizontal,showsIndicators:true) {
            HStack {
                ForEach(active?.profile.bands ?? []){band in
                    Text(studioText("%.0f Hz  %+.1f dB",band.hz,band.gain))
                        .font(.system(size:11,design:.monospaced))
                        .foregroundStyle(p.soft).padding(6).background(p.inset,in:RoundedRectangle(cornerRadius:5))
                }
            }
        }.frame(height:28)
    }

    private func inspector(_ p:StudioPalette)->some View {
        VStack(spacing:11) {
            HStack {
                Text("Correction").font(.system(size:19,weight:.bold))
                Spacer()
                Button("Reset"){
                    tolerance=StudioTolerance()
                    resetStudioFit()
                    mode=0
                }.buttonStyle(StudioKey(p:p,flat:true,small:true))
                .help("Reset correction settings and return to the bundled measurement")
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    fitRange(p)
                    Picker("Target",selection:Binding(get:{config.target},set:{setTarget($0)})) {
                        ForEach(TargetCurve.allCases,id:\.self){t in
                            Text(t == .harman ? "Source reference":t.rawValue).tag(t)
                        }
                    }.disabled(prefs.imported != nil)
                    HStack {
                        Text("Fitting")
                        Spacer()
                        Menu(config.options.preset?.rawValue ?? "Custom") {
                            ForEach(FitMode.allCases,id:\.self){fit in
                                Button(fit.rawValue) {config.advanced=fit.defaults;config.calibration?.adaptive=false}
                            }
                        }.frame(maxWidth:145)
                    }
                    Divider()
                    strip("Strength",$config.strength,0...100,1,"%.0f%%")
                    strip("Maximum boost",$config.limit,0...15,0.5,"%.1f dB")
                    Toggle("Limit cuts",isOn:Binding(get:{config.cutLimit != nil},set:{config.cutLimit=$0 ? 10:nil}))
                        .toggleStyle(StudioSwitch(p:p))
                        .help("Off allows unrestricted cuts. Turning it on sets a 10 dB limit.")
                    if config.cutLimit != nil {
                        strip("Maximum cut",Binding(get:{config.cutLimit ?? 10},set:{config.cutLimit=$0}),0...15,0.5,"%.1f dB")
                    }
                    strip("Filter budget",Binding(get:{Double(prefs.budget)},set:{config.calibration?.budget=Int($0.rounded())}),2...20,1,"%.0f")
                    toleranceControls(p)
                    Divider()
                    HStack {
                        Button("Advanced…"){page = .fit;expanded=true}
                        Button("Target…"){design();expanded=true}.disabled(prefs.imported != nil)
                    }
                    Button(config.limitsText){limits=true}
                        .popover(isPresented:$limits){CorrectionLimits(studio:p,draft:$config){limits=false}}
                    Text("Apply replaces filters in slot "+model.slotName+" and keeps personal tone.")
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                        .foregroundStyle(p.soft).padding(9).background(p.inset,in:RoundedRectangle(cornerRadius:7))
                }.padding(2)
            }
            HStack {
                Button("Cancel"){model.showStudio(.personal)}
                Spacer()
                Button(applyTitle){
                    guard let fit=active else {return}
                    if model.applyStudioFit(fit,config:config,original:original,rate:rate,owner:owner) {
                        model.showStudio(.parametric)
                    } else {
                        model.message="The active tuning changed. Check the current source and try again."
                    }
                }
                .buttonStyle(StudioKey(p:p,active:true))
                .help("Apply this fit and edit its filters in Parametric EQ.")
                .disabled(active?.stats.isEmpty != false || pendingFile != nil || model.soloID != nil || model.audition != nil)
            }
        }.padding(14)
    }

    private var applyTitle:String {
        if active==nil {return pending ? "Fitting…":"Unavailable"}
        if active?.stats.isEmpty==true {return "No samples"}
        return overlay==nil ? "Apply fit →":"Apply bundled fit"
    }

    private func strip(_ name:String,_ value:Binding<Double>,_ bounds:ClosedRange<Double>,_ step:Double,_ format:String)->some View {
        VStack(spacing:2) {
            HStack {
                Text(name)
                Spacer()
                Text(studioText(format,value.wrappedValue)).monospacedDigit().fontWeight(.semibold)
            }
            Slider(value:Binding(get:{value.wrappedValue},set:{value.wrappedValue=($0/step).rounded()*step}),in:bounds)
                .modifier(StudioTrack(p:studio ?? StudioPalette(dark:false),amount:(value.wrappedValue-bounds.lowerBound)/(bounds.upperBound-bounds.lowerBound)))
                .accessibilityLabel(name)
                .accessibilityValue(studioText(format,value.wrappedValue))
        }
    }
}
