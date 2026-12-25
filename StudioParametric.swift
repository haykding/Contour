import SwiftUI
import AppKit

private let filterShapes = ["Bell", "Notch", "Low shelf", "High shelf"]

extension Model {
    fileprivate func selectFilter(_ b: Band) {
        if soloID != nil && soloID != b.id { solo(b.enabled ? b.id : nil) }
        if selected != b.id || selectedTone != nil { selected = b.id }
    }

    fileprivate func filterBinding(_ band: Band) -> Binding<Band> {
        let slot = key(usingB)
        return Binding(get: { self.profile.bands.first { $0.id == band.id } ?? band }, set: { next in
            guard self.key(self.usingB) == slot, !self.listening, self.audition == nil,
                  let i = self.profile.bands.firstIndex(where: { $0.id == next.id }) else { return }
            if self.soloID == next.id && !next.enabled { self.solo(nil) }
            self.selectFilter(next)
            if self.profile.bands[i] != next { self.profile.bands[i] = next }
        })
    }
}

struct StudioParametric: View {
    @ObservedObject var m: Model
    let p: StudioPalette
    private var bands: [Band] { m.profile.bands }
    private var selected: Int? { bands.firstIndex { $0.id == m.selected } ?? bands.indices.first }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 1150
            HStack(spacing: wide ? 18 : 12) {
                VStack(spacing: 8) {
                    header
                    legend
                    FilterCanvas(m:m,p:p,dial:false)
                        .frame(height:max(115,geo.size.height * 0.43))
                        .background(p.plot,in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line).allowsHitTesting(false))
                    table
                }.padding(wide ? 18 : 10).studioPanel(p)
                ScrollView {
                    if let i = selected {
                        inspector(i,bands[i],wide).id(bands[i].id)
                    } else {
                        Text("Add a band to start editing.").foregroundStyle(p.soft).padding()
                    }
                }.frame(width:wide ? min(365,geo.size.width*0.26) : 246).studioPanel(p)
            }.disabled(m.listening || m.audition != nil)
        }
        .onChange(of: bands.map(\.id),initial:true) { _,ids in
            if !ids.contains(where: { $0 == m.selected }) { m.selected = ids.first }
        }
    }

    private var header: some View {
        HStack(spacing:6) {
            Text("Parametric EQ").font(.system(size:19,weight:.bold))
            Spacer()
            Button {m.travel(redo:false)} label:{Image(systemName:"arrow.uturn.backward")}
                .disabled(m.history.past.isEmpty).accessibilityLabel("Undo")
            Button {m.travel(redo:true)} label:{Image(systemName:"arrow.uturn.forward")}
                .disabled(m.history.future.isEmpty).accessibilityLabel("Redo")
            Menu {
                Button("Zero gains") {
                    m.edit("Zero gains") {
                        var all = bands
                        for i in all.indices { all[i].gain = 0 }
                        m.profile.bands = all
                    }
                }
                Toggle("Bandwidth in octaves",isOn:$m.octaves)
            } label:{Image(systemName:"ellipsis.circle")}.fixedSize().accessibilityLabel("Filter options")
            Button {m.solo(nil);m.add()} label:{Label("Add band",systemImage:"plus")}
                .buttonStyle(StudioKey(p:p,active:true,small:true)).disabled(bands.count >= 32)
        }.buttonStyle(StudioKey(p:p,small:true))
    }

    private var legend: some View {
        HStack(spacing:7) {
            Capsule().fill(p.accent).frame(width:15,height:3)
            Text(m.soloID != nil ? "Solo" : m.splitOutput ? "L solid · R dotted" : "Combined")
            Capsule().fill(p.measuredBlue).frame(width:15,height:3)
            Text("Selected filter")
            Spacer()
            if !m.live || m.bypassed {Text("Inactive")}
            Text("\(bands.filter(\.enabled).count)/\(bands.count) on · Auto scale (dB)").monospacedDigit()
        }.font(.caption).foregroundStyle(p.soft)
    }

    private var table: some View {
        VStack(spacing:0) {
            HStack(spacing:5) {
                Text("On").frame(width:24)
                Text("#").frame(width:23)
                Text("Shape").frame(width:76,alignment:.leading)
                Text("Hz").frame(maxWidth:.infinity)
                Text("Gain · dB").frame(maxWidth:.infinity)
                Button(m.octaves ? "Octaves ⇄":"Q ⇄"){m.octaves.toggle()}.buttonStyle(.plain).frame(maxWidth:.infinity)
                Text("Channel").frame(width:56)
                Text("Solo").frame(width:32)
            }.font(.caption.weight(.medium)).foregroundStyle(p.soft).padding(.horizontal,6).padding(.trailing, NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for:.regular,scrollerStyle:.legacy):0).frame(height:25).background(p.inset)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(Array(bands.enumerated()),id:\.element.id) { i,b in
                            row(i,b).id(b.id)
                        }
                    }
                }.onChange(of:m.selected,initial:true) { _,id in
                    if let id {reader.scrollTo(id)}
                }
            }
        }
    }

    private func width(_ b:Band) -> Double {m.octaves ? 2*asinh(0.5/b.q)/log(2) : b.q}

    private func row(_ i:Int,_ b:Band) -> some View {
        let active = m.selected == b.id
        let fmt = EQNumberFormat()
        return HStack(spacing:5) {
            Toggle("Enable filter \(i+1)",isOn:m.filterBinding(b).enabled).labelsHidden().toggleStyle(.checkbox).frame(width:24)
            Button {m.selectFilter(b)} label:{
                HStack(spacing:5) {
                    Text("\(i+1)").frame(width:23)
                    Text(filterShapes[b.kind]).frame(width:76,alignment:.leading)
                    Text(fmt.format(b.hz)).frame(maxWidth:.infinity)
                    Text(b.kind == 1 ? "—":fmt.format(b.gain)).frame(maxWidth:.infinity)
                    Text(fmt.format(width(b))).frame(maxWidth:.infinity)
                    Text(channels[b.channel]).frame(width:56)
                }.monospacedDigit().frame(height:35).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
            Button {m.solo(m.soloID == b.id ? nil : b.id)} label:{
                Text("S").fontWeight(.bold).foregroundStyle(m.soloID == b.id ? p.reverse:p.soft)
                    .frame(width:24,height:22).background(m.soloID == b.id ? p.ink:p.inset,in:RoundedRectangle(cornerRadius:5))
            }.buttonStyle(.plain).disabled(!b.enabled).frame(width:32)
                .accessibilityLabel("Solo filter \(i+1)").accessibilityValue(m.soloID == b.id ? "On":"Off")
        }.font(.system(size:12)).padding(.horizontal,6).background(active ? p.selected:p.panel)
            .overlay(alignment:.leading){if active {p.hot.frame(width:3)}}
            .overlay(alignment:.bottom){p.line.frame(height:1)}
            .contextMenu {
                Button("Move up"){move(b,-1)}.disabled(i == 0)
                Button("Move down"){move(b,1)}.disabled(i+1 == bands.count)
                Button("Reset gain"){m.filterBinding(b).gain.wrappedValue = 0}.disabled(b.kind == 1)
                actions(b)
            }
    }

    private func move(_ b:Band,_ step:Int) {
        guard let i=bands.firstIndex(where:{$0.id == b.id}),bands.indices.contains(i+step) else {return}
        m.edit("Move filter"){m.profile.bands.swapAt(i,i+step);m.selectFilter(b)}
    }
    @ViewBuilder private func actions(_ b:Band) -> some View {
        Button("Duplicate"){
            guard let i=bands.firstIndex(where:{$0.id == b.id}),bands.count<32 else{return}
            var copy=bands[i];copy.id=UUID()
            m.edit("Duplicate filter"){m.profile.bands.insert(copy,at:i+1);m.selectFilter(copy)}
        }.disabled(bands.count>=32)
        Button("Remove",role:.destructive){
            guard let i=bands.firstIndex(where:{$0.id == b.id}) else{return}
            m.edit("Remove filter"){
                m.profile.bands.remove(at:i)
                if m.selected == b.id {m.selected=bands.isEmpty ? nil:bands[min(i,bands.count-1)].id}
            }
        }
    }

    private func inspector(_ i:Int,_ b:Band,_ wide:Bool) -> some View {
        let binding=m.filterBinding(b)
        let q=Binding<Double>(get:{width(binding.wrappedValue)},set:{v in
            binding.q.wrappedValue=m.octaves ? min(30,max(0.1,0.5/sinh(v*log(2)/2))) : v
        })
        return VStack(spacing:wide ? 11:6) {
            HStack {
                Text(String(format:"Band %02d",i+1)).font(.system(size:wide ? 21:17,weight:.bold))
                Spacer()
                Toggle("Enabled",isOn:binding.enabled).toggleStyle(StudioSwitch(p:p))
            }
            FilterCanvas(m:m,p:p,dial:true).frame(height:wide ? 135:87).disabled(b.kind == 1).opacity(b.kind == 1 ? 0.4:1)
            Text(b.kind == 1 ? "Notch":String(format:"%+.2f dB",b.gain)).font(.title3.bold()).monospacedDigit()
            Divider()
            Grid(alignment:.leading,horizontalSpacing:5,verticalSpacing:wide ? 10:5) {
                GridRow {
                    Text("Filter shape")
                    Picker("Filter \(i+1) shape",selection:binding.kind) {
                        ForEach(0..<4) {j in Text(filterShapes[j]).tag(j)}
                    }.labelsHidden().frame(maxWidth:.infinity,alignment:.trailing)
                }
                GridRow {
                    Text("Frequency · Hz")
                    NumberBox(value:binding.hz,limits:10...m.maxHz,step:1,label:"Filter \(i+1) frequency in Hz",defaultValue:1000,owner:m)
                }
                GridRow {
                    Text("Gain · dB")
                    NumberBox(value:binding.gain,limits:-24...24,step:0.1,label:"Filter \(i+1) gain in dB",owner:m).disabled(b.kind==1)
                }
                GridRow {
                    Button(m.octaves ? "Octaves ⇄":"Q factor ⇄"){m.octaves.toggle()}.buttonStyle(.plain)
                    NumberBox(value:q,limits:m.octaves ? 0.05...5:0.1...30,step:0.01,label:"Filter \(i+1) "+(m.octaves ? "width in octaves":"Q factor"),defaultValue:m.octaves ? 2*asinh(0.5/1.414)/log(2):1.414,owner:m)
                }
                GridRow {
                    Text("Channel")
                    Picker("Filter \(i+1) channel",selection:binding.channel) {
                        ForEach(0..<3){j in Text(channels[j]).tag(j)}
                    }.labelsHidden().frame(maxWidth:.infinity,alignment:.trailing)
                }
            }.font(.system(size:12))
            Divider()
            HStack { actions(b) }.buttonStyle(StudioKey(p:p,small:true))
            Text("Drag a point for frequency and gain. Shift locks frequency. Option adjusts Q. Esc cancels.")
                .font(.caption).lineLimit(nil).fixedSize(horizontal:false,vertical:true).foregroundStyle(p.soft)
        }.padding(wide ? 17:11)
    }
}

