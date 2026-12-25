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
    final class Trace:NSView {
        override var isFlipped:Bool {true}
        let shape=CAShapeLayer()
        var timer:Timer?
        var rate=44100.0,top=22006.0
        var bins=[Float](repeating:-100,count:320)
        var levels=[Float](repeating:-100,count:320)
        var reading=false
        func active(_ enabled:Bool){
            guard enabled != reading else {return}
            reading=enabled
            SpectrumReader.shared.setTrace(self,enabled)
            if !enabled {
                shape.path=nil
                levels=Array(repeating:-100,count:bins.count)
            }
        }
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self,name:NSWindow.didChangeOcclusionStateNotification,object:nil)
            timer?.invalidate()
            guard let window else {active(false);return}
            NotificationCenter.default.addObserver(self,selector:#selector(visibilityChanged),name:NSWindow.didChangeOcclusionStateNotification,object:window)
            wantsLayer=true
            shape.fillColor=NSColor.systemTeal.withAlphaComponent(0.11).cgColor
            shape.strokeColor=NSColor.systemTeal.withAlphaComponent(0.55).cgColor
            shape.lineWidth=1
            if shape.superlayer == nil {layer?.addSublayer(shape)}
            let clock=Timer(timeInterval:1/24,target:self,selector:#selector(refresh),userInfo:nil,repeats:true)
            timer=clock
            RunLoop.main.add(clock,forMode:.common)
            visibilityChanged()
        }
        @objc func visibilityChanged(){
            let visible=window?.occlusionState.contains(.visible)==true
            timer?.fireDate=visible ? .now:.distantFuture
            active(visible)
        }
        @objc func refresh(){
            active(window?.occlusionState.contains(.visible)==true && !isHiddenOrHasHiddenAncestor)
            guard reading, bounds.width>0, bounds.height>0 else {return}
            SpectrumReader.shared.refresh(from:self)
        }
        func drawBins(){
            let path=CGMutablePath()
            path.move(to:CGPoint(x:0,y:bounds.height+2))
            for i in bins.indices {
                levels[i]=max(bins[i],levels[i]-1.5)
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
    func updateNSView(_ view:Trace,context:Context){view.rate=rate;view.top=top}
    static func dismantleNSView(_ view:Trace,coordinator:()){
        view.timer?.invalidate()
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
    var flag:ReferenceWritableKeyPath<Model,Bool>{
        switch self {
        case .target:return \.showTarget
        case .predicted:return \.showPrediction
        case .measured:return \.showMeasured
        case .combined:return \.showSum
        }
    }
}

struct GraphHeader:View {
    @ObservedObject var m:Model
    var body:some View {
        HStack(spacing:12){
            Button(action:m.openLibrary){
                HStack(spacing:7){
                    Image(systemName:"headphones").foregroundStyle(mint)
                    Text(Headphones.item(m.profile.headphoneID)?.model ?? "Sennheiser HD 660S2")
                        .font(.headline).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain).help(m.measurementHelp+" · Headphone presets (⇧⌘H)")
            Button("Calibrate"){m.openCalibration(.sources)}
                .disabled(m.samples.isEmpty || m.soloID != nil)
                .help("Compare sources, design a target and preview correction")
            if m.isFlat {
                Button{m.switchFlat()}label:{Image(systemName:"arrow.uturn.backward")}
                    .help("Restore previous tuning").accessibilityLabel("Restore previous")
            } else {
                Button("Auto Flat"){m.switchFlat()}.disabled(m.samples.isEmpty)
                    .help("Fit this measurement to a target")
            }
            Spacer(minLength:0)
            if m.showPrediction && !m.samples.isEmpty {
                Text(String(format:"RMS %.2f dB",m.rms)).monospacedDigit().foregroundStyle(.secondary)
                    .help("Predicted deviation from the applied target before preamp")
            }
            if m.excess>0.05 {
                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help(String(format:"Possible clipping by %.1f dB. Recommended preamp %.1f dB.",m.excess,m.recommendedTrim))
            }
            Button{m.preampOpen.toggle()}label:{
                HStack(spacing:6){
                    Text(m.profile.auto ? "Auto":"Manual").foregroundStyle(.secondary)
                    Text(String(format:"%+.1f dB",m.preamp)).monospacedDigit().foregroundStyle(mint)
                    Image(systemName:"chevron.down").font(.caption)
                }
            }.help("Preamp and effective gain").accessibilityLabel("Preamp")
                .popover(isPresented:$m.preampOpen){PreampEditor(m:m)}
        }.padding(.horizontal,18).frame(height:32)
    }
}

struct PreampEditor:View {
    @ObservedObject var m:Model
    func row(_ title:String,_ value:Double)->some View {
        HStack{Text(title);Spacer();Text(String(format:"%+.2f dB",value)).monospacedDigit()}
    }
    var studio:StudioPalette? = nil
    @ViewBuilder var body:some View {
        if let studio {content.studioPopup(studio)} else {content.environment(\.colorScheme,.dark).tint(mint)}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Preamp").font(.headline)
            Group {
                if let studio { StudioChoice(p:studio,name:"Mode",labels:["Automatic","Manual"],first:Binding(get:{m.profile.auto},set:m.setAutomaticPreamp)) }
                else { Picker("Mode",selection:Binding(get:{m.profile.auto},set:m.setAutomaticPreamp)){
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
        private var last=0.0
        private var generation:UInt32?
        override var isFlipped:Bool {true}
        override var acceptsFirstResponder:Bool {true}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            schedule()
        }
        func configure(_ active:Bool,_ before:Bool,_ gr:Bool){
            guard active != live || before != pre || gr != reduction else {return}
            if active != live || before != pre {clear()}
            live=active;pre=before;reduction=gr
            schedule()
            needsDisplay=true
        }
        private func schedule(){
            timer?.invalidate();timer=nil
            guard window != nil && live else {return}
            let clock=Timer(timeInterval:1.0/30,target:self,selector:#selector(refresh),userInfo:nil,repeats:true)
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
        display.configure(live,pre,reduction)
    }
    static func dismantleNSView(_ display:Display,coordinator:()){display.configure(false,false,false)}
}

// Place shelves at their half-gain midpoint so the handle follows the curve.
let toneColors:[Color]=[mint,.cyan,.orange,.pink,Color(red:0.74,green:0.68,blue:1)]
extension PlotScale {
    func tonePoint(_ b:Band)->CGPoint {
        CGPoint(x:rect.minX+rect.width*log(b.hz/10)/log(top/10),
                y:rect.minY+rect.height*axis.position(b.kind==0 ? b.gain:b.gain/2))
    }
    func toneHit(_ point:CGPoint,_ m:Model)->Int? {
        var best:Int?,distance=16.0
        for i in 0..<5 {
            guard let b=m.toneBand(i) else {continue}
            let p=tonePoint(b),d=hypot(p.x-point.x,p.y-point.y)
            if d<distance || (i==m.selectedTone && d<=distance+1 && d<12) {
                best=i
                distance=d
            }
        }
        return best
    }
    func drawTones(_ context:GraphicsContext,_ m:Model,_ focus:Int?){
        var ctx=context
        ctx.clip(to:Path(rect))
        var slots=(0..<5).compactMap{i in m.toneBand(i).map{(i,$0)}}
        if let j=slots.firstIndex(where:{$0.0==focus}) {slots.append(slots.remove(at:j))}
        for (i,b) in slots where b.gain != 0 && !m.profile.toneSettings.muted(i) {
            let filter=b.filter(m.rate),color=toneColors[i]
            var line=Path()
            for (j,hz) in m.frequencies.enumerated(){
                let p=CGPoint(x:rect.minX+rect.width*log(hz/10)/log(top/10),
                              y:rect.minY+rect.height*axis.position(response(filter,hz,m.rate)))
                if j==0 {line.move(to:p)} else {line.addLine(to:p)}
            }
            ctx.stroke(line,with:.color(color.opacity(i==focus ? 1:0.8)),lineWidth:i==focus ? 2.6:1.6)
            let zero=rect.minY+rect.height*axis.position(0)
            guard let last=line.currentPoint else {continue}
            line.addLine(to:CGPoint(x:last.x,y:zero))
            line.addLine(to:CGPoint(x:rect.minX,y:zero))
            line.closeSubpath()
            ctx.fill(line,with:.color(color.opacity(i==focus ? 0.22:0.10)))
        }
        ctx=context
        for (i,b) in slots {
            let p=tonePoint(b)
            let circle=Path(ellipseIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20))
            ctx.stroke(circle,with:.color(i==focus ? .white:.black),lineWidth:i==focus ? 4:2)
            ctx.fill(circle,with:.color(m.profile.toneSettings.muted(i) ? .gray:toneColors[i]))
            ctx.draw(Text(String(m.toneName(i).prefix(1))).font(.system(size:11,weight:.bold)).foregroundColor(.black),at:p)
        }
    }
}

struct ToneGesture {
    let index:Int,band:Band,start:CGPoint,scale:PlotScale,five:Bool,flags:NSEvent.ModifierFlags
    func apply(_ point:CGPoint,_ m:Model){
        let t=m.profile.toneSettings
        guard m.toneCurvesActive,t.usePersonal==five else {return}
        let dx=point.x-start.x,dy=point.y-start.y
        var b=band
        if five && flags.contains(.option) {
            b.q=min(10,max(0.1,(band.q*pow(2,-dy/48)*1000).rounded()/1000))
        } else {
            let delta=(scale.db(point.y)-scale.db(start.y))*(band.kind==0 ? 1:2)
            b.gain=min(9,max(-9,((band.gain+delta)*10).rounded()/10))
            if !flags.contains(.shift) && (five || index==2) {
                let hz=band.hz*pow(scale.top/10,dx/scale.rect.width)
                b.hz=min(five ? 20000:4000,max(five ? 20:200,hz.rounded()))
            }
        }
        m.replaceTone(index,b)
    }
}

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
    func previewFromMenu(_ i:Int){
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

extension Tracking.Surface {
    func bandMenu(_ point:CGPoint)->NSMenu? {
        guard let m=model,m.toneCurvesActive,let i=scale?.toneHit(point,m) else {return nil}
        m.selectedTone=i
        let menu=NSMenu()
        menu.autoenablesItems=false
        let titles=["Inspect frequency (4 seconds)","Edit band…","Reset gain","Reset band",m.profile.toneSettings.muted(i) ? "Enable band":"Disable band"]
        for (tag,title) in titles.enumerated(){
            if tag==2 || tag==4 {menu.addItem(.separator())}
            let item=menu.addItem(withTitle:title,action:#selector(bandAction(_:)),keyEquivalent:"")
            item.tag=tag
            item.target=self
            item.representedObject=i
            item.isEnabled=tag != 0 || (m.live && !m.bypassed)
            if !item.isEnabled {item.toolTip="Turn on Live EQ and exit matched bypass to inspect."}
        }
        return menu
    }
    @objc func bandAction(_ sender:NSMenuItem){
        guard let m=model,m.toneCurvesActive,let i=sender.representedObject as? Int,var b=m.toneBand(i) else {return}
        let five=m.profile.toneSettings.usePersonal
        switch sender.tag {
        case 0:m.previewFromMenu(i)
        case 1:m.toneDialog=ToneDialog(id:i,band:b,five:five)
        case 2:b.gain=0;m.replaceTone(i,b)
        case 3:
            m.edit("Reset band") {
            if five {b=Tone().personalBands[i]}
            else {b.gain=0;if i==2 {b.hz=1000}}
            m.replaceTone(i,b)
            if m.profile.toneSettings.muted(i) {m.profile.toneSettings.toggleMute(i)}
            }
        case 4:m.profile.toneSettings.toggleMute(i)
        default:break
        }
    }
}

extension Tracking.Surface {
    func updateHit(_ flags:NSEvent.ModifierFlags){
        modifiers=flags
        guard let m=model,m.toneCurvesActive,let scale else {return}
        let next=cursorPoint.flatMap{scale.toneHit($0,m)}
        if next != hit {
            if hit != nil && m.hoveredTone==hit {m.hoveredTone=nil}
            hit=next
            if let next {
                m.hoveredTone=next
                if m.inspecting != nil && m.menuPreview==nil {m.previewInspect(next)}
            }
        }
        if hit != nil || gesture != nil {
            if flags.contains(.shift) || flags.contains(.option) {NSCursor.resizeUpDown.set()}
            else {NSCursor.openHand.set()}
        } else if cursorPoint != nil {NSCursor.arrow.set()}
        needsDisplay=true
    }

    func drawCurveHelp()->Bool {
        guard let m=model,m.toneCurvesActive,let scale else {return false}
        let flags=gesture?.flags ?? modifiers
        let five=m.profile.toneSettings.usePersonal
        let q=five && flags.contains(.option)
        let locked=flags.contains(.shift) && !q
        let listening=m.inspectingTone
        guard let i=listening ?? gesture?.index ?? hit ?? ((locked || q) ? m.selectedTone:nil),
              let b=m.toneBand(i) else {return false}
        let p=scale.tonePoint(b),r=scale.rect
        if listening != nil || q {
            // Approximate width in log frequency from the standard Q bandwidth relation.
            let half=r.width*asinh(0.5/b.q)/log(scale.top/10)
            let band=CGRect(x:p.x-half,y:r.minY,width:2*half,height:r.height).intersection(r)
            if listening != nil {
                NSColor.black.withAlphaComponent(0.57).setFill()
                NSRect(x:r.minX,y:r.minY,width:band.minX-r.minX,height:r.height).fill()
                NSRect(x:band.maxX,y:r.minY,width:r.maxX-band.maxX,height:r.height).fill()
            }
            NSColor(toneColors[i]).withAlphaComponent(0.17).setFill()
            band.fill()
        } else if locked {
            let path=NSBezierPath()
            path.move(to:CGPoint(x:p.x,y:r.minY));path.line(to:CGPoint(x:p.x,y:r.maxY))
            NSColor.white.withAlphaComponent(0.8).setStroke()
            path.stroke()
        }
        guard gesture==nil,listening==nil,hit != nil,!q,!locked else {return true}
        let detail=String(format:"%.0f Hz    %+.1f dB    Q %.3g",b.hz,b.gain,b.q)
        let drag=five || i==2 ? "Drag   Hz & gain     ⇧   Gain only":"Drag vertically for gain"
        let lines=[m.toneName(i)+(m.profile.toneSettings.muted(i) ? "  ·  Disabled":""),detail,drag]
            + (five ? ["⌥ Drag   Adjust Q"]:[]) + [m.live && !m.bypassed ? "Hold I   Inspect":"Hold I   Inspect with Live EQ","Right-click   Band options","⇧⌥ Scroll fields   Fine steps"]
        let width=215.0,height=Double(lines.count)*16+14
        let box=CGRect(x:p.x+width+18<bounds.maxX ? p.x+18:p.x-width-18,
                       y:max(0,min(bounds.height-height,p.y-height/2)),width:width,height:height)
        NSColor(white:0.08,alpha:opaqueHelp ? 1:0.96).setFill()
        NSBezierPath(roundedRect:box,xRadius:9,yRadius:9).fill()
        for (j,line) in lines.enumerated(){
            let color=j==0 ? NSColor(toneColors[i]):j==1 ? NSColor.white:NSColor.lightGray
            (line as NSString).draw(at:CGPoint(x:box.minX+10,y:box.minY+6+Double(j)*16),
                                    withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:j==0 ? .bold:.regular),.foregroundColor:color])
        }
        return true
    }
}
