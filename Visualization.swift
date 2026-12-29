import SwiftUI
import AppKit

struct PlotScale:Equatable {
    let size:CGSize
    let axis:DBAxis
    let top:Double
    var rect:CGRect {CGRect(x:44,y:18,width:max(1,size.width-76),height:max(1,size.height-48))}
    func frequency(_ x:Double)->Double {10*pow(top/10,(x-rect.minX)/rect.width)}
    func db(_ y:Double)->Double {axis.gain((y-rect.minY)/rect.height)}
}

// This layer updates independently of the SwiftUI chart, table and sliders.
struct SpectrumView:NSViewRepresentable {
    let rate:Double
    let top:Double
    @ObservedObject private var graphRefresh=GraphRefresh.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    final class Trace:NSView {
        override var isFlipped:Bool {true}
        let shape=CAShapeLayer()
        var reduced=false {didSet {if reading && oldValue != reduced {SpectrumReader.shared.schedule()}}}
        private var lastFrame:Double?
        func due(_ now:Double)->Bool {
            !reduced || lastFrame.map{now-$0 >= 0.95} ?? true
        }
        var rate=44100.0,top=22006.0
        var bins=[Float](repeating:-100,count:320)
        var levels=[Float](repeating:-100,count:320)
        var reading=false
        func active(_ enabled:Bool){
            guard enabled != reading else {return}
            reading=enabled
            SpectrumReader.shared.setTrace(self,enabled)
            if !enabled {
                lastFrame=nil
                shape.path=nil
                levels=Array(repeating:-100,count:bins.count)
            }
        }
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self,name:NSWindow.didChangeOcclusionStateNotification,object:nil)
            guard let window else {active(false);return}
            NotificationCenter.default.addObserver(self,selector:#selector(visibilityChanged),name:NSWindow.didChangeOcclusionStateNotification,object:window)
            wantsLayer=true
            shape.fillColor=NSColor.systemTeal.withAlphaComponent(0.11).cgColor
            shape.strokeColor=NSColor.systemTeal.withAlphaComponent(0.55).cgColor
            shape.lineWidth=1
            if shape.superlayer == nil {layer?.addSublayer(shape)}
            visibilityChanged()
        }
        override func viewDidHide(){super.viewDidHide();active(false)}
        override func viewDidUnhide(){super.viewDidUnhide();visibilityChanged()}
        @objc func visibilityChanged(){
            active(window?.occlusionState.contains(.visible)==true && !isHiddenOrHasHiddenAncestor)
        }
        func drawBins(_ now:Double=ProcessInfo.processInfo.systemUptime){
            // Preserve the original 36 dB/s decay at any display cadence.
            let decay=Float(36*max(0,now-(lastFrame ?? now)))
            lastFrame=now
            let path=CGMutablePath()
            path.move(to:CGPoint(x:0,y:bounds.height+2))
            for i in bins.indices {
                levels[i]=max(bins[i],levels[i]-decay)
            }
            // Smooth adjacent display bins only. The FFT and meter taps stay untouched.
            for i in levels.indices {
                let level=0.15*levels[max(0,i-1)]+0.7*levels[i]+0.15*levels[min(i+1,levels.count-1)]
                let height=CGFloat(min(1,max(0,-level/90)))
                path.addLine(to:CGPoint(x:bounds.width*CGFloat(i)/CGFloat(bins.count-1),y:bounds.height*height))
            }
            path.addLine(to:CGPoint(x:bounds.width,y:bounds.height+2))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shape.frame=bounds
            shape.path=path
            CATransaction.commit()
        }
    }
    func makeNSView(context:Context)->Trace {Trace()}
    func updateNSView(_ view:Trace,context:Context){view.rate=rate;view.top=top;view.reduced=graphRefresh.slow(reduced)}
    static func dismantleNSView(_ view:Trace,coordinator:()){
        view.active(false)
    }
}

