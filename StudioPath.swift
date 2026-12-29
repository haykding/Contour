import SwiftUI
import AppKit
private typealias PathState<T> = SwiftUI.State<T>

enum StudioStage:String,CaseIterable {
    case input="Input", preamp="Preamp", parametric="Parametric", personal="Personal EQ"
    case crossfeed="Crossfeed", inspect="Inspect", limiter="Limiter", output="Output", device="Headphones"
    var symbol:String {
        switch self {
        case .input: "waveform"
        case .preamp: "plus.forwardslash.minus"
        case .parametric: "waveform.path"
        case .personal: "slider.vertical.3"
        case .crossfeed: "arrow.triangle.swap"
        case .inspect: "scope"
        case .limiter: "shield"
        case .output: "hifispeaker"
        case .device: "headphones"
        }
    }
}

extension Model {
    var meterIdentity:String { "\(route)/\(deviceUID)/\(rate)/\(live)/\(showLevels)/\(dryPath)/\(slotName)/\(listening)" }
    var inspectedProfile:Profile { audition?.candidate ?? profile }
    var dryPath:Bool { bypassed || audition?.original != nil }
    var pathSummary:String {
        if !live {return failure == nil ? "Off · configured path only":"Stopped · configured path only"}
        if audition != nil {return dryPath ? "Audition · matched dry":"Audition"}
        if dryPath {return "Matched dry → protection"}
        if soloID != nil {return "Solo · one filter"}
        return "Live · slot "+slotName
    }
    var visibleStages:[StudioStage] {
        StudioStage.allCases.filter {
            switch $0 {
            case .crossfeed: inspectedProfile.headphoneMix.enabled
            case .inspect: inspecting != nil
            default: true
            }
        }
    }
    func stageStatus(_ stage:StudioStage)->String {
        let config=inspectedProfile
        let solo=soloID != nil && audition==nil
        switch stage {
        case .input: return rateLabel(self)
        case .preamp: return dryPath ? "Skipped":studioText("%+.1f dB",audition==nil ? playbackTrim:(studioHold==nil ? config.trim:referenceTrim))
        case .parametric:
            let count=config.bands.filter{$0.enabled}.count
            return dryPath ? "Skipped":solo ? "Solo":count==1 ? "1 filter":"\(count) filters"
        case .personal: return dryPath || solo || config.toneSettings.bypass ? "Skipped":config.toneSettings.usePersonal ? "Five bands":"Simple"
        case .crossfeed: return dryPath || solo ? "Skipped":config.headphoneMix.enabled ? studioText("%.0f%%",config.headphoneMix.percent):"Off"
        case .inspect: return inspecting.map{studioText("%.0f Hz",$0.hz)} ?? "Off"
        case .limiter: return limiterEnabled ? studioText("%.1f %@",ceilingDB,truePeak ? "dBTP":"dBFS"):"Off"
        case .output: return device
        case .device: return Headphones.item(config.headphoneID)?.model ?? (config == .hd ? "HD 660S2":"Profile")
        }
    }
}

struct StudioPath:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let wide:Bool
    var body:some View {
        if !m.listening {
            StudioLevels(m:m,p:p,compact:true,routeWide:wide).id(m.meterIdentity)
        }
    }
}

