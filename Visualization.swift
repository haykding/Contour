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
            enableSpectrum(enabled ? 1:0)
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
            shape.fillColor=NSColor.systemTeal.withAlphaComponent(0.18).cgColor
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
            let n=bins.count
            guard readSpectrum(&bins,Int32(n),rate,top) != 0 else {return}
            drawBins()
        }
        func drawBins(){
            let path=CGMutablePath()
            path.move(to:CGPoint(x:0,y:bounds.height+2))
            for i in bins.indices {
                levels[i]=max(bins[i],levels[i]-1.5)
                let height=CGFloat(min(1,max(0,-levels[i]/90)))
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
        var lines=[String(format:"%.1f Hz   %+.1f dB",hz,scale.db(p.y))]
        if hz<=m.maxHz && m.showSum {
            let (l,r)=m.eqAt(hz)
            lines.append(abs(l-r)<0.005 ? String(format:"EQ  %+.2f dB",l):String(format:"L %+.1f  R %+.1f dB",l,r))
        }
        let samples=m.samples
        if let first=samples.first,let last=samples.last,hz>=first.0,hz<=last.0,r.height>=130 {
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
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium),.foregroundColor:NSColor.white]
        let size=text.size(withAttributes:attrs)
        let w=size.width+18,h=size.height+12
        let left=p.x+w+12<r.maxX ? p.x+12:p.x-w-12
        let box=CGRect(x:max(r.minX,left),y:max(r.minY,min(p.y-h-9,r.maxY-h)),width:w,height:h)
        NSColor(white:0.045,alpha:0.94).setFill()
        NSBezierPath(roundedRect:box,xRadius:6,yRadius:6).fill()
        text.draw(in:box.insetBy(dx:9,dy:6),withAttributes:attrs)
    }
}

struct PlotTools:View {
    @ObservedObject var m:Model
    var body:some View {
        HStack(spacing:9){
            Toggle("Spectrum",isOn:$m.showSpectrum).toggleStyle(.checkbox)
                .help("Live EQ output level from −90 to 0 dBFS on the right axis")
            if m.showSpectrum {
                Text(m.live ? "dBFS":"Requires Live EQ").foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("All filters"){m.solo(nil)}
                ForEach(Array(m.profile.bands.enumerated()),id:\.element.id){i,b in
                    Button("\(i+1) · \(Int(b.hz.rounded())) Hz · \(kinds[b.kind])"){m.solo(b.id)}
                        .disabled(!b.enabled)
                }
            } label:{Text(m.soloIndex.map{"Solo \($0+1)"} ?? "Solo filter")}
                .frame(width:108)
                .disabled(m.profile.bands.isEmpty)
            if m.soloID != nil {
                Button("End solo"){m.solo(nil)}.foregroundStyle(.orange)
            }
            Divider().frame(height:16)
            Picker("Y scale",selection:$m.zoom) {
                Text("Auto").tag(0)
                ForEach([3,6,12,18,24,36,48],id:\.self){v in Text("±\(v) dB").tag(v)}
            }.frame(width:144)
            Button(action:m.toggleExpanded){
                Image(systemName:m.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")
            }.help(m.expanded ? "Exit full-screen graph":"Full-screen graph")
                .accessibilityLabel(m.expanded ? "Exit full-screen graph":"Full-screen graph")
        }.font(.callout).padding(.horizontal,18).frame(height:25)
    }
}