class HoverSurface:NSView {
    var opaqueHelp=false
    override var isFlipped:Bool {true}
    var scale:PlotScale? {didSet {if oldValue != scale {needsDisplay=true}}}
    weak var model:Model?
    var cursorPoint:CGPoint? {didSet {needsDisplay=true}}
    private var region:NSTrackingArea?
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let region {removeTrackingArea(region)}
        let area=NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.enabledDuringMouseDrag],owner:self,userInfo:nil)
        addTrackingArea(area)
        region=area
    }
    override func mouseExited(with event:NSEvent){cursorPoint=nil}
    override func mouseEntered(with event:NSEvent){mouseMoved(with:event)}
    override func mouseMoved(with event:NSEvent){
        cursorPoint=convert(event.locationInWindow,from:nil)
    }
    override func draw(_ dirtyRect:NSRect){
        guard let scale,let p=cursorPoint,scale.rect.contains(p),let m=model else {return}
        let r=scale.rect,hz=scale.frequency(p.x)
        let cross=NSBezierPath()
        cross.move(to:CGPoint(x:p.x,y:r.minY));cross.line(to:CGPoint(x:p.x,y:r.maxY))
        cross.move(to:CGPoint(x:r.minX,y:p.y));cross.line(to:CGPoint(x:r.maxX,y:p.y))
        NSColor.white.withAlphaComponent(0.36).setStroke()
        cross.lineWidth=0.8
        cross.stroke()
        var lines=[String(format:"%.1f Hz  ·  %+.1f dB",hz,scale.db(p.y))]
        if hz<=m.maxHz && m.showSum {
            let (l,r)=m.eqAt(hz)
            lines.append(abs(l-r)<0.005 ? String(format:"EQ  %+.2f dB",l):String(format:"L %+.1f  R %+.1f dB",l,r))
        }
        let samples=m.samples
        if m.measuredRange.contains(hz),let first=samples.first,let last=samples.last,hz>=first.0,hz<=last.0,r.height>=130 {
            var a=0,b=samples.count-1
            while b-a>1 {
                let mid=(a+b)/2
                if samples[mid].0<hz {a=mid} else {b=mid}
            }
            let t=log(hz/samples[a].0)/log(samples[b].0/samples[a].0)
            func interpolate(_ left:Double,_ right:Double)->Double {left+(right-left)*t}
            if m.showMeasured {
                lines.append(String(format:"Measured  %+.2f dB",interpolate(samples[a].1,samples[b].1)))
            }
            if m.hasFit && m.showTarget && b<m.targetValues.count {
                lines.append(String(format:"Target  %+.2f dB",interpolate(m.targetValues[a],m.targetValues[b])))
            }
            if m.showPrediction && b<m.prediction.count {
                let l=interpolate(m.prediction[a].0,m.prediction[b].0)
                let r=interpolate(m.prediction[a].1,m.prediction[b].1)
                lines.append(m.splitOutput ? String(format:"Pred. L %+.1f R %+.1f dB",l,r):String(format:"Predicted  %+.2f dB",l))
            }
        }
        let text=lines.joined(separator:"\n") as NSString
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:11,weight:.medium),.foregroundColor:NSColor.white]
        let size=text.size(withAttributes:attrs)
        let w=size.width+18,h=size.height+12
        let left=p.x+w+12<r.maxX ? p.x+12:p.x-w-12
        let box=CGRect(x:max(r.minX,left),y:max(r.minY,min(p.y-h-9,r.maxY-h)),width:w,height:h)
        NSColor(white:0.045,alpha:opaqueHelp ? 1:0.94).setFill()
        NSBezierPath(roundedRect:box,xRadius:6,yRadius:6).fill()
        text.draw(in:box.insetBy(dx:9,dy:6),withAttributes:attrs)
    }
}

