import SwiftUI
import AppKit
private typealias EditLocal<T> = SwiftUI.State<T>

// View-only selection. Keep per-band locks out of exported profiles.
struct StudioSelection {
    var ids=Set<UUID>(), locked=Set<UUID>()
    var owner:EditKey?
    var anchor:UUID?
    var allLocked=false
    var compact=false, enabledOnly=false
    mutating func pick(_ id:UUID,in rows:[Band],modifiers:NSEvent.ModifierFlags) {
        if modifiers.contains(.shift),let a=rows.firstIndex(where:{$0.id==anchor}),let b=rows.firstIndex(where:{$0.id==id}) {
            ids=Set(rows[min(a,b)...max(a,b)].map(\.id))
        } else if modifiers.contains(.command) {
            if ids.contains(id) {ids.remove(id)} else {ids.insert(id)}
            anchor=id
        } else {
            ids=[id];anchor=id
        }
    }
}

enum StudioBatch {
    case scale(Double), channel(Int), enabled(Bool)
    func apply(_ b:inout Band) {
        switch self {
        case .scale(let f): if b.kind != 1 && f.isFinite { b.gain=min(24,max(-24,b.gain*f)) }
        case .channel(let channel):if (0...2).contains(channel){b.channel=channel}
        case .enabled(let value):b.enabled=value
        }
    }
}

extension Model {
    var parametricLocked:Bool {studioPage == .parametric && studioSelection.allLocked && studioSelection.owner == key(usingB)}
    func refreshSelection() {
        let slot=key(usingB)
        if studioSelection.owner != slot {
            studioSelection=StudioSelection(owner:slot)
            referenceOffset=0
            referencePreset=nil
        }
    }
    func batch(_ action:StudioBatch, ids:Set<UUID>, owner:EditKey) {
        guard !parametricLocked,studioPage == .parametric,key(usingB)==owner,!listening,audition==nil,transaction==nil else{return}
        let editable=ids.subtracting(studioSelection.locked)
        var next=profile.bands
        for i in next.indices where editable.contains(next[i].id) && (!studioSelection.enabledOnly || next[i].enabled) {action.apply(&next[i])}
        guard next != profile.bands else{return}
        if let id=soloID,next.contains(where:{$0.id==id && !$0.enabled}) {solo(nil)}
        edit("Edit filters"){profile.bands=next}
    }

    func studioHeadroom(){
        guard !parametricLocked,!listening,audition==nil,soloID==nil,transaction==nil,excess>0.05 else{return}
        edit("Reserve headroom"){profile.auto=true}
    }
}

struct StudioGroupBar:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @EditLocal private var scale=100.0
    @EditLocal private var relink=false
    var body:some View {
        let owner=m.key(m.usingB)
        let selection=m.studioSelection
        let ids=selection.ids.intersection(m.profile.bands.filter{!selection.enabledOnly || $0.enabled}.map(\.id))
        let available=m.profile.bands.filter{ids.contains($0.id) && !selection.locked.contains($0.id)}
        let count=available.filter{$0.kind != 1}.count
        let channels=Set(available.map(\.channel))
        HStack(spacing:5) {
            Text("\(ids.count) selected").font(.caption.bold())
            if available.count<ids.count {Text("\(ids.count-available.count) locked").font(.caption)}
            Menu("Actions") {
                Button("Enable"){m.batch(.enabled(true),ids:ids,owner:owner)}.disabled(available.isEmpty)
                Button("Disable"){m.batch(.enabled(false),ids:ids,owner:owner)}.disabled(available.isEmpty)
                Button("Zero gains"){m.batch(.scale(0),ids:ids,owner:owner)}.disabled(count==0)
                Divider()
                Button("Lock edits"){m.studioSelection.locked.formUnion(ids)}
                Button("Unlock edits"){m.studioSelection.locked.subtract(ids)}
            }.fixedSize()
            HStack(spacing:2){
                ForEach([1,0,2],id:\.self){channel in
                    let name=["Both","Left","Right"][channel]
                    let active=channels.count==1 && channels.contains(channel)
                    Button(String(name.prefix(1))){
                        if channel==0 {relink=true}
                        else {m.batch(.channel(channel),ids:ids,owner:owner)}
                    }.buttonStyle(StudioKey(p:p,active:active,flat:!active,small:true))
                    .accessibilityLabel("Assign \(available.count) filters to "+name)
                    .accessibilityAddTraits(active ? .isSelected:[])
                    .help("Assign \(available.count) filters to "+name)
                }
                if channels.count>1 {Text("Mixed").font(.caption2)}
            }.disabled(available.isEmpty)
            .confirmationDialog("Apply each unlocked filter to both ears?",isPresented:$relink){
                Button("Assign both"){m.batch(.channel(0),ids:ids,owner:owner)}
            }
            Spacer(minLength:0)
            Slider(value:$scale,in:0...200).frame(minWidth:36,maxWidth:125).disabled(count==0)
                .accessibilityLabel("Gain strength").help("Scale unlocked gains. Notches are excluded.")
            Button("Apply \(Int(scale.rounded()))%"){
                m.batch(.scale(scale.rounded()/100),ids:ids,owner:owner);scale=100
            }.disabled(count==0 || scale.rounded()==100)
            Button {m.studioSelection.ids=[]} label:{Image(systemName:"xmark")}.accessibilityLabel("Clear selection")
        }.buttonStyle(StudioKey(p:p,small:true)).padding(.horizontal,4)
    }
}

