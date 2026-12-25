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
        .confirmationDialog("Replace the tuning in "+m.slotName+"?",isPresented:Binding(
            get:{replacement != nil},set:{if !$0 {replacement=nil}}),titleVisibility:.visible,presenting:replacement){ request in
            Button("Use "+request.source.model,role:.destructive){commit(request)}
            Button("Cancel",role:.cancel){}
        } message:{_ in Text("Unsaved tuning changes will be replaced. Undo restores the previous tuning.")}
    }

    private func catalog(_ ids:[String],_ wide:Bool)->some View {
        VStack(alignment:.leading,spacing:wide ? 14:10) {
            HStack {
                Text("Headphone library").font(.system(size:wide ? 21:18,weight:.bold))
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

    private func detail(_ entry:HeadphoneEntry,_ wide:Bool,_ height:CGFloat)->some View {
        let roomy=wide && height>570
        let fit=entry.studioCanFit
        let auditioning=m.audition != nil
        return VStack(alignment:.leading,spacing:roomy ? 14:9) {
            HStack {
                Text("Preset preview").font(.system(size:wide ? 21:18,weight:.bold))
                Spacer()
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
                    Text(entry.source+" · "+entry.fixture).font(.callout).foregroundStyle(p.soft)
                }
            }
            HStack {
                Capsule().fill(p.accent).frame(width:15,height:3)
                Text(m.audition?.original != nil || (auditioning && m.bypassed) ? "Preset response · inactive":"Filter response").font(.caption).foregroundStyle(p.soft)
                Spacer()
                badge(fit ? "Auto Flat available":"EQ only",fit ? p.signal:p.soft)
            }
            StudioProfilePlot(profile:entry.profile,rate:m.rate,p:p)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            HStack(spacing:8) {
                metric("Filters",String(entry.params.count/4),true)
                metric("Preamp",String(format:"%+.1f dB",entry.preamp),false)
                metric("Source",entry.offset==nil ? "EQ only":"Measured",false)
            }.frame(height:38)
            Text(auditioning && m.audition?.original != nil ? "Matched dry signal · EQ skipped before protection" :
                 (CalibrationCatalog.shared.entries[entry.id]?.rig ?? "No bundled measurement for Auto Flat"))
                .font(.caption).foregroundStyle(p.soft)
            Divider()
            if auditioning {
                HStack {
                    if m.canHearOriginal {
                        OriginalControl(m:m,p:p)
                    } else {
                        Text(m.live ? "Matched bypass":"Preview · Live EQ off").foregroundStyle(p.signal).font(.caption)
                    }
                    Spacer()
                    Button("Cancel"){m.endAudition()}.keyboardShortcut(.cancelAction)
                    Button("Keep"){use(entry)}.buttonStyle(StudioKey(p:p,active:true,small:true))
                }
            } else {
                HStack(spacing:6) {
                    Button("Audition"){m.beginAudition(entry)}.disabled(m.soloID != nil)
                        .help("Temporarily preview this preset. Live EQ stays off until you start it.")
                    Button("Use & calibrate"){use(entry,calibrate:true)}.disabled(!fit)
                        .help("Load into "+m.slotName+" and open the Auto Flat preview.")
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
                    Text("Preamp "+String(entry.preamp).replacingOccurrences(of:"-",with:"−")+" dB").bold()
                    Text("A negative preamp leaves headroom for boosted bands. Personal EQ and Auto Flat edits are excluded.")
                        .foregroundStyle(p.soft)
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

struct OriginalControl:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @FocusState private var focused:Bool
    @LibraryState private var held:UUID?
    @LibraryState private var timed:UUID?

    private func press(_ down:Bool) {
        if down {
            guard held==nil else {return}
            held=m.beginOriginal()
        } else if let token=held {
            held=nil
            m.endOriginal(token)
        }
    }
    private func cancel() {
        press(false)
        if let token=timed {
            timed=nil
            m.endOriginal(token)
        }
    }
    private func sample() {
        if timed != nil {cancel();return}
        timed=m.beginOriginal()
    }
    var body:some View {
        HStack(spacing:6) {
            // Press state drives the momentary path. The normal click on
            // release must not trigger a second, timed comparison.
            Button {} label: {
                Text(m.audition?.original == nil ? "Hold Original":"Original").frame(width:90)
            }
                .buttonStyle(HoldStyle(p:p,active:m.audition?.original != nil,press:press))
                .focusable()
                .focused($focused)
                .onAppear {focused=true}
                .onKeyPress("o",phases:[.down,.repeat,.up]) { key in
                    if key.phase == .down && !key.modifiers.isEmpty {return .ignored}
                    if key.phase != .repeat {press(key.phase == .down)}
                    return .handled
                }
                .onChange(of:focused) { if !focused {press(false)} }
                .help("Hold here or hold O while focused. Release to return to the preset.")
                .accessibilityLabel("Hold Original")
                .accessibilityValue(m.audition?.original == nil ? "Preset":"Original")
                .accessibilityHint("Hold O while focused or activate to compare for three seconds.")
                .accessibilityAction {sample()}
            Button(action:sample) {
                Text(timed == nil ? "3 sec":"Return").frame(width:44)
            }
                .help("Hear Original for three seconds, then return to the preset.")
                .accessibilityLabel(timed == nil ? "Hear Original for three seconds":"Return to preset")
                .disabled(held != nil)
                .task(id:timed) {
                    guard let token=timed else {return}
                    do {try await Task.sleep(for:.seconds(3))} catch {return}
                    if timed==token {cancel()}
                }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) {_ in cancel()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)) {_ in cancel()}
        .onReceive(NotificationCenter.default.publisher(for:NSMenu.didBeginTrackingNotification)) {_ in cancel()}
        .onDisappear {cancel()}
    }

    private struct HoldStyle:ButtonStyle {
        let p:StudioPalette
        let active:Bool
        let press:(Bool)->Void
        func makeBody(configuration:Configuration)->some View {
            StudioKey(p:p,active:active,small:true).makeBody(configuration:configuration)
                .onChange(of:configuration.isPressed) { _,down in press(down)}
        }
    }
}
