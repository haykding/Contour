import SwiftUI
import AppKit

private let filterShapes = ["Bell", "Notch", "Low shelf", "High shelf"]

struct StudioLayers {
    var zoom=0,compare=false,overlay=false
    var goal:TargetCurve?
    var combined=true, selected=true, filters=true
    var measured=false, target=false, predicted=false
}

private func bandInk(_ index:Int,_ p:StudioPalette,text:Bool=false)->Color {
    let hues=[201,161,267,340,38,223,104,13,187,304,78,247,149,322,51,213,121,285,355,173,232,93,26,195,313,66,258,136,332,5,276,155]
    return Color(hue:Double(hues[index%32])/360,saturation:p.dark ? (text ? 0.40:0.4791):0.85057,brightness:p.dark ? 0.9468:(text ? 0.41:0.6264))
}

extension Model {
    @discardableResult
    func addGraphBell(hz:Double,channel:Int,owner:EditKey,heard:HeardShape?=nil)->Bool {
        guard !parametricLocked,studioPage == .parametric,!listening,audition==nil,transaction==nil,
              key(usingB)==owner,profile.bands.count<32,(0...2).contains(channel),
              hz.isFinite,hz>=10,hz<=maxHz else {return false}
        let band=Band(hz:hz,gain:heard?.gain ?? 0,q:heard?.q(hz) ?? 2,channel:channel)
        if soloID != nil {solo(nil)}
        edit("Add bell") {
            profile.bands.append(band)
            selected=band.id
        }
        return true
    }

    // The handle is the configured gain. The trace is the actual filter response.
    func parametricReadout(_ band:Band)->(single:Double?,left:Double,right:Double) {
        var left=0.0,right=0.0,single:Double?
        for b in profile.bands where b.enabled && (soloID == nil || soloID == b.id) {
            let gain=response(b.filter(rate),band.hz,rate)
            if b.id==band.id {single=gain}
            if b.channel != 2 {left+=gain}
            if b.channel != 1 {right+=gain}
        }
        return (single,left,right)
    }

    fileprivate func selectFilter(_ b: Band) {
        if !studioSelection.ids.contains(b.id) {
            studioSelection.ids=[b.id];studioSelection.anchor=b.id
        }
        if soloID != nil && soloID != b.id { solo(b.enabled ? b.id : nil) }
        if selected != b.id || selectedTone != nil { selected = b.id }
    }

    fileprivate func filterBinding(_ band: Band) -> Binding<Band> {
        let slot = key(usingB)
        return Binding(get: { self.profile.bands.first { $0.id == band.id } ?? band }, set: { next in
            guard !self.parametricLocked,!self.studioSelection.locked.contains(next.id),self.key(self.usingB) == slot, !self.listening, self.audition == nil,
                  let i = self.profile.bands.firstIndex(where: { $0.id == next.id }) else { return }
            if self.soloID == next.id && !next.enabled { self.solo(nil) }
            self.selectFilter(next)
            if self.profile.bands[i] != next { self.profile.bands[i] = next }
        })
    }
}