struct StudioCompareBar:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @EditLocal private var held:UUID?
    @EditLocal private var timer:Task<Void,Never>?
    @EditLocal private var latched=false
    private var blocked:Bool { !m.live || m.bypassed || m.soloID != nil || m.inspecting != nil || m.listening }
    private func release() {
        latched=false
        timer?.cancel();timer=nil
        guard let token=held else{return}
        held=nil
        m.endStudioHold(token)
    }
    private var status:String {
        if held != nil {return m.audition?.original != nil ? "Original":studioText("Ref gain %+.1f dB",m.referenceTrim)}
        if !m.live {return "Live EQ off"}
        if m.bypassed {return "Bypassed"}
        if blocked {return "End solo or inspect"}
        if m.studioReference == nil {return "Choose a preset"}
        return m.matchAB && m.other != nil ? m.slotName+studioText(" %+.1f dB",m.comparisonDB):"A/B unmatched"
    }
    private func press(_ original:Bool,_ down:Bool) {
        guard !latched else{return}
        if !down {release();return}
        guard held==nil else{return}
        held=m.beginStudioHold(original:original)
    }
    private func hold(_ title:String,_ original:Bool)->some View {
        Button {} label:{Text(title)}
            .buttonStyle(Press(p:p){press(original,$0)})
            .accessibilityLabel(title)
            .accessibilityHint("Activate for three seconds")
            .accessibilityAction {
                release()
                press(original,true)
                guard let token=held else{return}
                timer=Task { @MainActor in
                    do {try await Task.sleep(for:.seconds(3))} catch {return}
                    if held==token {release()}
                }
            }
            .disabled(latched || blocked || (!original && m.studioReference==nil))
    }
    struct Press:ButtonStyle {
        let p:StudioPalette
        let change:(Bool)->Void
        func makeBody(configuration:Configuration)->some View{
            configuration.label.font(.caption.bold()).padding(6)
                .foregroundStyle(configuration.isPressed ? p.reverse:p.ink)
                .background(configuration.isPressed ? p.ink:p.inset,in:RoundedRectangle(cornerRadius:6))
                .onChange(of:configuration.isPressed){_,value in change(value)}
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:5){
            HStack(spacing:6) {
                Text("Reference").bold()
                Menu {
                    Button("Slot "+m.otherName){m.referencePreset=nil}.disabled(m.other==nil)
                    Divider()
                    ForEach(Array(m.saved.enumerated()),id:\.offset){_,preset in
                        Button(preset.name){m.referencePreset=preset}
                    }
                } label:{Text(m.referencePreset?.name ?? "Slot "+m.otherName).lineLimit(1)}
                .frame(minWidth:60,maxWidth:180).disabled(held != nil)
                .accessibilityLabel("Comparison reference").accessibilityValue(m.referencePreset?.name ?? "Slot "+m.otherName)
                .help("Preview a saved copy without replacing A or B")
                hold(m.referencePreset==nil ? "Hold slot":"Hold preset",false)
                Button(latched ? "Stop":"Start"){
                    if latched {release()}
                    else {press(false,true);latched=held != nil}
                }.disabled(!latched && (blocked || held != nil || m.studioReference==nil))
                .help("Compare until Stop, Escape or focus loss")
                Spacer(minLength:0)
                hold("Hold Original",true)
            }
            HStack(spacing:6){
                Toggle("Match A/B",isOn:$m.matchAB).toggleStyle(StudioSwitch(p:p))
                    .disabled(held != nil || m.soloID != nil || m.other==nil)
                    .help("Matches slots A and B. Reference playback only attenuates to the active level when possible.")
                Text("Offset").foregroundStyle(p.soft)
                Slider(value:$m.referenceOffset,in:-12...0).frame(maxWidth:105)
                    .accessibilityLabel("Reference offset").accessibilityValue(studioText("%+.1f dB",m.referenceOffset))
                    .disabled(held != nil).help("Temporary reference attenuation only")
                Text(studioText("%+.1f dB",m.referenceOffset)).monospacedDigit()
                Button("Reset"){m.referenceOffset=0}.disabled(held != nil || m.referenceOffset==0)
                    .accessibilityLabel("Reset reference offset")
                Spacer(minLength:0)
                Text(status).foregroundStyle(p.accent).monospacedDigit()
            }
        }.font(.caption).buttonStyle(StudioKey(p:p,small:true)).padding(6)
        .background(p.inset,in:RoundedRectangle(cornerRadius:8))
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)){_ in release()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)){_ in release()}
        .onChange(of:m.key(m.usingB)){release()}
        .onChange(of:m.studioHold){if m.studioHold==nil {release()}}
        .onDisappear{release()}
    }
}

struct StudioChannelRow:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let band:Band
    let index:Int
    @Binding var channel:Int
    var wide=false
    @EditLocal private var confirm=false
    var body:some View {
        HStack(spacing:1) {
            ForEach([1,0,2],id:\.self) { ch in
                let active=channel==ch
                let name=["Both","Left","Right"][ch]
                Button {
                    if ch==0 && channel != 0 {confirm=true} else {channel=ch}
                } label:{
                    Text(wide ? name:(ch==0 ? "Both":String(name.prefix(1)))).font(.system(size:wide ? 12:10,weight:.semibold))
                        .frame(width:wide ? 53:(ch==0 ? 34:21),height:wide ? 28:21)
                        .foregroundStyle(active ? p.reverse:p.soft)
                        .background(active ? p.ink:p.inset,in:RoundedRectangle(cornerRadius:4))
                }.buttonStyle(.plain).accessibilityLabel("Filter \(index+1) · "+name)
                    .accessibilityAddTraits(active ? .isSelected:[]).help(name)
            }
        }.confirmationDialog("Assign filter \(index+1) to both ears?",isPresented:$confirm) {
            Button("Assign both"){channel=0}
        }
    }
}
