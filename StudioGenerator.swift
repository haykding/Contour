import SwiftUI
import AppKit

enum HeardShape:String,CaseIterable {
    case peak="Peak",dip="Dip",broadPeak="Broad peak",broadDip="Broad dip"
    var gain:Double {self == .peak || self == .broadPeak ? -2 : 1}
    func q(_ frequency:Double)->Double {
        if self == .broadPeak || self == .broadDip {return 1}
        return frequency >= 3000 ? 6 : frequency >= 500 ? 4 : 2
    }
    var hint:String {gain<0 ? "Cut 2 dB":"Boost 1 dB"}
}

// Control state only. The device callback owns the oscillator and sweep clock.
@MainActor final class StudioProbeState: ObservableObject {
    struct Mark: Identifiable {
        let id = UUID()
        let hz: Double
        let tag: String
        let channel: Int
    }
    @Published var expanded = false
    @Published var picking = false
    @Published var wave = "Sine"
    @Published var level = -54
    @Published var width = 1.0/3
    @Published var ear = 0
    @Published var mode = 0
    @Published var hz = 1000.0
    @Published var start = 500.0
    @Published var end = 2000.0
    @Published var speed = 1.0
    @Published var loop = false
    @Published var tag = "Harsh"
    @Published private(set) var marks = [Mark]()
    @Published private(set) var running = false
    @Published private(set) var holding = false
    private var task: Task<Void,Never>?
    private var owner: EditKey?
    private(set) var upper = 20000.0

    func bind(_ key: EditKey) {
        guard key != owner else {return}
        stop()
        owner = key
        upper = min(20000, floor(key.rate*0.499))
        hz = limit(hz)
        start = limit(start)
        end = limit(end)
        marks.removeAll()
    }
    func limit(_ f: Double) -> Double {
        f.isFinite ? min(upper,max(20,f)) : hz
    }
    func pick(_ value: Double) {
        if running {stop();return}
        picking = false
        hz = limit((value*10).rounded()/10)
    }
    func responseAtCursor(_ bands:[Band],selected:UUID?,rate:Double)->(Double,Double,Int,Int) {
        var l=0.0,r=0.0,left=0,right=0
        for band in bands where band.enabled && (mode==1 || (mode==0 && band.id==selected)) {
            let gain=response(band.filter(rate),hz,rate)
            if band.channel != 2 {l+=gain;left+=1}
            if band.channel != 1 {r+=gain;right+=1}
        }
        return (l,r,left,right)
    }
    func mark() {
        guard marks.count<16 else {return}
        marks.append(Mark(hz:hz,tag:tag,channel:ear))
    }
    func remove(_ id: UUID) {marks.removeAll{$0.id==id}}
    @Published private(set) var following=false
    @Published private(set) var pinned=false
    @Published private(set) var correction:HeardShape?
    private var expiry:Task<Void,Never>?

