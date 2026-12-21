import SwiftUI
// Explicit property wrapper for Command Line Tools SDKs without SwiftUIMacros.
private typealias LocalState<Value> = SwiftUI.State<Value>

private let traceColors:[Color]=[.white,.cyan,.orange,.pink,.green,.blue,.red,.indigo,.teal,.brown,.gray,.purple,.mint]
enum CalPage:String,CaseIterable {case sources="Sources",fit="Correction",design="Target designer",report="Deviation"}
private struct PlotArea {
    let width,height:CGFloat
    func x(_ hz:Double)->CGFloat {38+(width-56)*log10(hz/20)/3}
    func y(_ db:Double)->CGFloat {12+(height-39)*(20-db)/50}
    func anchor(_ p:CGPoint)->Anchor {
        Anchor(hz:min(20000,max(20,(20*pow(1000,(p.x-38)/(width-56))).rounded())),
               db:min(20,max(-30,((20-(p.y-12)*50/(height-39))*10).rounded()/10)))
    }
}
private struct CalibrationPlot:View {
    let sources:[SourceCurve]
    let visible:Set<String>
    let target:[Double]
    let preview:CalibrationPreview?
    let design:Bool
    @Binding var points:[Anchor]
    @Binding var selected:Int
    let checkpoint:()->Void
    @LocalState<Int?> private var dragging=nil
    @LocalState<CGPoint?> private var hover=nil
    var body:some View {
        GeometryReader { geo in
            let area=PlotArea(width:geo.size.width,height:geo.size.height)
            Canvas { ctx,size in
                let hz=CalibrationGrid.hz
                func rule(_ a:CGPoint,_ b:CGPoint,_ opacity:Double) {
                    var p=Path();p.move(to:a);p.addLine(to:b)
                    ctx.stroke(p,with:.color(.white.opacity(opacity)),lineWidth:0.7)
                }
                func label(_ text:String,_ x:Double,_ y:Double) {
                    ctx.draw(Text(text).font(.system(size:10)).foregroundColor(.secondary),at:CGPoint(x:x,y:y))
                }
                for d in stride(from:-30,through:20,by:5) {
                    let y=area.y(Double(d))
                    rule(CGPoint(x:38,y:y),CGPoint(x:area.x(20000),y:y),d==0 ? 0.42:0.12)
                    if d%10==0 {label("\(d)",17,y)}
                }
                for decade in [10,100,1000,10000] {
                    for n in 1...9 {
                        let f=n*decade
                        if f<20 || f>20000 {continue}
                        let x=area.x(Double(f))
                        rule(CGPoint(x:x,y:12),CGPoint(x:x,y:area.y(-30)),n==1 ? 0.26:0.1)
                        if [1,2,5].contains(n){label(f<1000 ? "\(f)":"\(f/1000)k",x,size.height-10)}
                    }
                }
                func line(_ data:[Double],_ color:Color,_ thickness:Double=1.6,_ dashed:Bool=false){
                    var path=Path()
                    for i in data.indices {
                        let p=CGPoint(x:area.x(hz[i]),y:area.y(data[i]))
                        if i==0 {path.move(to:p)} else {path.addLine(to:p)}
                    }
                    ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:thickness,dash:dashed ? [5,4]:[]))
                }
                for (i,s) in sources.enumerated().reversed() where i==0 || visible.contains(s.id) {
                    line(s.raw,traceColors[i%traceColors.count].opacity(i==0 ? 0.85:0.72))
                }
                if let preview {
                    if preview.plan.baseline != sources[0].raw {line(preview.plan.baseline,.blue,2,true)}
                    line(preview.predicted,.yellow,1.8)
                    for i in hz.indices where preview.plan.protected[i] {
                        let x=area.x(hz[i])
                        rule(CGPoint(x:x,y:12),CGPoint(x:x,y:18),0.8)
                    }
                }
                line(target,GraphCurve.target.color,2,!design)
                if design {
                    for (i,p) in points.enumerated(){
                        let rect=CGRect(x:area.x(p.hz)-5,y:area.y(p.db)-5,width:10,height:10)
                        ctx.fill(Path(ellipseIn:rect),with:.color(i==selected ? .white:mint))
                        ctx.stroke(Path(ellipseIn:rect),with:.color(.black),lineWidth:1)
                    }
                }
                if let hover {
                    let f=area.anchor(hover).hz
                    let i=min(hz.count-1,max(0,Int((log(f/20)/log(1.01)).rounded())))
                    rule(CGPoint(x:area.x(hz[i]),y:12),CGPoint(x:area.x(hz[i]),y:area.y(-30)),0.55)
                    var info=String(format:"%.0f Hz   Measured %+.1f   Target %+.1f dB",hz[i],sources[0].raw[i],target[i])
                    if let preview,preview.predicted.indices.contains(i) {
                        info+=String(format:"   Fit %+.1f dB   Strength %.0f%%",preview.predicted[i],100*preview.plan.scale[i])
                        if preview.plan.protected[i] {info+="   Dip protected"}
                    }
                    ctx.draw(Text(info).font(.system(size:11,weight:.medium)).foregroundColor(.white),at:CGPoint(x:size.width/2,y:12))
                }
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                if case let .active(p)=phase {hover=p} else {hover=nil}
            }
            .gesture(DragGesture(minimumDistance:0).onChanged { event in
                guard design else {return}
                if dragging==nil {
                    dragging=points.indices.first { i in
                        hypot(area.x(points[i].hz)-event.startLocation.x,area.y(points[i].db)-event.startLocation.y)<11
                    }
                    if dragging != nil {checkpoint()}
                }
                guard let i=dragging,points.indices.contains(i) else {return}
                selected=i
                if hypot(event.translation.width,event.translation.height)<2 {return}
                var a=area.anchor(event.location)
                let bounds=Anchor.bounds(points,i)
                a.hz=min(bounds.upperBound,max(bounds.lowerBound,a.hz))
                points[i]=a
            }.onEnded{_ in dragging=nil})
            .simultaneousGesture(SpatialTapGesture(count:2).onEnded{ event in
                guard design else {return}
                let point=area.anchor(event.location)
                var next=points
                if let i=Anchor.insert(point,into:&next){checkpoint();points=next;selected=i}
            })
        }.background(Color.black.opacity(0.24),in:RoundedRectangle(cornerRadius:10)).clipped()
    }
}