enum GraphCurve:String,CaseIterable {
    case target="Target", predicted="Predicted", measured="Measured", combined="Combined EQ"
    var color:Color {
        switch self {
        case .target:return Color(red:0.79,green:0.62,blue:1)
        case .predicted:return .yellow
        case .measured:return .white.opacity(0.88)
        case .combined:return mint
        }
    }
    @MainActor var flag:ReferenceWritableKeyPath<Model,Bool>{
        switch self {
        case .target:return \.showTarget
        case .predicted:return \.showPrediction
        case .measured:return \.showMeasured
        case .combined:return \.showSum
        }
    }
}

struct PreampEditor:View {
    @ObservedObject var m:Model
    static func decibels(_ value:Double,locale:Locale = .current)->String {
        value.formatted(.number.locale(locale).precision(.fractionLength(2)).sign(strategy:.always())) + " dB"
    }
    func row(_ title:String,_ value:Double)->some View {
        HStack{Text(title);Spacer();Text(Self.decibels(value)).monospacedDigit()}
    }
    var studio:StudioPalette? = nil
    @ViewBuilder var body:some View {
        if let studio {content.studioPopup(studio)} else {content.environment(\.colorScheme,.dark).tint(mint)}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Preamp").font(.headline)
            Group {
                if let studio { StudioChoice(p:studio,name:"Mode",labels:["Automatic","Manual"],first:Binding(get:{m.profile.auto},set:{m.setAutomaticPreamp($0)})) }
                else { Picker("Mode",selection:Binding(get:{m.profile.auto},set:{m.setAutomaticPreamp($0)})){
                Text("Automatic").tag(true)
                Text("Manual").tag(false)
            }.pickerStyle(.segmented).labelsHidden() }
            }.disabled(m.soloID != nil)
            if !m.profile.auto && m.soloID==nil {
                HStack{
                    Text("Manual gain")
                    Spacer()
                    NumberBox(value:$m.profile.trim,limits:-48...12,step:0.1,label:"Preamp in dB",owner:m).frame(width:100)
                    Text("dB")
                }
            }
            row("Applied preamp",m.preamp)
            row("A/B adjustment",m.comparisonDB)
            Divider()
            row("Effective gain",m.playbackTrim).font(.headline).foregroundStyle(studio?.signal ?? mint)
            if m.bypassed {
                Text("Bypass is active. These values describe the filtered signal.").foregroundStyle(studio?.soft ?? .secondary)
            } else if m.comparisonDB < -0.005 {
                Text("Match A/B lowers this slot. Raising preamp may leave effective gain unchanged.").foregroundStyle(studio?.accent ?? .orange)
            }
            row("Recommended preamp",m.recommendedTrim)
            row("Extra headroom",m.headroom)
            row("Auto reserve",m.reservedDB)
            Label(m.limiterEnabled ? (m.truePeak ? "True Peak 8×":"Sample peak limiter"):"Limiter off",
                  systemImage:m.limiterEnabled ? "checkmark.shield":"shield.slash")
                .foregroundStyle(m.limiterEnabled ? (studio?.signal ?? mint):(studio?.soft ?? Color.secondary))
        }.font(.callout).padding(18).frame(width:340).fixedSize(horizontal:false,vertical:true)

    }
}