struct StudioInspector:View {
    @ObservedObject var m:Model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    private var p:StudioPalette { StudioPalette(dark:m.studioDark,contrast:contrast == .increased) }
    private var stage:StudioStage {m.inspectorStage}
    private var config:Profile {m.inspectedProfile}
    private func gain(_ value:Double)->String {studioText("%+.2f dB",value)}
    var body:some View {
        VStack(spacing:14){
            HStack {
                Label("Audio inspector",systemImage:"scope").font(.title2.bold())
                Text(m.pathSummary).foregroundStyle(p.soft)
                Spacer()
                Button("Done"){dismiss()}.keyboardShortcut(.cancelAction).buttonStyle(StudioKey(p:p,active:true))
            }
            if !m.listening {
                HStack(spacing:14) {
                    VStack(spacing:3){
                        ForEach(StudioStage.allCases,id:\.self){item in
                            Button {m.inspectorStage=item} label:{
                                HStack {
                                    Image(systemName:item.symbol).frame(width:22)
                                    VStack(alignment:.leading,spacing:2){
                                        Text(item.rawValue).fontWeight(.semibold)
                                        Text(m.stageStatus(item)).font(.caption).foregroundStyle(p.soft).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer(minLength:0)
                                }.padding(.horizontal,10).frame(height:48)
                                .background(item==stage ? p.selected:p.panel,in:RoundedRectangle(cornerRadius:7))
                                .overlay(alignment:.leading){if item==stage {Capsule().fill(p.accent).frame(width:3,height:28)}}
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(item==stage ? .isSelected:[])
                        }
                    }.padding(9).frame(width:180).frame(maxHeight:.infinity).studioPanel(p)
                    VStack(spacing:12){
                        HStack{
                            Label(stage.rawValue,systemImage:stage.symbol).font(.title2.bold())
                            StudioSectionHelp(title:stage.rawValue,text:stageHelp,p:p).id(stage)
                            Spacer()
                            action.disabled(m.audition != nil || m.studioPreview)
                        }
                        ScrollView {
                            VStack(alignment:.leading,spacing:10) {
                                details
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
                        }.id(stage)
                        p.line.frame(height:1)
                        StudioLevels(m:m,p:p,compact:false).id(m.meterIdentity)
                    }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity).studioPanel(p)
                }
            }
        }.padding(18).frame(width:760,height:570).foregroundStyle(p.ink).background(p.window)
        .tint(p.accent).preferredColorScheme(m.studioDark ? .dark:.light)
        .buttonStyle(StudioKey(p:p,small:true))
    }
    private func navigate(_ page:StudioPage) {dismiss();m.showStudio(page)}
    @ViewBuilder private var action:some View {
        switch stage {
        case .input,.output: Button("Devices →"){navigate(.devices)}
        case .parametric,.inspect: Button("Parametric EQ →"){navigate(.parametric)}
        case .personal: Button("Personal EQ →"){navigate(.personal)}
        case .device: Button("Headphone library →"){navigate(.headphones)}
        case .crossfeed:
            Button("Tone & mix…"){m.openToneShape()}
                .popover(isPresented:$m.showingToneShape){StudioMixPanel(m:m,p:p).frame(width:350,height:445).background(p.panel).foregroundStyle(p.ink)}
        case .preamp:
            Button("Edit preamp…"){m.preampOpen=true}
                .popover(isPresented:$m.preampOpen){PreampEditor(m:m,studio:p)}
        case .limiter:
            Button("Protection…"){m.showingProtection=true}
                .popover(isPresented:$m.showingProtection){OutputProtection(m:m,meter:m.peakMeter,studio:p)}
        }
    }
    private func row(_ key:String,_ value:String)->some View {
        HStack(alignment:.firstTextBaseline,spacing:12){
            Text(key).foregroundStyle(p.soft)
            Spacer(minLength:0)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }.padding(.vertical,3).accessibilityElement(children:.combine)
    }
    private var stageHelp:String {
        switch stage {
        case .input:return "Stereo sample peaks before preamp. Levels pause during tuning transitions."
        case .preamp:return "Matched dry bypasses gain, correction, tone and crossfeed. It rejoins before Frequency Inspect and protection."
        case .parametric,.personal:return "The graph shows configured filters before protection. The stage meter shows the actual output of this filter bank."
        case .crossfeed:return "Only the opposite-channel contribution is delayed. The limiter adds a separate delay."
        case .inspect:return "Select a band and hold I during playback. Release to restore the full signal."
        case .limiter:return "Both tuned and matched dry audio pass through protection. A final clamp remains active with the limiter off."
        case .output:return "Known delay covers limiter buffering only. Capture and hardware latency, sharing mode and downstream gain are unknown."
        case .device:return "The profile describes tuning. It cannot identify connected headphones. Manual DAC notes never change hardware."
        }
    }
    private func note(_ value:String)->some View {
        Text(value).font(.callout).foregroundStyle(p.soft).fixedSize(horizontal:false,vertical:true)
    }
    private var plotProfile:Profile {
        var result=config
        result.tone=nil
        if stage == .personal {result.bands=config.toneSettings.filters(at:m.rate)}
        else if let solo=m.soloID {result.bands.removeAll{$0.id != solo}}
        return result
    }
    @ViewBuilder private var details:some View {
        if m.stageStatus(stage)=="Skipped" {Text("Skipped · configured values below").foregroundStyle(p.accent)}
        switch stage {
        case .input:
            row("Capture",m.live ? "Stereo Float32":"Inactive")
            row("Rate",rateLabel(m))
            TimelineView(.periodic(from:.now,by:0.5)){_ in
                row("Callbacks",m.live ? (m.monitor.advanced ? (ProcessInfo.processInfo.systemUptime-m.monitor.progress>1 ? "Stale":"Advancing"):"Waiting"):"Stopped")
            }
            row("Tuning",config.name)
            row("Tuning transition","512-frame crossfade")
            if let error=m.failure {note(error.fault.explanation)}
        case .preamp:
            let trim=m.audition==nil ? m.preamp:(m.studioHold==nil ? config.trim:m.referenceTrim)
            let offset=m.audition==nil ? m.comparisonDB:0
            row(m.studioHold != nil && !m.dryPath ? "Reference gain":(config.auto ? "Automatic preamp":"Manual preamp"),gain(trim))
            row("A/B adjustment",m.matchAB && m.other != nil && m.soloID==nil && m.audition==nil ? "IEC fixed · "+gain(offset):"Off or unavailable")
            row("Combined wet gain",gain(trim+offset))
            row("Matched dry",m.dryPath ? (m.adaptiveMatch ? "Adaptive LUFS":"IEC fixed"):"Off")

        case .parametric,.personal:
            StudioProfilePlot(profile:plotProfile,rate:m.rate,p:p).frame(height:159)
            row("Filter response",stage == .personal ? (config.toneSettings.usePersonal ? "Five bands":"Simple"):(config.fitRate==nil ? "Parametric EQ":"Auto Flat"))
            row("Enabled filters","\(plotProfile.bands.filter{$0.enabled}.count)")

        case .crossfeed:
            let mix=config.headphoneMix
            row("Mix",studioText("%.1f%%",mix.percent))
            row("Cutoff",studioText("%.0f Hz",mix.cutoff))
            row("Mixed channel delay","\(mix.dsp(at:m.rate).delay) frames")

        case .inspect:
            row("Frequency Inspect",m.stageStatus(.inspect))
            note("Hold I to inspect a selected band")
        case .limiter:
            row("Detection",m.limiterEnabled ? (m.truePeak ? "8× true peak":"Sample peak"):"Off")
            row("Ceiling",m.stageStatus(.limiter))
            row("Limiter buffering",m.pathDelay)
            row("Final clamp","±1 · stereo Float32")
            note("Final clamp always active")
        case .output:
            row("Current output",m.device)
            row("Physical format",m.deviceUID.isEmpty ? "Unavailable":String(cString:physicalFormat(m.route)))
            row("Digital output","Stereo Float32 · clamped")
            row("Known DSP delay",m.pathDelay)
            note("Hardware latency and gain unknown")
        case .device:
            let manual=m.deviceNotes[m.deviceUID]?.manual
            row("Tuning profile",config.name)
            row("System output",m.device)
            row("Manual DAC volume",manual?.volume.map(gain) ?? "Unknown")
            row("Manual DAC gain",manual?.gain?.label ?? "Unknown")
            note("Digital levels cannot determine listening volume.")
        }
    }
}

// Consume the existing main-thread snapshots in a small view. The inspector
// suspends the summary reader. Hold only freezes the values painted here.
struct StudioLevels:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let compact:Bool
    var routeWide:Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ObservedObject private var graphRefresh=GraphRefresh.shared
    @PathState private var held=false
    @PathState private var sample:Snapshot?
    @PathState private var stale=false
    private struct Snapshot {
        let path:PathReading?
        let frame:LevelReading?
        let reduction:Double
        let clipped:UInt32
        let peak:Double?
        let match:String
    }
    private var active:Bool { m.live && !m.listening && (!compact || (!m.showPath && m.showLevels)) }
    private var status:String {
        if !m.live {return "Inactive"}
        if stale {return "Stale"}
        if !m.showLevels {return "Meters off"}
        return (routeWide == nil ? sample?.frame==nil : sample?.path==nil) ? "Waiting":held ? "Held · dBFS":"dBFS"
    }
    private func db(_ value:Double?)->String {
        guard let value else {return "—"}
        guard value>0 else {return "Silent"}
        return value<0.000001 ? "< −120" : studioText("%.1f",20*log10(value))
    }
    private func pair(_ name:String,_ channels:StereoLevel?)->some View {
        VStack(spacing:4){
            HStack {
                Text(name).tracking(0.6)
                Spacer()
                if compact {Text(status)}
            }.font(.system(size:10,weight:.semibold,design:.monospaced))
            ForEach(0..<2){i in
                let channel=i==0 ? channels?.left:channels?.right
                let value=channel?.peak
                let level=value.map{20*log10(max($0,1e-12))} ?? -200
                HStack(spacing:5){
                    Text(i==0 ? "L":"R")
                    Canvas{ctx,size in
                        for j in 0..<30 {
                            let dx=size.width/30
                            ctx.fill(Path(CGRect(x:dx*CGFloat(j),y:0,width:max(1,dx-1.6),height:size.height)),with:.color(level >= -60+Double(j)*60/29 ? level>0 ? p.accent:p.signal:p.line))
                        }
                    }.frame(height:7)
                    Text(db(value)).frame(width:52,alignment:.trailing)
                }.font(.system(size:11,design:.monospaced))
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(name+(i==0 ? " left":" right")).accessibilityValue(db(value)+(level > -200 ? " dBFS":""))
            }
        }
    }
    private var standardLevels:some View {
        VStack(spacing:8){
            if compact {
                pair(m.meterPre ? "BEFORE LIMITER":"AFTER CLAMP",m.meterPre ? sample?.frame?.pre:sample?.frame?.post)
            } else {
                HStack{
                    Text("Stereo sample peaks").fontWeight(.semibold)
                    Text(status)
                    Spacer()
                    if held {Text("Frozen").foregroundStyle(p.accent)}
                    Button(held ? "Resume":"Hold"){held.toggle()}.disabled(sample==nil)
                        .help("Freeze the display only. Audio keeps running.")
                }
                HStack(spacing:20){
                    if [.input,.preamp,.parametric,.personal,.crossfeed].contains(m.inspectorStage) {
                        pair(m.inspectorStage == .input ? "INPUT":"AFTER "+m.inspectorStage.rawValue.uppercased(),
                             stereo(after:m.inspectorStage))
                    } else {
                        pair("BEFORE LIMITER",sample?.frame?.pre)
                    }
                    pair("AFTER CLAMP",sample?.frame?.post)
                }
                HStack {
                    Text("Before clamp "+db(sample?.peak)+" dBFS")
                    Spacer()
                    if m.meterGR {Text("Reduction "+(sample.map{studioText("%.1f",$0.reduction)} ?? "—")+" dB")}
                    Spacer()
                    Text("Clipped frames "+(sample.map{String($0.clipped)} ?? "—"))
                }.font(.caption.monospacedDigit())
                HStack{
                    Text("Output max L / R   "+db(sample?.frame?.post.left.maximum)+" / "+db(sample?.frame?.post.right.maximum)+" dBTP")
                    Spacer()
                    if m.dryPath {Text(sample?.match ?? "—")}
                }.font(.caption.monospacedDigit())
            }
        }
    }
    var body:some View {
        Group {
            if let wide=routeWide { routePanel(wide) }
            else { standardLevels }
        }.foregroundStyle(p.soft)
        .task(id:active){
            sample=nil;held=false;stale=false
            guard active else {return}
            var last=ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let now=ProcessInfo.processInfo.systemUptime
                let visible=NSApp.occlusionState.contains(.visible)
                var frame=LevelReading()
                var path=PathReading()
                let enabled=visible && m.showLevels
                let pathRead=enabled && (!compact || routeWide != nil) && readPathLevels(&path) != 0
                let frameRead=enabled && routeWide == nil && readLevels(&frame) != 0
                let received=routeWide == nil ? frameRead:pathRead
                if received {last=now}
                let expired = !visible || now-m.monitor.progress>1 || (m.showLevels && now-last>1)
                if stale != expired {stale=expired}
                if expired {
                    if sample != nil {sample=nil;held=false}
                } else if m.monitor.advanced && (received || !m.showLevels) {
                    if let old=sample?.frame, old.generation != frame.generation {held=false}
                    if let old=sample?.path, pathRead && old.generation != path.generation {held=false}
                    if !held {
                        let peak=m.peakMeter
                        let reduction=pathRead ? max(0,-20*log10(max(path.gain,1e-12))):peak.reduction
                        sample=Snapshot(path:pathRead ? path:nil,frame:frameRead ? frame:nil,
                                        reduction:reduction,clipped:peak.clipped,peak:peak.pathPeak,match:peak.matchText)
                    }
                }
                let interval = !visible ? 500 : graphRefresh.slow(reduced) ? 250 : held || !m.showLevels ? 80 : 17
                try? await Task.sleep(for:.milliseconds(interval))
            }
        }
    }
}

