import SwiftUI
import AppKit

private typealias LibraryState<T> = SwiftUI.State<T>

extension Model {
    /// Inactive EQ previews are local drafts. No device or tap is needed to keep one.
    @discardableResult func keepStudioAudition() -> Bool {
        guard let preview=audition, !listening, preview.key==key(usingB), preview.route==route else {
            endAudition()
            return false
        }
        if live {
            endAudition(keep:true)
        } else {
            endAudition()
            choose(preview.candidate,preserveBypass:true)
        }
        return profile==preview.candidate
    }
}

extension HeadphoneEntry {
    var studioCanFit:Bool {
        offset != nil && CalibrationCatalog.shared.target(id) != nil
    }
}

struct StudioLibrary:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @StateObject private var search:LibrarySearch
    @LibraryState private var pinned=false
    @LibraryState private var replacement:Replacement?
    @LibraryState private var brands=false
    @LibraryState private var details=false
    @LibraryState private var measurements=false
    @LibraryState private var editing:HeadphoneEntry?

    init(m:Model,p:StudioPalette) {
        self.m=m
        self.p=p
        _search=StateObject(wrappedValue:LibrarySearch(selected:m.profile.headphoneID ?? CalibrationCatalog.starter))
    }

    private struct Replacement {
        let source:HeadphoneEntry
        let slot:EditKey
        let profile:Profile
        let calibrate:Bool
        let auditioning:Bool
    }

    private func commit(_ request:Replacement) {
        guard m.key(m.usingB)==request.slot, m.profile==request.profile,
              !m.listening, request.auditioning == (m.audition != nil) else {return}
        if request.auditioning {
            guard m.audition?.candidate.headphoneID==request.source.id, m.keepStudioAudition() else {return}
        } else {
            m.choose(request.source.profile)
        }
        m.showStudio(request.calibrate ? .flat:.personal)
    }

    private func use(_ entry:HeadphoneEntry,calibrate:Bool=false) {
        let next=Replacement(source:entry,slot:m.key(m.usingB),profile:m.profile,
                             calibrate:calibrate,auditioning:m.audition != nil)
        if m.dirty || (m.hasFit && m.pending) {replacement=next}
        else {commit(next)}
    }

    private var results:[String] {
        search.matches.compactMap { item in
            if pinned && !m.favorites.contains(item.id) {return nil}
            if search.measuredOnly && !item.studioCanFit {return nil}
            return item.id
        }
    }

    private func reset(){
        search.brand=""
        search.query=""
        search.measuredOnly=false
        pinned=false
        search.selection=m.profile.headphoneID ?? CalibrationCatalog.starter
    }

    var body:some View {
        let ids=results
        GeometryReader { area in
            let wide=area.size.width>=1100
            HStack(spacing:wide ? 16:12){
                catalog(ids,wide)
                    .frame(width:area.size.width*(wide ? 0.555:0.505))
                    .studioPanel(p)
                    .disabled(m.audition != nil)
                Group {
                    if let item=Headphones.item(m.audition?.candidate.headphoneID ?? search.selection),
                       m.audition != nil || ids.contains(item.id) {
                        detail(item,wide,area.size.height)
                    } else {
                        VStack(spacing:12) {
                            Image(systemName:"headphones").font(.largeTitle)
                            Text("Select a headphone preset")
                        }.foregroundStyle(p.soft)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }.studioPanel(p)
            }
        }
        .onChange(of:ids,initial:true){_,current in
            if !current.contains(where:{$0==search.selection}) {search.selection=current.first}
        }
        .onDisappear {m.endAudition()}
        .sheet(item:$editing) { entry in
            StudioCopyEditor(m:m,entry:entry,p:p)
        }
        .confirmationDialog("Replace the tuning in "+m.slotName+"?",isPresented:Binding(
            get:{replacement != nil},set:{if !$0 {replacement=nil}}),titleVisibility:.visible,presenting:replacement){ request in
            Button("Use "+request.source.model,role:.destructive){commit(request)}
            Button("Cancel",role:.cancel){}
        } message:{_ in Text("Unsaved tuning changes will be replaced. Undo restores the previous tuning.")}
    }

    private func catalog(_ ids:[String],_ wide:Bool)->some View {
        VStack(alignment:.leading,spacing:wide ? 14:10) {
            HStack {
                Text("Headphones").font(.system(size:wide ? 21:18,weight:.bold))
                StudioSectionHelp(title:"Headphones",text:"Select a source to preview its preset. Edit a copy without changing playback. Audition temporarily replaces the sound when Live EQ is on. Auto Flat requires a compatible measurement.",p:p)
                Spacer()
                badge(Headphones.entries.count.formatted()+" presets",p.soft)
            }
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(p.soft)
                TextField("Search model, brand or source",text:$search.query)
                    .textFieldStyle(.plain)
                if !search.query.isEmpty {
                    Button {search.query=""} label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }.padding(.horizontal,10).frame(height:36)
                .background(p.key,in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(p.line))
            HStack(spacing:wide ? 12:7) {
                Button {brands=true} label:{
                    HStack {
                        Text(search.brand.isEmpty ? "All brands":search.brand).truncationMode(.middle)
                        Spacer(minLength:2)
                        Image(systemName:"chevron.down").font(.caption)
                    }
                }.buttonStyle(StudioKey(p:p,small:true)).frame(maxWidth:220)
                    .popover(isPresented:$brands) {
                        CatalogTable(ids:[""]+Headphones.brands,selection:Binding(get:{search.brand},set:{
                            search.brand=$0 ?? "";brands=false
                        }),height:30,label:"Brands"){ brand in
                            Text(brand.isEmpty ? "All brands":brand)
                                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10)
                        }.frame(width:265,height:320).studioPopup(p)
                    }
                Toggle("Auto Flat",isOn:$search.measuredOnly).fixedSize()
                Toggle("Favorites",isOn:$pinned).fixedSize()
                Button("Clear",action:reset).buttonStyle(StudioKey(p:p,flat:true,small:true))
            }.toggleStyle(.checkbox).font(.system(size:12))
            Text("Built-in · "+ids.count.formatted()+" results").foregroundStyle(p.soft).font(.system(size:12,design:.monospaced))
            if ids.isEmpty {
                VStack(spacing:14) {
                    Text(pinned && m.favorites.isEmpty ? "No favorites yet":"No matching presets").foregroundStyle(p.soft)
                    Button("Clear filters",action:reset).buttonStyle(StudioKey(p:p))
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                CatalogTable(ids:ids,selection:$search.selection,height:56,label:"Headphone presets",studio:p){id in
                    if let entry=Headphones.item(id) {
                        StudioLibraryRow(m:m,search:search,entry:entry)
                    }
                }.id(p.dark)
            }
        }.padding(wide ? 20:12)
    }

    private static let art=Bundle.main.url(forResource:"StudioHeadset",withExtension:"png").flatMap(NSImage.init(contentsOf:))

    @ViewBuilder private func sourcePicker(_ entry:HeadphoneEntry) -> some View {
        let choices=(CalibrationCatalog.groups[entry.model] ?? []).filter {
            $0.brand==entry.brand && $0.studioCanFit && $0.id != entry.id
        }
        if choices.isEmpty || m.audition != nil {
            Text(entry.source+" · "+entry.fixture).font(.callout).foregroundStyle(p.soft)
        } else {
            Menu(entry.source+" · "+entry.fixture) {
                ForEach(choices){source in
                    Button(source.source+" · "+source.fixture) {
                        // Source-specific searches and pinned filters may hide the requested row.
                        if !results.contains(source.id) {
                            if pinned && !m.favorites.contains(source.id) {pinned=false}
                            if !search.matches.contains(where:{$0.id==source.id}) {search.query=entry.model}
                        }
                        search.selection=source.id
                    }
                }
            }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
            .accessibilityLabel("Preview measurement source")
            .accessibilityValue(entry.source+" · "+entry.fixture)
            .help("Preview another measurement for this model. Playback stays unchanged.")
        }
    }

    private func detail(_ entry:HeadphoneEntry,_ wide:Bool,_ height:CGFloat)->some View {
        let roomy=wide && height>570
        let fit=entry.studioCanFit
        let auditioning=m.audition != nil
        return VStack(alignment:.leading,spacing:roomy ? 14:9) {
            HStack {
                Text("Preview").font(.system(size:wide ? 21:18,weight:.bold))
                Spacer()
                if !auditioning {
                    Button("Edit"){editing=entry}
                        .help("Edit a copy before loading it")
                        .accessibilityLabel("Edit a copy of this headphone preset")
                }
                Button("Details") { details=true }
                    .popover(isPresented:$details) {
                        PublishedHeadphoneDetails(entry:entry,p:p).id(entry.id).studioPopup(p)
                    }
                Text("Slot "+m.slotName+(m.dirty ? " · Modified":"")).foregroundStyle(p.soft).font(.caption)
            }
            HStack(spacing:12) {
                if let art=Self.art {
                    Image(nsImage:art).resizable().scaledToFit().padding(5)
                        .frame(width:roomy ? 126:78,height:roomy ? 88:60)
                        .background(p.inset,in:RoundedRectangle(cornerRadius:8))
                        .accessibilityHidden(true)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(entry.brand.uppercased()).font(.system(size:10,weight:.bold)).tracking(1).foregroundStyle(p.soft)
                    Text(entry.model).font(.system(size:wide ? 19:16,weight:.bold)).lineLimit(2).help(entry.model)
                    sourcePicker(entry)
                }
            }
            HStack {
                Capsule().fill(p.accent).frame(width:15,height:3)
                Text(auditioning && m.bypassed ? "Preset response · inactive":"Filter response").font(.caption).foregroundStyle(p.soft)
                Spacer()
                badge(fit ? "Auto Flat available":"EQ only",fit ? p.signal:p.soft)
            }
            StudioProfilePlot(profile:entry.profile,rate:m.rate,p:p)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            HStack(spacing:8) {
                metric("Filters",String(entry.params.count/4),true)
                metric("Preamp",studioText("%+.1f dB",entry.preamp),false)
                metric("Source",entry.offset==nil ? "EQ only":"Measured",false)
            }.frame(height:38)
            HStack {
                if fit, let info=CalibrationCatalog.shared.entries[entry.id] {
                    Text(info.rig).foregroundStyle(p.soft)
                    Spacer()
                    Button("Measurements") {measurements=true}
                        .accessibilityHint("Inspect or compare bundled measurements without changing playback.")
                        .help("Inspect or compare bundled measurements without changing playback.")
                        .popover(isPresented:$measurements) {
                            StudioMeasurements(entry:entry,p:p).id(entry.id).studioPopup(p)
                        }
                } else {
                    Text("No compatible measurement for Auto Flat").foregroundStyle(p.soft)
                }
            }.font(.caption).frame(minHeight:28)
            Divider()
            if auditioning {
                HStack {
                    Text(!m.live ? "Preview · Live EQ off" : m.bypassed ? "Audition · Bypassed":"Auditioning")
                        .foregroundStyle(p.signal).font(.caption)
                    Spacer()
                    Button("Cancel"){m.endAudition()}.keyboardShortcut(.cancelAction)
                    if fit {Button("Keep & fit"){use(entry,calibrate:true)}}
                    Button("Keep"){use(entry)}.buttonStyle(StudioKey(p:p,active:true,small:true))
                }
            } else {
                HStack(spacing:6) {
                    Button("Audition"){m.beginAudition(entry)}.disabled(m.soloID != nil)
                        .help("Temporarily preview this preset. Live EQ stays off until you start it.")
                    let current=m.profile.headphoneID==entry.id
                    Button("Auto Flat") {
                        if current {m.showStudio(.flat)}
                        else {use(entry,calibrate:true)}
                    }.disabled(!fit || m.soloID != nil)
                    .help(!fit ? "No compatible measurement" : m.soloID != nil ? "End Solo to open Auto Flat" :
                            current ? "Preview a fit with your current edits." : "Load into "+m.slotName+" and open Auto Flat.")
                    Spacer(minLength:0)
                    Button("Use preset"){use(entry)}.buttonStyle(StudioKey(p:p,active:true,small:true))
                }
            }
            HStack(spacing:5){
                Text("AutoEq · Jaakko Pasanen and contributors").foregroundStyle(p.soft)
                if let license=Bundle.main.url(forResource:"AutoEq-LICENSE",withExtension:"txt") {
                    Button("License"){NSWorkspace.shared.open(license)}.buttonStyle(.plain).foregroundStyle(p.accent)
                }
            }.font(.caption)
        }.buttonStyle(StudioKey(p:p,small:true)).padding(wide ? 20:12)
    }

    private func badge(_ text:String,_ ink:Color)->some View {
        Text(text).font(.system(size:11,weight:.semibold)).foregroundStyle(ink)
            .padding(.horizontal,7).padding(.vertical,5).background(p.inset,in:RoundedRectangle(cornerRadius:5))
    }

    private func metric(_ heading:String,_ value:String,_ first:Bool)->some View {
        HStack(spacing:8){
            Rectangle().fill(first ? p.accent:p.line).frame(width:2)
            VStack(alignment:.leading,spacing:3){
                Text(heading.uppercased()).font(.system(size:10,weight:.bold)).foregroundStyle(p.soft)
                Text(value).font(.system(size:15,weight:.semibold)).monospacedDigit()
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

// CatalogTable reuses its row hosts. Observe selection and pins independently
// so changing a star or moving the keyboard focus never reloads the entire list.
private struct StudioLibraryRow:View {
    @ObservedObject var m:Model
    @ObservedObject var search:LibrarySearch
    let entry:HeadphoneEntry
    @Environment(\.colorSchemeContrast) private var contrast
    var body:some View {
        let p=StudioPalette(dark:m.studioDark,contrast:contrast == .increased)
        let selected=search.selection==entry.id
        let star=m.favorites.contains(entry.id)
        return HStack(spacing:8){
            VStack(alignment:.leading,spacing:4){
                Text(entry.model).font(.system(size:14,weight:.semibold)).foregroundStyle(p.ink)
                Text(entry.source+" · "+entry.fixture).font(.system(size:12)).foregroundStyle(p.soft)
            }.frame(maxWidth:.infinity,alignment:.leading)
            if entry.studioCanFit {
                Text("Auto Flat").font(.caption.bold()).foregroundStyle(p.signal)
            } else {
                Text("EQ only").font(.caption).foregroundStyle(p.soft)
            }
            Button {m.pin(entry.id)} label:{
                Image(systemName:star ? "star.fill":"star").frame(width:24,height:30).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(p.accent)
                .accessibilityLabel((star ? "Unpin ":"Pin ")+entry.model+" · "+entry.source)
        }.lineLimit(1).padding(.horizontal,10).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(selected ? p.selected:p.panel)
            .overlay(alignment:.leading){if selected {p.accent.frame(width:3)}}
            .overlay(alignment:.bottom){p.line.frame(height:1)}
            .accessibilityAddTraits(selected ? .isSelected:[])
            .help(entry.model+" · "+entry.source+" · "+entry.fixture)
    }
}

// The catalog is the only source for sharing. Never serialize the working
// profile, imported measurements, output identity or listener's preset title.
extension HeadphoneEntry {
    static let catalogRevision:String = {
        guard let url=Bundle.main.url(forResource:"AutoEq-LICENSE",withExtension:"txt"),
              let text=try? String(contentsOf:url,encoding:.utf8),
              let start=text.range(of:"/tree/")?.upperBound,
              let hash=text[start...].split(separator:"/").first, hash.count==40,
              hash.allSatisfy(\.isHexDigit) else {return "Unknown"}
        return String(hash)
    }()

    var publishedFacts:[String] {
        let info=CalibrationCatalog.shared.entries[id]
        return [
            "Rig · "+(info?.rig ?? "Unknown")+"    Target family · "+(info?.family ?? "Unknown"),
            "Measurement channels · Unknown    EQ · Both channels",
            "Mode and retrieval date · Unknown",
            "AutoEq revision · "+Self.catalogRevision
        ]
    }

    var publishedSummary:String? {
        // Manual catalog bands are rate-independent. Use the text encoder
        // on the unedited preset so the table and copied order agree.
        guard let filters=try? PresetFile.encode(profile,preamp:preamp,rate:48000,format:.autoEQ) else {return nil}
        let header=["Published preset · "+model,source+" · "+fixture,
                    "AutoEq · Jaakko Pasanen and contributors"]+publishedFacts
        return header.map{"# "+$0+"\n"}.joined()+filters
    }
}

struct PublishedHeadphoneDetails:View {
    let entry:HeadphoneEntry
    let p:StudioPalette
    @LibraryState private var feedback=""
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(entry.model).font(.headline).lineLimit(2).help(entry.model)
            Text(entry.source+" · "+entry.fixture+" · Published preset").foregroundStyle(p.soft)
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(entry.publishedFacts,id:\.self) {Text($0).textSelection(.enabled)}
                    Divider()
                    HStack {
                        Text("Preamp "+String(entry.preamp).replacingOccurrences(of:"-",with:"−")+" dB").bold()
                        StudioSectionHelp(title:"Preamp",text:"A negative preamp leaves headroom for boosted bands. The summary includes only the published preset.",p:p)
                    }
                    Grid(horizontalSpacing:16,verticalSpacing:4) {
                        GridRow {
                            Text("#")
                            Text("Filter").gridColumnAlignment(.leading)
                            Text("Hz").gridColumnAlignment(.trailing)
                            Text("dB").gridColumnAlignment(.trailing)
                            Text("Q").gridColumnAlignment(.trailing)
                        }.foregroundStyle(p.soft)
                        ForEach(Array(entry.profile.bands.enumerated()),id:\.offset) { i,band in
                            GridRow {
                                Text(String(i+1))
                                Text(kinds[band.kind])
                                Text(String(band.hz))
                                Text(String(band.gain).replacingOccurrences(of:"-",with:"−"))
                                Text(String(band.q))
                            }.accessibilityElement(children:.combine)
                        }
                    }.monospacedDigit().frame(maxWidth:.infinity)
                    Text("AutoEq · Jaakko Pasanen and contributors").foregroundStyle(p.soft)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack {
                Text(feedback).foregroundStyle(p.soft)
                Spacer()
                Button("Copy summary") {
                    guard let text=entry.publishedSummary else {feedback="Summary unavailable";return}
                    let board=NSPasteboard.general
                    board.clearContents()
                    feedback=board.setString(text,forType:.string) ? "Copied":"Copy failed"
                }.buttonStyle(StudioKey(p:p))
            }
        }.font(.system(size:13)).foregroundStyle(p.ink).padding(18)
            .frame(width:460,height:560).background(p.panel)
    }
}

/// An uncommitted copy never becomes the live profile while this sheet is open.
private struct StudioCopyEditor:View {
    @ObservedObject var m:Model
    let entry:HeadphoneEntry
    let p:StudioPalette
    @LibraryState private var owner:EditKey
    @LibraryState private var original:EditState
    @LibraryState private var route:UInt32
    @Environment(\.dismiss) private var dismiss
    @LibraryState private var draft:Profile
    @LibraryState private var confirming=false

    init(m:Model,entry:HeadphoneEntry,p:StudioPalette) {
        self.m=m;self.entry=entry;self.p=p
        _owner=LibraryState(initialValue:m.key(m.usingB))
        _original=LibraryState(initialValue:m.state)
        _route=LibraryState(initialValue:m.route)
        _draft=LibraryState(initialValue:entry.profile)
    }
    private var current:Bool {
        m.key(m.usingB)==owner && m.route==route && m.state==original &&
            m.audition==nil && !m.listening && m.transaction==nil
    }
    private func loadCopy() {
        guard current else {return}
        var copy=draft
        if copy != entry.profile {
            copy.auto=true
            copy.name=entry.model+" · Edited"
        }
        m.choose(copy)
        dismiss()
        m.showStudio(.parametric)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Edit copy").font(.title2.bold())
                Text("Preview only").foregroundStyle(p.soft)
                Spacer()
                Button("Reset"){draft=entry.profile}.disabled(draft==entry.profile)
            }
            Text(entry.model+" · "+entry.source+" · "+entry.fixture).lineLimit(1).truncationMode(.middle)
            StudioProfilePlot(profile:draft,rate:owner.rate,p:p).frame(height:150)
            ScrollView {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:6) {
                    GridRow {
                        Text("On");Text("Filter");Text("Hz");Text("Gain · dB");Text("Q")
                    }.font(.caption).foregroundStyle(p.soft)
                    ForEach($draft.bands) { $band in
                        GridRow {
                            Toggle("Enable filter",isOn:$band.enabled).labelsHidden()
                            Text(["Bell","Notch","Low shelf","High shelf"][band.kind])
                            NumberBox(value:$band.hz,limits:10...m.maxHz,step:1,label:"Frequency in Hz",defaultValue:1000).frame(width:120)
                            NumberBox(value:$band.gain,limits:-24...24,step:0.1,label:"Gain in dB").frame(width:100).disabled(band.kind==1)
                            NumberBox(value:$band.q,limits:0.1...30,step:0.01,label:"Q factor",defaultValue:1).frame(width:96)
                        }
                    }
                }
            }.frame(height:188)
            HStack {
                if !current {Text("Tuning or output changed. Reopen this preview.").foregroundStyle(p.accent)}
                else if draft != entry.profile {Text("Edited copy · Auto preamp").foregroundStyle(p.soft)}
                Spacer()
                Button("Cancel"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("Load to "+m.slotName){
                    if m.dirty || m.preventSave {confirming=true} else {loadCopy()}
                }.disabled(!current).buttonStyle(StudioKey(p:p,active:true,small:true))
            }
        }
        .confirmationDialog("Replace unsaved changes in slot "+m.slotName+"?",isPresented:$confirming,titleVisibility:.visible) {
            Button("Replace",role:.destructive){loadCopy()}
            Button("Cancel",role:.cancel){}
        } message:{Text("Undo restores the previous tuning.")}
        .padding(20).frame(width:600).foregroundStyle(p.ink).background(p.panel)
        .buttonStyle(StudioKey(p:p,small:true)).tint(p.accent).preferredColorScheme(p.dark ? .dark:.light)
    }
}

/// This view has no model binding. Selecting a second measurement cannot replace
/// a preset, change the audition or opt a source into a consensus fit.
struct StudioMeasurements:View {
    let entry:HeadphoneEntry
    let p:StudioPalette
    @LibraryState private var selection=""
    @LibraryState private var cursor=Double(CalibrationGrid.hz.firstIndex(where:{$0 >= 1000}) ?? 0)
    @Environment(\.dismiss) private var dismiss

    private let sources:[SourceCurve]
    private let traces:[[Double]]

    init(entry:HeadphoneEntry,p:StudioPalette) {
        self.entry=entry
        self.p=p
        sources=Self.sources(for:entry)
        traces=sources.map(\.aligned)
    }

    static func sources(for entry:HeadphoneEntry)->[SourceCurve] {
        guard entry.studioCanFit else {return []}
        let sources=SourceCurve.load(entry.id).filter{$0.entry.brand==entry.brand}
        // Loading a damaged primary can still return peers. Never label one as primary.
        return sources.first?.id==entry.id ? sources:[]
    }

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Measurements").font(.headline)
                StudioSectionHelp(title:"Measurements",text:"Each trace is aligned to its own 300–1,000 Hz mean. Source smoothing and channel information are unknown. Comparing sources leaves the preset and Auto Flat unchanged.",p:p)
                Spacer()
                Button("Done"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text(entry.model).font(.headline).lineLimit(2).help(entry.model)
            if let primary=sources.first {
                let peers=sources.dropFirst()
                let peerIndex=peers.firstIndex(where:{$0.id==selection}) ?? peers.indices.first
                let peer=peerIndex.map{sources[$0]}
                if let peer {
                    Picker("Compare with",selection:Binding(get:{peer.id},set:{selection=$0})) {
                        ForEach(peers){source in
                            Text(source.entry.source+" · "+source.entry.fixture).tag(source.id)
                        }
                    }.pickerStyle(.menu)
                }
                let hz=CalibrationGrid.hz
                let index=Int(cursor)
                let first=traces[0]
                let second=peerIndex.map{traces[$0]}
                plot(hz,first,second,index).frame(height:190)
                HStack {
                    Text(studioText("%.1f Hz",hz[index])).monospacedDigit().frame(width:96,alignment:.leading)
                    // Snap to real samples without painting a tick for each measurement.
                    Slider(value:Binding(get:{cursor},set:{cursor=$0.rounded()}),in:0...Double(hz.count-1))
                        .tint(p.accent)
                        .accessibilityLabel("Measurement frequency")
                        .accessibilityValue(studioText("%.1f Hz",hz[index]))
                }
                row(primary,first[index],false)
                if let peer,let second {
                    row(peer,second[index],true)
                    Text((primary.exclusion(peer) ?? "Separate sources")+" · Preview only").foregroundStyle(p.soft)
                }
                Text(studioText("%.0f–%.2f Hz · Relative dB",hz[0],hz[hz.count-1])).foregroundStyle(p.soft)
            } else {
                Text("Measurement unavailable").foregroundStyle(p.soft)
            }
            Text("AutoEq · Jaakko Pasanen and contributors").font(.caption).foregroundStyle(p.soft)
        }.padding(18).frame(width:460).foregroundStyle(p.ink).background(p.panel)
            .buttonStyle(StudioKey(p:p,small:true))
    }

    private func row(_ source:SourceCurve,_ value:Double,_ dashed:Bool)->some View {
        HStack {
            VStack(alignment:.leading) {
                Text((dashed ? "Dashed · ":"Solid · ")+source.entry.source).bold()
                    .foregroundStyle(dashed ? p.signal:p.accent)
                Text(source.info.rig+" · "+source.info.family).foregroundStyle(p.soft).font(.caption)
            }
            Spacer()
            Text(studioText("%+.2f dB",value)).monospacedDigit()
        }.accessibilityElement(children:.combine)
    }

    private func plot(_ hz:[Double],_ first:[Double],_ second:[Double]?,_ index:Int)->some View {
        let values=first+(second ?? [])
        let axis=DBAxis(low:values.min() ?? 0,high:values.max() ?? 0)
        return Canvas {ctx,size in
            let box=CGRect(x:34,y:12,width:size.width-56,height:size.height-36)
            func x(_ f:Double)->Double {box.minX+box.width*log10(f/20)/3}
            func y(_ db:Double)->Double {box.minY+box.height*axis.position(db)}
            func rule(_ a:CGPoint,_ b:CGPoint,_ color:Color) {
                var path=Path()
                path.move(to:a)
                path.addLine(to:b)
                ctx.stroke(path,with:.color(color),lineWidth:1)
            }
            func label(_ text:String,_ x:Double,_ y:Double) {
                ctx.draw(Text(text).font(.system(size:10,design:.monospaced)).foregroundColor(p.soft),at:CGPoint(x:x,y:y))
            }
            for tick in axis.ticks {
                let db=tick*axis.step
                let height=y(Double(db))
                rule(.init(x:box.minX,y:height),.init(x:box.maxX,y:height),db==0 ? p.soft:p.grid)
                label(String(db),16,height)
            }
            for f in [20,50,100,200,500,1000,2000,5000,10000,20000] {
                let position=x(Double(f))
                rule(.init(x:position,y:box.minY),.init(x:position,y:box.maxY),p.grid)
                label(f<1000 ? String(f):String(f/1000)+"k",position,box.maxY+12)
            }
            let cursor=x(hz[index])
            rule(.init(x:cursor,y:box.minY),.init(x:cursor,y:box.maxY),p.soft)
            func trace(_ levels:[Double],_ dashed:Bool) {
                var path=Path()
                for i in levels.indices {
                    let point=CGPoint(x:x(hz[i]),y:y(levels[i]))
                    if i==0 {path.move(to:point)} else {path.addLine(to:point)}
                }
                ctx.stroke(path,with:.color(dashed ? p.signal:p.accent),style:StrokeStyle(lineWidth:2,dash:dashed ? [5,3]:[]))
            }
            trace(first,false)
            if let second {trace(second,true)}
        }.background(p.plot,in:RoundedRectangle(cornerRadius:8)).accessibilityHidden(true)
    }
}