    func arm() {
        stop()
        issue=""
        following=true
        expiry=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(60))} catch {return}
            self?.stop()
        }
    }
    func follow(_ value:Double?,_ m:Model) {
        guard following,!pinned else{return}
        guard let value,value.isFinite,value>=20,value<=upper else {
            if running {silence()}
            return
        }
        let target=(value*10).rounded()/10
        if hz != target {hz=target}
        if !running {play(m,fixed:true,tracking:true)}
    }
    func pin(_ value:Double,_ m:Model) {
        guard following,!pinned,value.isFinite,value>=20,value<=upper else{return}
        silence()
        hz=(value*10).rounded()/10
        pinned=true
        if let correction {choose(correction,m)}
    }
    func choose(_ shape:HeardShape,_ m:Model) {
        guard following else{return}
        guard pinned else {correction=correction==shape ? nil:shape;return}
        guard let owner,m.addGraphBell(hz:hz,channel:ear,owner:owner,heard:shape) else {
            issue="Cannot add a band. Check edit lock and band limit."
            return
        }
        stop()
    }
    func stop() {
        expiry?.cancel()
        expiry=nil
        if following {following=false}
        if pinned {pinned=false}
        if correction != nil {correction=nil}
        silence()
    }
    private func silence() {
        if ownsAudio {ownsAudio=false;probeStop()}
        task?.cancel()
        task = nil
        if holding {holding = false}
        if running {running = false}
        if picking {picking = false}
    }
    func consumeStop(_ event: NSEvent) -> Bool {
        guard following || (expanded && (running || picking)),
              event.modifierFlags.intersection([.command,.control,.option]).isEmpty,
              event.keyCode==53 || (event.keyCode==49 && !(event.window?.firstResponder is NSTextView)) else {return false}
        stop()
        return true
    }
    func around(_ f: Double) {
        stop()
        start = limit(f/sqrt(2))
        end = limit(f*sqrt(2))
        hz = limit(f)
    }
    @Published private(set) var issue=""
    private var ownsAudio=false

    private func send(_ m:Model,begin:Bool)->Int32 {
        guard let key=owner,key==m.key(m.usingB),m.studioPage == .parametric,
              !m.listening,m.audition==nil,m.inspecting==nil,m.soloID==nil,
              !m.showPath,expanded || following else{return -62005}
        let options=ProbeSettings(rate:key.rate,db:Double(following ? min(level,-54):level),start:holding ? hz:start,end:holding ? hz:end,
                                  width:width,speed:speed,wave:following || wave=="Sine" ? 0:wave=="Pink" ? 1:2,
                                  mode:Int32(mode),ear:Int32(ear),loop:loop ? 1:0)
        let bands=m.profile.bands.filter(\.enabled)
        let index=Int32(bands.firstIndex(where:{$0.id==m.selected}) ?? -1)
        let filters=bands.map{$0.filter(key.rate)}
        return filters.withUnsafeBufferPointer { buffer in
            if begin {return probeBegin(m.route,m.deviceUID,options,buffer.baseAddress,Int32(buffer.count),index)}
            return probeUpdate(options,buffer.baseAddress,Int32(buffer.count),index)
        }
    }
    private func fail(_ code:Int32) {
        stop()
        switch code {
        case -61001:issue="Another Contour owns audio. Turn off its Live EQ."
        case -62001:issue="Audio output changed. Check your device."
        case -62002:issue="Check frequency, level and sample rate."
        case -62003:issue="Audio disabled in QA."
        case -62004:issue="Choose a stereo output."
        case -62006:issue="No audio from this output. Check the connection."
        case -62005:issue="Exit Solo, Inspect or comparison first."
        default:issue="Generator stopped · Audio error \(code)"
        }
    }
    func play(_ m:Model,fixed:Bool,burst:Bool=false,tracking:Bool=false) {
        if !tracking {stop()}
        issue=""
        guard fixed || start != end else{return}
        holding=fixed
        if !fixed {hz=start}
        let result=send(m,begin:true)
        guard result==0 else {fail(result);return}
        ownsAudio=true
        running=true
        let until=ProcessInfo.processInfo.systemUptime+(burst ? 0.7:60)
        task=Task { [weak self,weak m] in
            while !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(tracking ? 10:25))} catch {return}
                guard let self,!Task.isCancelled else{return}
                guard let m,NSApp.isActive,NSApp.keyWindow != nil,ProcessInfo.processInfo.systemUptime<until else{stop();return}
                let code=send(m,begin:false)
                guard code==0 else{fail(code);return}
                let cursor=probePosition()
                guard cursor>0 else{
                    if cursor==0 && !holding && !loop {hz=end}
                    stop();return
                }
                if !holding {hz=cursor}
            }
        }
    }

    #if QA
    // Keep progress in octaves. Changing speed affects the next interval only.
    func advance(_ seconds: Double) {
        guard running, !holding, start != end else {return}
        let dir = start<end ? 1.0 : -1.0
        let span = abs(log2(end/start))
        var next = dir*log2(hz/start) + seconds*speed
        if next>=span {
            if !loop {hz = end;stop();return}
            next.formTruncatingRemainder(dividingBy:span)
        }
        hz = limit(start*exp2(dir*next))
    }
    // A bounded fixed-cursor preview. Both mouse release and keyboard activation
    // are supported. The timing display never claims a signal reached hardware.
    func hold() {
        stop()
        holding = true
        running = true
        task = Task { [weak self] in
            do {try await Task.sleep(for:.milliseconds(700))} catch {return}
            guard !Task.isCancelled else {return}
            self?.stop()
        }
    }
    func sweep() {
        stop()
        guard start != end else {return}
        hz = start
        running = true
        task = Task { [weak self] in
            var then = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(40))} catch {return}
                guard let self, !Task.isCancelled else {return}
                let now = ProcessInfo.processInfo.systemUptime
                self.advance(now-then)
                then = now
            }
        }
    }
    #endif
}