#if QA
// Component regression fixtures only. Studio uses its own layers and path meters.
// Sample modifiers at mouse-down, before SwiftUI schedules a button action.
// Retain the normal NSButton path for keyboard and accessibility presses.
struct LegendControl:NSViewRepresentable {
    let curve:GraphCurve
    let enabled:Bool
    let select:(Bool)->Void
    final class Button:NSButton {
        var select:((Bool)->Void)?
        private var isolate:Bool?
        override func mouseDown(with event:NSEvent){
            isolate=event.modifierFlags.contains(.option)
        }
        override func mouseUp(with event:NSEvent){
            defer {isolate=nil}
            guard let isolate,bounds.contains(convert(event.locationInWindow,from:nil)) else {return}
            select?(isolate)
        }
        @objc func activateCurve(){select?(NSApp.currentEvent?.modifierFlags.contains(.option) ?? false)}
    }
    func makeNSView(context:Context)->Button {
        let button=Button()
        button.title=""
        button.isBordered=false
        button.isTransparent=true
        button.target=button
        button.action=#selector(Button.activateCurve)
        return button
    }
    func updateNSView(_ button:Button,context:Context){
        button.select=select
        button.setAccessibilityLabel(curve.rawValue)
        button.setAccessibilityHelp("Press to toggle. Option-click to isolate or restore.")
        button.setAccessibilityValue(enabled ? "Visible":"Hidden")
    }
}

extension GraphCurve {
    func dash(_ differentiate: Bool, _ side: Int = 0) -> [CGFloat] {
        if self == .target { return [6,4] }
        guard differentiate else { return [] }
        switch self {
        case .measured: return [2,3]
        case .predicted: return side == 0 ? [] : [12,4]
        case .combined: return side == 0 ? [10,3,2,3] : [4,3,4,6]
        case .target: return [6,4]
        }
    }
}

struct PlotTools:View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @ObservedObject var m:Model
    func legend(_ curve:GraphCurve)->some View {
        let enabled=m[keyPath:curve.flag]
        let focused=m.emphasis==curve
        return HStack(spacing:5){
                Path{p in p.move(to:CGPoint(x:0,y:4));p.addLine(to:CGPoint(x:19,y:4))}
                    .stroke(style:StrokeStyle(lineWidth:focused ? 3:2,lineCap:.round,dash:curve.dash(differentiate)))
                    .frame(width:19,height:8)
                Text(curve == .combined && m.soloID != nil && m.splitOutput ? "EQ":curve.rawValue).underline(enabled && differentiate)
                if m.splitOutput && (curve == .combined || curve == .predicted) && enabled {
                    Text("L").font(.caption2)
                    Text("R").font(.caption2).foregroundStyle(curve == .combined ? Color.cyan:.pink)
                }
            }.foregroundStyle(enabled || focused ? curve.color:Color.secondary)
                .frame(height:24).contentShape(Rectangle())
        .accessibilityHidden(true)
        .overlay {
            LegendControl(curve:curve,enabled:enabled){isolate in
                m.selectCurve(curve,isolate:isolate)
            }
        }
        .help((curve == .measured ? m.measurementHelp+" · ":"")+"Click to toggle. Option-click to isolate or restore.")
        .onHover{inside in
            if inside {m.emphasis=curve}
            else if m.emphasis==curve {m.emphasis=nil}
        }
        .onDisappear{if m.emphasis==curve {m.emphasis=nil}}
    }
    var body:some View {
        HStack(spacing:m.soloID == nil ? 12:8){
            if m.hasFit {legend(.target)}
            if !m.samples.isEmpty {legend(.predicted);legend(.measured)}
            else {Text("EQ only").foregroundStyle(.secondary)}
            legend(.combined)
            Spacer(minLength:0)
            if m.soloID != nil {
                Button("End solo"){m.solo(nil)}.foregroundStyle(.orange)
            }
            Menu {
                Toggle("Spectrum analyzer",isOn:$m.showSpectrum)
                Toggle("Stereo meters",isOn:$m.showLevels)
                Toggle("Individual filters",isOn:$m.showFilters).disabled(m.toneCurvesActive)
                Divider()
                Menu("Solo filter"){
                    Button("All filters"){m.solo(nil)}
                    ForEach(Array(m.profile.bands.enumerated()),id:\.element.id){i,b in
                        Button("\(i+1) · \(Int(b.hz.rounded())) Hz · \(kinds[b.kind])"){m.solo(b.id)}
                            .disabled(!b.enabled)
                    }
                }.disabled(m.profile.bands.isEmpty)
                MeterOptions(m:m,title:"Meter settings")
                Divider()
                Button("Reset graph view"){m.resetGraph()}
            }label:{Label("Layers",systemImage:"square.3.layers.3d")}.fixedSize()
            Divider().frame(height:16)
            Picker("Y scale",selection:Binding(get:{m.toneCurvesActive && m.zoom>0 ? max(12,m.zoom):m.zoom},set:{m.zoom=$0})) {
                Text("Auto").tag(0)
                ForEach([3,6,12,18,24,36,48],id:\.self){v in Text("±\(v) dB").tag(v).disabled(m.toneCurvesActive && v<12)}
            }.labelsHidden().frame(width:92).help("Vertical scale in dB")
            Button(action:m.toggleExpanded){
                Image(systemName:m.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")
            }.help(m.expanded ? "Exit full-screen graph":"Full-screen graph")
                .accessibilityLabel(m.expanded ? "Exit full-screen graph":"Full-screen graph")
        }.font(.callout).padding(.horizontal,18).frame(height:26)
    }
}