extension Anchor {
    static func bounds(_ points:[Anchor],_ i:Int)->ClosedRange<Double> {
        let low=i>0 ? points[i-1].hz+1:20
        let high=i+1<points.count ? points[i+1].hz-1:20000
        return low...max(low,high)
    }
    static func insert(_ p:Anchor,into points:inout [Anchor])->Int? {
        guard points.count<32,(20...20000).contains(p.hz),points.allSatisfy({abs($0.hz-p.hz)>=1}) else {return nil}
        let index=points.firstIndex{$0.hz>p.hz} ?? points.count
        points.insert(p,at:index)
        return index
    }
}

struct CalibrationEditor:View {
    let model:Model
    let sources:[SourceCurve]
    let original:Profile
    let rate:Double
    let slot:Bool
    @LocalState<Correction> private var config:Correction
    @LocalState<CalPage> private var page=CalPage.sources
    @LocalState<Set<String>> private var visible:Set<String>
    @LocalState<Int> private var selected=0
    @LocalState<CalibrationPreview?> private var result:CalibrationPreview?
    @LocalState<Bool> private var limits=false
    @LocalState<Bool> private var confirmed=false
    @LocalState<Bool> private var pending=true
    init(model:Model,start:CalPage = .sources,initial:CalibrationPreview?=nil) {
        self.model=model
        _page=State(initialValue:start)
        original=model.profile;rate=model.rate;slot=model.usingB
        let list=SourceCurve.load(model.profile.headphoneID)
        sources=list
        _visible=State(initialValue:Set(list.prefix(4).map{$0.id}))
        var draft=model.hasFit ? model.draft:Correction(target:.harman,cutLimit:10)
        if draft.calibration==nil {draft.calibration=Calibration()}
        let ids=SourceCurve.validated(list,draft.calibration!.consensus).dropFirst().map{$0.id}
        draft.calibration!.consensus=ids
        _confirmed=State(initialValue:!ids.isEmpty)
        _config=State(initialValue:draft)
        _result=State(initialValue:initial)
        _pending=State(initialValue:initial==nil)
    }
    private var prefs:Calibration {config.calibration!}
    private var pref:Binding<Calibration> {Binding(get:{prefs},set:{config.calibration=$0})}
    private var tuning:Binding<FitOptions> {Binding(get:{config.options},set:{config.advanced=$0})}
    private var points:Binding<[Anchor]> {
        Binding(get:{
            prefs.points.isEmpty ? zip(Correction.anchors,config.custom).map{Anchor(hz:$0,db:$1)}:prefs.points
        },set:{config.calibration!.points=$0;config.target = .custom})
    }
    @LocalState<[[Anchor]]> private var history=[[Anchor]]()
    @LocalState<[[Anchor]]> private var future=[[Anchor]]()
    private func checkpoint(){
        if history.last != points.wrappedValue {
            history.append(points.wrappedValue)
            if history.count>64 {history.removeFirst()}
        }
        future=[]
    }
    private var active:CalibrationPreview? {pending || result?.profile.correction != config ? nil:result}
    private var target:[Double] {config.values(original.headphoneID)}
    private func setTarget(_ t:TargetCurve) {
        config.target=t
        if t != .custom && page == .design {page = .fit}
    }
    private func design() {
        if config.target != .custom {
            let values=target,grid=CalibrationGrid.hz
            let frequencies=[20.0,50,100,200,500,1000,1500,2000,2500,3000,3500,4000,5000,6000,7000,8000,9000,10000,12000,14000,16000,18000,20000]
            checkpoint()
            selected=0
            points.wrappedValue=frequencies.map{f in
                let i=grid.firstIndex{$0>=f} ?? (grid.count-1)
                return Anchor(hz:f,db:values[i])
            }
        }
        page = .design
    }
    private var header:some View {
        HStack {
            VStack(alignment:.leading,spacing:3) {
                Text("Auto Flat 2.0").font(.title2.bold())
                Text(sources[0].entry.model+" · "+sources[0].entry.source+" · "+sources[0].info.rig).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Picker("Target",selection:Binding(get:{config.target},set:setTarget)){
                ForEach(TargetCurve.allCases,id:\.self){t in Text(t == .harman ? "Fixture reference":t.rawValue).tag(t)}
            }.frame(width:205)
            Button(config.limitsText){limits=true}.popover(isPresented:$limits){CorrectionLimits(draft:$config){limits=false}}
        }
    }
    private var metrics:some View {
        HStack(spacing:15){
            Text("● Measured").foregroundStyle(.white)
            Text("● Target").foregroundStyle(GraphCurve.target.color)
            Text("● Predicted").foregroundStyle(.yellow)
            if !prefs.consensus.isEmpty {Text("┄ Consensus").foregroundStyle(.blue)}
            Spacer()
            if let p=active,let s=p.stats.first {
                Text(String(format:"%.2f → %.2f dB RMS",s.before,s.after)).monospacedDigit()
                Text("\(p.profile.bands.count) / \(prefs.budget) bands").foregroundStyle(mint)
            } else {Text(pending ? "Fitting…":"No samples in range").foregroundStyle(.secondary)}
        }.font(.callout)
    }
    private var sourcePanel:some View {
        let primary=sources[0]
        let candidates=sources.dropFirst().filter{primary.exclusion($0)==nil}
        return VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("\(sources.count) measured · "+primary.info.form+" · "+primary.info.family).font(.headline)
                Spacer()
                Text("Overlay").foregroundStyle(.secondary)
                Button("All"){visible=Set(sources.map{$0.id})}
                Button("Primary only"){visible=[primary.id]}
            }
            ForEach(Array(sources.enumerated()),id:\.element.id){i,s in
                HStack {
                    Toggle(s.entry.source,isOn:Binding(get:{i==0 || visible.contains(s.id)},set:{on in
                        if on {visible.insert(s.id)} else {visible.remove(s.id)}
                    })).disabled(i==0).foregroundStyle(traceColors[i%traceColors.count]).frame(width:192,alignment:.leading)
                    Text(s.info.rig+" · "+s.info.family).foregroundStyle(.secondary)
                    Spacer()
                    if i==0 {Text("Primary").foregroundStyle(mint)}
                    else if let reason=primary.exclusion(s) {Text(reason).foregroundStyle(.secondary)}
                    else {
                        let chosen=prefs.consensus.contains(s.id)
                        let proposed=prefs.consensus+[s.id]
                        let allowed=SourceCurve.validated(sources,proposed).count==proposed.count+1
                        Toggle("Use in consensus",isOn:Binding(get:{chosen},set:{on in
                            config.calibration!.consensus.removeAll{$0==s.id}
                            if on {config.calibration!.consensus.append(s.id);visible.insert(s.id)}
                        })).disabled(!confirmed || (!chosen && !allowed))
                    }
                }
            }
            if candidates.isEmpty {
                Text("Single-source fit. Consensus requires a matching rig, reference and close agreement.").foregroundStyle(.secondary)
            } else {
                Toggle("I verified the same revision, pads or tips for the sources I’m combining.",isOn:$confirmed)
                    .onChange(of:confirmed){_,on in if !on {config.calibration!.consensus=[]}}
            }
            Text("Overlays only change the graph. Choose a primary in Headphone presets. T1–T9 identify AutoEq target shapes.").font(.callout).foregroundStyle(.secondary)
        }
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Toggle("Adaptive smoothing",isOn:pref.adaptive)
                Spacer()
                Toggle("Protect narrow dips",isOn:pref.protect)
                Spacer()
                Toggle("Weight by reliability",isOn:pref.reliability)
            }
            HStack {
                Text("Range")
                NumberBox(value:tuning.low,limits:20...floor(config.options.high/1.1),step:10).frame(width:92)
                Text("–")
                NumberBox(value:tuning.high,limits:ceil(config.options.low*1.1)...20000,step:100).frame(width:100)
                Text("Hz")
                Spacer()
                Toggle("Smart stop",isOn:pref.smart)
                Stepper("Up to \(prefs.budget) bands",value:pref.budget,in:2...20).monospacedDigit()
            }
            HStack {
                Text("Strength")
                Slider(value:$config.strength,in:0...100,step:1)
                Text("\(Int(config.strength))%").monospacedDigit().frame(width:42)
                Picker("Base smoothing",selection:tuning.smoothing) {
                    ForEach(Smoothing.allCases,id:\.self){s in Text(s.rawValue).tag(s)}
                }.disabled(prefs.adaptive).frame(width:235)
            }
            if let plan=active?.plan {
                HStack {
                    Text("Effective strength").font(.headline)
                    ForEach(FitOptions.anchors,id:\.self){ f in
                        let i=CalibrationGrid.hz.firstIndex{$0>=f}!
                        Text("\(Int(f)) Hz  \(Int((plan.scale[i]*100).rounded()))%").font(.caption.monospacedDigit())
                    }
                }
            }
            Text("Reliability uses a frequency heuristic and disagreement among same-reference sources. Adaptive smoothing widens toward treble. White ticks flag limited dip requests. Smart stop skips peaks improving RMS by less than 0.02 dB.").font(.callout).foregroundStyle(.secondary)
            DisclosureGroup("Regional strength") {
                ForEach(0..<6,id:\.self){i in
                    HStack {
                        Text(FitOptions.names[i]).frame(width:100,alignment:.leading)
                        Slider(value:tuning.weights[i],in:0...100,step:1)
                        Text("\(Int(config.options.weights[i]))%").frame(width:45)
                    }
                }
            }
        }
    }
    private var designer:some View {
        let list=points.wrappedValue
        let i=min(selected,list.count-1)
        let bounds=Anchor.bounds(list,i)
        return VStack(alignment:.leading,spacing:14) {
            HStack {
                Picker("Point",selection:$selected){
                    ForEach(list.indices,id:\.self){j in Text("\(j+1) · \(Int(list[j].hz)) Hz").tag(j)}
                }.frame(width:172)
                NumberBox(value:Binding(get:{list[i].hz},set:{v in
                    if points.wrappedValue.indices.contains(i){checkpoint();points.wrappedValue[i].hz=min(bounds.upperBound,max(bounds.lowerBound,v.rounded()))}
                }),limits:bounds,step:1).frame(width:95)
                Text("Hz")
                NumberBox(value:Binding(get:{list[i].db},set:{v in
                    if points.wrappedValue.indices.contains(i){checkpoint();points.wrappedValue[i].db=v}
                }),limits:-30...20,step:0.1).frame(width:90)
                Text("dB")
                Spacer()
                Button("Remove"){
                    checkpoint();selected=max(0,i-1);points.wrappedValue.remove(at:i)
                }.disabled(list.count<=2)
                Button("Reset to flat"){checkpoint();selected=0;points.wrappedValue=Correction.anchors.map{Anchor(hz:$0,db:0)}}
            }
            HStack {
                Button("Undo"){
                    if let undo=history.popLast(){future.append(points.wrappedValue);selected=0;points.wrappedValue=undo}
                }.disabled(history.isEmpty).keyboardShortcut("z",modifiers:.command)
                Button("Redo"){
                    if let redo=future.popLast(){history.append(points.wrappedValue);selected=0;points.wrappedValue=redo}
                }.disabled(future.isEmpty).keyboardShortcut("z",modifiers:[.command,.shift])
                Spacer()
                Text("\(list.count) of 32 points").foregroundStyle(.secondary)
            }
            Text("Drag a handle or enter precise values. Double-click the graph to add a point. The curve connects 2–32 points on a logarithmic axis and holds the endpoint levels outside them.").foregroundStyle(.secondary)
            Text("A custom target uses absolute levels. Opening a reference in the designer creates an editable approximation. Apply to keep it with your tuning.").font(.callout).foregroundStyle(.secondary)
        }
    }
    private var report:some View {
        VStack(alignment:.leading,spacing:8) {
            if let p=active {
                Grid(alignment:.trailing,horizontalSpacing:22,verticalSpacing:6){
                    GridRow{Text("Region").gridColumnAlignment(.leading);Text("Samples");Text("Before");Text("After");Text("Change")}
                        .foregroundStyle(.secondary)
                    ForEach(p.stats,id:\.name){s in
                        GridRow {
                            Text(s.name);Text("\(s.count)")
                            Text(String(format:"%.2f dB",s.before))
                            Text(String(format:"%.2f dB",s.after))
                            Text(String(format:"%+.2f dB",s.after-s.before)).foregroundStyle(s.after<=s.before ? mint:.orange)
                        }
                    }
                }.monospacedDigit()
                Text(String(format:"With personal tone  %.2f dB RMS",p.withTone)).foregroundStyle(.secondary)
                let current=Deviation.report(raw:sources[0].raw,target:target,prediction:model.prediction,range:config.options.low...config.options.high)
                if let s=current.first {Text(String(format:"Current editor including tone    L %.2f  ·  R %.2f dB RMS",s.left,s.right))}
                Text("Before and after use the same unsmoothed primary measurement, selected range and target. The preview fits both channels together, before personal tone and preamp. Lower RMS means closer to the target.").foregroundStyle(.secondary).font(.callout)
            }
        }
    }
    private var footer:some View {
        HStack {
            Text("Apply replaces numbered filters and keeps personal tone.").foregroundStyle(.secondary).font(.callout)
            Spacer()
            Button("Cancel"){model.calibrating=false}.keyboardShortcut(.cancelAction)
            Button("Apply fit"){
                guard let p=active,!p.stats.isEmpty else {return}
                guard original==model.profile,model.rate==rate,model.usingB==slot else {
                    model.calibrating=false;model.message="The active tuning changed. Reopen Calibrate to preview it.";return
                }
                model.previous=original;save("beforeFlat",original)
                model.draft=config
                model.applyCorrection(newSession:true,preview:p.profile)
                model.calibrating=false
            }.buttonStyle(.borderedProminent).disabled(active?.stats.isEmpty != false)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if sources.isEmpty {
                Text("No calibration reference for this preset.")
                Button("Close"){model.calibrating=false}
            } else {
                header
                CalibrationPlot(sources:sources,visible:visible,target:target,preview:active,design:page == .design,
                                points:points,selected:$selected,checkpoint:checkpoint).frame(height:210)
                metrics
                Picker("Calibration",selection:Binding(get:{page},set:{p in
                    if p == .design {design()} else {page=p}
                })){
                    ForEach(CalPage.allCases,id:\.self){p in Text(p.rawValue).tag(p)}
                }.labelsHidden().pickerStyle(.segmented)
                ScrollView {
                    Group {
                        switch page {
                        case .sources:sourcePanel
                        case .fit:controls
                        case .design:designer
                        case .report:report
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                }.frame(height:210).background(panel,in:RoundedRectangle(cornerRadius:10))
                footer
            }
        }.padding(18).frame(width:804).background(Color(white:0.085)).preferredColorScheme(.dark).tint(mint)
        .task(id:config) {
            guard !sources.isEmpty else {return}
            if result?.profile.correction==config {pending=false;return}
            pending=true
            do {try await Task.sleep(for:.milliseconds(170))} catch {return}
            let draft=config,list=sources,id=original.headphoneID,tone=original.toneSettings,sr=rate
            let fit=await Task.detached(priority:.userInitiated){
                CalibrationPreview(config:draft,sources:list,id:id,rate:sr,tone:tone)
            }.value
            guard !Task.isCancelled,config==draft else {return}
            result=fit;pending=false
        }
    }
}