struct StudioProbeOverlay: View {
    let m:Model
    @ObservedObject var probe: StudioProbeState
    let p: StudioPalette
    let low, high: Double
    var body: some View {
        if probe.following {
            GeometryReader { geo in
                let width=max(1,geo.size.width-66)
                let x=39+width*log(probe.hz/low)/log(high/low)
                if probe.running || probe.pinned {
                    Rectangle().fill(p.accent).frame(width:1.5,height:max(1,geo.size.height-43)).offset(x:x,y:16)
                    Text(studioText("%.1f Hz",probe.hz)).font(.system(size:12,weight:.bold)).monospacedDigit()
                        .padding(6).foregroundStyle(p.reverse).background(p.ink,in:RoundedRectangle(cornerRadius:6))
                        .position(x:min(width-14,max(92,x)),y:32)
                }
            }.allowsHitTesting(false)
        } else if probe.expanded {
            GeometryReader { geo in
                let width=max(1,geo.size.width-66),height=max(1,geo.size.height-43)
                let x:(Double)->Double = {39+width*log(min(high,max(low,$0))/low)/log(high/low)}
                let a=x(probe.start),b=x(probe.end),center=x(probe.hz)
                ZStack(alignment:.topLeading) {
                    Rectangle().fill(p.hot.opacity(0.06))
                        .frame(width:abs(a-b),height:height).offset(x:min(a,b),y:16)
                    Rectangle().fill(p.accent.opacity(0.6)).frame(width:1,height:height).offset(x:a,y:16)
                    Rectangle().fill(p.accent.opacity(0.6)).frame(width:1,height:height).offset(x:b,y:16)
                    if probe.wave != "Sine" {
                        let edge=exp2(probe.width/2)
                        let left=x(probe.hz/edge),right=x(probe.hz*edge)
                        Rectangle().fill(p.signal.opacity(0.15))
                            .frame(width:right-left,height:height).offset(x:left,y:16)
                    }
                    ForEach(probe.marks) { mark in
                        Circle().fill(p.ink).frame(width:7,height:7)
                            .offset(x:x(mark.hz)-3.5,y:height+9)
                    }
                    Rectangle().fill(p.accent).frame(width:1.5,height:height).offset(x:center,y:16)
                }.frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading)
                    .allowsHitTesting(false).accessibilityHidden(true)
                let owner=m.key(m.usingB)
                Button {
                    let hz=probe.hz
                    probe.stop()
                    m.addGraphBell(hz:hz,channel:probe.ear,owner:owner)
                } label:{
                    Text(studioText("%.0f Hz · + Bell",probe.hz)).font(.system(size:12,weight:.bold).monospacedDigit())
                        .padding(.horizontal,9).padding(.vertical,6).foregroundStyle(p.reverse)
                        .background(p.ink,in:RoundedRectangle(cornerRadius:6))
                        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.hot))
                }.buttonStyle(.plain).position(x:min(width-6,max(84,center)),y:31)
                    .disabled(m.parametricLocked || m.profile.bands.count>=32 || m.audition != nil || m.listening || probe.running || probe.picking)
                    .help("Add a neutral bell at this frequency for the listening channel")
            }
        }
    }
}

struct StudioGenerator: View {
    @ObservedObject var m: Model
    let p: StudioPalette
    var body: some View {
        StudioProbePanel(m:m,p:p,g:m.studioProbe)
    }
}

