import SwiftUI
import UniformTypeIdentifiers
// Explicit property wrapper for Command Line Tools SDKs without SwiftUIMacros.
typealias CalibrationState<Value> = SwiftUI.State<Value>

private let traceColors:[Color]=[.white,.cyan,.orange,.pink,.green,.blue,.red,.indigo,.teal,.brown,.gray,.purple,.mint]
// Secondary sources use the same color in the plot and the source list.
private func sourceColor(_ index:Int,_ studio:StudioPalette?) -> Color {
    guard let studio else {return traceColors[index % traceColors.count]}
    if index == 0 {return studio.measuredBlue}
    let colors:[Color] = studio.dark ? [.cyan,.yellow,.pink,.mint,.orange,.purple] :
        [Color(red:0.37,green:0.24,blue:0.63),Color(red:0.54,green:0.25,blue:0.04),
         Color(red:0.58,green:0.14,blue:0.34),studio.signal,studio.measuredBlue,studio.soft]
    return colors[(index-1) % colors.count]
}
enum CalPage:String,CaseIterable {case sources="Sources",fit="Correction",design="Target designer",report="Deviation"}
private struct PlotArea {
    let width,height:CGFloat
    let axis:DBAxis
    func x(_ hz:Double)->CGFloat {38+(width-56)*log10(hz/20)/3}
    func y(_ db:Double)->CGFloat {12+(height-39)*axis.position(db)}
    func anchor(_ p:CGPoint)->Anchor {
        Anchor(hz:min(20000,max(20,(20*pow(1000,(p.x-38)/(width-56))).rounded())),
               db:min(20,max(-30,((axis.gain((p.y-12)/(height-39)))*10).rounded()/10)))
    }
}
struct CalibrationPlot:View {
    let sources:[SourceCurve]
    let visible:Set<String>
    let overlay:MeasurementOverlay?
    let imported:ImportedMeasurement?
    let target:[Double]
    let preview:CalibrationPreview?
    let design:Bool
    @Binding var points:[Anchor]
    @Binding var selected:Int
    let checkpoint:()->Void
    var studio:StudioPalette?
    var traceMode=0
    @CalibrationState<DBAxis?> private var lockedAxis=nil
    // Fit all comparison layers together to preserve the baseline between views.
    var responseAxis:DBAxis {
        if let lockedAxis {return lockedAxis}
        guard studio != nil else {return DBAxis(ticks:-6...4,step:5)}
        var lo=0.0,hi=0.0
        func include(_ v:Double?) {
            if let v,v.isFinite {lo=min(lo,v);hi=max(hi,v)}
        }
        target.forEach {include($0)}
        if let imported {imported.levels.forEach(include)}
        else {
            for (i,s) in sources.enumerated() where i==0 || visible.contains(s.id) {
                s.raw.forEach {include($0)}
            }
            preview?.plan.baseline.forEach {include($0)}
        }
        if let preview {
            for (i,v) in preview.predicted.enumerated() where imported==nil || imported?.levels[i] != nil {include(v)}
        }
        overlay?.levels.forEach(include)
        if design {points.forEach{include($0.db)}}
        return DBAxis(low:lo,high:hi)
    }
    @CalibrationState<Int?> private var dragging=nil
    @CalibrationState<CGPoint?> private var hover=nil
    var body:some View {
        GeometryReader { geo in
            let area=PlotArea(width:geo.size.width,height:geo.size.height,axis:responseAxis)
            Canvas { ctx,size in
                let hz=CalibrationGrid.hz
                func rule(_ a:CGPoint,_ b:CGPoint,_ opacity:Double) {
                    var p=Path();p.move(to:a);p.addLine(to:b)
                    ctx.stroke(p,with:.color((studio?.ink ?? .white).opacity(opacity)),lineWidth:0.7)
                }
                func label(_ text:String,_ x:Double,_ y:Double) {
                    ctx.draw(Text(text).font(.system(size:10)).foregroundColor(studio?.soft ?? .secondary),at:CGPoint(x:x,y:y))
                }
                for d in area.axis.ticks {
                    let d=d*area.axis.step
                    let y=area.y(Double(d))
                    rule(CGPoint(x:38,y:y),CGPoint(x:area.x(20000),y:y),d==0 ? 0.42:0.12)
                    if size.height>175 || d%(2*area.axis.step)==0 {label(d>0 ? "+\(d)":"\(d)",17,y)}
                }
                for decade in [10,100,1000,10000] {
                    for n in 1...9 {
                        let f=n*decade
                        if f<20 || f>20000 {continue}
                        let x=area.x(Double(f))
                        rule(CGPoint(x:x,y:12),CGPoint(x:x,y:area.y(area.axis.lower)),n==1 ? 0.26:0.1)
                        if [1,2,5].contains(n){label(f<1000 ? "\(f)":"\(f/1000)k",x,size.height-10)}
                    }
                }
                func line(_ data:[Double],_ color:Color,_ thickness:Double=1.6,_ dashed:Bool=false,masked:Bool=false,dotted:Bool=false){
                    var path=Path()
                    for i in data.indices {
                        if masked,let imported,imported.levels[i]==nil {continue}
                        let p=CGPoint(x:area.x(hz[i]),y:area.y(data[i]))
                        if path.isEmpty {path.move(to:p)} else {path.addLine(to:p)}
                    }
                    ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:thickness,dash:dotted ? [2,2]:dashed ? [5,4]:[]))
                }
                if let imported {
                    if traceMode != 2 {line(imported.raw,studio?.measuredBlue ?? .white,masked:true,dotted:studio != nil)}
                } else {
                    for (i,s) in sources.enumerated().reversed() where traceMode != 2 && (i==0 || visible.contains(s.id)) {
                        line(s.raw,i==0 ? (studio?.measuredBlue ?? .white.opacity(0.85)):sourceColor(i,studio).opacity(studio == nil ? 0.72:0.9),dotted:studio != nil && i==0)
                    }
                }
                if let preview,traceMode != 1 {
                    if imported==nil,preview.plan.baseline != sources[0].raw {line(preview.plan.baseline,.blue,2,true)}
                    line(preview.predicted,studio?.accent ?? .yellow,studio == nil ? 1.8:2.5,masked:true)
                    for i in hz.indices where preview.plan.protected[i] {
                        let x=area.x(hz[i])
                        rule(CGPoint(x:x,y:12),CGPoint(x:x,y:18),0.8)
                    }
                }
                line(target,studio?.signal ?? GraphCurve.target.color,2,!design)
                if let overlay {
                    var trace=Path()
                    for i in hz.indices {
                        guard let db=overlay.levels[i] else {continue}
                        let point=CGPoint(x:area.x(hz[i]),y:area.y(db))
                        if trace.isEmpty {trace.move(to:point)} else {trace.addLine(to:point)}
                    }
                    var plot=ctx
                    plot.clip(to:Path(CGRect(x:38,y:12,width:size.width-56,height:size.height-39)))
                    plot.stroke(trace,with:.color(studio?.signal ?? mint),style:StrokeStyle(lineWidth:2,dash:[7,3,2,3]))
                }
                if design {
                    for (i,p) in points.enumerated(){
                        let rect=CGRect(x:area.x(p.hz)-5,y:area.y(p.db)-5,width:10,height:10)
                        ctx.fill(Path(ellipseIn:rect),with:.color(i==selected ? (studio?.accent ?? .white):(studio?.signal ?? mint)))
                        ctx.stroke(Path(ellipseIn:rect),with:.color(.black),lineWidth:1)
                        if i==selected {ctx.stroke(Path(ellipseIn:rect.insetBy(dx:-3,dy:-3)),with:.color(studio?.ink ?? .white),lineWidth:1)}
                    }
                }
                if let hover {
                    let f=area.anchor(hover).hz
                    let i=min(hz.count-1,max(0,Int((log(f/20)/log(1.01)).rounded())))
                    rule(CGPoint(x:area.x(hz[i]),y:12),CGPoint(x:area.x(hz[i]),y:area.y(area.axis.lower)),0.55)
                    var info=String(format:"%.0f Hz   Target %+.1f dB",hz[i],target[i])
                    if let db=imported == nil ? sources[0].raw[i] : imported?.levels[i] {
                        info+=String(format:"   Measured %+.1f",db)
                        if let preview,preview.predicted.indices.contains(i) {
                            info+=String(format:"   Fit %+.1f dB   Strength %.0f%%",preview.predicted[i],100*preview.plan.scale[i])
                            if preview.plan.protected[i] {info+="   Dip protected"}
                        }
                    }
                    if studio != nil && size.width<690 {info=String(format:"%.0f Hz   Target %+.1f dB",hz[i],target[i]);if let preview,preview.predicted.indices.contains(i),imported==nil || imported?.levels[i] != nil {info+=String(format:"   Fit %+.1f dB",preview.predicted[i])}}
                    if let db=overlay?.levels[i] {info+=String(format:"   File %+.1f dB",db)}
                    ctx.draw(Text(info).font(.system(size:11,weight:.medium)).foregroundColor(studio?.ink ?? .white),at:CGPoint(x:size.width/2,y:12))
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
                    if dragging != nil {lockedAxis=area.axis;checkpoint()}
                }
                guard let i=dragging,points.indices.contains(i) else {return}
                selected=i
                if hypot(event.translation.width,event.translation.height)<2 {return}
                var a=area.anchor(event.location)
                let bounds=Anchor.bounds(points,i)
                a.hz=min(bounds.upperBound,max(bounds.lowerBound,a.hz))
                points[i]=a
            }.onEnded{_ in dragging=nil;lockedAxis=nil})
            .simultaneousGesture(SpatialTapGesture(count:2).onEnded{ event in
                guard design else {return}
                let point=area.anchor(event.location)
                var next=points
                if let i=Anchor.insert(point,into:&next){checkpoint();points=next;selected=i}
            })
        }.background(studio?.plot ?? Color.black.opacity(0.24),in:RoundedRectangle(cornerRadius:10)).clipped()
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
    let owner:EditKey
    var studio:StudioPalette?
    @CalibrationState<Int> var mode=0
    @CalibrationState<Bool> var expanded=false
    @CalibrationState<Correction> var config:Correction
    @CalibrationState<CalPage> var page=CalPage.sources
    @CalibrationState<Set<String>> var visible:Set<String>
    @CalibrationState<Int> var selected=0
    @CalibrationState<CalibrationPreview?> private var result:CalibrationPreview?
    @CalibrationState<Bool> var limits=false
    @CalibrationState<Bool> private var confirmed=false
    @CalibrationState<Bool> var pending=true
    @CalibrationState<MeasurementOverlay?> var overlay=nil
    @CalibrationState<String> private var channel="Unknown"
    @CalibrationState<String> private var fixture="Unknown"
    @CalibrationState<Bool> private var verified=false
    var comparison:MeasurementOverlay? {overlay?.selecting(channel)}
    @CalibrationState<Bool> private var choosingFile=false
    @CalibrationState<URL?> var pendingFile=nil
    @CalibrationState<String?> private var fileError=nil
    init(model:Model,start:CalPage = .sources,initial:CalibrationPreview?=nil,comparison:MeasurementOverlay?=nil,studio:StudioPalette?=nil) {
        self.studio=studio;owner=model.key(model.usingB)
        _overlay=State(initialValue:comparison)
        self.model=model
        _page=State(initialValue:start)
        original=model.profile;rate=model.rate;slot=model.usingB
        let list=SourceCurve.load(model.profile.headphoneID)
        sources=studio != nil && list.first?.id != (model.profile.headphoneID ?? CalibrationCatalog.starter) ? []:list
        _visible=State(initialValue:Set(list.prefix(studio == nil ? 4:1).map{$0.id}))
        var draft=model.hasFit ? model.draft:Correction(target:.harman,cutLimit:10)
        if draft.calibration==nil {draft.calibration=Calibration()}
        let ids=SourceCurve.validated(list,draft.calibration!.consensus).dropFirst().map{$0.id}
        draft.calibration!.consensus=ids
        _confirmed=State(initialValue:!ids.isEmpty)
        if let file=draft.calibration?.imported, !file.valid(original.headphoneID) || draft.target != .harman {
            draft.calibration!.imported=nil
        }
        if draft.calibration?.imported != nil && start == .design {_page=State(initialValue:.sources)}
        _config=State(initialValue:draft)
        _result=State(initialValue:initial)
        _pending=State(initialValue:initial==nil)
    }
    var prefs:Calibration {config.calibration!}
    private var pref:Binding<Calibration> {Binding(get:{prefs},set:{config.calibration=$0})}
    private var tuning:Binding<FitOptions> {Binding(get:{config.options},set:{config.advanced=$0})}
    var points:Binding<[Anchor]> {
        Binding(get:{
            prefs.points.isEmpty ? zip(Correction.anchors,config.custom).map{Anchor(hz:$0,db:$1)}:prefs.points
        },set:{config.calibration!.points=$0;config.target = .custom})
    }
    @CalibrationState<[[Anchor]]> private var history=[[Anchor]]()
    @CalibrationState<[[Anchor]]> private var future=[[Anchor]]()
    func checkpoint(){
        if history.last != points.wrappedValue {
            history.append(points.wrappedValue)
            if history.count>64 {history.removeFirst()}
        }
        future=[]
    }
    var active:CalibrationPreview? {pending || result?.profile.correction != config ? nil:result}
    var target:[Double] {config.values(original.headphoneID)}
    func setTarget(_ t:TargetCurve) {
        verified=false
        config.target=t
        if t != .custom && page == .design {page = .fit}
    }
    func design() {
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
                Text(prefs.imported.map{"Auto Flat · "+$0.name} ?? "Auto Flat").lineLimit(1).font(.title2.bold())
                Text(sources[0].entry.model+" · "+sources[0].entry.source+" · "+sources[0].info.rig).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Picker("Target",selection:Binding(get:{config.target},set:setTarget)){
                ForEach(TargetCurve.allCases,id:\.self){t in Text(t == .harman ? "Fixture reference":t.rawValue).tag(t)}
            }.frame(width:205).disabled(prefs.imported != nil)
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
                Text("\(p.profile.bands.count) / \(prefs.budget) bands").foregroundStyle(studio?.signal ?? mint)
            } else {Text(pending ? "Fitting…":"No samples in range").foregroundStyle(.secondary)}
        }.font(.callout)
    }
    func resetStudioFit(){
        removeComparison()
        confirmed=false
        selected=0
        history=[]
        future=[]
        page = .sources
        visible=Set(sources.prefix(1).map{$0.id})
        config=Correction(target:.harman,cutLimit:10,calibration:Calibration())
    }
    private func removeComparison(){
        overlay=nil;pendingFile=nil;channel="Unknown";fixture="Unknown";verified=false
    }
    private func importControls(_ file:MeasurementOverlay,_ primary:SourceCurve)->some View {
        let compatible=primary.info.specific && fixture==primary.info.rig && config.target == .harman
        let candidate=ImportedMeasurement.confirmed(file,channel:channel,rig:fixture,primary:primary,verified:verified && compatible)
        let rigs=CalibrationCatalog.rigs
        return VStack(alignment:.leading,spacing:7) {
            if !file.metadata.isEmpty {
                Text(file.metadata.keys.sorted().map{$0.capitalized+" · "+file.metadata[$0]!}.joined(separator:"    ")).font(.callout)
            }
            HStack {
                Picker("Channel",selection:$channel) {
                    Text("Unknown").tag("Unknown")
                    ForEach(file.channels,id:\.self){Text($0).tag($0)}
                }.frame(width:175)
                Picker("Fixture",selection:$fixture) {
                    Text("Unknown").tag("Unknown")
                    ForEach(rigs,id:\.self){Text($0).tag($0)}
                }.frame(width:270)
                Spacer()
                Button("Use for fit"){
                    guard let item=candidate else {return}
                    config.calibration!.consensus=[]
                    config.calibration!.imported=item
                    removeComparison()
                }.disabled(candidate==nil || pendingFile != nil)
            }.onChange(of:channel){verified=false}.onChange(of:fixture){verified=false}
            if compatible && channel != "Unknown" {
                if verified && candidate==nil {Text("Preview only · Check the declared fixture, target and level range.").foregroundStyle(studio?.accent ?? .orange)}
                Toggle("I verified the model, pads or tips, raw dB response and fixture reference "+primary.info.family,isOn:$verified)
            } else {
                Text("Preview only · Choose a channel, the matching fixture and Fixture reference. Unknown rigs cannot be fitted.").foregroundStyle(studio?.accent ?? .orange)
            }
            Text("One channel guides both ears. The comparison stays separate until you choose Use for fit.").font(.callout).foregroundStyle(.secondary)
        }
    }
    var sourcePanel:some View {
        let primary=sources[0]
        let candidates=sources.dropFirst().filter{primary.exclusion($0)==nil}
        return VStack(alignment:.leading,spacing:8) {
            if let item=prefs.imported {
                if let source=item.source {Text(source)}
                Text(item.name+" · "+item.channel+" · "+item.rig+" · "+item.family).foregroundStyle(studio?.signal ?? mint)
                Text(String(format:"%.0f–%.0f Hz · %+.2f dB aligned over 300–1,000 Hz",item.coverage.lowerBound,item.coverage.upperBound,item.shift))
                Text("Using the file alone for both ears. Switch back to compare bundled measurements or change the target.")
                Button("Use bundled source"){config.calibration!.imported=nil}
            } else {
                HStack {
                    Text("\(sources.count) measured · "+primary.info.form+" · "+primary.info.family).font(.headline)
                    Spacer()
                    Text("Overlay").foregroundStyle(.secondary)
                    Button(pendingFile == nil ? "Compare file…":"Reading…"){choosingFile=true}
                        .disabled(pendingFile != nil)
                        .help("Overlay one Hz and dB measurement from a text or CSV file. The fit stays unchanged.")
                    Button("All"){visible=Set(sources.map{$0.id})}
                    Button("Primary only"){visible=[primary.id];removeComparison()}
                }
                if let overlay {
                    HStack {
                        Text("┅ "+overlay.name).foregroundStyle(studio?.signal ?? mint).lineLimit(1).truncationMode(.middle).help(overlay.name)
                        Spacer()
                        Text(overlay.coverage+String(format:" · %+.2f dB at 300–1,000 Hz",comparison?.shift ?? overlay.shift)).monospacedDigit()
                        Button("Remove"){removeComparison()}
                    }
                    importControls(overlay,primary)
                }
                ForEach(Array(sources.enumerated()),id:\.element.id){i,s in
                    HStack {
                        Toggle(s.entry.source,isOn:Binding(get:{i==0 || visible.contains(s.id)},set:{on in
                            if on {visible.insert(s.id)} else {visible.remove(s.id)}
                        })).disabled(i==0).foregroundStyle(sourceColor(i,studio)).frame(width:192,alignment:.leading)
                        Text(s.info.rig+" · "+s.info.family).foregroundStyle(.secondary)
                        Spacer()
                        if i==0 {Text("Primary").foregroundStyle(studio?.signal ?? mint)}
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
    }
    private var regional:some View {
        VStack(alignment:.leading) {
            Toggle("Preserve bass below 250 Hz",isOn:Binding(get:{prefs.preserveBass==true},set:{config.calibration!.preserveBass=$0 ? true:nil}))
            DisclosureGroup("Regional tolerance and boost") {
                ForEach(RegionLimits.names.indices,id:\.self){i in
                    HStack {
                        Text(RegionLimits.names[i]+" Hz").frame(width:105,alignment:.leading)
                        Text("±")
                        NumberBox(value:pref.rules[i].tolerance,limits:0...12,step:0.25).frame(width:85)
                        Text("dB")
                        Toggle("No boost",isOn:pref.rules[i].noBoost)
                    }
                }
                Text("Tolerance is your acceptable error, scaled by strength. Preserve bass requests zero correction. No boost suppresses positive requests. Overlap can still change these levels. See Deviation.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder private func percentage(_ value:Binding<Double>,label:String)->some View {
        if let studio {
            Slider(value:Binding(get:{value.wrappedValue},set:{value.wrappedValue=$0.rounded()}),in:0...100)
                .tint(studio.hot).accessibilityLabel(label)
        } else {
            Slider(value:value,in:0...100,step:1)
        }
    }
    var controls:some View {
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
                NumberBox(value:tuning.low,limits:20...floor(config.options.high/1.1),step:10,label:"Low frequency in Hz",defaultValue:20).frame(width:92)
                Text("–")
                NumberBox(value:tuning.high,limits:ceil(config.options.low*1.1)...20000,step:100,label:"High frequency",defaultValue:20000).frame(width:100)
                Text("Hz")
                Spacer()
                Toggle("Smart stop",isOn:pref.smart)
                Stepper("Up to \(prefs.budget) bands",value:pref.budget,in:2...20).monospacedDigit()
            }
            HStack {
                Text("Strength")
                percentage($config.strength,label:"Correction strength")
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
            Text("Reliability uses a frequency heuristic and disagreement among same-reference sources. Adaptive smoothing widens toward treble. Ticks mark limited dip requests. Smart stop skips peaks improving RMS by less than 0.02 dB.").font(.callout).foregroundStyle(.secondary)
            regional
            DisclosureGroup("Regional strength") {
                ForEach(0..<6,id:\.self){i in
                    HStack {
                        Text(FitOptions.names[i]).frame(width:100,alignment:.leading)
                        percentage(tuning.weights[i],label:FitOptions.names[i])
                        Text("\(Int(config.options.weights[i]))%").frame(width:45)
                    }
                }
            }
        }
    }
    var designer:some View {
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
                }),limits:bounds,step:1,label:"Anchor frequency",defaultValue:1000).frame(width:95)
                Text("Hz")
                NumberBox(value:Binding(get:{list[i].db},set:{v in
                    if points.wrappedValue.indices.contains(i){checkpoint();points.wrappedValue[i].db=v}
                }),limits:-30...20,step:0.1,label:"Anchor \(i+1) gain in dB").frame(width:90)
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
    var report:some View {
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
                            Text(String(format:"%+.2f dB",s.after-s.before)).foregroundStyle(s.after<=s.before ? (studio?.signal ?? mint):(studio?.accent ?? .orange))
                        }
                    }
                }.monospacedDigit()
                Text(String(format:"With personal tone  %.2f dB RMS",p.withTone)).foregroundStyle(.secondary)
                if prefs.imported==nil && model.applied.calibration?.imported==nil {
                    let current=Deviation.report(raw:sources[0].raw,target:target,prediction:model.prediction,range:config.options.low...config.options.high)
                    if let s=current.first {Text(String(format:"Current editor including tone    L %.2f  ·  R %.2f dB RMS",s.left,s.right))}
                }
                if prefs.regions != nil || prefs.preserveBass==true {
                    ForEach(RegionLimits.names.indices,id:\.self){i in
                        let gains=p.predicted.indices.filter{RegionLimits.index(CalibrationGrid.hz[$0])==i && (prefs.imported?.levels[$0] != nil || prefs.imported==nil)}.map{p.predicted[$0]-(prefs.imported?.levels[$0] ?? sources[0].raw[$0])}
                        if let lo=gains.min(),let hi=gains.max(){
                            Text(RegionLimits.names[i]+String(format:" Hz · achieved EQ %+.2f to %+.2f dB",lo,hi))
                        }
                    }
                }
                Text("Before and after use the same unsmoothed primary measurement, selected range and target. The preview fits both channels together, before personal tone and preamp. Lower RMS means closer to the target.").foregroundStyle(.secondary).font(.callout)
            }
        }
    }
    private var footer:some View {
        HStack {
            Text("Apply replaces numbered filters and keeps personal tone.").foregroundStyle(.secondary).font(.callout)
            Spacer()
            Button("Cancel"){model.calibrating=false}.keyboardShortcut(.cancelAction)
            Button(overlay==nil ? "Apply fit":"Apply bundled fit"){
                guard let p=active,!p.stats.isEmpty else {return}
                guard original==model.profile,model.rate==rate,model.usingB==slot else {
                    model.calibrating=false;model.message="The active tuning changed. Reopen Calibrate to preview it.";return
                }
                model.edit("Apply calibration") {
                    model.previous=original;save("beforeFlat",original)
                    model.draft=config
                    model.applyCorrection(newSession:true,preview:p.profile)
                }
                model.calibrating=false
            }.buttonStyle(.borderedProminent).disabled(active?.stats.isEmpty != false || pendingFile != nil)
        }
    }
    private var classic:some View {
        VStack(alignment:.leading,spacing:12) {
            if sources.isEmpty {
                Text("No calibration reference for this preset.")
                Button("Close"){model.calibrating=false}
            } else {
                header
                CalibrationPlot(sources:sources,visible:visible,overlay:page == .sources ? comparison:nil,imported:prefs.imported,target:target,preview:active,design:page == .design,
                                points:points,selected:$selected,checkpoint:checkpoint).frame(height:210)
                metrics
                Picker("Calibration",selection:Binding(get:{page},set:{p in
                    if p == .design {if prefs.imported==nil {design()}} else {page=p}
                })){
                    ForEach(CalPage.allCases.filter{prefs.imported==nil || $0 != .design},id:\.self){p in Text(p.rawValue).tag(p)}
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
    }
    var body:some View {
        Group {
            if let studio {studioContent(studio)}
            else {classic}
        }
        .fileImporter(isPresented:$choosingFile,allowedContentTypes:[.plainText,.commaSeparatedText,.tabSeparatedText]) { result in
            do {pendingFile=try result.get()} catch {fileError=error.localizedDescription}
        }
        .task(id:pendingFile) {
            guard let url=pendingFile,let primary=sources.first?.raw else {return}
            let loaded=await Task.detached(priority:.userInitiated) {
                Result {try MeasurementOverlay.read(url,primary:primary)}
            }.value
            do {
                guard let file=try MeasurementOverlay.replacement(loaded,pending:pendingFile,url:url,cancelled:Task.isCancelled) else {return}
                removeComparison()
                overlay=file
            } catch {pendingFile=nil;fileError=error.localizedDescription}
        }
        .onDisappear {pendingFile=nil}
        .alert("Couldn’t compare measurement",isPresented:Binding(get:{fileError != nil},set:{if !$0 {fileError=nil}})){
            Button("OK"){fileError=nil}
        } message:{Text(fileError ?? "")}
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