private struct FilterCanvas: NSViewRepresentable {
    @ObservedObject var m:Model
    let p:StudioPalette
    let dial:Bool
    @Environment(\.isEnabled) var enabled
    func makeNSView(context:Context)->ParametricSurface {ParametricSurface()}
    func updateNSView(_ v:ParametricSurface,context:Context) {
        v.m=m;v.p=p;v.dial=dial;v.enabled=enabled
        v.focusRingType = .exterior
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(dial ? .slider:.image)
        v.setAccessibilityLabel(dial ? "Selected filter gain in dB":"Parametric EQ response. Use filter rows to select and edit.")
        v.setAccessibilityEnabled(enabled)
        v.setAccessibilityValue(dial ? m.profile.bands.first(where:{$0.id==m.selected})?.gain:nil)
        v.needsDisplay=true
    }
}

final class ParametricSurface: NSView {
    weak var m: Model?
    var p=StudioPalette(dark:false)
    var dial=false, enabled=true
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {enabled}
    override var focusRingMaskBounds: NSRect {
        guard dial else {return bounds.insetBy(dx:2,dy:2)}
        let size=min(bounds.width,bounds.height)*0.82
        return CGRect(x:bounds.midX-size/2,y:bounds.midY-size/2,width:size,height:size)
    }
    override func drawFocusRingMask() {
        if dial {NSBezierPath(ovalIn:focusRingMaskBounds).fill()}
        else {NSBezierPath(roundedRect:focusRingMaskBounds,xRadius:6,yRadius:6).fill()}
    }
    private var selected: Band? {m?.profile.bands.first { $0.id == m?.selected }}
    private var plot:CGRect {CGRect(x:39,y:16,width:max(1,bounds.width-66),height:max(1,bounds.height-43))}
    private var top:Double {
        if let drag,owns {return exp(drag.span)*drag.minHz}
        return min(m?.maxHz ?? 20000,max(20000,m?.profile.bands.map(\.hz).max() ?? 0))
    }
    private var low:Double {
        if let drag,owns {return drag.minHz}
        return (m?.profile.bands.contains{$0.hz<20} ?? false) ? 10:20
    }
    private var drag:(band:Band,origin:CGPoint,flags:NSEvent.ModifierFlags,key:EditKey,span:Double,minHz:Double,size:CGSize)?
    private func x(_ f:Double,_ lo:Double,_ span:Double)->CGFloat {plot.minX+log(f/lo)/span*plot.width}
    private(set) var axis=DBAxis(low:0,high:0)
    private func y(_ db:Double)->CGFloat {plot.minY+axis.position(db)*plot.height}
    func point(_ b:Band)->CGPoint {
        CGPoint(x:x(min(top,max(low,b.hz)),low,log(top/low)),y:y(b.kind==1 ? 0:b.gain))
    }
    private var owns:Bool {
        guard let drag,let m else{return false}
        return m.transaction?.name=="Adjust filter" && m.dragging==drag.band.id && drag.key==m.key(m.usingB)
    }
    private func end(_ cancel:Bool) {
        defer {drag=nil;needsDisplay=true}
        guard owns,let m else{return}
        m.dragging=nil
        if cancel {m.cancelEdit()} else {m.finishEdit()}
    }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        NotificationCenter.default.removeObserver(self,name:NSWindow.didResignKeyNotification,object:window)
        if let newWindow {
            NotificationCenter.default.addObserver(self,selector:#selector(lost),name:NSWindow.didResignKeyNotification,object:newWindow)
        } else {end(true)}
        super.viewWillMove(toWindow:newWindow)
    }
    @objc private func lost(){end(true)}
    override func cancelOperation(_ sender:Any?){end(true)}
    override func mouseDown(with event:NSEvent) {
        guard enabled,let m,!m.listening else{return}
        window?.makeFirstResponder(self)
        let pt=convert(event.locationInWindow,from:nil)
        let b:Band
        if dial {
            guard let s=selected,s.kind != 1 else{return}
            b=s
        } else {
            func distance(_ b:Band)->Double {let a=point(b);return hypot(a.x-pt.x,a.y-pt.y)}
            let hits=m.profile.bands.filter{distance($0)<15}.sorted{distance($0)<distance($1)}
            guard let nearest=hits.first else{return}
            let same=hits.filter{abs(distance($0)-distance(nearest))<0.5}
            if event.clickCount == 1,let current=same.firstIndex(where:{$0.id==m.selected}),same.count>1 {
                b=same[(current+1)%same.count]
            } else {b=same.first(where:{$0.id==m.selected}) ?? nearest}
        }
        m.selectFilter(b)
        if event.clickCount == 2 {
            if b.kind != 1 {m.filterBinding(b).gain.wrappedValue=0}
            return
        }
        guard m.transaction == nil else{return}
        m.beginEdit("Adjust filter");m.dragging=b.id
        drag=(b,pt,event.modifierFlags,m.key(m.usingB),log(top/low),low,bounds.size)
    }
    override func mouseDragged(with event:NSEvent) {
        guard owns,let m,let d=drag else{return}
        guard enabled,d.size==bounds.size,m.selected==d.band.id else {end(true);return}
        var b=d.band
        let pt=convert(event.locationInWindow,from:nil)
        let dy=d.origin.y-pt.y
        if !dial && d.flags.contains(.option) {
            b.q=min(30,max(0.1,(b.q*pow(2,dy/48)*1000).rounded()/1000))
        } else {
            if !dial && !d.flags.contains(.shift) && pt.x != d.origin.x {
                b.hz=min(top,max(low,(b.hz*exp((pt.x-d.origin.x)*d.span/plot.width)*10).rounded()/10))
            }
            if b.kind != 1 {
                let delta=dial ? dy/15:dy*(axis.upper-axis.lower)/plot.height
                let unit=dial && d.flags.contains(.shift) ? 100.0:10.0
                b.gain=min(24,max(-24,b.gain+(delta*10).rounded()/unit))
            }
        }
        m.filterBinding(b).wrappedValue=b
    }
    override func mouseUp(with event:NSEvent){end(false)}
    private func step(_ n:Double)->Bool {
        guard let m,let b=selected,enabled,dial,b.kind != 1 else{return false}
        m.filterBinding(b).gain.wrappedValue=min(24,max(-24,b.gain+n));return true
    }
    override func accessibilityPerformIncrement()->Bool {step(0.1)}
    override func accessibilityPerformDecrement()->Bool {step(-0.1)}
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 && owns {end(true);return}
        if !dial,enabled,let m,let b=selected,let i=m.profile.bands.firstIndex(where:{$0.id==b.id}) {
            if event.keyCode==123 || event.keyCode==124 {
                let j=i+(event.keyCode==124 ? 1:-1)
                if m.profile.bands.indices.contains(j) {m.selectFilter(m.profile.bands[j])}
                return
            }
            if event.keyCode==125 || event.keyCode==126,b.kind != 1 {
                let n=(event.keyCode==126 ? 1.0:-1.0)*(event.modifierFlags.contains(.shift) ? 0.01:0.1)
                m.filterBinding(b).gain.wrappedValue=min(24,max(-24,b.gain+n))
                return
            }
        }
        if [123,124,125,126].contains(event.keyCode),step(([124,126].contains(event.keyCode) ? 1.0:-1.0)*(event.modifierFlags.contains(.shift) ? 0.01:0.1)){return}
        super.keyDown(with:event)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let m,let c=NSGraphicsContext.current?.cgContext else{return}
        c.saveGState();defer{c.restoreGState()}
        func label(_ s:String,_ a:CGPoint,_ ink:Color,_ size:CGFloat=11) {
            let t=NSAttributedString(string:s,attributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium),.foregroundColor:NSColor(ink)])
            t.draw(at:CGPoint(x:a.x-t.size().width/2,y:a.y-t.size().height/2))
        }
        if dial {
            let scale=min(bounds.width/140,bounds.height/132)
            guard scale>0 else{return}
            c.translateBy(x:bounds.midX,y:bounds.midY+scale*3);c.scaleBy(x:scale,y:scale)
            c.draw(StudioRotary.Control.plate(p),in:CGRect(x:-70,y:-69,width:140,height:132))
            let angle=(selected?.gain ?? 0)/24*Double.pi*0.76
            c.setStrokeColor(NSColor(p.hot).cgColor);c.setLineWidth(3.5);c.setLineCap(.round)
            if angle != 0 {
                c.addArc(center:.zero,radius:52,startAngle:-Double.pi/2,endAngle:angle-Double.pi/2,clockwise:angle<0);c.strokePath()
            }
            label("−24",CGPoint(x:-47,y:52),p.soft);label("+24",CGPoint(x:47,y:52),p.soft)
            c.rotate(by:angle)
            c.move(to:CGPoint(x:0,y:-21));c.addLine(to:CGPoint(x:0,y:-34));c.strokePath()
            return
        }
        let lo=low,hi=top,span=log(hi/lo),r=plot
        func line(_ a:CGPoint,_ b:CGPoint,_ color:Color,_ weight:CGFloat=0.75) {
            c.setLineWidth(weight);c.setStrokeColor(NSColor(color).cgColor)
            c.move(to:a);c.addLine(to:b);c.strokePath()
        }
        let frequencies=m.frequencies
        var left=Array(repeating:0.0,count:frequencies.count),right=left
        for (i,b) in m.profile.bands.enumerated() {
            guard let values=m.shapes[i],values.count==left.count else{continue}
            for j in left.indices {
                if b.channel != 2 {left[j]+=values[j]}
                if b.channel != 1 {right[j]+=values[j]}
            }
        }
        if !owns {
            var minDB=0.0,maxDB=0.0
            func include(_ db:Double) {
                if db.isFinite {minDB=min(minDB,db);maxDB=max(maxDB,db)}
            }
            for j in frequencies.indices where frequencies[j]>=lo && frequencies[j]<=hi {
                include(left[j]);include(right[j])
            }
            for (i,b) in m.profile.bands.enumerated() {
                if b.kind != 1 {include(b.gain)}
                if b.id==m.selected,let values=m.shapes[i] {
                    for j in values.indices where frequencies.indices.contains(j) && frequencies[j]>=lo && frequencies[j]<=hi {include(values[j])}
                }
            }
            axis=DBAxis(low:minDB,high:maxDB)
        }
        for tick in axis.ticks {
            let db=tick*axis.step
            let h=y(Double(db))
            line(CGPoint(x:r.minX,y:h),CGPoint(x:r.maxX,y:h),db==0 ? p.soft:p.grid,db==0 ? 1.3:0.75)
            if r.height>=135 || tick%2==0 {label(db>0 ? "+\(db)":"\(db)",CGPoint(x:20,y:h),p.soft)}
        }
        for base in [10,100,1000,10000] {
            for n in 1...9 {
                let f=base*n
                guard Double(f)>=lo,Double(f)<=hi else{continue}
                let pos=x(Double(f),lo,span)
                line(CGPoint(x:pos,y:r.minY),CGPoint(x:pos,y:r.maxY),p.grid)
                if [1,2,5].contains(n) {label(f<1000 ? "\(f)":"\(f/1000)k",CGPoint(x:pos,y:r.maxY+14),p.soft)}
            }
        }
        c.saveGState();c.clip(to:r)
        func trace(_ values:[Double],_ color:Color,_ dash:[CGFloat],_ width:CGFloat) {
            c.setLineDash(phase:0,lengths:dash);c.setLineWidth(width);c.setStrokeColor(NSColor(color).cgColor)
            var first=true
            for (f,gain) in zip(frequencies,values) where f>0 && gain.isFinite {
                let pt=CGPoint(x:x(f,lo,span),y:y(gain))
                if first {c.move(to:pt);first=false}else{c.addLine(to:pt)}
            }
            c.strokePath()
        }
        trace(left,p.accent,[],2.5)
        if m.splitOutput {trace(right,p.signal,[2,3],2)}
        if let i=m.profile.bands.firstIndex(where:{$0.id==m.selected}),let shape=m.shapes[i] {trace(shape,p.measuredBlue,[6,4],1.8)}
        c.restoreGState()
        func handle(_ i:Int,_ b:Band) {
            let a=point(b),active=m.selected==b.id
            let box=CGRect(x:a.x-10,y:a.y-10,width:20,height:20)
            if active {c.setFillColor(NSColor(p.hot).withAlphaComponent(0.28).cgColor);c.fillEllipse(in:box.insetBy(dx:-6,dy:-6))}
            c.setFillColor(NSColor(active ? p.accent:p.plot).cgColor);c.fillEllipse(in:box)
            c.setStrokeColor(NSColor(b.enabled ? p.accent:p.soft).cgColor);c.setLineWidth(2);c.strokeEllipse(in:box)
            label("\(i+1)",a,active ? p.reverse:p.ink)
        }
        for (i,b) in m.profile.bands.enumerated() where b.id != m.selected {handle(i,b)}
        if let b=selected,let i=m.profile.bands.firstIndex(where:{$0.id==b.id}) {
            handle(i,b)
            if owns {
                let a=point(b),fmt=EQNumberFormat()
                let text="\(fmt.format(b.hz)) Hz   \(b.kind==1 ? "Notch":fmt.format(b.gain)+" dB")   Q \(fmt.format(b.q))"
                let center=CGPoint(x:min(r.maxX-135,max(r.minX+135,a.x)),y:a.y<r.midY ? a.y+32:a.y-32)
                c.setFillColor(NSColor(p.ink).cgColor);c.fill(CGRect(x:center.x-133,y:center.y-12,width:266,height:24))
                label(text,center,p.reverse)
            }
        }
    }
}