private struct ProbeHoldStyle: ButtonStyle {
    let p: StudioPalette
    let change:(Bool)->Void
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.bold)).padding(.horizontal,6).frame(minHeight:34)
            .foregroundStyle(configuration.isPressed ? Color.black:p.reverse)
            .background(configuration.isPressed ? p.hot:p.ink,in:RoundedRectangle(cornerRadius:6))
            .onChange(of:configuration.isPressed){_,down in change(down)}
    }
}

private struct StudioProbePanel: View {
    let m: Model
    let p: StudioPalette
    @ObservedObject var g: StudioProbeState
    private typealias ProbeState<T> = SwiftUI.State<T>
    @ProbeState private var help = false
    private var owner:EditKey {m.key(m.usingB)}
    private var selected:Band? {m.profile.bands.first{$0.id==m.selected}}
    private var blocked:Bool {m.listening || m.audition != nil ||  m.studioPage != .parametric}
    @ProbeState private var noise="Pink"
    private func field(_ name:String,_ value:Binding<Double>,large:Bool=false) -> some View {
        let bounded=Binding(get:{value.wrappedValue},set:{v in value.wrappedValue=g.limit(v)})
        return HStack(spacing:2) {
            TextField(name,value:bounded,format:EQNumberFormat())
                .textFieldStyle(.plain).multilineTextAlignment(large ? .trailing:.leading)
                .font(.system(size:large ? 21:15,weight:.bold,design:.monospaced))
                .accessibilityLabel(name+" in Hz").help(name+" in Hz")
            if large {Text("Hz").foregroundStyle(p.soft)}
        }.padding(.horizontal,6).frame(height:large ? 36:32)
            .background(p.key,in:RoundedRectangle(cornerRadius:6))
            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.line))
    }
    private func choice(_ name:String,_ labels:[String],_ values:[Int],_ binding:Binding<Int>) -> some View {
        HStack(spacing:1) {
            ForEach(labels.indices,id:\.self) { i in
                let chosen = binding.wrappedValue == values[i]
                Button {binding.wrappedValue=values[i]} label: {
                    Text(labels[i]).font(.system(size:12,weight:.semibold)).lineLimit(1)
                        .minimumScaleFactor(0.72).padding(.horizontal,2)
                        .frame(maxWidth:.infinity,minHeight:30)
                        .foregroundStyle(chosen ? p.reverse:p.soft)
                        .background(chosen ? p.ink:Color.clear,in:RoundedRectangle(cornerRadius:6))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(name+" · "+labels[i])
                    .accessibilityAddTraits(chosen ? .isSelected:[]).help(name+" · "+labels[i])
                    .frame(maxWidth:.infinity)
            }
        }.padding(3).background(p.line.opacity(0.35),in:RoundedRectangle(cornerRadius:8))
        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line))
    }
    private func selector<T:Hashable>(_ name:String,_ binding:Binding<T>,_ options:[T],_ label:@escaping (T)->String)->some View {
        Menu {
            Picker(name,selection:binding) {
                ForEach(options,id:\.self){ value in Text(label(value)).tag(value) }
            }.pickerStyle(.inline)
        } label:{
            HStack(spacing:4){
                Text(label(binding.wrappedValue)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:0)
                Image(systemName:"chevron.down").font(.caption2)
            }.padding(.horizontal,7).frame(height:30)
                .background(p.key,in:RoundedRectangle(cornerRadius:5))
                .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(p.line))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .accessibilityLabel(name).accessibilityValue(label(binding.wrappedValue))
    }
    private var source:some View {
        VStack(spacing:7) {
            HStack(spacing:6) {
                choice("Signal",["Tone","Noise"],[0,1],Binding(get:{g.wave=="Sine" ? 0:1},set:{g.wave=$0==0 ? "Sine":noise}))
                    .frame(maxWidth:116)
                Spacer(minLength:0)
                selector("Source level",$g.level,[-60,-54,-48,-42,-36]){"\($0) dBFS"}.frame(width:89)
            }.disabled(g.running)
            if g.wave != "Sine" {
                HStack {
                    selector("Noise color",$g.wave,["Pink","White"]){$0+" noise"}
                        .onChange(of:g.wave){_,value in if value != "Sine" {noise=value}}
                    selector("Noise width",$g.width,[1.0/6,1.0/3,1.0]){ $0==1 ? "1 octave":($0<0.2 ? "⅙ octave":"⅓ octave") }
                }.disabled(g.running)
            }
            choice("Monitor",["Selected","All Enabled","Bypass"],[0,1,2],$g.mode)
            responseText
            HStack {
                Text("Listen").fontWeight(.semibold)
                choice("Listen",["Left","Both","Right"],[1,0,2],$g.ear)
            }
        }
    }
    private var responseText:some View {
        let (l,r,left,right)=g.responseAtCursor(m.profile.bands,selected:m.selected,rate:m.rate)
        let a=g.ear==2 ? "Off":studioText("%+.1f dB",l)
        let b=g.ear==1 ? "Off":studioText("%+.1f dB",r)
        let index=m.profile.bands.firstIndex{$0.id==m.selected}
        let title=g.mode==2 ? "Bypass":g.mode==1 ? "All":index.map{studioText("Band %02d",$0+1)} ?? "No band"
        let detail="L (\(left)) "+a+" · R (\(right)) "+b
        let paths=(left>0 ? "L EQ":"L dry")+" / "+(right>0 ? "R EQ":"R dry")
        return Text(title+" · "+(g.mode==1 ? "L \(left) / R \(right)":paths))
            .foregroundStyle(p.soft).font(.system(size:12).monospacedDigit())
            .help("Predicted at cursor · "+detail).accessibilityValue(detail)
    }
    private var limits:some View {
        VStack(spacing:8) {
            HStack(alignment:.bottom,spacing:6) {
                VStack(alignment:.leading,spacing:3){Text("Start · Hz").foregroundStyle(p.soft);field("Start",$g.start)}
                Button {let old=g.start;g.start=g.end;g.end=old} label:{Image(systemName:"arrow.left.arrow.right")}
                    .accessibilityLabel("Reverse sweep").help("Reverse sweep")
                VStack(alignment:.leading,spacing:3){Text("End · Hz").foregroundStyle(p.soft);field("End",$g.end)}
            }.disabled(g.running)
            HStack(spacing:3) {
                Button("Around band"){if let band=selected {g.around(band.hz)}}.disabled(selected==nil || g.running)
                Spacer(minLength:0)
                Button("Full"){g.start=20;g.end=g.upper}.disabled(g.running)
                Spacer(minLength:0)
                Button("↻ Loop"){g.loop.toggle()}.buttonStyle(StudioKey(p:p,active:g.loop,small:true))
                    .accessibilityValue(g.loop ? "On":"Off")
            }.minimumScaleFactor(0.78)
        }
    }
    private var sweep:some View {
        VStack(spacing:7) {
            HStack(spacing:4) {
                Text("Speed").fontWeight(.semibold)
                Slider(value:Binding(get:{log2(g.speed)},set:{g.speed=exp2($0.rounded())}),in:-2...2,step:1)
                    .tint(p.accent).accessibilityLabel("Sweep speed").accessibilityValue(EQNumberFormat().format(g.speed)+" oct/s")
                Text(EQNumberFormat().format(g.speed)+" oct/s").font(.caption.monospacedDigit())
            }
            if g.start==g.end {Text("Choose different endpoints.").foregroundStyle(p.accent)}
            HStack(spacing:5) {
                Button("↤"){g.pick(g.start)}.disabled(g.running).accessibilityLabel("Go to start").help("Go to start")
                Button {
                    if g.running {g.stop()} else {g.play(m,fixed:false)}
                } label:{
                    Text(g.running ? "■ Stop sweep":"▶ Start sweep")
                        .font(.system(size:12,weight:.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth:.infinity,minHeight:34)
                        .foregroundStyle(p.accent).background(p.selected,in:RoundedRectangle(cornerRadius:6))
                        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.hot))
                }.buttonStyle(.plain)
                    .disabled(g.start==g.end && !g.running).help("Play the sweep. Space or Escape stops it.")
                Button("▶ Hold") {}.buttonStyle(ProbeHoldStyle(p:p) {down in
                    if down {g.play(m,fixed:true)} else if g.holding {g.stop()}
                })
                .disabled(g.running && !g.holding)
                .accessibilityAction {g.play(m,fixed:true,burst:true)}
                .help("Press and hold to listen. Release to stop.")
            }
            HStack(spacing:6) {
                Button("−"){g.pick(g.hz/exp2(1.0/12))}.accessibilityLabel("Down a semitone")
                field("Frequency",$g.hz,large:true)
                Button("+"){g.pick(g.hz*exp2(1.0/12))}.accessibilityLabel("Up a semitone")
            }.disabled(g.running)
            Slider(value:Binding(get:{log2(g.hz)},set:{g.pick(exp2($0))}),in:log2(20.0)...log2(g.upper))
                .disabled(g.running).tint(p.accent)
                .accessibilityLabel("Cursor frequency").accessibilityValue(studioText("%.1f Hz",g.hz))
        }
    }
    private var markers:some View {
        VStack(spacing:5) {
            HStack(spacing:4) {
                selector("Marker tag",$g.tag,["Harsh","Hiss","Ring","Buzz","Boom","Other"]){$0}.frame(width:80)
                Spacer(minLength:0)
                Button("+ Mark"){g.mark()}.disabled(g.marks.count>=16)
            }
            if g.marks.count>=16 {Text("16 marks · Remove one to add more.").foregroundStyle(p.soft)}
            ForEach(g.marks) {mark in
                HStack(spacing:4) {
                    let channel=mark.channel==0 ? "Both":channels[mark.channel]
                    Button {g.stop();g.pick(mark.hz);g.ear=mark.channel} label:{
                        VStack(alignment:.leading,spacing:2) {
                            Text(mark.tag+" · "+channel)
                            Text(studioText("%.1f Hz",mark.hz)).monospacedDigit()
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.buttonStyle(.plain).help("Return to this mark")
                    Button {
                        g.stop()
                        m.addGraphBell(hz:mark.hz,channel:mark.channel,owner:owner)
                    } label:{ Image(systemName:"plus") }
                        .disabled(m.parametricLocked || m.profile.bands.count>=32)
                        .accessibilityLabel("Add bell at "+studioText("%.1f Hz",mark.hz)+" · "+channel)
                        .help("Add a 0 dB, Q 2 bell at this mark")
                    Button {g.remove(mark.id)} label:{Image(systemName:"xmark")}
                        .accessibilityLabel("Remove "+mark.tag+" mark").help("Remove mark")
                }
            }
            if !g.marks.isEmpty && m.profile.bands.count>=32 { Text("32 bands · Remove one to add a bell.").foregroundStyle(p.soft) }
        }
    }
    private var heading:some View {
        HStack(spacing:5) {
            Button {
                g.stop()
                g.expanded.toggle()
            } label:{
                HStack(spacing:4) {
                    if !g.expanded {Image(systemName:"chevron.right")}
                    Text("Generator").font(.system(size:16,weight:.bold))
                }
            }.buttonStyle(.plain).accessibilityValue(g.expanded ? "Expanded":"Collapsed")
            Button {help.toggle()} label:{Image(systemName:"info.circle")}
                .buttonStyle(.plain).accessibilityLabel("Generator help")
                .help("Generator and marker controls")
                .popover(isPresented:$help) {
                    VStack(alignment:.leading,spacing:9) {
                        Text("Generator").font(.headline)
                        Text("Listen on graph plays a sine as you move. Leave the plot to mute. Click to pin, then choose what you heard. Peak cuts 2 dB and Dip boosts 1 dB. Broad uses Q 1. Undo removes a correction.")
                        Text("Output goes directly to the current stereo device, independent of Live EQ. Pause music first. Monitor compares parametric filters only. Levels are digital, before EQ. Playback stops after 60 seconds.")
                        Text("Pick Hz selects a point. During a sweep, click the graph or press Space or Escape to stop. Mark saves the frequency and ear until you switch slots or outputs.")
                        Button("Done"){help=false}.keyboardShortcut(.cancelAction).buttonStyle(StudioKey(p:p,small:true))
                    }.frame(width:270).fixedSize(horizontal:false,vertical:true).padding().background(p.panel).foregroundStyle(p.ink)
                }
            Spacer(minLength:0)
            Text(g.pinned ? "Pinned":g.following ? (g.running ? "Listening":"Armed"):g.holding ? "Playing":g.running ? "Sweeping":"Stopped").font(.system(size:12)).foregroundStyle(p.soft)
        }
    }
    var body:some View {
        VStack(spacing:12) {
            heading
            if g.expanded {
                if g.following {
                    Text("Sine · "+String(min(g.level,-54))+" dBFS · "+["Both","Left","Right"][g.ear])
                        .foregroundStyle(p.accent)
                    choice("Monitor",["Selected","All Enabled","Bypass"],[0,1,2],$g.mode)
                    responseText
                    Button("Exit graph listening"){g.stop()}
                } else {
                source
                Divider()
                limits
                if !g.issue.isEmpty {Text(g.issue).foregroundStyle(p.accent).lineLimit(3).fixedSize(horizontal:false,vertical:true)}
                sweep
                markers
                HStack {
                    Text("Real audio · Lower volume first").foregroundStyle(p.accent).bold()
                    Spacer(minLength:0)
                    Button(g.picking ? "Cancel":"Pick Hz"){g.picking.toggle()}
                        .disabled(g.running).help("Choose a frequency on the graph")
                }
                }
            }
        }.font(.system(size:12)).foregroundStyle(p.ink)
            .buttonStyle(StudioKey(p:p,small:true))
            .padding(10).background(p.inset,in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(p.line))
            .onChange(of:g.expanded){_,open in if !open {g.stop()}}
            .disabled(blocked)
            .onChange(of:owner,initial:true){_,key in g.bind(key)}
            .onChange(of:m.live){g.stop()}
            .onChange(of:blocked){_,value in if value {g.stop();help=false}}
            .onDisappear{g.stop();help=false}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.willSleepNotification)){_ in g.stop()}
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)){_ in g.stop()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)){_ in g.stop()}
    }
}