private extension StudioLevels {
    func routePanel(_ wide:Bool)->some View {
        let stages=m.visibleStages
        return VStack(spacing:0) {
            HStack(spacing:10) {
                Text("Signal path").font(.system(size:wide ? 18:15,weight:.bold)).foregroundStyle(p.ink)
                Text(m.live ? "L / R · "+status:"Live EQ off").font(.callout)
                Spacer()
                Text(m.pathSummary).font(.system(size:12,design:.monospaced)).minimumScaleFactor(0.85)
                if let sample, active, !stale {
                    if sample.clipped>0 {
                        Text("Clipped \(sample.clipped)").foregroundStyle(p.accent)
                            .help("Frames clipped at the final clamp")
                    } else if m.limiterEnabled && m.meterGR && sample.path != nil {
                        Text(studioText("GR %.1f dB",sample.reduction)).monospacedDigit()
                            .help("Limiter gain reduction")
                    }
                }
                if m.excess>0.05 && !m.dryPath && m.audition==nil {
                    Button(studioText("△ Clip risk · +%.1f dB",m.excess)){
                        m.inspectorStage = .preamp
                        m.showPath=true
                    }.help("Inspect preamp and headroom")
                }
                Button(held ? "Resume meters":"Hold meters"){held.toggle()}
                    .disabled(sample?.path==nil)
                    .help("Freeze meter readings without changing playback")
                Button("Inspector ↗"){m.showPath=true}
            }.frame(height:wide ? 55:42).buttonStyle(StudioKey(p:p,small:!wide))
            GeometryReader { area in
                let width=area.size.width
                let n=CGFloat(stages.count)
                let link=min(96,max(25,min(width*0.057,(width-n*85)/(n-1))))
                let cell=(width-link*(n-1))/n
                let branch:StudioStage = !m.live ? .output:(stages.contains(.inspect) ? .inspect:.limiter)
                let index=CGFloat(stages.firstIndex(of:branch) ?? 4)
                VStack(spacing:0){
                    HStack(spacing:0){
                        ForEach(stages,id:\.self){stage in
                            if stage != .input { tap(stage).frame(width:link) }
                            routeNode(stage,wide && cell>=99).frame(width:cell)
                        }
                    }.frame(height:wide ? 92:70)
                    bypassBranch(start:cell/2,length:index*(cell+link))
                }
            }.frame(height:wide ? 122:96)
        }.padding(.horizontal,wide ? 19:10).padding(.bottom,wide ? 12:6)
    }

