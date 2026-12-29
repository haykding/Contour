import SwiftUI
import AppKit
private typealias PresetState<T> = SwiftUI.State<T>

enum StudioPresetEdit {
    case rename(String), duplicate(String), replace, delete
}

extension Model {
    /// Work on value copies. Library edits never rewrite A, B or output assignments.
    @discardableResult func editStudioPreset(_ original:Profile,_ action:StudioPresetEdit)->Bool {
        guard !listening, audition == nil, !libraryStore.blocked else {return false}
        var next=saved
        let index=next.firstIndex(of:original)
        var stars=load("studio.presetStars",Set<String>())
        switch action {
        case .rename(let proposed),.duplicate(let proposed):
            let name=proposed.trimmingCharacters(in:.whitespacesAndNewlines)
            let taken=presets.map(\.name)+[Profile.fitName,profile.fitTitle,original.fitTitle]
            guard !name.isEmpty,!taken.contains(where:{$0.caseInsensitiveCompare(name) == .orderedSame}) else {return false}
            var copy=original
            copy.name=name
            if case .rename=action {
                guard let index else {return false}
                next[index]=copy
                if stars.remove(original.name) != nil {stars.insert(name)}
            } else {
                guard presets.contains(original) else {return false}
                next.append(copy)
            }
        case .replace:
            guard let index,!preventSave else {return false}
            next[index]=profile
            next[index].name=original.name
        case .delete:
            guard let index else {return false}
            next.remove(at:index)
            stars.remove(original.name)
        }
        guard storeProfiles(next) else {return false}
        save("studio.presetStars",stars)
        return true
    }
}

private struct PresetRequest:Identifiable {
    enum Action:String {
        case rename="Rename", duplicate="Duplicate", delete="Delete"
        case replace="Replace", assign="Assign", choose="Load"
    }
    let id=UUID()
    let action:Action
    let saved:Profile
    let current:EditState
    let owner:EditKey
    let assignment:Profile?
    var needsName:Bool {action == .rename || action == .duplicate}
}