private struct ReferenceKey:Equatable {
    let profile:Profile
    let rate:Double
}
private struct ReferenceBank {
    let key:ReferenceKey
    let filters:[Filter]
}
struct StudioParametric: View {
    @ObservedObject var m: Model
    let p: StudioPalette
    private typealias LocalState<T> = SwiftUI.State<T>
    @LocalState private var helpVisible=false
    @LocalState private var risk=false
    @LocalState private var bank:ReferenceBank?
    private var referenceKey:ReferenceKey? {
        guard !m.listening, m.studioLayers.compare || m.studioLayers.overlay,
              let profile=m.studioLayers.compare ? m.studioReference:m.other?.profile else{return nil}
        return ReferenceKey(profile:profile,rate:m.rate)
    }
    private var referenceName:String {
        m.studioLayers.compare && m.referencePreset != nil ? "Preset":"EQ "+m.otherName
    }
    @LocalState private var sortOrder=0
    private var ordered:[Band] {
        switch sortOrder {
        case 1:return visibleBands.sorted{$0.hz<$1.hz}
        case 2:return visibleBands.sorted{$0.gain>$1.gain}
        default:return visibleBands
        }
    }
    private var visibleBands:[Band] {bands.filter{!m.studioSelection.enabledOnly || $0.enabled}}
    private var locked:Bool {m.parametricLocked || m.selected.map{m.studioSelection.locked.contains($0)} ?? false}
    private var bands: [Band] { m.profile.bands }
    private var selected: Int? { bands.firstIndex { $0.id == m.selected } ?? bands.indices.first }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 1010
            let tall=geo.size.height>810
            // Reserve filter rows when comparison and the selection toolbar coexist.
            let comparing=m.studioLayers.compare
            let dense=comparing && geo.size.height<660
            let graphHeight=geo.size.height * (tall ? 0.365:0.32)
            HStack(spacing: wide ? 18 : 12) {
                VStack(spacing:dense ? 4:(tall ? 17:6)) {
                    header.disabled(m.audition != nil)
                    tools(geo.size.width >= 1150).disabled(m.audition != nil)
                    if m.studioLayers.compare { StudioCompareBar(m:m,p:p) }
                    traces(wide)
                    FilterCanvas(m:m,p:p,dial:false,layers:m.studioLayers,bank:bank)
                        .frame(height:max(120,graphHeight - (comparing ? 52:0)))
                        .overlay { StudioProbeOverlay(m:m,probe:m.studioProbe,p:p,low:bands.contains{$0.hz<20} ? 10:20,high:min(m.maxHz,max(20000,bands.map(\.hz).max() ?? 0))) }
                        .disabled(m.audition != nil)
                        .background(p.plot,in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line).allowsHitTesting(false))
                    GraphListeningBar(m:m,g:m.studioProbe,p:p,wide:wide)
                    readouts(wide)
                    if tall {caption.padding(.vertical,6)}
                    Divider()
                    filtersBar(wide).disabled(m.audition != nil)
                    if m.studioSelection.ids.count>1 {
                        StudioGroupBar(m:m,p:p).id(m.studioSelection.ids).disabled(m.audition != nil || m.parametricLocked)
                    }
                    table(wide).disabled(m.audition != nil)
                }.padding(.horizontal,wide ? 18:10).padding(.vertical,dense ? 8:(wide ? 18:10)).studioPanel(p)
                ScrollViewReader { reader in
                    ScrollView {
                        if let i = selected {
                            inspector(i,bands[i],wide).id(bands[i].id)
                        } else {
                            Text("Add a band to start editing.").foregroundStyle(p.soft).padding()
                        }
                        StudioGenerator(m:m,p:p).padding(.horizontal,wide ? 16:10)
                            .id("generator")
                        if let i=selected {inspectorFooter(bands[i])}
                    }
                    .background { GeneratorReveal(g:m.studioProbe,reader:reader) }
                }.disabled(m.audition != nil).frame(width:wide ? min(370,geo.size.width*0.295) : 240).studioPanel(p)
            }.disabled(m.listening || (m.audition != nil && m.studioHold==nil))
        }
        .onChange(of:referenceKey,initial:true){_,key in
            bank=key.map{ item in
                let filters=m.adapted(item.profile).bands.filter(\.enabled).map{$0.filter(item.rate)}
                return ReferenceBank(key:item,filters:filters)
            }
        }
        .onChange(of:m.key(m.usingB),initial:true) {m.refreshSelection()}
        .onChange(of:visibleBands.map(\.id)) {_,visible in
            m.studioSelection.ids.formIntersection(visible)
            if let anchor=m.studioSelection.anchor,!visible.contains(anchor) {m.studioSelection.anchor=nil}
            if m.studioSelection.enabledOnly,let selected=m.selected,!visible.contains(selected) {m.selected=visible.first}
        }
        .onChange(of:m.selected) {_,id in
            if let id,!m.studioSelection.ids.contains(id) {
                m.studioSelection.ids=[id];m.studioSelection.anchor=id
            }
        }
        .onChange(of: bands.map(\.id),initial:true) { _,ids in
            m.studioSelection.ids.formIntersection(ids)
            m.studioSelection.locked.formIntersection(ids)
            if !ids.contains(where: { $0 == m.selected }) { m.selected = ids.first }
        }
    }

    private var header: some View {
        HStack(spacing:6) {
            Text("Parametric EQ").font(.system(size:21,weight:.bold))
            Button {helpVisible.toggle()} label:{Image(systemName:"info.circle")}
                .accessibilityLabel("Parametric EQ help").help("Filter controls and shortcuts")
                .popover(isPresented:$helpVisible) {
                    VStack(alignment:.leading,spacing:9) {
                        Text("Parametric EQ").font(.headline)
                        Text("Band shows the selected filter’s response at its frequency. Combined includes active parametric filters. Prediction also includes personal tone.")
                        Text("Control-click the graph to add a neutral bell for either ear or both. Drag to tune. Shift locks frequency. Option adjusts Q. Escape cancels a drag. Hold I to inspect during playback.")
                        Button("Done"){helpVisible=false}.buttonStyle(StudioKey(p:p,small:true)).keyboardShortcut(.cancelAction)
                    }.lineLimit(nil).fixedSize(horizontal:false,vertical:true).frame(width:290).padding().foregroundStyle(p.ink).background(p.panel)
                }
            Spacer()
            Button(m.excess>0.05 ? studioText("△ Clip risk · +%.1f dB",m.excess):studioText("Headroom · %.1f dB",max(0,-m.playbackTrim-m.filterPeak))) {risk.toggle()}
                .popover(isPresented:$risk){
                    VStack(alignment:.leading,spacing:12){
                        Text(studioText("Preamp %+.1f → %+.1f dB",m.preamp,m.recommendedTrim))
                        Button("Use Auto"){m.studioHeadroom();risk=false}.disabled(m.parametricLocked || m.soloID != nil || m.profile.auto || m.excess<=0.05)
                    }.padding().foregroundStyle(p.ink).background(p.panel)
                }.buttonStyle(PEQKey(p:p,accent:true))
            Button {m.travel(redo:false)} label:{Image(systemName:"arrow.uturn.backward")}
                .disabled(m.parametricLocked || m.history.past.isEmpty).accessibilityLabel("Undo")
            Button {m.travel(redo:true)} label:{Image(systemName:"arrow.uturn.forward")}
                .disabled(m.parametricLocked || m.history.future.isEmpty).accessibilityLabel("Redo")
            Button {m.solo(nil);m.add()} label:{Label("Add band",systemImage:"plus")}
                .buttonStyle(PEQKey(p:p,primary:true)).disabled(m.parametricLocked || bands.count >= 32)
        }.buttonStyle(StudioKey(p:p,small:true))
    }

    private func tools(_ wide:Bool)->some View {
        HStack(spacing:wide ? 7:3){
            if wide {
                Button("A/B overlay"){m.studioLayers.overlay.toggle()}
                    .buttonStyle(PEQKey(p:p,on:m.studioLayers.overlay)).disabled(m.other==nil || m.studioLayers.compare)
            }
            if let i=selected {
                let b=bands[i]
                Button(m.soloID==nil ? "Solo":"End solo"){m.solo(m.soloID==nil ? b.id:nil)}
                    .disabled(!b.enabled && m.soloID==nil)
                Button(m.inspecting==nil ? "Inspect":"Stop"){
                    if m.inspecting != nil {m.endInspect()} else {m.selectFilter(b);m.previewFromMenu(nil)}
                }.disabled(!b.enabled || !m.live || m.bypassed).help("Inspect for four seconds or hold I")
            }
            GraphListenButton(g:m.studioProbe,p:p,blocked:m.listening || m.audition != nil || m.inspecting != nil || m.soloID != nil)
            Menu {
                if !wide {
                    Toggle("A/B overlay",isOn:$m.studioLayers.overlay)
                        .disabled(m.other==nil || m.studioLayers.compare)
                    Divider()
                }
                Toggle("Combined",isOn:$m.studioLayers.combined)
                Toggle("Selected",isOn:$m.studioLayers.selected)
                Toggle("All filters",isOn:$m.studioLayers.filters)
                Divider()
                Toggle("Measured",isOn:$m.studioLayers.measured).disabled(m.samples.isEmpty)
                Toggle("Target",isOn:$m.studioLayers.target).disabled(m.samples.isEmpty)
                Toggle("Predicted",isOn:$m.studioLayers.predicted).disabled(m.prediction.isEmpty)

            } label:{Text("Layers").padding(.horizontal,6).frame(height:28).background(p.key,in:RoundedRectangle(cornerRadius:6)).overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.line))}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.horizontal,5).frame(height:29)
                .background(p.key,in:RoundedRectangle(cornerRadius:6))
                .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.line))
            Button("Compare"){m.studioLayers.compare.toggle()}.buttonStyle(PEQKey(p:p,on:m.studioLayers.compare))
            if wide {
                Button(m.studioLayers.filters ? "All filters":"Selected only"){m.studioLayers.filters.toggle();m.studioLayers.selected=true}
                    .buttonStyle(PEQKey(p:p,on:m.studioLayers.filters))
            }
            PEQProbeButton(g:m.studioProbe,p:p)
            Spacer(minLength:0)
            Picker("Y range",selection:$m.studioLayers.zoom){
                Text(wide ? "Auto range":"Auto").tag(0)
                ForEach([6,9,12,18,24,36],id:\.self){Text("±\($0) dB").tag($0)}
            }.labelsHidden().frame(width:wide ? 106:72)
        }.font(.system(size:12,weight:.semibold)).buttonStyle(PEQKey(p:p)).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func layer(_ title:String,_ ink:Color,_ flag:Binding<Bool>,_ line:String)->some View {
        Button {flag.wrappedValue.toggle()} label:{
            HStack(spacing:3) {
                Text((flag.wrappedValue ? "":"+ ")+line).foregroundStyle(ink)
                Text(title).foregroundStyle(flag.wrappedValue ? p.ink:p.soft)
            }
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(flag.wrappedValue ? "On":"Off")
    }
    private func traces(_ wide:Bool)->some View {
        HStack(spacing:wide ? 12:6) {
            if !m.samples.isEmpty {
                layer("Target",p.signal,$m.studioLayers.target,"╍")
                layer(m.splitOutput ? "Predicted L / R":"Predicted L + R",p.accent,$m.studioLayers.predicted,"━")
                layer("Measured",p.spectrum,$m.studioLayers.measured,"···")
            }
            layer(m.usingB ? "EQ B":"EQ A",p.soft,$m.studioLayers.combined,"━")
            if bank != nil {
                Text("╍ "+referenceName).foregroundStyle(p.soft)
                    .help("Dashed response shows enabled parametric filters before tone, preamp and playback matching")
            }
            Spacer(minLength:0)
            if !m.samples.isEmpty {
                Picker("Graph target",selection:$m.studioLayers.goal){
                    Text(m.profile.correction == nil ? "Source reference":"Applied · "+m.applied.target.rawValue).tag(TargetCurve?.none)
                    ForEach(TargetCurve.allCases.filter{$0 != .custom},id:\.self){Text($0.rawValue).tag(Optional($0))}
                }.labelsHidden().frame(width:wide ? 162:152).help("Graph reference only. Auto Flat settings stay unchanged.")
            }
        }.font(.system(size:wide ? 13:11,weight:.semibold))
    }
    private func metric(_ name:String,_ text:String,_ color:Color,_ wide:Bool)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(name).foregroundStyle(p.soft).font(.system(size:wide ? 12:10))
            Text(text).foregroundStyle(color).font(.system(size:wide ? 15:12,weight:.bold)).monospacedDigit()
        }.minimumScaleFactor(0.7).help(name+" · "+text)
    }
    @ViewBuilder private func readouts(_ wide:Bool)->some View {
        if let i=selected {
            let b=bands[i],v=m.parametricReadout(b)
            let sample=m.peqSample(b.hz)
            HStack(spacing:5){
                metric("Frequency",peqHz(b.hz),p.ink,wide)
                Spacer(minLength:0)
                metric(String(format:"Band %02d · ",i+1)+(b.channel==0 ? "Both":channels[b.channel]),v.single.map{studioText("%+.1f dB",$0)} ?? "Off",bandInk(i,p,text:true),wide)
                Spacer(minLength:0)
                metric(m.soloID==nil ? (m.usingB ? "Combined B":"Combined A"):"Solo",pair(v.left,v.right),p.ink,wide)
                if let bank {
                    let (l,r)=stereoResponse(bank.filters,b.hz,bank.key.rate)
                    Spacer(minLength:0)
                    metric(referenceName,abs(l-r)<0.005 ? studioText("L + R %+.2f dB",l):studioText("L %+.2f R %+.2f dB",l,r),p.soft,wide)
                }
                if let (goal,l,r)=sample {
                    Spacer(minLength:0)
                    metric("Target",studioText("%+.2f dB",goal),p.signal,wide)
                    Spacer(minLength:0)
                    metric("Predicted",pair(l,r),p.accent,wide)
                    Spacer(minLength:0)
                    metric("From target",pair(l-goal,r-goal),p.ink,wide)
                }
            }
        }
    }
    private func pair(_ a:Double,_ b:Double)->String {
        m.splitOutput ? studioText("L %+.2f R %+.2f dB",a,b):studioText("L + R %+.2f dB",a)
    }
    private var caption:some View {
        HStack {
            if let i=selected {Text(String(format:"▰ Δ Band %02d",i+1)).bold().foregroundStyle(bandInk(i,p))}
            Text((Headphones.item(m.profile.headphoneID)?.model ?? (m.samples.isEmpty ? m.profile.name:"HD 660S2 · oratory1990"))+" · relative dB").foregroundStyle(p.soft)
            Button {helpVisible=true} label:{Image(systemName:"info.circle")}.buttonStyle(.plain).accessibilityLabel("Response help")
            Spacer()
        }
    }
    private func filtersBar(_ wide:Bool)->some View {
        HStack(spacing:6){
            Text("Filters · \(bands.filter{$0.enabled}.count)/\(bands.count)").font(.headline).foregroundStyle(p.ink)
            Menu {
                Toggle("Compact rows",isOn:$m.studioSelection.compact)
                Toggle("Enabled only",isOn:$m.studioSelection.enabledOnly)
                Button("Select visible"){m.studioSelection.ids=Set(visibleBands.map(\.id))}
                Divider()
                Menu("Add bell here") {
                    ForEach([1,0,2],id:\.self){ch in
                        Button(ch==0 ? "Both":channels[ch]) {
                            m.addGraphBell(hz:selected.map{bands[$0].hz} ?? 1000,channel:ch,owner:m.key(m.usingB))
                        }
                    }
                }.disabled(m.parametricLocked || bands.count>=32)
                Button("Zero gains") {
                    guard m.audition==nil,!m.parametricLocked else{return}
                    m.edit("Zero gains") {
                        var all = bands
                        for i in all.indices where (!m.studioSelection.enabledOnly || all[i].enabled) && all[i].kind != 1 && !m.studioSelection.locked.contains(all[i].id) { all[i].gain = 0 }
                        m.profile.bands = all
                    }
                }.disabled(m.parametricLocked)
                Toggle("Bandwidth in octaves",isOn:$m.octaves)
            } label:{Image(systemName:"ellipsis.circle")}.fixedSize().accessibilityLabel("Filter options")

            Spacer(minLength:0)
            Button("Compact"){m.studioSelection.compact.toggle()}.buttonStyle(PEQKey(p:p,on:m.studioSelection.compact))
            Button("Enabled only"){m.studioSelection.enabledOnly.toggle()}.buttonStyle(PEQKey(p:p,on:m.studioSelection.enabledOnly))
            Picker("Sort filters",selection:$sortOrder) {
                Text("Band #").tag(0);Text("Frequency").tag(1);Text("Gain").tag(2)
            }.labelsHidden().frame(width:wide ? 115:85)
            Button {
                m.cancelEdit()
                m.refreshSelection()
                m.studioSelection.allLocked.toggle()
            } label:{Label(m.parametricLocked ? "Unlock":"Lock edits",systemImage:m.parametricLocked ? "lock.fill":"lock.open")}
            .buttonStyle(.plain).help("Protect parametric edits on this slot until you unlock or change outputs or slots")
        }.font(.caption).foregroundStyle(p.soft)
    }

    private func table(_ wide:Bool)->some View {
        VStack(spacing:0) {
            HStack(spacing:5) {
                Text("On").frame(width:24)
                Text("#").frame(width:23)
                Text("Shape").frame(width:wide ? 100:78,alignment:.leading)
                Text(wide ? "Frequency":"Hz").frame(maxWidth:.infinity)
                Text("Gain · dB").frame(maxWidth:.infinity)
                Button(m.octaves ? "Octaves ⇄":"Q ⇄"){m.octaves.toggle()}.buttonStyle(.plain).frame(maxWidth:.infinity)
                Text("Channel").frame(width:wide ? 166:82)

            }.font(.caption.weight(.medium)).foregroundStyle(p.soft).padding(.horizontal,6).padding(.trailing, NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for:.regular,scrollerStyle:.legacy):0).frame(height:25).background(p.inset)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:0) {
                        if m.studioSelection.enabledOnly && !bands.isEmpty && visibleBands.isEmpty {
                            HStack {
                                Text("No enabled filters").foregroundStyle(p.soft)
                                Button("Show all"){m.studioSelection.enabledOnly=false}
                                    .buttonStyle(PEQKey(p:p))
                            }.padding(.vertical,4)
                        }
                        ForEach(ordered) { b in
                            if let i=bands.firstIndex(where:{$0.id==b.id}) {row(i,b,wide).id(b.id)}
                        }
                    }
                }.onChange(of:m.selected,initial:true) { _,id in
                    if let id {reader.scrollTo(id)}
                }
            }
        }
    }

    private func width(_ b:Band) -> Double {m.octaves ? 2*asinh(0.5/b.q)/log(2) : b.q}

    private func row(_ i:Int,_ b:Band,_ wide:Bool) -> some View {
        let active = m.studioSelection.ids.count>1 ? m.studioSelection.ids.contains(b.id):m.selected==b.id
        let fixed=m.studioSelection.locked.contains(b.id)
        let fmt = EQNumberFormat()
        return HStack(spacing:5) {

            Toggle("Enable filter \(i+1)",isOn:m.filterBinding(b).enabled).labelsHidden().toggleStyle(.checkbox).frame(width:24).disabled(fixed || m.parametricLocked)
            Button {
                let flags=NSApp.currentEvent?.modifierFlags ?? []
                if flags.contains(.command),m.studioSelection.ids.isEmpty,let id=m.selected {m.studioSelection.ids=[id]}
                m.studioSelection.pick(b.id,in:ordered,modifiers:flags)
                if m.studioSelection.ids.contains(b.id) {m.selectFilter(b)}
                else if let next=bands.first(where:{m.studioSelection.ids.contains($0.id)}) {m.selectFilter(next)}
            } label:{
                HStack(spacing:5) {
                    Group {
                        if fixed {Image(systemName:"lock.fill").accessibilityLabel("Locked filter \(i+1)")}
                        else {Text(String(format:"%02d",i+1)).bold()}
                    }.foregroundStyle(bandInk(i,p,text:true)).frame(width:23)
                    HStack(spacing:4) {
                        Text(["∩","∪","⌟","⌜"][b.kind]).foregroundStyle(bandInk(i,p))
                        Text(filterShapes[b.kind])
                    }.frame(width:wide ? 100:78,alignment:.leading)
                    Text(wide ? peqHz(b.hz):fmt.format(b.hz)).frame(maxWidth:.infinity)
                    Text(b.kind == 1 ? "—":studioText("%+.1f",b.gain)+(wide ? " dB":"")).frame(maxWidth:.infinity)
                    Text(studioText("%.2f",width(b))).frame(maxWidth:.infinity)

                }.monospacedDigit().frame(height:m.studioSelection.compact ? 24:(wide ? 45:34)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
            StudioChannelRow(m:m,p:p,band:b,index:i,channel:m.filterBinding(b).channel,wide:wide)
                .frame(width:wide ? 166:82).disabled(fixed || m.parametricLocked)
        }.font(.system(size:wide ? 14:12)).padding(.horizontal,6).background(active ? bandInk(i,p).opacity(0.14):Color.clear)
            .overlay(alignment:.leading){bandInk(i,p).frame(width:3)}
            .overlay(alignment:.bottom){p.line.frame(height:1)}
            .contextMenu {
                Button(fixed ? "Unlock edits":"Lock edits"){
                    if fixed {m.studioSelection.locked.remove(b.id)} else {m.studioSelection.locked.insert(b.id)}
                }
                if !fixed && !m.parametricLocked {
                Button("Move up"){move(b,-1)}.disabled(i == 0)
                Button("Move down"){move(b,1)}.disabled(i+1 == bands.count)
                Button("Reset gain"){m.filterBinding(b).gain.wrappedValue = 0}.disabled(b.kind == 1)
                actions(b)
                }
            }
    }

    private func move(_ b:Band,_ step:Int) {
        guard let i=bands.firstIndex(where:{$0.id == b.id}),bands.indices.contains(i+step),!m.studioSelection.locked.contains(bands[i+step].id) else {return}
        m.edit("Move filter"){m.profile.bands.swapAt(i,i+step);m.selectFilter(b)}
    }
    @ViewBuilder private func actions(_ b:Band,spaced:Bool=false) -> some View {
        Button("Duplicate"){
            guard let i=bands.firstIndex(where:{$0.id == b.id}),bands.count<32 else{return}
            var copy=bands[i];copy.id=UUID()
            m.edit("Duplicate filter"){m.profile.bands.insert(copy,at:i+1);m.selectFilter(copy)}
        }.disabled(bands.count>=32)
        if spaced {Spacer()}
        Button("Remove",role:.destructive){
            guard let i=bands.firstIndex(where:{$0.id == b.id}) else{return}
            m.edit("Remove filter"){
                m.profile.bands.remove(at:i)
                if m.selected == b.id {m.selected=bands.isEmpty ? nil:bands[min(i,bands.count-1)].id}
            }
        }
    }

    private struct BandField:NSViewRepresentable {
        let box:NumberBox
        let wide:Bool
        func makeNSView(context:Context)->PrecisionField.Field {
            let field=PrecisionField.Field()
            field.isBordered=false
            field.drawsBackground=false
            field.alignment = .center
            field.delegate=field
            field.cell?.isScrollable=true
            field.setAccessibilityRole(.textField)
            field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            field.setContentHuggingPriority(.defaultLow,for:.horizontal)
            return field
        }
        func updateNSView(_ field:PrecisionField.Field,context:Context) {
            field.config=box
            field.font = .monospacedDigitSystemFont(ofSize:wide ? 16:14,weight:.semibold)
            field.isEnabled=context.environment.isEnabled
            field.setAccessibilityLabel(box.label)
            field.setAccessibilityHelp(box.helpText)
            if field.pending != nil && (!field.isEnabled || field.initial != box.value || field.contextKey != box.owner.map({ $0.key($0.usingB) })) { field.cancelWheel() }
            if field.currentEditor()==nil && field.pending==nil {field.display(box.value)}
        }
        static func dismantleNSView(_ field:PrecisionField.Field,coordinator:()){field.cancelWheel()}
    }

    private func shapeKey(_ kind:Int,_ binding:Binding<Band>,_ ink:Color,_ wide:Bool)->some View {
        let active=binding.wrappedValue.kind==kind
        return Button {binding.kind.wrappedValue=kind} label:{
            VStack(spacing:4) {
                Canvas {ctx,size in
                    ctx.scaleBy(x:size.width/44,y:size.height/22)
                    var path=Path()
                    let low:CGFloat=(kind==0 || kind==3) ? 17:4
                    let high:CGFloat=kind==0 ? 3:(kind==1 ? 18:(kind==2 ? 17:4))
                    path.move(to:CGPoint(x:1,y:low))
                    if kind<2 {
                        let a:CGFloat=kind==0 ? 6:9
                        let c:CGFloat=kind==0 ? 13:16
                        path.addLine(to:CGPoint(x:a,y:low))
                        path.addCurve(to:CGPoint(x:22,y:high),control1:CGPoint(x:a+10,y:low),control2:CGPoint(x:c,y:high))
                        path.addCurve(to:CGPoint(x:44-a,y:low),control1:CGPoint(x:44-c,y:high),control2:CGPoint(x:38-a-4,y:low))
                        path.addLine(to:CGPoint(x:43,y:low))
                    } else {
                        path.addLine(to:CGPoint(x:12,y:low))
                        path.addCurve(to:CGPoint(x:32,y:high),control1:CGPoint(x:23,y:low),control2:CGPoint(x:21,y:high))
                        path.addLine(to:CGPoint(x:43,y:high))
                    }
                    ctx.stroke(path,with:.color(active ? ink:p.ink),style:StrokeStyle(lineWidth:2.3,lineCap:.round))
                }.frame(width:36,height:20).accessibilityHidden(true)
                Text(filterShapes[kind]).font(.system(size:wide ? 12:11,weight:.semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }.frame(minWidth:0,maxWidth:.infinity).frame(height:56)
            .foregroundStyle(active ? ink:p.ink)
            .background(active ? ink.opacity(0.12):p.inset,in:RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(active ? ink:p.line))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(filterShapes[kind])
        .accessibilityAddTraits(active ? .isSelected:[])
    }

    private func bandCell(_ axis:DialAxis,_ box:NumberBox,_ wide:Bool)->some View {
        let name=axis == .frequency ? "Frequency":(axis == .gain ? "Gain":(m.octaves ? "Octaves":"Q factor"))
        return VStack(spacing:5) {
            if axis == .q {
                Button(name){m.octaves.toggle()}.buttonStyle(.plain).help("Switch Q factor and bandwidth in octaves")
            } else {Text(name)}
            FilterCanvas(m:m,p:p,dial:true,parameter:axis).frame(height:wide ? 101:70)
            BandField(box:box,wide:wide)
                .frame(height:wide ? 21:18).padding(.horizontal,3).frame(height:34)
                .background(p.key,in:RoundedRectangle(cornerRadius:6))
                .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(p.line).allowsHitTesting(false))
                .padding(.horizontal,wide ? 5:2)
                .contextMenu {Button(box.resetTitle){box.commit(box.reset)}}
                .accessibilityAction(named:Text(box.resetTitle)){box.commit(box.reset)}
                .help(box.helpText)
            Text(axis == .frequency ? "Hz":(axis == .gain ? "dB":(m.octaves ? "oct":"Q"))).font(.system(size:12))
        }.font(.system(size:wide ? 13:12,weight:.semibold)).foregroundStyle(p.soft)
        .frame(minWidth:0,maxWidth:.infinity)
    }

    private func inspectorFooter(_ b:Band)->some View {
        HStack {actions(b,spaced:true)}.buttonStyle(StudioKey(p:p)).disabled(locked)
            .frame(maxWidth:.infinity,alignment:.leading).padding(14)
    }

    private func inspector(_ i:Int,_ b:Band,_ wide:Bool) -> some View {
        let binding=m.filterBinding(b)
        let ink=bandInk(i,p)
        let q=Binding<Double>(get:{width(binding.wrappedValue)},set:{v in
            binding.q.wrappedValue=m.octaves ? min(30,max(0.1,0.5/sinh(v*log(2)/2))) : v
        })
        let label="Filter \(i+1) "
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Circle().fill(ink).frame(width:13,height:13)
                Text(studioText("Band %02d",i+1)).font(.system(size:wide ? 23:18,weight:.bold)).tracking(-0.6)
                Spacer(minLength:0)
                Button {binding.enabled.wrappedValue.toggle()} label:{
                    HStack(spacing:5) {
                        Circle().fill(b.enabled ? p.accent:p.soft).frame(width:10,height:10)
                        Text(b.enabled ? "Enabled":"Disabled").font(.system(size:wide ? 13:11,weight:.semibold)).fixedSize()
                    }.padding(.horizontal,wide ? 10:5).frame(height:30)
                    .foregroundStyle(b.enabled ? p.accent:p.soft)
                    .background(b.enabled ? p.selected:p.inset,in:RoundedRectangle(cornerRadius:6))
                    .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(b.enabled ? p.hot:p.line))
                }.buttonStyle(.plain).disabled(locked).accessibilityLabel("Enable filter \(i+1)").accessibilityValue(b.enabled ? "On":"Off")
            }
            if locked && !m.parametricLocked {
                Button("Unlock edits"){m.studioSelection.locked.remove(b.id)}.buttonStyle(StudioKey(p:p,small:true))
            }
            Group {
                Text("Filter shape").font(.system(size:13,weight:.semibold)).foregroundStyle(p.soft).padding(.top,18).padding(.bottom,9)
                HStack(spacing:4) {ForEach(0..<4) {kind in shapeKey(kind,binding,ink,wide)}}
                HStack(spacing:wide ? 6:1) {
                    bandCell(.frequency,NumberBox(value:binding.hz,limits:10...m.maxHz,step:1,label:label+"frequency in Hz",defaultValue:1000,owner:m),wide)
                    bandCell(.gain,NumberBox(value:binding.gain,limits:-24...24,step:0.1,label:label+"gain in dB",owner:m),wide)
                        .disabled(b.kind==1).opacity(b.kind==1 ? 0.5:1)
                    bandCell(.q,NumberBox(value:q,limits:m.octaves ? 0.05...5:0.1...30,step:0.01,label:label+(m.octaves ? "width in octaves":"Q factor"),defaultValue:m.octaves ? 2*asinh(0.5/1.414)/log(2):1.414,owner:m),wide)
                        .id(m.octaves)
                }.padding(.horizontal,-6).padding(.top,22)
                if b.kind==1 { Text("Fixed notch depth").font(.caption).foregroundStyle(p.soft) }
                HStack(spacing:wide ? 12:4) {
                    Text("Filter").font(.system(size:13,weight:.semibold))
                    HStack(spacing:1) {
                        ForEach([1,0,2],id:\.self) { channel in
                            let name=channel==0 ? "Both":channels[channel]
                            Button {binding.channel.wrappedValue=channel} label:{Text(name).frame(maxWidth:.infinity)}
                                .buttonStyle(StudioKey(p:p,active:b.channel==channel,flat:b.channel != channel,small:!wide))
                                .accessibilityLabel("Filter channel · "+name)
                                .accessibilityAddTraits(b.channel==channel ? .isSelected:[])
                        }
                    }.padding(3).background(p.inset,in:RoundedRectangle(cornerRadius:8)).help("Assign this filter to an ear")
                }.padding(.top,wide ? 18:10)
            }.disabled(locked)
        }.padding(.bottom,wide ? 12:4).padding(.horizontal,wide ? 18:12).padding(.top,wide ? 16:12)
    }
}

