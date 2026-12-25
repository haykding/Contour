import SwiftUI

enum ListenChoice:String, CaseIterable { case a="A", b="B", x="X" }

struct BlindScore {
    static let count = 10
    private let hidden:[Bool]
    private(set) var answered=0
    private var outcomes=[Bool]()
    init() { hidden=(0..<Self.count).map { _ in Bool.random() } }
    #if QA
    init(test:[Bool]) { precondition(test.count==Self.count); hidden=test }
    #endif
    func isB(_ choice:ListenChoice)->Bool {
        choice == .x ? hidden[answered] : choice == .b
    }
    mutating func submit(b:Bool, trial:Int) {
        guard trial==answered, answered<Self.count else {return}
        outcomes.append(b==hidden[answered])
        answered+=1
    }
    var result:BlindResult? {
        guard answered==Self.count else {return nil}
        let correct=outcomes.filter{$0}.count
        var term=1, sum=0
        for k in 0...Self.count {
            if k>=correct {sum+=term}
            term=term*(Self.count-k)/(k+1)
        }
        return BlindResult(correct:correct, probability:Double(sum)/Double(1<<Self.count),outcomes:outcomes)
    }
}

struct BlindResult {
    let correct:Int
    let probability:Double
    var references:(a:Profile,b:Profile)?
    var outcomes=[Bool]()
    var protection=false
}

struct FrozenTuning {
    let filters:[Filter]
    let mix:CrossfeedDSP
    let trim,level:Double
    func gain(to target:Double)->Double { trim+min(0,target-level) }
}

struct BlindSession {
    let references:(a:Profile,b:Profile)
    let route:AudioRoute
    let usingB,bypassed,matchAB,adaptive:Bool
    var score=BlindScore()
    var choice=ListenChoice.a
    var heardX=false
    var pending:UInt32?
}

extension Model {
    var blindBlock:String? {
        if studioPreview {return "Apply or leave Auto Flat before comparing."}
        if !live {return "Start Live EQ on your chosen output first."}
        if other==nil {return "Switch A/B once to create the second slot."}
        if soloID != nil || audition != nil || inspecting != nil || transaction != nil || editingFit || calibrating || library != nil || showingToneShape {
            return "Finish editing, solo or preview first."
        }
        return nil
    }
    func startBlind(){
        guard blind==nil, blindBlock==nil, let other, intendedRoute.supported,
              intendedRoute==readRoute(), health()>=0 else {return}
        let active=frozen(profile), inactive=frozen(other.profile)
        let (a,b)=usingB ? (inactive,active):(active,inactive)
        let target=min(a.level,b.level)
        var session=BlindSession(references:usingB ? (other.profile,profile):(profile,other.profile),route:intendedRoute,usingB:usingB,bypassed:bypassed,matchAB:matchAB,adaptive:adaptiveMatch)
        session.pending=beginBlind(a.filters,Int32(a.filters.count),a.gain(to:target),a.mix,
                                  b.filters,Int32(b.filters.count),b.gain(to:target),b.mix)
        blindResult=nil
        blind=session
        showListening=false
    }
    func validBlind()->Bool {
        guard let run=blind else {return false}
        guard live,run.usingB==usingB,run.bypassed==bypassed,run.matchAB==matchAB,run.adaptive==adaptiveMatch,
              run.route==intendedRoute,run.route==readRoute(),health()>=0 else {
            interruptBlind()
            return false
        }
        return true
    }
    func listen(_ choice:ListenChoice){
        guard validBlind(),var run=blind,run.pending==nil else {return}
        run.choice=choice
        run.pending=selectBlind(run.score.isB(choice) ? 1:0)
        blind=run
    }
    func pollBlind(){
        guard var run=blind, let pending=run.pending, settledBlind()==pending else {return}
        run.pending=nil
        if run.choice == .x {run.heardX=true}
        blind=run
    }
    func answerBlind(b:Bool,trial:Int){
        guard validBlind(),var run=blind,run.pending==nil,run.heardX,trial==run.score.answered else {return}
        run.score.submit(b:b,trial:trial)
        if var result=run.score.result {
            result.references=run.references
            result.protection=blindProtection() != 0
            cancelBlind()
            blindResult=result
            showListening=true
        } else {
            run.heardX=false
            run.choice = .a
            run.pending=selectBlind(0)
            blind=run
        }
    }
    func cancelBlind(stopping:Bool=false){
        guard let run=blind else {return}
        endBlind()
        blind=nil
        if !stopping && live && run.route != readRoute() {stopLive()}
    }
    func interruptBlind(){
        guard blind != nil else {return}
        stopLive()
        stoppedReason="Blind test interrupted. Check the output before restarting Live EQ."
    }
}