// The meter refreshes its own small view without invalidating the EQ graph.
struct StereoMeterView:NSViewRepresentable {
    @ObservedObject private var graphRefresh=GraphRefresh.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    let live:Bool
    let pre:Bool
    let reduction:Bool

    struct Strip {
        var peak = -80.0, rms = -80.0, hold = -80.0, until=0.0, maximum = -80.0
        var clipped=false
        static func db(_ v:Double)->Double {20*log10(max(0.0001,v))}
        mutating func update(_ v:ChannelLevel,_ now:Double,_ elapsed:Double){
            peak=max(Self.db(v.peak),peak-24*elapsed)
            rms=Self.db(sqrt(max(0,v.power)))
            let tp=Self.db(v.truePeak)
            if tp>=hold {hold=tp;until=now+2}
            else if now>until {hold=max(tp,hold-24*elapsed)}
            maximum=Self.db(v.maximum)
            clipped=v.overload != 0
        }
        var value:String {maximum <= -80 ? "—":String(format:"%+.1f",maximum)}
    }

    final class Display:NSView {
        var left=Strip(),right=Strip(),gain=0.0
        private var live=false,pre=false,reduction=false
        private var timer:Timer?
        var reduced=false {
            didSet {
                guard reduced != oldValue else {return}
                timer?.invalidate();timer=nil
                schedule()
            }
        }
        private var last=0.0
        private var generation:UInt32?
        override var isFlipped:Bool {true}
        override var acceptsFirstResponder:Bool {true}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            let center=NotificationCenter.default
            center.removeObserver(self,name:NSWindow.didChangeOcclusionStateNotification,object:nil)
            if let window {
                center.addObserver(self,selector:#selector(schedule),name:NSWindow.didChangeOcclusionStateNotification,object:window)
            }
            schedule()
        }
        override func viewDidHide(){super.viewDidHide();schedule()}
        override func viewDidUnhide(){super.viewDidUnhide();schedule()}
        #if QA
        var polling:Bool {timer?.isValid == true}
        #endif
        func configure(_ active:Bool,_ before:Bool,_ gr:Bool){
            guard active != live || before != pre || gr != reduction else {return}
            if active != live || before != pre {clear()}
            live=active;pre=before;reduction=gr
            schedule()
            needsDisplay=true
        }
        @objc private func schedule(){
            guard live, window?.occlusionState.contains(.visible)==true, !isHiddenOrHasHiddenAncestor else {
                timer?.invalidate();timer=nil
                return
            }
            guard timer == nil else {return}
            let clock=Timer(timeInterval:reduced ? 0.25:1.0/60,target:self,selector:#selector(refresh),userInfo:nil,repeats:true)
            RunLoop.main.add(clock,forMode:.common)
            timer=clock
        }
        private func clear(){
            left=Strip();right=Strip();gain=0;last=0
            setAccessibilityValue("No signal")
            needsDisplay=true
        }
        @objc private func refresh(){
            guard window?.occlusionState.contains(.visible)==true else {return}
            var frame=LevelReading()
            if readLevels(&frame) != 0 {consume(frame,ProcessInfo.processInfo.systemUptime)}
        }
        func consume(_ frame:LevelReading,_ now:Double){
            if generation != frame.generation {clear();generation=frame.generation}
            let dt=last==0 ? 0:now-last
            last=now
            let side=pre ? frame.pre:frame.post
            left.update(side.left,now,dt)
            right.update(side.right,now,dt)
            gain=max(0,-Strip.db(frame.gain),gain-20*dt)
            setAccessibilityValue("Maximum true peak, left "+left.value+", right "+right.value+" dBTP"+(left.clipped || right.clipped ? ", sample overload":""))
            needsDisplay=true
        }
        override func mouseDown(with event:NSEvent){_ = accessibilityPerformPress()}
        override func keyDown(with event:NSEvent) {
            if event.charactersIgnoringModifiers == " " && event.modifierFlags.intersection([.option,.control,.command]).isEmpty {
                if !event.isARepeat { _ = accessibilityPerformPress() }
            } else { super.keyDown(with:event) }
        }
        override func accessibilityPerformPress()->Bool {
            resetLevels()
            clear()
            return true
        }
        override func draw(_ dirtyRect:NSRect){
            let top:CGFloat=20, bottom=max(top+1,bounds.height-22)
            let height=bottom-top
            let secondary=NSColor(white:0.68,alpha:1)
            let red=NSColor.systemRed,amber=NSColor.systemOrange
            func y(_ db:Double)->CGFloat {
                // Expand the last 12 dB for precise readings near full scale.
                let v=min(3,max(-60,db))
                return top+height*(v >= -12 ? (3-v)/30 : 0.5+(-12-v)/96)
            }
            func text(_ str:String,_ x:CGFloat,_ y:CGFloat,_ color:NSColor,_ size:CGFloat=10){
                let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium),.foregroundColor:color]
                let label=str as NSString
                label.draw(at:NSPoint(x:x-label.size(withAttributes:attrs).width/2,y:y-6),withAttributes:attrs)
            }
            func bar(_ x:CGFloat,_ width:CGFloat,_ a:CGFloat,_ b:CGFloat,_ color:NSColor){
                guard b>a else {return}
                color.setFill()
                NSRect(x:x-width/2,y:a,width:width,height:b-a).fill()
            }
            let ticks=height>210 ? [3,0,-3,-6,-9,-12,-18,-24,-30,-36,-48,-60] :
                height>120 ? [0,-3,-6,-12,-24,-36,-60]:[0,-6,-12,-36,-60]
            for tick in ticks {
                let line=y(Double(tick))
                text(tick>0 ? "+3":String(tick),12,line,tick==0 ? .white:secondary)
                bar(52,56,line,line+0.5,.init(white:1,alpha:0.18))
            }
            func strip(_ channel:Strip,_ x:CGFloat,_ title:String){
                let alert=channel.clipped || channel.maximum>0
                text(channel.clipped ? (pre ? "OVER":"CLIP"):alert ? "TP!":title,x,8,alert ? red:secondary)
                bar(x,16,top,bottom,.init(white:0.055,alpha:1))
                let zones:[(Double,Double,NSColor)]=[(-60,-12,NSColor(mint)),(-12,-6,.systemGreen),(-6,-3,.systemYellow),(-3,-1,amber),(-1,3,red)]
                for (lo,hi,color) in zones {
                    bar(x,14,y(min(hi,channel.peak)),y(lo),color.withAlphaComponent(0.48))
                    bar(x,14,y(min(hi,channel.rms)),y(lo),color)
                }
                if channel.hold > -60 {
                    let line=y(channel.hold)
                    bar(x,18,line,line+2,channel.hold>0 ? red:.white)
                }
                text(channel.value,x,bottom+13,alert ? red:secondary,9)
            }
            strip(left,37,"L")
            strip(right,68,"R")
            if reduction {
                text("GR",97,8,amber)
                bar(97,9,top,bottom,.init(white:0.055,alpha:1))
                bar(97,9,top,top+height*min(1,gain/12),amber)
                text(String(format:"%.1f",gain<0.05 ? 0:gain),97,bottom+13,amber,9)
            }
        }
    }
    func makeNSView(context:Context)->Display {
        let display=Display()
        display.wantsLayer=true
        display.setAccessibilityElement(true)
        display.setAccessibilityRole(.button)
        display.setAccessibilityValue("No signal")
        display.setAccessibilityLabel("Stereo levels. Press to reset peak history.")
        display.toolTip="Solid: 300 ms RMS · shaded: sample peak · white line: 2 s true-peak hold. Numbers: maximum dBTP. OVER before limiting · CLIP at output. TP!: above 0 dBTP. GR: gain reduction, 0–12 dB. Click to reset both taps."
        return display
    }
    func updateNSView(_ display:Display,context:Context){
        display.reduced=graphRefresh.slow(reduced)
        display.configure(live,pre,reduction)
    }
    static func dismantleNSView(_ display:Display,coordinator:()){display.configure(false,false,false)}
}