enum DialAxis:String {case gain="Gain",frequency="Hz",q="Q"}
private struct FilterCanvas: NSViewRepresentable {
    @ObservedObject var m:Model
    let p:StudioPalette
    let dial:Bool
    var parameter:DialAxis = .gain
    var layers=StudioLayers()
    var bank:ReferenceBank?
    @Environment(\.isEnabled) var enabled
    func makeNSView(context:Context)->ParametricSurface {ParametricSurface()}
    func updateNSView(_ v:ParametricSurface,context:Context) {
        v.m=m;v.parameter=parameter;v.p=p;v.layers=layers;v.dial=dial;v.enabled=enabled
        v.prepareReference(bank)
        v.focusRingType = .exterior
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(dial ? .slider:.image)
        v.setAccessibilityLabel(dial ? "Selected filter "+parameter.rawValue:"Parametric EQ response. Use filter rows to select and edit.")
        v.setAccessibilityEnabled(enabled)
        v.setAccessibilityValue(dial ? v.dialValue:nil)
        v.needsDisplay=true
    }
}

final class ParametricSurface: NSView {
    weak var m: Model?
    var p=StudioPalette(dark:false)
    var layers=StudioLayers()
    var parameter:DialAxis = .gain
    var dialValue:Double? {
        guard let b=selected else{return nil}
        switch parameter {case .frequency:return b.hz;case .gain:return b.gain;case .q:return b.q}
    }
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
    private var pointer:CGPoint?
    private var tracking:NSTrackingArea?
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let tracking {removeTrackingArea(tracking)}
        let area=NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow],owner:self,userInfo:nil)
        tracking=area;addTrackingArea(area)
    }
    override func mouseMoved(with event:NSEvent){
        guard !dial else{return}
        let pt=convert(event.locationInWindow,from:nil)
        if let m,m.studioProbe.following {
            pointer=nil
            m.studioProbe.follow(plot.contains(pt) ? low*pow(top/low,(pt.x-plot.minX)/plot.width):nil,m)
            return
        }
        pointer=plot.contains(pt) ? pt:nil;needsDisplay=true
    }
    override func mouseExited(with event:NSEvent){
        if !dial,let m {m.studioProbe.follow(nil,m)}
        pointer=nil;needsDisplay=true
    }
    private var referenceCache:ReferenceKey?
    private var referenceL=[Double](),referenceR=[Double]()
    private var referenceRevision = -1
    fileprivate func prepareReference(_ bank:ReferenceBank?){
        guard !dial,let m,let bank else {
            referenceL=[];referenceR=[];referenceRevision = -1;referenceCache=nil;return
        }
        guard referenceCache != bank.key || referenceRevision != m.baseRevision else{return}
        referenceCache=bank.key
        let filters=bank.filters
        let ref=m.frequencies.map{stereoResponse(filters,$0,m.rate)}
        referenceL=ref.map{$0.0}
        referenceR=filters.contains(where:{$0.channel != 0}) ? ref.map{$0.1}:[]
        referenceRevision=m.baseRevision
    }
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
        CGPoint(x:x(min(top,max(low,b.hz)),low,log(top/low)),y:min(plot.maxY,max(plot.minY,y(b.kind==1 ? 0:b.gain))))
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
    private struct BellRequest {
        let owner:EditKey
        let hz:Double
    }
    override func menu(for event:NSEvent)->NSMenu? {
        guard !dial,enabled,let m,!m.parametricLocked,!m.listening,m.audition==nil else {return nil}
        let pt=convert(event.locationInWindow,from:nil)
        guard plot.contains(pt) else {return nil}
        let f=low*pow(top/low,(pt.x-plot.minX)/plot.width)
        let hz=min(top,max(low,(f*10).rounded()/10))
        let menu=NSMenu()
        menu.autoenablesItems=false
        let heading=menu.addItem(withTitle:"Add bell · "+EQNumberFormat().format(hz)+" Hz · 0 dB · Q 2",action:nil,keyEquivalent:"")
        heading.isEnabled=false
        for channel in [1,0,2] {
            let item=menu.addItem(withTitle:channel==0 ? "Both":channels[channel],action:#selector(insertBell(_:)),keyEquivalent:"")
            item.tag=channel
            item.target=self
            item.representedObject=BellRequest(owner:m.key(m.usingB),hz:hz)
            item.isEnabled=m.profile.bands.count<32
        }
        return menu
    }
    @objc private func insertBell(_ item:NSMenuItem) {
        guard enabled,let request=item.representedObject as? BellRequest else {return}
        m?.addGraphBell(hz:request.hz,channel:item.tag,owner:request.owner)
    }
    override func mouseDown(with event:NSEvent) {
        guard enabled,let m,!m.listening else{return}
        window?.makeFirstResponder(self)
        let pt=convert(event.locationInWindow,from:nil)
        if !dial,m.studioProbe.following {
            if plot.contains(pt) {m.studioProbe.pin(low*pow(top/low,(pt.x-plot.minX)/plot.width),m)}
            return
        }
        if !dial,plot.contains(pt),m.studioProbe.picking || m.studioProbe.running {
            m.studioProbe.pick(low*pow(top/low,(pt.x-plot.minX)/plot.width));return
        }
        let b:Band
        if dial {
            guard let s=selected,parameter != .gain || s.kind != 1 else{return}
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
        m.studioSelection.ids=[b.id];m.studioSelection.anchor=b.id
        m.selectFilter(b)
        guard !m.parametricLocked,!m.studioSelection.locked.contains(b.id) else{return}
        if event.clickCount == 2 {
            if dial && parameter == .frequency {m.filterBinding(b).hz.wrappedValue=1000}
            else if dial && parameter == .q {m.filterBinding(b).q.wrappedValue=1.414}
            else if b.kind != 1 {m.filterBinding(b).gain.wrappedValue=0}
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
        if dial && parameter != .gain {
            let move=dy/(d.flags.contains(.shift) ? 10:1)
            if parameter == .frequency {b.hz=min(m.maxHz,max(10,(b.hz*pow(2,move/30)*10).rounded()/10))}
            else {b.q=min(30,max(0.1,(b.q*pow(2,move/42)*1000).rounded()/1000))}
        } else if !dial && d.flags.contains(.option) {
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
        guard let m,let b=selected,enabled,dial,!m.studioSelection.locked.contains(b.id) else{return false}
        if parameter == .frequency {m.filterBinding(b).hz.wrappedValue=min(m.maxHz,max(10,b.hz+n*10));return true}
        if parameter == .q {m.filterBinding(b).q.wrappedValue=min(30,max(0.1,b.q+n/10));return true}
        guard b.kind != 1 else{return false}
        m.filterBinding(b).gain.wrappedValue=min(24,max(-24,b.gain+n));return true
    }
    override func accessibilityPerformIncrement()->Bool {step(0.1)}
    override func accessibilityPerformDecrement()->Bool {step(-0.1)}
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 && owns {end(true);return}
        if !dial,enabled,let m,let b=selected,let i=m.profile.bands.firstIndex(where:{$0.id==b.id}) {
            if event.keyCode==123 || event.keyCode==124 {
                let j=i+(event.keyCode==124 ? 1:-1)
                var target=j
                while m.profile.bands.indices.contains(target),m.studioSelection.enabledOnly,!m.profile.bands[target].enabled {target += event.keyCode==124 ? 1:-1}
                if m.profile.bands.indices.contains(target) {
                    m.studioSelection.ids=[]
                    m.selectFilter(m.profile.bands[target])
                }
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
            let fraction:Double
            switch parameter {
            case .gain:fraction=(selected?.gain ?? 0)/24
            case .frequency:fraction=2*log((selected?.hz ?? 1000)/10)/log(m.maxHz/10)-1
            case .q:fraction=2*log((selected?.q ?? 1)*10)/log(300)-1
            }
            let angle=max(-1,min(1,fraction))*Double.pi*0.76
            c.setStrokeColor(NSColor(m.profile.bands.firstIndex(where:{$0.id==m.selected}).map{bandInk($0,p)} ?? p.hot).cgColor);c.setLineWidth(3.5);c.setLineCap(.round)
            if angle != 0 {
                c.addArc(center:.zero,radius:52,startAngle:-Double.pi/2,endAngle:angle-Double.pi/2,clockwise:angle<0);c.strokePath()
            }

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
        let covered = !(layers.measured || layers.predicted || layers.target) ? [] : m.samples.indices.filter { m.measuredRange.contains(m.samples[$0].0) && (lo...hi).contains(m.samples[$0].0) }
        var references=[([Double],Color,[CGFloat])]()
        if layers.measured {references.append((m.samples.map{$0.1},p.soft,[2,3]))}
        if layers.target {references.append((m.peqTarget,p.signal,[6,3]))}
        if layers.predicted {
            references.append((m.prediction.map{$0.0},p.accent,[]))
            if m.splitOutput {references.append((m.prediction.map{$0.1},p.accent,[3,3]))}
        }
        if !owns {
            var minDB=0.0,maxDB=0.0
            func include(_ db:Double) {
                if db.isFinite {minDB=min(minDB,db);maxDB=max(maxDB,db)}
            }
            for v in referenceL {include(v)}
            for v in referenceR {include(v)}
            for (values,_,_) in references {
                for index in covered where values.indices.contains(index) {include(values[index])}
            }
            if layers.combined {
                for j in frequencies.indices where frequencies[j]>=lo && frequencies[j]<=hi {
                    include(left[j]);include(right[j])
                }
            }
            for (i,b) in m.profile.bands.enumerated() {
                if b.kind != 1 {include(b.gain)}
                if layers.filters || (layers.selected && b.id==m.selected),let values=m.shapes[i] {
                    for j in values.indices where frequencies.indices.contains(j) && frequencies[j]>=lo && frequencies[j]<=hi {include(values[j])}
                }
            }
            if layers.zoom==0 && !covered.isEmpty {
                let extent=max(abs(minDB),abs(maxDB))+0.5
                let step=([2,3,4,6,8,10,12,16,20,24,32,48,64,96,128].first {Double($0*3)>=extent} ?? Int(ceil(extent/3)))
                axis=DBAxis(ticks:(-3)...3,step:step)
            } else {axis=layers.zoom==0 ? DBAxis(low:minDB,high:maxDB):DBAxis(zoom:layers.zoom)}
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
                line(CGPoint(x:pos,y:r.minY),CGPoint(x:pos,y:r.maxY),[1,2,5].contains(n) ? p.grid:p.grid.opacity(0.34))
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
        for (values,color,dash) in references {
            c.setStrokeColor(NSColor(color).cgColor);c.setLineWidth(dash.isEmpty ? 2.6:1.8);c.setLineDash(phase:0,lengths:dash)
            var first=true
            for j in covered where values.indices.contains(j) && values[j].isFinite {
                let pt=CGPoint(x:x(m.samples[j].0,lo,span),y:y(values[j]))
                if first {c.move(to:pt);first=false} else {c.addLine(to:pt)}
            }
            c.strokePath()
        }
        c.setLineDash(phase:0,lengths:[])
        if layers.filters {
            for i in m.profile.bands.indices {
                guard m.profile.bands[i].enabled,m.soloID==nil || m.soloID==m.profile.bands[i].id,let values=m.shapes[i],let start=frequencies.first,let end=frequencies.last else {continue}
                let ink=bandInk(i,p)
                c.move(to:CGPoint(x:x(start,lo,span),y:y(0)))
                for (f,g) in zip(frequencies,values) where f>0 && g.isFinite {c.addLine(to:CGPoint(x:x(f,lo,span),y:y(g)))}
                c.addLine(to:CGPoint(x:x(end,lo,span),y:y(0)))
                c.closePath();c.setFillColor(NSColor(ink).withAlphaComponent(0.10).cgColor);c.fillPath()
                trace(values,ink,[],1)
            }
        }
        if !referenceL.isEmpty {trace(referenceL,p.soft,[7,4],2)}
        if !referenceR.isEmpty {trace(referenceR,p.soft,[2,4],2)}
        if layers.combined {
            trace(left,layers.predicted && !covered.isEmpty ? p.soft:p.accent,[],2.5)
            if m.splitOutput {trace(right,p.signal,[2,3],2)}
        }
        if let i=m.profile.bands.firstIndex(where:{$0.id==m.selected}) {
            let ink=bandInk(i,p),pos=point(m.profile.bands[i]).x
            if layers.selected,m.profile.bands[i].enabled,let shape=m.shapes[i] {trace(shape,ink,[],2.5)}
            c.setLineDash(phase:0,lengths:[3,3])
            line(CGPoint(x:pos,y:r.minY),CGPoint(x:pos,y:r.maxY),ink,1)
        }
        c.restoreGState()
        if !owns,let pt=pointer,r.contains(pt) {
            let f=lo*exp((pt.x-r.minX)*span/r.width)
            let point=stereoResponse(m.profile.bands.filter{$0.enabled && (m.soloID==nil || m.soloID==$0.id)}.map{$0.filter(m.rate)},f,m.rate)
            let text=m.splitOutput ? studioText("%.1f Hz   L %+.1f  R %+.1f dB",f,point.0,point.1):studioText("%.1f Hz   %+.2f dB",f,point.0)
            let center=CGPoint(x:min(r.maxX-117,max(r.minX+117,pt.x)),y:pt.y<r.midY ? r.maxY-15:r.minY+15)
            line(CGPoint(x:pt.x,y:r.minY),CGPoint(x:pt.x,y:r.maxY),p.soft)
            c.setFillColor(NSColor(p.ink).cgColor);c.fill(CGRect(x:center.x-114,y:center.y-11,width:228,height:22))
            label(text,center,p.reverse)
        }
        func handle(_ i:Int,_ b:Band) {
            var a=point(b)
            a.y=min(r.maxY,max(r.minY,a.y))
            let active=m.selected==b.id
            if active,layers.predicted,let (_,left,right)=m.peqSample(b.hz) {
                for db in m.splitOutput ? [left,right]:[left] {
                    let h=y(db)
                    if h>=r.minY && h<=r.maxY {
                        let dot=CGRect(x:a.x-4,y:h-4,width:8,height:8)
                        c.setFillColor(NSColor(p.signal).cgColor);c.fillEllipse(in:dot)
                        c.setStrokeColor(NSColor(p.plot).cgColor);c.setLineWidth(1.5);c.strokeEllipse(in:dot)
                    }
                }
            }
            let box=CGRect(x:a.x-10,y:a.y-10,width:20,height:20)
            if active {c.setFillColor(NSColor(bandInk(i,p)).withAlphaComponent(0.30).cgColor);c.fillEllipse(in:box.insetBy(dx:-6,dy:-6))}
            c.setFillColor(NSColor(active ? bandInk(i,p):p.plot).cgColor);c.fillEllipse(in:box)
            c.setStrokeColor(NSColor(b.enabled ? bandInk(i,p):p.soft).cgColor);c.setLineWidth(2);c.strokeEllipse(in:box)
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

private func peqHz(_ f:Double)->String {
    f>=1000 ? EQNumberFormat().format(f/1000)+" kHz":EQNumberFormat().format(f)+" Hz"
}
// Observe the disclosure locally so sweep ticks never invalidate the editor.
private struct GeneratorReveal:View {
    @ObservedObject var g:StudioProbeState
    let reader:ScrollViewProxy
    var body:some View {
        Color.clear.allowsHitTesting(false)
            .onChange(of:g.expanded) { _,open in
                if open {reader.scrollTo("generator",anchor:.top)}
            }
    }
}
private struct GraphListenButton:View {
    @ObservedObject var g:StudioProbeState
    let p:StudioPalette
    let blocked:Bool
    var body:some View {
        if g.running && !g.following {
            Button("Stop generator"){g.stop()}
                .buttonStyle(PEQKey(p:p,on:true))
                .accessibilityIdentifier("peq.stopGenerator")
                .help("Stop with Space or Escape")
        } else {
            Button(g.following ? "Stop listening":"Listen on graph") {
                if g.following {g.stop()} else {g.arm()}
            }
            .buttonStyle(PEQKey(p:p,on:g.following))
            .fixedSize()
            .disabled(!g.following && blocked)
            .accessibilityIdentifier("peq.listenOnGraph")
            .help(g.following ? "Exit with Space or Escape. Leave the graph to mute.":"Lower volume first. Move over the graph to hear a sine, then click to pin.")
        }
    }
}
private struct GraphListeningBar:View {
    let m:Model
    @ObservedObject var g:StudioProbeState
    let p:StudioPalette
    let wide:Bool
    var body:some View {
        if g.following || g.expanded || !g.issue.isEmpty {
            HStack(spacing:6) {
                if g.following {
                    if g.pinned {
                        Text(studioText("%.1f Hz",g.hz)).monospacedDigit().bold()
                        Button("Retry"){g.arm()}.buttonStyle(PEQKey(p:p))
                    } else {
                        Text(g.correction == nil ? "Click to pin":"Click to apply")
                        Text(wide ? "Sine · "+String(min(g.level,-54))+" dBFS · Lower volume first":"Lower volume first")
                            .foregroundStyle(p.accent)
                    }
                    Spacer(minLength:0)
                    if m.parametricLocked || m.profile.bands.count>=32 {
                        Text(m.parametricLocked ? "Unlock edits to add a band":"32 bands · Remove one to add a band")
                            .foregroundStyle(p.accent).lineLimit(2)
                    } else {
                        ForEach(HeardShape.allCases,id:\.self){shape in
                            Button(shape.rawValue){g.choose(shape,m)}
                                .buttonStyle(PEQKey(p:p,on:g.correction==shape))
                                .help(shape.hint+" · Q "+String(shape.q(g.hz)))
                                .accessibilityLabel(shape.rawValue+", "+shape.hint)
                        }
                    }
                } else {
                    let signal=g.wave=="Sine" ? g.wave:g.wave+" noise"
                    let monitor=["Selected","All Enabled","Bypass"][g.mode]
                    let ear=["Both","Left","Right"][g.ear]
                    Text(g.issue.isEmpty ? "\(signal) · \(g.level) dBFS · \(monitor) · \(ear) · Lower volume first":g.issue)
                        .foregroundStyle(p.accent).lineLimit(2)
                    Spacer(minLength:0)
                }
            }.font(.system(size:12)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.85)
        }
    }
}
private struct PEQProbeButton:View {
    @ObservedObject var g:StudioProbeState
    let p:StudioPalette
    var body:some View {
        Button("∿ Generator"){g.expanded.toggle();if !g.expanded {g.stop()}}
            .buttonStyle(PEQKey(p:p,on:g.expanded))
            .accessibilityLabel("Generator")
            .accessibilityValue(g.expanded ? "Expanded":"Collapsed")
            .help(g.expanded ? "Stop and collapse the generator":"Show tone and noise controls below the selected band")
    }
}
private struct PEQKey:ButtonStyle {
    let p:StudioPalette
    var primary=false,accent=false,on=false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c:Configuration)->some View {
        c.label.font(.system(size:primary || accent ? 14:12,weight:.semibold))
            .padding(.horizontal,7).frame(height:primary || accent ? 34:29)
            .foregroundStyle(primary ? Color.black:(on || accent ? p.accent:p.ink))
            .background(primary ? p.hot:(on || c.isPressed ? p.inset:p.key),in:RoundedRectangle(cornerRadius:6))
            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(primary ? p.hot:(on ? p.accent:p.line)))

            .opacity(enabled ? 1:0.55)
            .accessibilityAddTraits(on ? .isSelected:[])
    }
}
extension Model {
    var peqTarget:[Double] {
        guard let goal=studioLayers.goal else{
            if profile.correction==nil {return CalibrationCatalog.shared.target(profile.headphoneID) ?? HDMeasurement.harman}
            return targetValues
        }
        var config=applied
        config.target=goal
        config.calibration=nil
        return config.values(profile.headphoneID)
    }
    func peqSample(_ f:Double)->(Double,Double,Double)? {
        guard measuredRange.contains(f),let j=samples.firstIndex(where:{$0.0>=f}) else{return nil}
        let goals=peqTarget
        guard goals.indices.contains(j),prediction.indices.contains(j) else{return nil}
        let i=max(0,j-1)
        let t=i==j ? 0:log(f/samples[i].0)/log(samples[j].0/samples[i].0)
        func mix(_ x:Double,_ y:Double)->Double{x+t*(y-x)}
        return (mix(goals[i],goals[j]),mix(prediction[i].0,prediction[j].0),mix(prediction[i].1,prediction[j].1))
    }
}