struct ListeningPanel:View {
    @ObservedObject var m:Model
    var body:some View {
        Group {
            if m.studio {StudioLab(m:m)}
            else {classic}
        }.background(ListeningWindow(model:m))
    }
    private var classic:some View {
        VStack(spacing:18) {
            if let run=m.blind {
                let trial=run.score.answered
                Text("Blind ABX  ·  Trial \(trial+1) of \(BlindScore.count)").font(.title2.bold()).monospacedDigit()
                Text("Listen as often as you like. Which reference matches X?").foregroundStyle(.secondary)
                HStack(spacing:14) {
                    ForEach(ListenChoice.allCases,id:\.self){ choice in
                        Button {m.listen(choice)} label:{
                            Label(choice.rawValue,systemImage:choice==run.choice ? "speaker.wave.2.fill":"play.fill")
                                .font(.title2.bold()).frame(width:116,height:54)
                                .background(choice==run.choice ? mint:Color(white:0.2),in:RoundedRectangle(cornerRadius:10))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(choice==run.choice ? Color.black:.primary)
                        .accessibilityLabel("Listen to "+choice.rawValue)
                        .accessibilityAddTraits(choice==run.choice ? .isSelected:[])
                        .keyboardShortcut(KeyEquivalent(Character(choice.rawValue.lowercased())),modifiers:[])
                    }
                }.disabled(run.pending != nil)
                HStack(spacing:12){
                    Button("X is A"){m.answerBlind(b:false,trial:trial)}
                    Button("X is B"){m.answerBlind(b:true,trial:trial)}
                }.controlSize(.large).disabled(!run.heardX || run.pending != nil)
                Text(run.heardX ? "One answer per trial" : "Listen to X before answering").font(.callout).foregroundStyle(.secondary)
                Button("Cancel test"){m.cancelBlind()}.keyboardShortcut(.cancelAction)
            } else if let result=m.blindResult {
                Text("\(result.correct) of \(BlindScore.count) correct").font(.largeTitle.bold())
                Text(String(format:"Exact one-sided p = %.10g",result.probability)).monospacedDigit()
                Text("The probability of this many correct answers or more with independent fair guesses.\nThis measures discrimination only. It does not establish preference or quality.")
                if result.protection {Text("Limiting or clipping occurred and may have influenced the result.").foregroundStyle(.orange)}
                Button("Done"){m.showListening=false;m.blindResult=nil}.keyboardShortcut(.defaultAction)
            } else {
                Text("Blind ABX").font(.title.bold())
                Text("Compare A and B in 10 trials. Each X is independently assigned to A or B.\nUse A, B and X to listen, then answer once. Scores appear at the end.")
                Text("Both tunings stay fixed. The louder IEC estimate is lowered to match the quieter one.\nBypass pauses during the test. Protection stays active if enabled and may affect the result.")
                    .foregroundStyle(.secondary)
                if let reason=m.blindBlock {Text(reason).foregroundStyle(.orange)}
                HStack {
                    Button("Cancel"){m.showListening=false}.keyboardShortcut(.cancelAction)
                    Button("Start 10 trials"){m.startBlind()}.disabled(m.blindBlock != nil).buttonStyle(.borderedProminent)
                }
            }
        }.multilineTextAlignment(.center).padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

extension Model {
    var pathFrames:Int {
        Int(protectionFrames(rate,limiterEnabled ? 1:0,truePeak ? 1:0))
    }
    var pathDelay:String {
        String(format:"%d frames · %.3f ms",pathFrames,1000*Double(pathFrames)/rate)
    }
}

struct SignalPath:View {
    @ObservedObject var m:Model
    @ObservedObject var meter:PeakMeter
    @Environment(\.dismiss) private var dismiss
    private func db(_ x:Double)->String {String(format:"%.2f dB",x)}
    private func row(_ name:String,_ value:String)->some View {
        HStack(alignment:.firstTextBaseline,spacing:14){
            Text(name).foregroundStyle(.secondary).frame(width:152,alignment:.leading)
            Text(value).monospacedDigit().textSelection(.enabled)
            Spacer(minLength:0)
        }.accessibilityElement(children:.combine)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Text("Signal Path Inspector").font(.title2.bold())
                Spacer()
                Button("Done"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            if m.blind==nil {
                ScrollView {
                    VStack(alignment:.leading,spacing:10){
                        Text(m.live ? "Live EQ · \(m.device)" : "Live EQ off · configured path only").font(.headline)
                        row("Capture",m.live ? String(format:"Stereo Float32 · %.0f Hz",m.rate):"Inactive")
                        row("Callbacks",m.live ? (m.monitor.advanced ? "Advancing":"Waiting") : (m.failure?.fault.explanation ?? "Stopped"))
                        Divider()
                        wetRows
                        row("Tuning transitions","512-frame crossfade")
                        row("Matched bypass",m.bypassed ? (m.live ? meter.matchText:"Selected") : "Off")
                        if m.bypassed {Text("Dry audio skips the tuning. Matching and protection can still reduce gain and add delay.").foregroundStyle(.orange)}
                        row("Frequency Inspect",m.inspecting.map{String(format:"%.1f Hz",$0.hz)} ?? "Off")
                        row("Protection",m.limiterEnabled ? String(format:m.truePeak ? "8× true peak · %.1f dBTP":"Sample · %.1f dBFS",m.ceilingDB):"Limiter off")
                        row("Known DSP delay",m.pathDelay)
                        row("Final output","Clamp to ±1 · stereo Float32")
                        Divider()
                        TimelineView(.periodic(from:.now,by:0.25)){ _ in
                            let peak=meter.pathPeak.map{$0>0 ? String(format:"%.2f dBFS",20*log10($0)):"Silence"} ?? "Waiting"
                            row("Measured peak",m.live ? peak+" · before clamp":"Inactive")
                        }
                        row("Reduction / clips",m.live ? db(meter.reduction)+" · \(meter.clipped) clipped frames":"Inactive")
                        if m.live && m.limiterEnabled && m.truePeak {row("Measured true peak",meter.maxTruePeak)}
                        row("Output format",String(cString:physicalFormat(m.route)))
                        row("Manual DAC notes",notes)
                        row("Unknown","Capture and DAC latency, sharing mode and downstream gain")
                        Text("Delay covers limiter buffering only. Crossfeed delays the mixed channel only. Digital readings cannot establish bit-perfect playback or acoustic level.")
                            .font(.callout).foregroundStyle(.secondary)
                    }.padding(.trailing,10)
                }
            }
        }.padding(22).frame(width:610,height:570)
    }
    @ViewBuilder private var wetRows:some View {
        let p=m.audition?.candidate ?? m.profile
        let solo=m.soloID != nil
        let mix=p.headphoneMix
        let trim=m.audition==nil ? m.preamp:p.trim
        let offset=m.audition==nil ? m.comparisonDB:0
        row("Wet tuning",m.audition==nil ? m.slotName+" · "+p.name : "Audition · "+p.name)
        row("Preamp",(p.auto ? "Auto ":"Manual ")+db(trim))
        row("A/B matching",m.matchAB && !solo && m.other != nil && m.audition==nil ? "Fixed IEC · "+db(offset):"Off or unavailable")
        row("Combined gain",db(trim+offset))
        let source=p.fitRate==nil ? "Parametric":"Auto Flat"
        let layout=p.toneSettings.usePersonal ? "Five bands":"Simple"
        row("Correction",solo ? "Solo · one filter" : source+" · \(p.bands.filter{$0.enabled}.count) of \(p.bands.count) enabled")
        row("Tone",solo || p.toneSettings.bypass ? "Bypassed":layout+" · \(p.toneSettings.filters(at:m.rate).count) active")
        row("Crossfeed",mix.enabled && !solo ? String(format:"%.1f%% · %.0f Hz · %d frames",mix.percent,mix.cutoff,mix.dsp(at:m.rate).delay):"Off")
    }
    private var notes:String {
        let manual=m.deviceNotes[m.deviceUID]?.manual
        return "Volume "+(manual?.volume.map(db) ?? "unknown")+" · gain "+(manual?.gain?.label ?? "unknown")
    }
}

// Observe only the editor hosting these controls. Closing Devices must
// never end a trial, and closing the editor need not terminate the app.
private struct ListeningWindow:NSViewRepresentable {
    let model:Model
    final class Observer:NSView {
        weak var model:Model?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self,selector:#selector(closeEditor),
                    name:NSWindow.willCloseNotification,object:window)
            }
        }
        @objc private func closeEditor(){
            model?.cancelBlind()
            model?.showListening=false
        }
    }
    func makeNSView(context:Context)->Observer {Observer()}
    func updateNSView(_ view:Observer,context:Context){view.model=model}
}