    func routeNode(_ stage:StudioStage,_ large:Bool)->some View {
        let label=m.stageStatus(stage)
        let selected=m.inspectorStage==stage
        let skipped=label=="Skipped" || label=="Off" || label=="0 filters"
        let running=m.live && !skipped && stage != .device && !stale && m.monitor.advanced
        return Button {
            m.inspectorStage=stage
            m.showPath=true
        } label:{
            VStack(spacing:large ? 5:3){
                Image(systemName:stage.symbol).font(.system(size:large ? 21:16))
                    .foregroundStyle(selected ? p.accent:running ? p.signal:p.soft)
                Text(stage.rawValue).font(.system(size:large ? 14:12,weight:.semibold))
                    .minimumScaleFactor(0.82).foregroundStyle(p.ink)
                Text(label).font(.system(size:large ? 12:11)).truncationMode(.middle).foregroundStyle(p.soft)
            }.padding(.horizontal,3).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(selected ? p.selected:p.inset,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(selected ? p.hot:p.line,lineWidth:selected ? 2:1))
        }.buttonStyle(.plain).help("Inspect "+stage.rawValue+" · "+label)
            .accessibilityLabel("Inspect "+stage.rawValue).accessibilityValue(label)
    }

    func bypassBranch(start:CGFloat,length:CGFloat)->some View {
        let active=m.dryPath || !m.live
        let color=active ? p.accent:p.soft
        return ZStack(alignment:.leading){
            Path { path in
                path.move(to:CGPoint(x:start,y:0))
                path.addLine(to:CGPoint(x:start,y:15))
                path.addLine(to:CGPoint(x:start+length,y:15))
                path.addLine(to:CGPoint(x:start+length,y:0))
            }.stroke(color,style:StrokeStyle(lineWidth:active ? 1.6:1,dash:active ? []:[4,5]))
            Image(systemName:"chevron.up").font(.system(size:10)).position(x:start+length,y:4)
            Text(m.live ? (m.dryPath ? "Matched bypass · "+(sample?.match ?? "Active"):"Matched bypass"):"Direct output").font(.system(size:12,weight:.semibold))
                .padding(.horizontal,14).background(p.panel).position(x:start+length/2,y:15)
        }.foregroundStyle(color).accessibilityHidden(true)
    }

