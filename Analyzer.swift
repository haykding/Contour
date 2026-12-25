import SwiftUI
import AppKit

// The editor drives the single reader at 24 Hz when present. The floating
// window supplies a slower clock only when it is the sole visible client.
@MainActor final class SpectrumReader {
    static let shared = SpectrumReader()
    private weak var trace:SpectrumView.Trace?
    private weak var analyzer:AnalyzerDisplay?
    private var timer:Timer?
    private var bins=[Float](repeating:-100,count:320)
    private var xy=[Float](repeating:0,count:512)

    func setTrace(_ view:SpectrumView.Trace,_ enabled:Bool) {
        if enabled {trace=view} else if trace===view {trace=nil}
        schedule()
    }

    func setAnalyzer(_ view:AnalyzerDisplay,_ enabled:Bool) {
        if enabled {analyzer=view} else if analyzer===view {analyzer=nil}
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        timer=nil
        enableSpectrum(trace != nil || analyzer != nil ? 1:0)
        if trace==nil,analyzer != nil {
            let clock=Timer(timeInterval:0.1,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
            timer=clock
            RunLoop.main.add(clock,forMode:.common)
            clock.fireDate = .now
        }
    }

    @objc private func tick() {
        guard analyzer != nil else {schedule();return}
        refresh(from:nil)
    }

    func refresh(from source:SpectrumView.Trace?) {
        guard source===trace,let rate=source?.rate ?? analyzer?.rate else {return}
        let top=source?.top ?? min(20000,rate*0.499)
        let now=ProcessInfo.processInfo.systemUptime
        if let analyzer,analyzer.rate==rate,analyzer.due(now) {
            var a=AnalyzerReading()
            guard readSpectrumFrame(&bins,320,rate,top,&a,&xy,256) != 0 else {
                analyzer.expire(now)
                return
            }
            if a.db.isFinite {analyzer.consume(a,xy,bins,top,now)}
        } else if source==nil || readSpectrum(&bins,320,rate,top)==0 {return}
        if let source {
            source.bins=bins
            source.drawBins()
        }
    }
}

private typealias AnalyzerState<T> = SwiftUI.State<T>

struct AnalyzerWindow:View {
    @ObservedObject var m:Model
    @AnalyzerState private var compact:Bool
    init(m:Model,compact:Bool=false){
        self.m=m
        _compact=AnalyzerState(initialValue:compact)
    }
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body:some View {
        let p=StudioPalette(dark:m.studioDark,contrast:contrast == .increased)
        Group {
            if m.listening {
                Text("Listening Lab").font(.headline)
            } else {
                let connected=m.intendedRoute.supported
                let active=connected && m.live
                let profile=m.audition?.candidate ?? m.profile
                let preview=m.audition != nil || m.inspecting != nil
                let state = !connected ? "Disconnected" : !active ? "Stopped" :
                    m.dryPath ? "Matched bypass" : preview ? "Preview" : m.soloID != nil ? "Solo" : "Live EQ"
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text(state).font(.headline).foregroundStyle(active ? p.signal:p.soft)
                        Spacer()
                        Button(compact ? "Show analyzer":"Compact view"){compact.toggle()}
                            .buttonStyle(StudioKey(p:p,small:true))
                    }
                    if connected {
                        let assignment=m.assignmentsBlocked ? "Assignments unavailable" :
                            m.assignments[m.deviceUID]==nil ? "Unassigned":"Assigned"
                        Text(m.device+" · "+assignment).foregroundStyle(p.soft)
                        if active {
                            Text(Headphones.item(profile.headphoneID)?.model ?? (profile == .hd ? "HD 660S2":"No headphone selected")).font(.title3.bold())
                            Text((m.dryPath ? "Inactive · ":"")+profile.name+(m.audition==nil && m.dirty ? " •":""))
                                .foregroundStyle(p.accent)
                        }
                    }
                    if active && compact && !m.dryPath && m.soloID==nil && m.inspecting==nil {
                        StudioProfilePlot(profile:profile,rate:m.rate,p:p).frame(minHeight:102)
                    } else if active && !compact {
                        AnalyzerSurface(rate:m.rate,p:p,reduced:reduced)
                            .id(m.deviceUID).id(m.route).id(m.rate)
                            .frame(minHeight:218)
                    } else {
                        Text(active ? "Full EQ curve inactive":"No processed output")
                            .foregroundStyle(p.soft).frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }.lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(16).frame(minWidth:compact ? 346:460,maxWidth:.infinity,minHeight:compact ? 252:380,maxHeight:.infinity)
        .foregroundStyle(p.ink).background(p.panel)
        .preferredColorScheme(p.dark ? .dark:.light)
        .background(FloatingHost(compact:compact))
    }
}

private struct FloatingHost:NSViewRepresentable {
    let compact:Bool
    final class Host:NSView {
        var compact=false
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            window?.level = .floating
        }
        func resize(_ next:Bool){
            guard next != compact else {return}
            compact=next
            DispatchQueue.main.async { [weak self] in
                guard let self,compact==next,let window else {return}
                window.setContentSize(next ? NSSize(width:380,height:260):NSSize(width:560,height:430))
            }
        }
    }
    func makeNSView(context:Context)->Host {Host()}
    func updateNSView(_ view:Host,context:Context){view.resize(compact)}
}

private struct AnalyzerSurface:NSViewRepresentable {
    let rate:Double
    let p:StudioPalette
    let reduced:Bool
    func makeNSView(context:Context)->AnalyzerDisplay {AnalyzerDisplay()}
    func updateNSView(_ view:AnalyzerDisplay,context:Context){
        view.rate=rate
        view.palette=p
        view.reduced=reduced
        view.needsDisplay=true
    }
    static func dismantleNSView(_ view:AnalyzerDisplay,coordinator:()){view.activate(false)}
}

// Fixed time buckets leave gaps for missed snapshots. Time denotes observation
// at the display reader, not sample-accurate onset or transport position.
struct AnalyzerHistory {
    static let width=60, height=96
    private(set) var pixels=[UInt8](repeating:0,count:width*height)
    private(set) var tick:Int?
    mutating func append(_ bins:[Float],top:Double,now:Double) {
        let t=Int(now*10+1e-7)
        let shift=min(Self.width,max(0,t-(tick ?? t)))
        tick=t
        let w=Self.width,h=Self.height
        for y in 0..<h {
            let start=y*w
            if shift>0 {
                for j in 0..<(w-shift) {pixels[start+j]=pixels[start+j+shift]}
                for j in (w-shift)..<w {pixels[start+j]=0}
            }
        }
        for (i,db) in bins.enumerated() where db.isFinite {
            let hz=10*pow(top/10,Double(i)/Double(bins.count-1))
            guard hz>=20,hz<=20000 else {continue}
            let row=max(0,h-1-Int(log10(hz/20)*Double(h)/3))
            let index=row*w+w-1
            pixels[index]=max(pixels[index],UInt8(max(0,min(255,(db+90)*255/90))))
        }
    }
}

final class AnalyzerDisplay:NSView {
    override var isFlipped:Bool {true}
    var palette=StudioPalette(dark:false)
    var rate=48000.0
    var reduced=false
    private(set) var history=AnalyzerHistory()
    private var xy=[Float]()
    private var last:Double?
    private(set) var active=false
    private var peak="Waiting for output"
    private var phase="Unavailable"


    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            NotificationCenter.default.addObserver(self,selector:#selector(closing),
                name:NSWindow.willCloseNotification,object:window)
            NotificationCenter.default.addObserver(self,selector:#selector(visibility),
                name:NSWindow.didChangeOcclusionStateNotification,object:window)
        }
        visibility()
    }
    override func viewDidHide(){super.viewDidHide();activate(false)}
    override func viewDidUnhide(){super.viewDidUnhide();visibility()}
    @objc private func closing(){activate(false)}
    @objc private func visibility(){
        activate(window?.occlusionState.contains(.visible)==true && !isHiddenOrHasHiddenAncestor)
    }
    func activate(_ enabled:Bool){
        guard enabled != active else {return}
        active=enabled
        clear()
        SpectrumReader.shared.setAnalyzer(self,enabled)
    }
    private func clear(){
        history=AnalyzerHistory()
        xy=[]
        peak="Waiting for output"
        phase="Unavailable"
        last=nil
        updateLabels()
    }
    private func updateLabels(){
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Final stereo output. Spectrogram, last six seconds, 20 to 20000 Hz. "+peak+". Left and right correlation "+phase)
        needsDisplay=true
    }
    func due(_ now:Double)->Bool {
        guard let last else {return true}
        return reduced ? now-last >= 0.99 : Int(now*10) != Int(last*10)
    }
    func expire(_ now:Double){
        if let last,now-last>1.2 {clear()}
    }
    func consume(_ a:AnalyzerReading,_ points:[Float],_ bins:[Float],_ upper:Double,_ now:Double){
        last=now
        history.append(bins,top:upper,now:now)
        xy=points
        peak=a.db > -100 ? String(format:"%.1f Hz   %.2f dBFS",a.hz,a.db):"Below −100 dBFS"
        phase=a.correlation.isFinite ? String(format:"%+.3f",a.correlation):"Unavailable"
        updateLabels()
    }

    override func draw(_ dirtyRect:NSRect){
        guard bounds.width>=380,bounds.height>=180 else {return}
        let p=palette
        let side=min(154,bounds.height-94,bounds.width*0.33)
        let plot=CGRect(x:46,y:54,width:bounds.width-side-66,height:bounds.height-93)
        let scope=CGRect(x:bounds.width-side,y:54,width:side,height:side)
        func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ main:Bool=false){
            (s as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[
                .font:NSFont.monospacedDigitSystemFont(ofSize:main ? 13:11,weight:main ? .semibold:.regular),
                .foregroundColor:NSColor(main ? p.ink:p.soft)])
        }
        label("Final output · Spectrogram",0,0,true)
        label(peak,0,23)
        label("Stereo correlation",scope.minX,0,true)
        label(phase,scope.minX,23)
        NSColor(p.plot).setFill()
        plot.fill();scope.fill()
        let w=AnalyzerHistory.width,h=AnalyzerHistory.height
        if let data=CGDataProvider(data:Data(history.pixels) as CFData),
           let mask=CGImage(maskWidth:w,height:h,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:w,
                            provider:data,decode:[1,0],shouldInterpolate:false),
           let ctx=NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            ctx.translateBy(x:plot.minX,y:plot.maxY)
            ctx.scaleBy(x:1,y:-1)
            let rect=CGRect(origin:.zero,size:plot.size)
            ctx.clip(to:rect,mask:mask)
            ctx.setFillColor(NSColor(p.signal).cgColor)
            ctx.fill(rect)
            ctx.restoreGState()
        }
        NSColor(p.grid).setStroke()
        for (hz,text) in [(20000.0,"20k"),(2000,"2k"),(200,"200"),(20,"20 Hz")] {
            let y=plot.maxY-plot.height*log10(hz/20)/3
            label(text,0,y-7)
            NSBezierPath.strokeLine(from:.init(x:plot.minX,y:y),to:.init(x:plot.maxX,y:y))
        }
        label("−6 s",plot.minX,plot.maxY+3)
        label("−3 s",plot.midX-12,plot.maxY+3)
        label("Now",plot.maxX-25,plot.maxY+3)
        label("−90",plot.minX,plot.maxY+20)
        let ramp=CGRect(x:plot.minX+32,y:plot.maxY+24,width:plot.width-83,height:7)
        NSGradient(starting:NSColor(p.plot),ending:NSColor(p.signal))?.draw(in:ramp,angle:0)
        label("0 dBFS",plot.maxX-42,plot.maxY+20)
        NSColor(p.grid).setStroke()
        for direction in [-1.0,1.0] {
            NSBezierPath.strokeLine(from:.init(x:scope.midX-direction*side/2,y:scope.minY),
                                    to:.init(x:scope.midX+direction*side/2,y:scope.maxY))
        }
        let path=NSBezierPath()
        for i in stride(from:0,to:xy.count,by:2) {
            let l=Double(xy[i]),r=Double(xy[i+1])
            guard l.isFinite,r.isFinite else {continue}
            let point=CGPoint(x:scope.midX+(r-l)*side/4,y:scope.midY-(l+r)*side/4)
            if path.isEmpty {path.move(to:point)} else {path.line(to:point)}
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:scope).addClip()
        NSColor(p.accent).setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
        label("L",scope.minX+5,scope.minY+3,true)
        label("R",scope.maxX-15,scope.minY+3,true)
        label(String(format:"%.0f ms window",8192000/rate),scope.minX,scope.maxY+5)
        label(String(format:"%.1f kHz",rate/1000),scope.minX,scope.maxY+21)
    }
}
