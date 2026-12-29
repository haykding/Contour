import SwiftUI
import AppKit

// One display clock and one FFT read, even with both windows visible.
// No new snapshot means no repaint. The audio callback never waits for us.
@MainActor final class SpectrumReader {
    static let shared = SpectrumReader()
    private weak var trace:SpectrumView.Trace?
    private weak var analyzer:AnalyzerDisplay?
    private var link:CADisplayLink?
    private var slowClock:Timer?
    private var bins=[Float](repeating:-100,count:320)
    private var xy=[Float](repeating:0,count:8192*2)

    func setTrace(_ view:SpectrumView.Trace,_ enabled:Bool) {
        if enabled {trace=view} else if trace===view {trace=nil}
        schedule()
    }

    func setAnalyzer(_ view:AnalyzerDisplay,_ enabled:Bool) {
        if enabled {analyzer=view} else if analyzer===view {analyzer=nil}
        schedule()
    }

    func schedule() {
        link?.invalidate()
        link=nil
        slowClock?.invalidate()
        slowClock=nil
        guard let view=(trace as NSView?) ?? analyzer else {
            enableSpectrum(0)
            return
        }
        enableSpectrum(1)
        if (analyzer?.reduced ?? true) && (trace?.reduced ?? true) {
            let timer=Timer(timeInterval:1,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
            slowClock=timer
            RunLoop.main.add(timer,forMode:.common)
            timer.fireDate = .now
            return
        }
        let clock=view.displayLink(target:self,selector:#selector(tick))
        clock.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        link=clock
        clock.add(to:.main,forMode:.common)
    }

    @objc private func tick(_ sender:AnyObject){
        guard sender === link || sender === slowClock else {return}
        guard trace != nil || analyzer != nil else {schedule();return}
        refresh(from:trace)
    }

    #if QA
    var displayScheduled:Bool {link != nil}
    #endif
    func refresh(from source:SpectrumView.Trace?,now:Double=ProcessInfo.processInfo.systemUptime) {
        guard source===trace,let rate=source?.rate ?? analyzer?.rate else {return}
        let top=source?.top ?? min(20000,rate*0.499)
        let showTrace=source?.due(now) == true
        if let analyzer,analyzer.rate==rate,analyzer.due(now) {
            var a=AnalyzerReading()
            guard readSpectrumFrame(&bins,320,rate,top,&a,&xy,8192) != 0 else {
                analyzer.expire(now)
                return
            }
            if a.db.isFinite {analyzer.consume(a,xy,bins,top,now)}
        } else if !showTrace || readSpectrum(&bins,320,rate,top)==0 {return}
        if showTrace,let source {
            source.bins=bins
            source.drawBins(now)
        }
    }
}

// A deliberate graph-only choice lasts for this app session. Leave system
// accessibility settings, playback profiles and blind trials untouched.
@MainActor final class GraphRefresh:ObservableObject {
    static let shared=GraphRefresh()
    @Published var realtime:Bool?
    func slow(_ reduceMotion:Bool)->Bool { !(realtime ?? !reduceMotion) }
}

private typealias AnalyzerState<T> = SwiftUI.State<T>

enum AnalyzerMode:String,CaseIterable {
    case split="Split", spectrogram="Spectrogram", waterfall="Waterfall"
    var title:String {self == .split ? "Spectrum + history":rawValue}
}

struct AnalyzerWindow:View {
    @ObservedObject var m:Model
    @ObservedObject private var refresh=GraphRefresh.shared
    @AnalyzerState private var compact:Bool
    @AnalyzerState private var mode=AnalyzerMode.split
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(m:Model,compact:Bool=false){
        self.m=m
        _compact=AnalyzerState(initialValue:compact)
    }

    private var profile:Profile {m.audition?.candidate ?? m.profile}
    private var connected:Bool {m.intendedRoute.supported}
    private var active:Bool {connected && m.live}
    private var headphone:String {
        Headphones.item(profile.headphoneID)?.model ?? (profile == .hd ? "HD 660S2":"No headphone selected")
    }
    private var correction:String {
        (m.dryPath ? "Inactive · ":"")+profile.name+(m.audition==nil && m.dirty ? " •":"")
    }
    private var state:String {
        if !connected {return "Disconnected"}
        if !active {return "Stopped"}
        if m.dryPath {return "Matched bypass"}
        if m.audition != nil || m.inspecting != nil {return "Preview"}
        return m.soloID != nil ? "Solo":"Live EQ"
    }
    private var assignment:String {
        m.assignmentsBlocked ? "Assignments unavailable":m.assignments[m.deviceUID]==nil ? "Unassigned":"Assigned"
    }

    var body:some View {
        let p=StudioPalette(dark:m.studioDark,contrast:contrast == .increased)
        Group {
            if m.listening {
                Text("Listening Lab").font(.headline)
            } else if compact {
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text(state).font(.headline).foregroundStyle(active ? p.signal:p.soft)
                        Spacer()
                        toggleSize(p)
                    }
                    if connected {
                        Text(m.device+" · "+assignment).foregroundStyle(p.soft)
                        if active {
                            Text(headphone).font(.title3.bold())
                            Text(correction).foregroundStyle(p.accent)
                        }
                    }
                    if active && !m.dryPath && m.soloID==nil && m.inspecting==nil {
                        StudioProfilePlot(profile:profile,rate:m.rate,p:p).frame(minHeight:102)
                    } else {
                        Text(active ? "Full EQ curve inactive":"No processed output")
                            .foregroundStyle(p.soft).frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }.padding(16)
            } else {
                VStack(spacing:0) {
                    HStack(spacing:8) {
                        ContourMark(ink:p.ink,point:p.hot).frame(width:30,height:30).accessibilityHidden(true)
                        Text("Contour").font(.title2.bold())
                        Divider().frame(height:18).padding(.horizontal,6)
                        Text("Audio Analyzer").font(.headline)
                        Spacer()
                        Toggle("Real-time",isOn:Binding(
                            get:{!refresh.slow(reduced)},
                            set:{refresh.realtime=$0}
                        )).toggleStyle(StudioSwitch(p:p))
                            .help("Update graphs and meters at up to 60 Hz for this session. Off reduces motion.")
                            .padding(.trailing,8)
                        toggleSize(p)
                        ForEach([false,true],id:\.self){dark in
                            Button {m.studioDark=dark} label:{
                                Image(systemName:dark ? "moon":"sun.max").frame(width:16)
                            }.buttonStyle(StudioKey(p:p,active:p.dark==dark,small:true))
                                .accessibilityLabel(dark ? "Graphite":"Porcelain")
                                .accessibilityAddTraits(p.dark==dark ? .isSelected:[])
                                .help(dark ? "Graphite":"Porcelain")
                        }
                    }.padding(.horizontal,18).frame(height:58).background(p.panel)
                    HStack(spacing:5) {
                        ForEach(AnalyzerMode.allCases,id:\.self){item in
                            Button(item.rawValue){mode=item}
                                .buttonStyle(StudioKey(p:p,active:mode==item,flat:true))
                                .accessibilityAddTraits(mode==item ? .isSelected:[])
                        }
                        Spacer()
                        if active {
                            Text("Final output").foregroundStyle(p.soft)
                            Divider().frame(height:15).padding(.horizontal,7)
                            Text(String(format:"%g kHz",m.rate/1000)).monospacedDigit()
                            Text("8,192 FFT").foregroundStyle(p.soft).padding(.leading,7)
                        }
                    }.padding(.horizontal,16).frame(height:50).background(p.inset)
                    if active {
                        AnalyzerSurface(rate:m.rate,p:p,reduced:refresh.slow(reduced),mode:mode)
                            .id(m.deviceUID).id(m.route).id(m.rate).padding(14)
                    } else {
                        Text("No processed output").foregroundStyle(p.soft)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                    HStack(spacing:10) {
                        if active {
                            Image(systemName:"headphones").accessibilityHidden(true)
                            Text(headphone).bold()
                            let short=correction.hasPrefix(headphone+" · ") ? String(correction.dropFirst(headphone.count+3)):correction
                            Text(short).foregroundStyle(p.soft).help(correction)
                        }
                        Spacer()
                        Text(state).bold().foregroundStyle(active ? p.signal:p.soft).fixedSize()
                        if connected {
                            Divider().frame(height:16)
                            Text(m.device+" · "+assignment).help(m.device+" · "+assignment)
                        }
                    }.padding(.horizontal,18).frame(height:46).background(p.panel)
                }
            }
        }
        .lineLimit(1).truncationMode(.middle)
        .frame(minWidth:compact ? 346:720,maxWidth:.infinity,minHeight:compact ? 252:540,maxHeight:.infinity)
        .foregroundStyle(p.ink).background(compact ? p.panel:p.window)
        .preferredColorScheme(p.dark ? .dark:.light)
        .background(FloatingHost(compact:compact))
    }

    private func toggleSize(_ p:StudioPalette)->some View {
        Button(compact ? "Show analyzer":"Compact view"){compact.toggle()}
            .buttonStyle(StudioKey(p:p,small:true))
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
                window.setContentSize(next ? NSSize(width:380,height:260):NSSize(width:1030,height:690))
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
    let mode:AnalyzerMode
    func makeNSView(context:Context)->AnalyzerDisplay {AnalyzerDisplay()}
    func updateNSView(_ view:AnalyzerDisplay,context:Context){
        view.rate=rate
        view.palette=p
        view.mode=mode
        view.reduced=reduced
        view.needsDisplay=true
    }
    static func dismantleNSView(_ view:AnalyzerDisplay,coordinator:()){view.activate(false)}
}

// Each row represents one display observation. Missing snapshots stay blank.
// The trace can change its upper frequency when the editor opens or closes.
struct AnalyzerHistory {
    static let fps=60, count=6*fps, width=320
    private(set) var rows=[[Float]?](repeating:nil,count:count)
    private(set) var tick:Int?
    private var lookup=[Int]()
    private var sourceTop=0.0,displayTop=0.0
    private var sourceCount=0
    var top=20000.0

    func row(_ age:Int)->[Float]? {
        guard let tick, (0..<Self.count).contains(age) else {return nil}
        return rows[(tick+Self.count-age)%Self.count]
    }

    mutating func append(_ bins:[Float],top source:Double,now:Double) {
        guard bins.count>1,source>20 else {return}
        if source != sourceTop || top != displayTop || bins.count != sourceCount {
            sourceTop=source;displayTop=top;sourceCount=bins.count
            let factor=Double(bins.count-1)/log(source/10)
            lookup=(0..<Self.width).map {Int((log(frequency($0)/10)*factor).rounded())}
        }
        let t=Int((now*Double(Self.fps)).rounded())
        let shift=min(Self.count,max(0,t-(tick ?? t)))
        if shift>1 {
            // Hold the previous observation over one or two missed refreshes.
            // Real gaps (route changes, reduced motion, stalls) stay empty.
            let previous=shift<=3 ? row(0):nil
            for offset in 1..<shift {rows[(t-offset)%Self.count]=previous}
        }
        tick=t
        rows[t%Self.count]=lookup.map { j in
            bins.indices.contains(j) && bins[j].isFinite ? max(-100,min(0,bins[j])) : -100
        }
    }

    func frequency(_ bin:Int)->Double {
        20*pow(top/20,Double(bin)/Double(Self.width-1))
    }
}

final class AnalyzerDisplay:NSView {
    override var isFlipped:Bool {true}
    var palette=StudioPalette(dark:false)
    var rate=48000.0
    var reduced=false {
        didSet {
            guard oldValue != reduced else {return}
            waterfallTick=nil
            if active {SpectrumReader.shared.schedule()}
        }
    }
    private(set) var history=AnalyzerHistory()
    private var xy=[Float]()
    private var last:Double?
    private(set) var active=false
    private var peak="Waiting for output"
    private var phase="Unavailable"
    var mode=AnalyzerMode.split {didSet {if mode != oldValue {updateLabels()}}}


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
        xy=[];peaks=[];cursor=nil;correlation=nil;heat=nil
        heatTick=nil;waterfallTick=nil;waterfall=nil;slices.removeAll();lastLabel=nil
        peak="Waiting for output"
        phase="Unavailable"
        last=nil
        updateLabels()
    }

    private var correlation:Double?
    private var peaks:[Double]=[]
    private var cursor:(bin:Int,age:Int)?
    private var tracking:NSTrackingArea?
    private var heat:CGImage?
    private var heatTick:Int?
    private var pixels=[UInt32](repeating:0,count:AnalyzerHistory.count*AnalyzerHistory.width)
    private var slices=[Int:CGImage]()
    private var waterfall:CGImage?
    private var waterfallTick:Int?
    private var layerSize=CGSize.zero
    private var lastLabel:Double?
    private var pointsToDraw=[CGRect]()
    private var ramp:[UInt32]=[]
    private var rampDark:Bool?
    private var inspectorWidth:CGFloat {min(252,max(202,bounds.width*0.247))}
    private var chartWidth:CGFloat {bounds.width-inspectorWidth-14}
    private var plot:CGRect {CGRect(x:48,y:78,width:chartWidth-79,height:bounds.height-156)}
    private var timeRect:CGRect {
        var box=plot
        if mode == .split {box.origin.y+=box.height*0.47;box.size.height*=0.53}
        return box
    }
    private var readout:String {
        guard let cursor else {return peak}
        let hz=history.frequency(cursor.bin)
        let age=cursor.age
        let value=history.row(age).map {String(format:"%.1f dBFS",$0[cursor.bin])} ?? "Unavailable"
        return String(format:"%.0f Hz · %@ · %.1f s",hz,value,-Double(age)/Double(AnalyzerHistory.fps))
    }
    private func levelText(_ peak:Double)->String {
        peak>0 ? String(format:"%.1f",20*log10(peak)):"−∞"
    }
    private func updateLabels(){
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        let levels=peaks.count==2 ? ". Sample peaks, left "+levelText(peaks[0])+", right "+levelText(peaks[1])+" dBFS":""
        setAccessibilityLabel("Final stereo output. "+mode.title+", six seconds. "+readout+". Correlation "+phase+levels)
        setAccessibilityHelp("Use arrow keys to inspect frequency and time. Escape returns to the latest peak.")
        needsDisplay=true
    }
    func due(_ now:Double)->Bool {
        guard let last else {return true}
        return !reduced || now-last >= 0.95
    }
    func expire(_ now:Double){
        if let last,now-last>1.2 {clear()}
    }
    func consume(_ a:AnalyzerReading,_ points:[Float],_ bins:[Float],_ upper:Double,_ now:Double){
        last=now
        history.top=min(20000,rate*0.499)
        history.append(bins,top:upper,now:now)
        heat=nil
        // Meter the whole FFT window. Only thin the plotted point cloud.
        var left=0.0,right=0.0
        xy.removeAll(keepingCapacity:true)
        for i in stride(from:0,to:points.count-1,by:2) {
            left=max(left,abs(Double(points[i])))
            right=max(right,abs(Double(points[i+1])))
            if i%16==0 {xy.append(points[i]);xy.append(points[i+1])}
        }
        peaks=[left,right]
        peak=a.db > -100 ? String(format:"%.1f Hz · %.2f dBFS",a.hz,a.db):"Below −100 dBFS"
        correlation=a.correlation.isFinite ? a.correlation:nil
        phase=correlation.map{String(format:"%+.3f",$0)} ?? "Unavailable"
        if lastLabel.map({now-$0<0.2}) == true {
            needsDisplay=true
        } else {
            lastLabel=now
            updateLabels()
        }
    }

    override var acceptsFirstResponder:Bool {true}
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let tracking {removeTrackingArea(tracking)}
        let area=NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeInActiveApp,.mouseMoved,.mouseEnteredAndExited],owner:self)
        tracking=area
        addTrackingArea(area)
    }
    override func mouseDown(with event:NSEvent){
        window?.makeFirstResponder(self)
        mouseMoved(with:event)
    }
    override func mouseExited(with event:NSEvent){cursor=nil;updateLabels()}
    override func mouseMoved(with event:NSEvent){
        let point=convert(event.locationInWindow,from:nil)
        guard plot.contains(point) else {mouseExited(with:event);return}
        let x=(point.x-plot.minX)/plot.width
        let y=(point.y-timeRect.minY)/timeRect.height
        let age=mode == .waterfall ? (1-y)/0.73 : y
        inspect(Int((x*319).rounded()),y<0 ? cursor?.age ?? 0:Int((age*CGFloat(AnalyzerHistory.count-1)).rounded()))
    }
    func inspect(_ bin:Int,_ age:Int){
        cursor=(min(319,max(0,bin)),min(AnalyzerHistory.count-1,max(0,age)))
        updateLabels()
    }
    override func keyDown(with event:NSEvent){
        let (x,y)=cursor ?? (160,0)
        let step=mode == .waterfall ? -1:1
        switch event.keyCode {
        case 123:inspect(x-1,y)
        case 124:inspect(x+1,y)
        case 125:inspect(x,y+step)
        case 126:inspect(x,y-step)
        case 53:cursor=nil;updateLabels()
        default:super.keyDown(with:event)
        }
    }

    private func prepareRamp(){
        guard rampDark != palette.dark else {return}
        rampDark=palette.dark
        heat=nil;heatTick=nil;waterfallTick=nil;waterfall=nil;slices.removeAll()
        let stops:[Int]=palette.dark ?
            [0x191c1f,0x243240,0x355770,0x5089a1,0x80c3c6,0xc1ebd9,0xffb376]:
            [0xfafaf6,0xe0e8e9,0xafcad5,0x749eb2,0x39728b,0x17465b,0x102531]
        ramp=(0...255).map { i in
            let f=Double(i)*6/255,j=min(5,Int(f))
            var pixel:UInt32=0
            for shift in [16,8,0] {
                let a=(stops[j]>>shift)&255,b=(stops[j+1]>>shift)&255
                let component=UInt32(Double(a)+Double(b-a)*(f-Double(j)))
                pixel=(pixel<<8)|component
            }
            return ((pixel<<8)|255).bigEndian
        }
    }
    private func image(_ pixels:[UInt32],width:Int)->CGImage? {
        let data=pixels.withUnsafeBytes {Data($0)}
        guard let provider=CGDataProvider(data:data as CFData) else {return nil}
        return CGImage(width:width,height:pixels.count/width,bitsPerComponent:8,bitsPerPixel:32,
            bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
            provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }
    private func drawImage(_ image:CGImage?,_ box:CGRect){
        guard let ctx=NSGraphicsContext.current?.cgContext,let image else {return}
        ctx.saveGState()
        ctx.translateBy(x:box.minX,y:box.maxY)
        ctx.scaleBy(x:1,y:-1)
        ctx.interpolationQuality = .low
        ctx.draw(image,in:CGRect(origin:.zero,size:box.size))
        ctx.restoreGState()
    }
    private func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ color:Color,size:CGFloat=12,bold:Bool=false,align:CGFloat=0){
        let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:bold ? .semibold:.regular)
        let attributes:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:NSColor(color)]
        let extent=(text as NSString).size(withAttributes:attributes)
        (text as NSString).draw(at:CGPoint(x:x-extent.width*align,y:y-extent.height/2),withAttributes:attributes)
    }
    private func line(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat,_ color:Color,dashed:Bool=false){
        let path=NSBezierPath()
        if dashed {path.setLineDash([4,3],count:2,phase:0)}
        path.move(to:.init(x:x,y:y));path.line(to:.init(x:u,y:v))
        NSColor(color).setStroke();path.stroke()
    }
    private func dot(_ x:CGFloat,_ y:CGFloat){
        let circle=NSBezierPath(ovalIn:.init(x:x-4.5,y:y-4.5,width:9,height:9))
        NSColor(palette.hot).setFill();circle.fill()
        NSColor(palette.ink).setStroke();circle.lineWidth=1.5;circle.stroke()
    }
    private func trace(_ row:[Float],base:CGFloat,height:CGFloat,stroke:Color,fill:Color){
        let path=NSBezierPath()
        for (i,value) in row.enumerated(){
            let x=plot.minX+plot.width*CGFloat(i)/319
            let point=CGPoint(x:x,y:base-height*max(0,1+CGFloat(value)/90))
            if i==0 {path.move(to:point)} else {path.line(to:point)}
        }
        NSColor(stroke).setStroke();path.lineWidth=1.3;path.stroke()
        path.line(to:.init(x:plot.maxX,y:base));path.line(to:.init(x:plot.minX,y:base))
        path.close();NSColor(fill).setFill();path.fill()
    }

    override func draw(_ dirtyRect:NSRect){
        guard bounds.width>=600,bounds.height>=320 else {return}
        let p=palette
        for box in [CGRect(x:0,y:0,width:chartWidth,height:bounds.height),
                    CGRect(x:chartWidth+14,y:0,width:inspectorWidth,height:bounds.height)] {
            let card=NSBezierPath(roundedRect:box.insetBy(dx:0.5,dy:0.5),xRadius:13,yRadius:13)
            NSColor(p.panel).setFill();card.fill()
            NSColor(p.line).setStroke();card.stroke()
            line(box.minX,54,box.maxX,54,p.line)
        }
        let narrow=chartWidth<530
        label(mode.title,16,27,p.ink,size:narrow ? 15:18,bold:true)
        label(readout,chartWidth-16,27,p.accent,size:narrow ? 11:13,bold:true,align:1)
        NSColor(p.plot).setFill();plot.fill()
        let a=plot,b=timeRect
        let age=cursor?.age ?? 0
        let base=mode == .waterfall ? a.maxY-a.height*0.73*CGFloat(age)/CGFloat(AnalyzerHistory.count-1):b.minY-20
        let span=mode == .waterfall ? a.height*0.27:base-a.minY
        prepareRamp()
        if mode != .waterfall {
            if heat==nil {
                // Move already-colored rows and map only newly received bins.
                let tick=history.tick ?? 0
                let shift=min(AnalyzerHistory.count,max(0,tick-(heatTick ?? (tick-AnalyzerHistory.count))))
                if shift>0 && shift<AnalyzerHistory.count {
                    pixels.withUnsafeMutableBytes { raw in
                        let bytes=shift*AnalyzerHistory.width*MemoryLayout<UInt32>.stride
                        if let ptr=raw.baseAddress {memmove(ptr+bytes,ptr,raw.count-bytes)}
                    }
                }
                for j in 0..<max(1,shift) {
                    let start=j*AnalyzerHistory.width
                    if let row=history.row(j) {
                        for (i,db) in row.enumerated() {pixels[start+i]=ramp[max(0,Int((db+90)*255/90))]}
                    } else {
                        for i in 0..<AnalyzerHistory.width {pixels[start+i]=0}
                    }
                }
                heatTick=tick
                heat=image(pixels,width:AnalyzerHistory.width)
            }
            drawImage(heat,b)
            let bar=CGRect(x:chartWidth*0.3,y:bounds.height-27,width:chartWidth*0.4,height:8)
            drawImage(image(ramp,width:256),bar)
            label("−90",bar.minX-10,bar.midY,p.soft,align:1)
            label("0 dBFS",bar.maxX+10,bar.midY,p.soft)
        } else {
            label("History   ·   6 s",chartWidth/2,bounds.height-23,p.soft,align:0.5)
        }
        line(0,bounds.height-46,chartWidth,bounds.height-46,p.line)
        if mode == .split {
            for db in stride(from:0,through:60,by:20){
                let y=a.minY+span*CGFloat(db)/90
                label(String(-db),a.minX-9,y,p.soft,align:1)
                line(a.minX,y,a.maxX,y,p.grid)
            }
            label("dBFS",a.minX-8,base,p.soft,size:11,align:1)
        }
        for sec in stride(from:0,through:6,by:mode == .split ? 2:1){
            let f=CGFloat(sec)/6
            let y=mode == .waterfall ? a.maxY-a.height*0.73*f:b.minY+b.height*f
            label(sec==0 ? "Now":"−\(sec)s",a.minX-9,y,p.soft,align:1)
            line(a.minX,y,a.maxX,y,p.ink.opacity(p.contrast ? 0.3:0.12))
        }
        let ticks=narrow ? [20,100,500,2000,10000]:[20,50,100,200,500,1000,2000,5000,10000]
        for hz in ticks+[Int(history.top)] {
            let x=a.minX+a.width*log(Double(hz)/20)/log(history.top/20)
            let text=hz==Int(history.top) ? String(format:"%.0fk Hz",history.top/1000):hz>=1000 ? "\(hz/1000)k":"\(hz)"
            label(text,x,a.maxY+16,p.soft,size:11,align:0.5)
            line(x,a.minY,x,a.maxY,p.ink.opacity(p.contrast ? 0.3:0.12))
        }
        let blue=p.dark ? Color(red:0.56,green:0.74,blue:0.86):Color(red:0.30,green:0.47,blue:0.57)
        if mode == .waterfall {
            drawWaterfall(a,blue)
        }
        if mode != .spectrogram,let row=history.row(age) {
            let color=mode == .split ? blue:p.accent
            trace(row,base:base,height:span,stroke:color,fill:color.opacity(mode == .split ? 0.38:0.12))
        }
        if let cursor {
            let x=a.minX+a.width*CGFloat(cursor.bin)/319
            line(x,a.minY,x,a.maxY,p.accent,dashed:true)
            if mode != .waterfall {
                let y=b.minY+b.height*(CGFloat(age)+0.5)/CGFloat(AnalyzerHistory.count)
                line(a.minX,y,a.maxX,y,p.accent,dashed:true)
                dot(x,y)
            }
            if mode != .spectrogram,let row=history.row(age) {
                dot(x,base-span*max(0,1+CGFloat(row[cursor.bin])/90))
            }
        }
        drawInspector()
        if window?.firstResponder === self {
            NSColor(p.accent).setStroke();NSBezierPath(rect:a.insetBy(dx:-2,dy:-2)).stroke()
        }
    }

    // Rebuild one 1× backing image only when a new historical slice enters.
    // Between slices the entire stack scrolls, with the live trace drawn above.
    private func drawWaterfall(_ box:CGRect,_ blue:Color){
        guard let tick=history.tick else {return}
        let step=reduced ? AnalyzerHistory.fps:AnalyzerHistory.count/20
        let phase=reduced ? 0:tick%step
        let offset=box.height*0.73/CGFloat(AnalyzerHistory.count)
        let anchor=tick-phase
        if waterfallTick != anchor || layerSize != box.size {
            let w=min(1280,Int(box.width.rounded(.up)))
            let h=min(720,Int(box.height.rounded(.up)))
            let sliceHeight=Int((Double(h)*0.27).rounded(.up))
            func bitmap(_ height:Int)->CGContext? {
                CGContext(data:nil,width:w,height:height,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            }
            guard let context=bitmap(h) else {return}
            context.interpolationQuality = .none
            if layerSize != box.size {slices.removeAll()}
            slices=slices.filter{$0.key>tick-AnalyzerHistory.count}
            for age in stride(from:AnalyzerHistory.count-step,through:0,by:-step) {
                let key=anchor-age
                if slices[key]==nil,let row=history.row(phase+age),let slice=bitmap(sliceHeight) {
                    let path=CGMutablePath()
                    for (i,value) in row.enumerated() {
                        let point=CGPoint(x:CGFloat(i)*CGFloat(w)/319,y:CGFloat(sliceHeight)*max(0,1+CGFloat(value)/90))
                        if i==0 {path.move(to:point)} else {path.addLine(to:point)}
                    }
                    slice.setStrokeColor(NSColor(blue).withAlphaComponent(0.7).cgColor)
                    slice.addPath(path);slice.strokePath()
                    path.addLine(to:CGPoint(x:w,y:0));path.addLine(to:.zero)
                    path.closeSubpath()
                    slice.setFillColor(NSColor(palette.plot).withAlphaComponent(0.85).cgColor)
                    slice.addPath(path);slice.fillPath()
                    slices[key]=slice.makeImage()
                }
                if let slice=slices[key] {
                    let y=Int((Double(h)*0.73*Double(age)/Double(AnalyzerHistory.count)).rounded())
                    context.draw(slice,in:CGRect(x:0,y:y,width:w,height:sliceHeight))
                }
            }
            waterfall=context.makeImage()
            layerSize=box.size
            waterfallTick=anchor
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:box).addClip()
        drawImage(waterfall,box.offsetBy(dx:0,dy:-offset*CGFloat(phase)))
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawInspector(){
        let p=palette,x=chartWidth+30,end=bounds.width-16,mid=(x+end)/2
        let divider=bounds.height-193,cy=(divider+54)/2
        let radius=min((divider-54)/2-14,inspectorWidth/2-28)
        label("Stereo field",x,27,p.ink,size:16,bold:true)
        label(String(format:"%.0f ms",8192000/rate),end,27,p.soft,align:1)
        NSColor(p.grid).setStroke()
        for f in [1.0,2.0/3,1.0/3] {
            let r=radius*f
            NSBezierPath(ovalIn:CGRect(x:mid-r,y:cy-r,width:2*r,height:2*r)).stroke()
        }
        for j in 0...3 {
            let dx=radius*cos(Double(j) * .pi/4),dy=radius*sin(Double(j) * .pi/4)
            line(mid-dx,cy-dy,mid+dx,cy+dy,p.grid)
        }
        label("L",mid-radius*0.86,cy-radius*0.8,p.soft,align:0.5)
        label("R",mid+radius*0.86,cy-radius*0.8,p.soft,align:0.5)
        NSColor(p.signal.opacity(0.7)).setFill()
        pointsToDraw.removeAll(keepingCapacity:true)
        for i in stride(from:0,to:xy.count-1,by:2){
            let l=CGFloat(xy[i]),r=CGFloat(xy[i+1])
            guard l.isFinite && r.isFinite else {continue}
            pointsToDraw.append(CGRect(x:mid+(r-l)*radius/2-1,y:cy-(l+r)*radius/2-1,width:2,height:2))
        }
        NSGraphicsContext.current?.cgContext.fill(pointsToDraw)
        line(x,divider,end,divider,p.line)
        label("Correlation",x,divider+23,p.ink,bold:true)
        label(phase,end,divider+23,p.signal,size:14,bold:true,align:1)
        let y=divider+45
        NSColor(p.grid).setFill()
        CGRect(x:x,y:y,width:end-x,height:6).fill()
        if let correlation {
            let marker=mid+correlation*(end-mid)
            NSColor(p.signal).setFill()
            CGRect(x:min(marker,mid),y:y,width:abs(marker-mid),height:6).fill()
            NSColor(p.ink).setFill();CGRect(x:marker-1,y:y-4,width:3,height:14).fill()
        }
        label("−1",x,y+20,p.soft);label("0",mid,y+20,p.soft,align:0.5);label("+1",end,y+20,p.soft,align:1)
        line(x,y+39,end,y+39,p.line)
        label("Sample peak",x,y+59,p.ink,bold:true)
        label("dBFS",end,y+59,p.soft,align:1)
        for channel in 0...1 {
            let row=y+84+CGFloat(channel)*24
            let value=peaks.isEmpty ? 0:peaks[channel]
            label(channel==0 ? "L":"R",x,row,p.soft)
            label(peaks.isEmpty ? "—":levelText(value),end,row,p.ink,bold:true,align:1)
            let n=Int((end-x-64)/6)
            for j in 0..<n {
                let on=value>0 && 1+20*log10(value)/60>=Double(j+1)/Double(n)
                NSColor(on ? p.signal:p.grid).setFill()
                CGRect(x:x+18+CGFloat(j)*6,y:row-6,width:4,height:12).fill()
            }
        }
    }
}