struct StudioPresets:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @PresetState private var exportSource: HardwareSource?
    @PresetState private var selection:String?
    @PresetState private var request:PresetRequest?
    @PresetState private var title=""
    @PresetState private var stars=load("studio.presetStars",Set<String>())
    private static let art=Bundle.main.url(forResource:"StudioHeadset",withExtension:"png").flatMap(NSImage.init(contentsOf:))

    private func source(_ item:Profile)->HeadphoneEntry? {
        if let id=item.headphoneID {return Headphones.item(id)}
        if item.bands == Profile.hd.bands || item.correction != nil {return Headphones.item(CalibrationCatalog.starter)}
        return nil
    }

    private func propose(_ action:PresetRequest.Action,_ item:Profile) {
        title=action == .duplicate ? m.importedName(item.name+" copy"):item.name
        request=PresetRequest(action:action,saved:item,current:m.state,owner:m.key(m.usingB),assignment:m.currentAssignment?.profile)
    }

    private func commit(_ job:PresetRequest) {
        request=nil
        guard job.owner==m.key(m.usingB),job.current==m.state,m.presets.contains(job.saved),
              !m.listening,m.audition==nil else {
            m.message="The tuning or output changed. Review your selection and try again."
            return
        }
        let name=title.trimmingCharacters(in:.whitespacesAndNewlines)
        let edit:StudioPresetEdit
        switch job.action {
        case .rename:edit = .rename(name)
        case .duplicate:edit = .duplicate(name)
        case .delete:edit = .delete
        case .replace:edit = .replace
        case .choose:m.choose(job.saved);return
        case .assign:
            guard m.currentAssignment?.profile == job.assignment else {
                m.message="The assignment changed. Review the current output and try again."
                return
            }
            m.assign(job.saved)
            return
        }
        if m.editStudioPreset(job.saved,edit) {
            stars=load("studio.presetStars",Set<String>())
            selection=job.action == .delete ? nil:name
        } else if m.message.isEmpty {
            m.message="The saved preset could not be changed. Check the name and try again."
        }
    }

    private func confirmation(_ job:PresetRequest)->some View {
        let name=title.trimmingCharacters(in:.whitespacesAndNewlines)
        let taken=m.presets.map(\.name)+[Profile.fitName,m.profile.fitTitle,job.saved.fitTitle]
        let invalid=job.needsName && (name.isEmpty || taken.contains{$0.caseInsensitiveCompare(name) == .orderedSame})
        return VStack(alignment:.leading,spacing:14) {
            Text(job.action.rawValue+" “"+job.saved.name+"”?").font(.title3.bold())
            switch job.action {
            case .rename,.duplicate:
                TextField("Unique preset name",text:$title)
                Text(invalid ? "Choose a new, unique preset name.":"Working slots and device copies stay unchanged.")
            case .delete:Text("Remove the saved preset. Working slots and device copies stay unchanged.")
            case .replace:Text("Overwrite this saved preset with slot "+m.slotName+". Existing device copies stay unchanged.")
            case .assign:
                Text("Recall this copy automatically when switching to "+m.device+"? Slots A and B stay unchanged now.")
                if let prior=job.assignment {Text("Replaces “"+prior.name+"”.")}
            case .choose:
                Text("Replace unsaved changes in slot "+m.slotName+"? Undo restores your previous tuning.")
            }
            HStack {
                Spacer()
                Button("Cancel"){request=nil}.keyboardShortcut(.cancelAction)
                Button(job.action.rawValue,role:job.action == .delete ? .destructive:nil){commit(job)}
                    .keyboardShortcut(.defaultAction).disabled(invalid)
            }
        }.lineLimit(nil).padding(22).frame(width:390).foregroundStyle(p.ink).background(p.panel)
    }

    var body:some View {
        let favorites=(m.saved+[.hd,.flat]).filter{stars.contains($0.name)}
        let saved=m.saved.filter{!stars.contains($0.name)}
        let builtins=[Profile.hd,.flat].filter{!stars.contains($0.name)}
        let all=favorites+saved+builtins
        let selected=all.first(where:{$0.name==selection}) ?? all.first(where:{$0==m.profile}) ?? m.saved.first ?? Profile.hd
        return GeometryReader {geo in
            let wide=geo.size.width>=1080
            HStack(spacing:wide ? 18:12) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Text("Presets").font(.system(size:wide ? 21:18,weight:.bold))
                        StudioSectionHelp(title:"Presets",text:"Turn the dial or select a row to preview. The graph includes tone before preamp. Load replaces the active slot. Assign saves an independent copy for the current output.",p:p)
                        Spacer()
                        Menu("Files") {
                            Button("Export slot \(m.slotName) for hardware…") {
                                exportSource = HardwareSource(profile:m.profile, preamp:m.preamp, slot:m.slotName)
                            }.disabled(m.preventSave || m.listening || m.soloID != nil)
                            Divider()
                            FileActions(m:m)
                        }.fixedSize().help("Import and paste presets, back up tunings, or export the working slot.")
                        Button {m.name="";m.naming=true} label:{Label("Save as",systemImage:"plus")}
                            .buttonStyle(StudioKey(p:p,active:true,small:!wide))
                            .disabled(m.preventSave || m.libraryStore.blocked)
                    }
                    HStack {
                        StudioBrowseDial(p:p,title:"Browse presets",ids:all.map(\.name),selected:selected.name,label:selected.name){selection=$0}
                            .frame(width:52,height:50)
                        VStack(alignment:.leading,spacing:4) {
                            Text("Slot "+m.slotName+(m.dirty ? " · Unsaved":"")).font(.callout.bold())
                            Text(m.profile.name).foregroundStyle(p.soft).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    ScrollViewReader {scroll in
                        ScrollView {
                            LazyVStack(spacing:0) {
                                group("Favorites",favorites,selected)
                                group("Saved",saved,selected)
                                group("Built-in",builtins,selected)
                            }
                        }.onChange(of:all.map(\.name)+[selected.name],initial:true){_,_ in
                            scroll.scrollTo(selected.name)
                        }
                    }
                    if m.libraryStore.notice != nil {
                        Button("Preset Recovery…"){m.libraryStore.exportOriginal()}
                    }
                }.padding(wide ? 22:14).frame(width:geo.size.width*(wide ? 0.51:0.43)).studioPanel(p)
                preview(selected,wide:wide,height:geo.size.height)
                    .padding(wide ? 20:13).studioPanel(p)
            }.buttonStyle(StudioKey(p:p,small:!wide))
        }
        .sheet(item:$exportSource) { StudioHardwareExport(source:$0,p:p) }
        .sheet(item:$request){confirmation($0)}
        .onChange(of:m.naming){old,new in if old && !new && m.saved.contains(m.profile) {selection=m.profile.name}}
    }

    @ViewBuilder private func group(_ title:String,_ items:[Profile],_ selected:Profile)->some View {
        if !items.isEmpty {
            Text(title.uppercased()).font(.caption.bold()).foregroundStyle(p.soft)
                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,9)
            ForEach(items,id:\.name){item in row(item,selected).id(item.name)}
        }
    }

    private func row(_ item:Profile,_ selected:Profile)->some View {
        let active=selected==item
        let favorite=stars.contains(item.name)
        return HStack(spacing:5) {
            Button {selection=item.name} label:{
                HStack(spacing:10) {
                    Image(systemName:"folder").foregroundStyle(p.soft)
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.name).fontWeight(.semibold).truncationMode(.middle)
                        Text((source(item)?.model ?? "EQ only")+" · "+String(item.bands.count)+" filters")
                            .font(.caption).foregroundStyle(p.soft).truncationMode(.middle)
                    }
                    Spacer(minLength:0)
                    if item==m.profile || (m.dirty && item.name==m.profile.name) {Text(item==m.profile ? "Loaded":"Edited").font(.caption.bold()).foregroundStyle(p.accent)}
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
            Button {
                if favorite {stars.remove(item.name)} else {stars.insert(item.name)}
                save("studio.presetStars",stars)
            } label:{Image(systemName:favorite ? "star.fill":"star").foregroundStyle(p.accent).frame(width:25,height:28)}
                .buttonStyle(.plain).accessibilityLabel((favorite ? "Unfavorite ":"Favorite ")+item.name)
        }.padding(.horizontal,10).frame(height:57)
            .background(active ? p.selected:p.panel)
            .overlay(alignment:.leading){if active {Rectangle().fill(p.hot).frame(width:3)}}
            .overlay(alignment:.bottom){p.line.frame(height:1)}
    }

    private func stat(_ name:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(name.uppercased()).font(.system(size:10,weight:.bold)).foregroundStyle(p.soft)
            Text(value).font(.headline).monospacedDigit()
        }.padding(.leading,10).frame(maxWidth:.infinity,alignment:.leading)
            .overlay(alignment:.leading){p.line.frame(width:2)}
    }

    private func preview(_ item:Profile,wide:Bool,height:CGFloat)->some View {
        let user=m.saved.contains(item)
        let info=source(item)
        let measured=info?.offset != nil
        let tone=item.toneSettings
        let gains=tone.usePersonal ? tone.personalBands.map(\.gain):[tone.bass,tone.mid,tone.treble]
        let loaded=item==m.profile
        return VStack(alignment:.leading,spacing:wide ? 12:8) {
            Text(item.name).font(.system(size:wide ? 22:18,weight:.bold)).truncationMode(.middle).help(item.name)
            HStack(spacing:12) {
                if info != nil,let art=Self.art {
                    Image(nsImage:art).resizable().scaledToFit().padding(5)
                        .frame(width:wide ? 120:78,height:wide ? 80:55)
                        .background(p.inset,in:RoundedRectangle(cornerRadius:8)).accessibilityHidden(true)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(info?.model ?? "No linked measurement").font(.headline).truncationMode(.middle)
                    Text(info.map{$0.source+" · "+$0.fixture} ?? "EQ only").foregroundStyle(p.soft)
                }
            }
            HStack {
                Text("━ Filter response").foregroundStyle(p.accent)
                Text(studioText("%.1f kHz",m.rate/1000)).monospacedDigit().foregroundStyle(p.soft)
                Spacer()
                if m.currentAssignment?.profile==item {Text("Assigned to current output").foregroundStyle(p.signal)}
                else {Text(user ? "Saved copy":"Built-in").foregroundStyle(p.soft)}
            }.font(.caption.weight(.semibold))
            StudioProfilePlot(profile:item,rate:m.rate,p:p).frame(minHeight:85,maxHeight:.infinity)
            HStack(spacing:6){
                stat("Filters",String(item.bands.filter(\.enabled).count))
                stat("Preamp",item.auto ? "Auto":studioText("%+.1f dB",item.trim))
                stat("Source",measured ? "Measured":"EQ only")
            }
            Text(tone.bypass ? "Personal EQ · Bypassed":"Personal EQ · "+gains.map{studioText("%+.1f",$0)}.joined(separator:" / ")+" dB")
                .foregroundStyle(p.soft).font(.caption).monospacedDigit()
            p.line.frame(height:1)
            HStack(spacing:6) {
                Button("Load to "+m.slotName) {
                    if m.dirty || m.preventSave {propose(.choose,item)} else {m.choose(item)}
                }.buttonStyle(StudioKey(p:p,active:true,small:!wide)).disabled(loaded && !m.preventSave)
                if user {
                    Button("Overwrite…"){propose(.replace,item)}.disabled(m.preventSave || m.libraryStore.blocked || loaded)
                }
                Button("Assign…"){propose(.assign,item)}
                    .disabled(m.deviceUID.isEmpty || m.assignmentsBlocked)
                    .help("Assign a snapshot to "+m.device)
            }
            HStack(spacing:6){
                if user {Button("Rename"){propose(.rename,item)}}
                Button("Duplicate"){propose(.duplicate,item)}
                if user {Button("Delete"){propose(.delete,item)}.foregroundStyle(p.accent)}
            }.disabled(m.libraryStore.blocked)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

/// Browses the displayed rows only. IDs stay stable across route and list changes.
struct StudioBrowseDial:NSViewRepresentable {
    let p:StudioPalette
    let title:String
    let ids:[String]
    let selected:String
    let label:String
    let select:(String)->Void

    func makeNSView(context:Context)->Dial {
        let dial=Dial()
        dial.focusRingType = .exterior
        dial.target=dial
        dial.action = #selector(Dial.changed)
        return dial
    }
    func updateNSView(_ dial:Dial,context:Context) {
        if dial.ids != ids {dial.drag=nil}
        dial.ids=ids
        dial.pick=select
        dial.palette=p
        dial.maxValue=Double(max(1,ids.count-1))
        dial.doubleValue=Double(ids.firstIndex(of:selected) ?? 0)
        dial.isEnabled=context.environment.isEnabled && ids.count>1
        dial.setAccessibilityLabel(title)
        dial.setAccessibilityValueDescription(label)
        dial.needsDisplay=true
    }
    static func dismantleNSView(_ dial:Dial,coordinator:()) {
        dial.pick=nil
        dial.drag=nil
    }

    final class Dial:NSSlider {
        var ids=[String]()
        var pick:((String)->Void)?
        var palette:StudioPalette?
        var drag:(y:CGFloat,index:Int)?
        override var isFlipped:Bool {true}
        override var acceptsFirstResponder:Bool {isEnabled}
        override var intrinsicContentSize:NSSize {NSSize(width:52,height:50)}
        override func draw(_ dirtyRect:NSRect) {
            guard let palette,let context=NSGraphicsContext.current?.cgContext else{return}
            StudioRotary.Control.render(context,bounds:bounds,palette:palette,
                position:ids.count>1 ? 2*doubleValue/maxValue-1:0,selected:isEnabled,labels:false)
        }
        override func resetCursorRects(){if isEnabled {addCursorRect(bounds,cursor:.resizeUpDown)}}
        private func move(_ proposed:Int) {
            guard isEnabled,!ids.isEmpty else{return}
            let index=min(ids.count-1,max(0,proposed))
            doubleValue=Double(index)
            pick?(ids[index])
            needsDisplay=true
        }
        @objc func changed(){move(Int(doubleValue.rounded()))}
        override func mouseDown(with event:NSEvent) {
            guard isEnabled else{return}
            window?.makeFirstResponder(self)
            drag=(event.locationInWindow.y,integerValue)
        }
        override func mouseDragged(with event:NSEvent) {
            guard let drag else{return}
            move(drag.index+Int((event.locationInWindow.y-drag.y)/12))
        }
        override func mouseUp(with event:NSEvent){drag=nil}
        override func cancelOperation(_ sender:Any?){
            if let drag {move(drag.index)}
            drag=nil
        }
        override func resignFirstResponder()->Bool {drag=nil;return super.resignFirstResponder()}
        override func keyDown(with event:NSEvent) {
            switch event.keyCode {
            case 53:cancelOperation(nil)
            case 123,125:move(integerValue-1)
            case 124,126:move(integerValue+1)
            case 115:move(0)
            case 119:move(ids.count-1)
            default:super.keyDown(with:event)
            }
        }
    }
}