// Place shelves at their half-gain midpoint so the handle follows the curve.
let toneColors:[Color]=[mint,.cyan,.orange,.pink,Color(red:0.74,green:0.68,blue:1)]
#endif

final class ToneDialog:ObservableObject,Identifiable {
    let id:Int
    @Published var band:Band
    let five:Bool
    init(id:Int,band:Band,five:Bool){self.id=id;self.band=band;self.five=five}
}

extension Model {
    func replaceTone(_ i:Int,_ b:Band){
        var t=profile.toneSettings
        if t.usePersonal {
            var bands=t.personalBands
            bands[i]=b
            t.personal=bands
        } else if i==0 {t.bass=b.gain}
        else if i==2 {t.mid=b.gain;t.midHz=b.hz}
        else {t.treble=b.gain}
        if t != profile.toneSettings {profile.toneSettings=t}
    }
    func previewFromMenu(_ i:Int?){
        endInspect()
        guard live,!bypassed,previewInspect(i) else {return}
        let stop=DispatchWorkItem{[weak self] in self?.endInspect()}
        menuPreview=stop
        DispatchQueue.main.asyncAfter(deadline:.now()+4,execute:stop)
    }
}

struct ToneEditor:View {
    let m:Model
    @ObservedObject var dialog:ToneDialog
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text("Edit "+m.toneName(dialog.id)).font(.title3.bold())
            Grid(alignment:.trailing,verticalSpacing:10){
                GridRow {Text("Frequency · Hz");NumberBox(value:$dialog.band.hz,limits:dialog.five ? 20...20000:200...4000,step:1,label:"Frequency in Hz",defaultValue:dialog.five ? Tone().personalBands[dialog.id].hz:1000).disabled(!dialog.five && dialog.id != 2)}
                GridRow {Text("Gain · dB");NumberBox(value:$dialog.band.gain,limits:-9...9,step:0.1)}
                GridRow {Text("Q");NumberBox(value:$dialog.band.q,limits:0.1...10,step:0.01,label:"Q factor",defaultValue:Tone().personalBands[dialog.id].q).disabled(!dialog.five)}
            }
            HStack{
                Spacer()
                Button("Cancel"){m.toneDialog=nil}.keyboardShortcut(.cancelAction)
                Button("Apply"){
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    if m.toneCurvesActive && m.profile.toneSettings.usePersonal==dialog.five {m.replaceTone(dialog.id,dialog.band)}
                    m.toneDialog=nil
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:310)
    }
}