    func stereo(after stage:StudioStage)->StereoLevel? {
        guard active, !stale, let path=sample?.path, (path.dry != 0)==m.dryPath else {return nil}
        let pair:PathPair
        switch stage {
        case .input: pair=path.input
        case .preamp: guard !m.dryPath else {return nil}; pair=path.trim
        case .parametric: guard !m.dryPath else {return nil}; pair=path.parametric
        case .personal: guard !m.dryPath else {return nil}; pair=path.personal
        case .crossfeed: guard !m.dryPath else {return nil}; pair=path.crossfeed
        case .inspect: pair=path.pre
        case .limiter: pair=path.post
        case .output,.device: return nil
        }
        var result=StereoLevel()
        result.left.peak=pair.left
        result.right.peak=pair.right
        return result
    }

    func tap(_ stage:StudioStage)->some View {
        // Link labels identify a boundary. There is no meter beyond the DAC.
        let values:StereoLevel?
        let source:String
        switch stage {
        case .preamp: values=stereo(after:.input);source="Input"
        case .parametric: values=stereo(after:.preamp);source="After preamp"
        case .personal: values=stereo(after:.parametric);source="After Parametric EQ"
        case .crossfeed: values=stereo(after:.personal);source="After Personal EQ"
        case .inspect:
            if active, !stale, let path=sample?.path, (path.dry != 0)==m.dryPath {
                var meter=StereoLevel()
                meter.left.peak=path.beforeInspect.left
                meter.right.peak=path.beforeInspect.right
                values=meter
            } else { values=nil }
            source="Before Inspect"
        case .limiter: values=stereo(after:.inspect);source="Before limiter"
        case .output: values=stereo(after:.limiter);source="After clamp"
        default: values=nil;source="Hardware level unavailable"
        }
        let visible=stage != .device && (!m.dryPath || [.inspect,.limiter,.output].contains(stage))
        let peak=values.map{max($0.left.peak,$0.right.peak)}
        return ZStack {
            Rectangle().fill(p.line).frame(height:1)
            Image(systemName:"arrowtriangle.right.fill").font(.system(size:7)).frame(maxWidth:.infinity,alignment:.trailing)
            if visible {
                VStack(spacing:6){
                    Text(db(peak)).font(.system(size:11,design:.monospaced)).foregroundStyle(p.ink).minimumScaleFactor(0.7)
                    Canvas { ctx,size in
                        for row in 0...1 {
                            let value=row==0 ? values?.left.peak:values?.right.peak
                            let level=20*log10(max(value ?? 0,1e-12))
                            let dx=size.width/13
                            for i in 0..<13 {
                                let rect=CGRect(x:CGFloat(i)*dx,y:CGFloat(row)*9,width:max(0.6,dx-1),height:7)
                                let ink=level >= -60+Double(i)*5 ? (level>0 ? p.accent:p.signal):p.line
                                ctx.fill(Path(rect),with:.color(ink))
                            }
                        }
                    }.frame(height:16).padding(2).background(p.panel)
                    Text("dBFS").font(.system(size:10)).minimumScaleFactor(0.7)
                }.padding(.horizontal,2)
            }
        }.accessibilityElement(children:.ignore)
            .accessibilityLabel(source)
            .accessibilityValue(values.map{"Left "+db($0.left.peak)+" right "+db($0.right.peak)+" dBFS"} ?? "Unavailable")
            .accessibilityHidden(!visible)
            .help(source)
    }
}