#if QA
@MainActor func studioGeneratorQA() {
    let g=StudioProbeState()
    let key=EditKey(uid:"probe",rate:48000,b:false)
    g.bind(key)
    let common=Band(hz:1000,gain:-2)
    let filters=[common,Band(hz:1000,gain:3,channel:1),Band(hz:1000,gain:-1,channel:2),Band(hz:1000,gain:12,enabled:false)]
    func expect(_ mode:Int,_ left:Double,_ right:Double,_ count:Int) {
        g.mode=mode
        let (l,r,n,m)=g.responseAtCursor(filters,selected:common.id,rate:key.rate)
        precondition(abs(l-left)<0.0001 && abs(r-right)<0.0001 && n==count && m==count)
    }
    expect(0,-2,-2,1)
    expect(1,1,-3,2)
    expect(2,0,0,0)
    g.start=2000;g.end=1000;g.speed=1;g.sweep()
    g.advance(0.5)
    precondition(abs(g.hz-sqrt(2)*1000)<1e-8)
    g.speed=4;g.advance(0.2)
    precondition(!g.running && g.hz==1000)
    g.loop=true;g.sweep()
    g.advance(0.375)
    precondition(abs(g.hz-sqrt(2)*1000)<1e-8)
    let frozen=g.hz
    g.pick(1500);g.advance(1)
    precondition(g.hz==frozen && !g.running)
    g.pick(800);g.ear=2;g.mark()
    precondition(g.marks.first?.channel==2 && g.marks.first?.hz==800)
    g.remove(g.marks[0].id)
    precondition(g.marks.isEmpty)
    g.mark();g.sweep()
    g.bind(EditKey(uid:"probe",rate:32000,b:true))
    precondition(g.marks.isEmpty && !g.running && g.upper==15968)
    g.hold();precondition(g.holding && g.running)
    g.stop();precondition(!g.running && !g.holding)
    print("PASS: offline generator response, ear counts, sweep direction, loop, speed, graph stop, marks and cancellation.")
}
#endif
