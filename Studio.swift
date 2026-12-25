import SwiftUI
import AppKit
private typealias StudioState<T> = SwiftUI.State<T>

// Presentation only. Studio preferences live outside working profiles and history.
struct StudioPalette {
    let dark: Bool
    var contrast = false
    private func pair(_ light:Int,_ graphite:Int) -> Color {
        let n = dark ? graphite : light
        return Color(.sRGB,red:Double(n>>16)/255,green:Double(n>>8 & 255)/255,blue:Double(n & 255)/255)
    }
    var window:Color {pair(0xe4e4df,0x121416)}
    var panel:Color {pair(0xf8f8f4,0x202326)}
    var inset:Color {pair(0xefefea,0x292c2e)}
    var plot:Color {pair(0xfafaf6,0x191c1f)}
    var line:Color {contrast ? soft : pair(0xd5d6cf,0x393d3f)}
    var grid:Color {contrast ? pair(0x919998,0x687074) : pair(0xd7dcd8,0x323639)}
    var ink:Color {pair(0x202322,0xf5f4ec)}
    var soft:Color {contrast ? ink : pair(0x59615f,0xafb7b9)}
    var accent:Color {pair(0xbd3c09,0xff8957)}
    var hot:Color {pair(0xf46124,0xff7235)}
    var selected:Color {pair(0xffede0,0x402f27)}
    var signal:Color {pair(0x12745e,0x77ddbe)}
    var spectrum:Color {pair(0x7799ab,0x6690ad)}
    var key:Color {pair(0xffffff,0x34383a)}
    var reverse:Color {pair(0xffffff,0x1a1d1d)}
}

struct StudioKey:ButtonStyle {
    let p: StudioPalette
    var active = false
    var flat = false
    var small = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration)->some View {
        Face(label:configuration.label,p:p,active:active,flat:flat,small:small,pressed:configuration.isPressed)
            .opacity(enabled ? 1:0.62)
    }
    struct Face:View {
        let label:ButtonStyleConfiguration.Label
        let p:StudioPalette
        let active,flat,small,pressed:Bool
        @StudioState private var hover=false
        var body:some View {
            label.lineLimit(1).font(.system(size:small ? 12:13,weight:.semibold))
                .foregroundStyle(active ? p.reverse : (flat ? p.soft:p.ink))
                .padding(.horizontal,small ? 7:10).frame(minHeight:small ? 27:33)
                .background(active ? p.ink : pressed ? p.selected : hover ? p.inset : flat ? .clear:p.key,in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(hover || pressed ? p.accent : flat || active ? .clear:p.line))
                .contentShape(Rectangle()).onHover{hover=$0}
        }
    }
}

struct StudioSwitch:ToggleStyle {
    let p:StudioPalette
    var spectrum=false
    func makeBody(configuration:Configuration)->some View {
        Button {configuration.isOn.toggle()} label:{
            HStack(spacing:6){
                Capsule().fill(configuration.isOn ? (spectrum ? p.soft:p.hot) : p.soft.opacity(0.68))
                    .frame(width:30,height:18)
                    .overlay(alignment:configuration.isOn ? .trailing:.leading){
                        Circle().fill(.white).frame(width:14,height:14).padding(2)
                    }
                configuration.label.font(.system(size:13,weight:.semibold))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "On":"Off")
        .accessibilityAddTraits(configuration.isOn ? .isSelected:[])
    }
}

extension View {
    func studioPanel(_ p:StudioPalette)->some View {
        clipShape(RoundedRectangle(cornerRadius:13))
            .background(p.panel,in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(p.line))
            .shadow(color:.black.opacity(p.dark ? 0.16:0.055),radius:3,y:2)
    }
}

enum StudioPage:String, CaseIterable, Identifiable {
    case personal = "Personal EQ"
    case parametric = "Parametric EQ"
    case flat = "Auto Flat"
    case headphones = "Headphones"
    case presets = "Presets"
    case devices = "Devices"

    var id:Self { self }
    var icon:String {
        switch self {
        case .personal: "slider.vertical.3"
        case .parametric: "waveform.path"
        case .flat: "scope"
        case .headphones: "headphones"
        case .presets: "folder"
        case .devices: "hifispeaker"
        }
    }
}

extension Model {
    var canEditStudioBand:Bool { !studio || studioPage == .personal || studioPage == .parametric }
    var studioPreview:Bool { studio && studioPage == .flat }
    var preventSave:Bool { audition != nil || studioPreview || (hasFit && pending) }

    func showStudio(_ page:StudioPage) {
        guard studio, !listening, page != studioPage, page != .flat || soloID == nil else { return }
        endAudition()
        endInspect()
        cancelEdit()
        hoveredTone=nil
        selectedTone=nil
        if page == .parametric, !profile.bands.contains(where:{$0.id == selected}) {
            selected=profile.bands.first?.id
        }
        studioPage=page
    }

    func changeEditor(_ hybrid:Bool) {
        guard !listening, hybrid != studio else {return}
        endAudition()
        endInspect()
        cancelEdit()
        hoveredTone=nil
        studioPage = .personal
        studio=hybrid
    }
    func studioLayout(_ five:Bool) {
        guard five != profile.toneSettings.usePersonal else {return}
        endInspect()
        edit("Tone layout") {
            var tone=profile.toneSettings
            if five && tone.personal == nil {tone.personal=tone.personalBands}
            tone.usePersonal=five
            profile.toneSettings=tone
        }
    }
    func zeroStudioGains(){
        edit("Zero personal gains"){
            var t=profile.toneSettings
            if t.usePersonal {t.personal=t.personalBands.map{ var b=$0;b.gain=0;return b }}
            else {t.bass=0;t.mid=0;t.treble=0}
            profile.toneSettings=t
        }
    }
}

struct StudioEditor:View {
    @ObservedObject var m:Model
    @Environment(\.colorSchemeContrast) private var contrast
    @StudioState private var details=false
    private struct LoadRequest {
        let item:Profile
        let key:EditKey
        let state:EditState
    }
    @StudioState private var replacing:LoadRequest?
    @StudioState private var focusGraph=false
    private var p:StudioPalette {StudioPalette(dark:m.studioDark,contrast:contrast == .increased)}
    var body:some View {
        GeometryReader { geo in
            let w=geo.size.width,h=geo.size.height
            let compact=h<540 && m.studioPage == .personal
            let wide=w>=1200 && h>=740 && !focusGraph
            let inset:CGFloat=w>=1200 ? 22:14
            VStack(spacing:0){
                top(w).padding(.horizontal,inset).frame(height:compact ? 48:w>=1200 ? 64:54)
                rule
                if !compact {navigation(w).padding(.horizontal,inset).frame(height:w>=1200 ? 49:44);rule}
                notices
                VStack(spacing:wide ? 16:12){
                    switch m.studioPage {
                    case .headphones: StudioLibrary(m:m,p:p)
                    case .presets: StudioPresets(m:m,p:p)
                    case .devices: StudioDevices(m:m,p:p)
                    case .flat:
                        StudioFlat(m:m,p:p)
                    case .parametric:
                        StudioParametric(m:m,p:p)
                    case .personal:
                        HStack(spacing:18){
                            personal(w,h,compact,wide)
                            if wide {StudioSummary(m:m,p:p).frame(width:min(365,w*0.245)).studioPanel(p)}
                        }
                    }
                    if (m.studioPage == .personal ? h>=680 && !focusGraph : h>=840) {StudioPath(m:m,p:p,wide:wide && h>=800).studioPanel(p)}
                }.padding(.horizontal,inset).padding(.vertical,compact ? 6:wide ? 16:12).background(p.window)
                footer(w,compact).padding(.horizontal,inset).frame(height:32)
            }
            .lineLimit(1).font(.system(size:13)).foregroundStyle(p.ink)
            .background(p.panel).tint(p.accent)
            .onChange(of:m.studioPage){_,_ in details=false;focusGraph=false}
            .onChange(of:wide){_,now in if now {details=false}}
            .popover(isPresented:$details){if !wide {StudioSummary(m:m,p:p).frame(width:340,height:535).background(p.panel)}}
            .confirmationDialog("Replace the working tuning in "+m.slotName+"?",isPresented:Binding(get:{replacing != nil},set:{if !$0 {replacing=nil}}),titleVisibility:.visible,presenting:replacing){request in
                Button("Load "+request.item.name,role:.destructive){
                    guard m.key(m.usingB)==request.key, m.state==request.state,
                          m.presets.contains(request.item), !m.listening, m.audition==nil else {return}
                    m.choose(request.item)
                }
                Button("Cancel",role:.cancel){}
            } message:{_ in Text("Unsaved changes will be replaced. Undo restores the previous tuning.")}

        }
        .frame(minWidth:845,minHeight:380)
        .onDisappear{m.endInspect();m.cancelEdit();m.hoveredTone=nil}
    }
    private var rule:some View {p.line.frame(height:1)}
    @ViewBuilder private var notices:some View {
        if let failure=m.failure {
            HStack{
                Text(failure.summary).foregroundStyle(p.accent);Spacer()
                Button("Restart Audio"){m.restartAudio(failure.id)}
                Button("Keep Audio Off"){if m.failure?.id==failure.id {m.stopLive()}}
            }.padding(8)
        }
        ForEach([m.libraryStore,m.assignmentStore],id:\.key){store in
            if let notice=store.notice {
                HStack{Text(notice);Spacer();Button("Preset Recovery…"){store.exportOriginal()}}.padding(8)
            }
        }
    }
    private func logo(_ full:Bool)->some View {
        HStack(spacing:6){
            ContourMark(ink:p.ink,point:p.hot).frame(width:30,height:30)
            if full {Text("Contour").font(.system(size:23,weight:.heavy)).tracking(-1)}
        }.fixedSize().accessibilityElement(children:.ignore).accessibilityLabel("Contour")
    }
    @ViewBuilder private var choices:some View {
        ForEach(m.presets,id:\.name){item in
            Button(item.name){
                if m.dirty || (m.hasFit && m.pending) {replacing=LoadRequest(item:item,key:m.key(m.usingB),state:m.state)} else {m.choose(item)}
            }
        }
        Divider()
        Button("Headphone presets…"){m.openLibrary()}
        Button("Save As…"){m.name="";m.naming=true}.disabled(m.preventSave)
        Button("Manage presets…"){m.showStudio(.presets)}
        FileActions(m:m)
    }
    private func top(_ w:CGFloat)->some View {
        let long=w>=1050,full=w>=1200
        return HStack(spacing:full ? 15:7){
            logo(w>=906)
            Menu {choices} label:{
                HStack(spacing:6){
                    Image(systemName:"headphones")
                    Text(m.profile.name).truncationMode(.middle)
                    if m.dirty {Text("•").foregroundStyle(p.accent)}
                    Spacer(minLength:0)
                }.padding(.horizontal,10).frame(width:full ? 240:long ? 180:w>=906 ? 112:103,height:34)
                .background(p.key,in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(p.line))
            }.menuStyle(.borderlessButton).menuIndicator(.visible).tint(p.ink)
                .frame(width:full ? 240:long ? 180:w>=906 ? 112:103).padding(.horizontal,7).frame(height:34)
                .background(p.key,in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(p.line))
                .help(m.profile.name+(m.dirty ? " · Unsaved changes":""))
                .accessibilityLabel("Preset, "+m.profile.name+(m.dirty ? ", modified":""))
            Button {m.name="";m.naming=true} label:{
                if long {Text("Save as")} else {Image(systemName:"square.and.arrow.down")}
            }.accessibilityLabel("Save As").help(m.studioPreview ? "Apply or cancel Auto Flat before saving.":"Save As (⇧⌘S)").disabled(m.preventSave)
            HStack(spacing:5){
                HStack(spacing:1){
                    ForEach([false,true],id:\.self){b in
                        Button {if b != m.usingB {m.switchSlot()}} label:{Text(b ? "B":"A").frame(width:long ? 23:15)}
                            .buttonStyle(StudioKey(p:p,active:b==m.usingB,flat:true))
                            .accessibilityLabel(b ? "Tuning B":"Tuning A")
                            .accessibilityAddTraits(b==m.usingB ? .isSelected:[])
                    }
                }.padding(2).background(p.inset,in:RoundedRectangle(cornerRadius:8))
                Button(m.slotName+" → "+m.otherName){
                    if m.other == nil {m.copyToOther()} else {m.confirmCopy=true}
                }.fixedSize().disabled(m.audition != nil).help("Copy "+m.slotName+" to "+m.otherName)
                .confirmationDialog("Replace tuning "+m.otherName+" with "+m.slotName+"?",isPresented:$m.confirmCopy,titleVisibility:.visible){
                    Button("Replace "+m.otherName,role:.destructive){m.copyToOther()}
                    Button("Cancel",role:.cancel){}
                }
            }
            Spacer(minLength:0)
            Button {m.endInspect();m.cancelEdit();m.blindResult=nil;m.showListening=true} label:{
                Text("Blind test").foregroundStyle(p.accent)
            }.disabled(m.audition != nil || m.studioPreview)
                .help(m.studioPreview ? "Apply or leave Auto Flat before comparing":"Open Listening Lab")
            Button {m.toggleBypass()} label:{
                HStack(spacing:6){
                    if long {Image(systemName:"shuffle")}
                    Text(m.bypassed ? "Return to "+m.slotName:"Matched bypass")
                }
            }.buttonStyle(StudioKey(p:p,active:m.bypassed)).disabled(m.audition != nil)
            Toggle("Live EQ",isOn:Binding(get:{m.live},set:{if m.live != $0 {m.toggle()}})).toggleStyle(StudioSwitch(p:p))
            HStack(spacing:0){
                ForEach([false,true],id:\.self){dark in
                    Button {m.studioDark=dark} label:{Image(systemName:dark ? "moon":"sun.max").frame(width:17)}
                        .buttonStyle(StudioKey(p:p,active:m.studioDark==dark,flat:true,small:!long))
                        .accessibilityLabel(dark ? "Graphite":"Porcelain")
                        .accessibilityAddTraits(m.studioDark==dark ? .isSelected:[])
                        .help(dark ? "Graphite":"Porcelain")
                }
            }.padding(2).background(p.inset,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(StudioKey(p:p)).fixedSize(horizontal:false,vertical:true)
    }
    private func navigation(_ w:CGFloat)->some View {
        let small=w<1150
        return HStack(spacing:small ? 2:7){
            ForEach(StudioPage.allCases) { page in
                let active=m.studioPage==page
                Button {focusGraph=false;m.showStudio(page)} label:{
                    Label(page.rawValue,systemImage:page.icon)
                }
                .disabled(page == .flat && m.soloID != nil)
                .buttonStyle(StudioKey(p:p,active:active,flat:!active,small:small))
                .accessibilityAddTraits(active ? .isSelected:[])
                .help(page == .flat && m.soloID != nil ? "End solo before calibrating":page.rawValue)
            }
            Spacer(minLength:2)
            Button {m.showStudio(.devices)} label:{
                HStack(spacing:5){
                    Image(systemName:"hifispeaker")
                    Text(m.device).truncationMode(.middle)
                    if w>=940 {Text(rateLabel(m)).monospacedDigit().fixedSize()}
                }.padding(.horizontal,8).frame(height:30).background(p.inset,in:RoundedRectangle(cornerRadius:6))
            }.buttonStyle(.plain).help(m.device+" · "+rateLabel(m))
        }.labelStyle(.titleAndIcon).buttonStyle(StudioKey(p:p,flat:true,small:small))
    }
    private func personal(_ w:CGFloat,_ h:CGFloat,_ compact:Bool,_ wide:Bool)->some View {
        let t=m.profile.toneSettings
        return GeometryReader { area in
            VStack(spacing:0){
                HStack(spacing:9){
                    Text("Personal EQ").font(.system(size:wide ? 21:18,weight:.bold)).tracking(-0.6)
                    if !compact {
                        p.line.frame(width:1,height:20)
                        Circle().fill(p.hot).frame(width:7,height:7)
                        Text(m.bypassed || t.bypass || m.soloID != nil ? "Tone inactive":"Tone response").foregroundStyle(p.soft)
                    }
                    Spacer(minLength:2)
                    if !compact {
                        Toggle("Spectrum",isOn:$m.showSpectrum).toggleStyle(StudioSwitch(p:p,spectrum:true))
                            .help(m.live ? "Show the measured spectrum":"The spectrum appears during Live EQ")
                        p.line.frame(width:1,height:20)
                    }
                    Button {m.travel(redo:false)} label:{Image(systemName:"arrow.uturn.backward")}
                        .disabled(m.history.past.isEmpty).help("Undo (⌘Z)").accessibilityLabel("Undo")
                    Button {m.travel(redo:true)} label:{Image(systemName:"arrow.uturn.forward")}
                        .disabled(m.history.future.isEmpty).help("Redo (⇧⌘Z)").accessibilityLabel("Redo")
                    Button("Zero gains"){m.zeroStudioGains()}.disabled(m.soloID != nil)
                    if !wide {
                        Button {details=true} label:{Image(systemName:"sidebar.right")}
                            .help("Audio inspector").accessibilityLabel("Audio inspector")
                    }
                    Button {
                        if compact {NSApp.keyWindow?.setContentSize(NSSize(width:w,height:870))}
                        else {focusGraph.toggle()}
                    } label:{Image(systemName:focusGraph ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")}
                        .accessibilityLabel(focusGraph ? "Restore controls":"Expand graph")
                }.buttonStyle(StudioKey(p:p,flat:true,small:true)).padding(.horizontal,14).frame(height:compact ? 38:wide ? 55:46)
                if !compact {StudioGraph(m:m,p:p)}
                if !focusGraph || compact {
                    rule
                    StudioDials(m:m,p:p)
                        .frame(height:compact ? max(112,area.size.height-80):min(244,max(150,area.size.height*0.39)))
                        .disabled(t.bypass || m.soloID != nil)
                    rule
                    HStack(spacing:7){
                        ForEach([false,true],id:\.self){five in
                            Button(five ? "Five bands":"Simple"){m.studioLayout(five)}
                                .buttonStyle(StudioKey(p:p,active:t.usePersonal==five,flat:true,small:true))
                                .accessibilityAddTraits(t.usePersonal==five ? .isSelected:[])
                        }
                        Spacer()
                        if !compact && w>=900 {
                            Text("Shift for fine gain  ·  Hold I to inspect").font(.caption).foregroundStyle(p.soft)
                        }
                        Spacer()
                        Button {m.openToneShape()} label:{Label("Tone & mix",systemImage:"slider.horizontal.3")}
                            .popover(isPresented:Binding(get:{m.showingToneShape && !m.showPath},set:{if !m.showPath {m.showingToneShape=$0}})){AdvancedControls(m:m,session:m.toneSession,studio:p)}
                        Button(t.bypass ? "Enable tone":"Bypass tone"){m.profile.toneSettings.bypass.toggle()}
                            .buttonStyle(StudioKey(p:p,active:t.bypass,small:true))
                    }.padding(.horizontal,14).frame(height:40).buttonStyle(StudioKey(p:p,small:true)).disabled(m.soloID != nil)
                }
            }.frame(width:area.size.width,height:area.size.height)
        }.studioPanel(p)
    }
    private func footer(_ w:CGFloat,_ compact:Bool)->some View {
        HStack(spacing:10){
            if compact {
                Button {m.showStudio(.devices)} label:{Label(m.device,systemImage:"hifispeaker").truncationMode(.middle)}
                Button {m.openLibrary()} label:{Label("Headphones",systemImage:"headphones")}
            } else {
                Text("04.3   /   HYBRID STUDIO").font(.system(size:10,weight:.bold,design:.monospaced)).tracking(0.7)
            }
            Text(compact && m.liveStatus.hasPrefix("Live EQ off · No automatic") ? "EQ off · No preset assigned":m.liveStatus).help(m.liveStatus).foregroundStyle(m.live ? p.signal:p.soft)
            if m.excess>0.05 && !m.bypassed {Text("Predicted clip risk").help("Estimated from EQ gain and preamp at full-scale input. This is not a measured peak.").foregroundStyle(p.accent)}
            Spacer()
            Toggle("Match A/B",isOn:$m.matchAB).toggleStyle(StudioSwitch(p:p)).disabled(m.soloID != nil)
            Button {m.showHistory=true} label:{Label("History",systemImage:"clock.arrow.circlepath")}.disabled(m.studioPreview)
            Button {m.changeEditor(false)} label:{Label("Classic",systemImage:"rectangle.split.2x1")}
        }.font(.caption).foregroundStyle(p.soft).buttonStyle(StudioKey(p:p,flat:true,small:true))
    }
}

func rateLabel(_ m:Model)->String {
    m.deviceUID.isEmpty ? "No output":String(format:"%g kHz",m.rate/1000)
}

private struct StudioSummary:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    private static let art=Bundle.main.url(forResource:"StudioHeadset",withExtension:"png").flatMap(NSImage.init(contentsOf:))
    private func line(_ title:String,_ value:String)->some View {
        HStack {Text(title).foregroundStyle(p.soft);Spacer();Text(value).fontWeight(.medium).truncationMode(.middle)}
            .font(.system(size:13)).padding(.vertical,8)
    }
    var body:some View {
        VStack(spacing:0){
            HStack{
                Image(systemName:"scope")
                Text("Audio inspector").font(.system(size:17,weight:.bold))
                Spacer()
                Button {m.showPath=true} label:{Image(systemName:"arrow.up.right.square")}.accessibilityLabel("Signal Path Inspector")
            }.padding(.horizontal,16).frame(height:52)
            p.line.frame(height:1)
            ZStack {
                p.inset
                Canvas{ctx,size in
                    for x in stride(from:8.0,to:size.width,by:15){
                        for y in stride(from:8.0,to:size.height,by:15){
                            ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.5,height:1.5)),with:.color(p.soft.opacity(0.38)))
                        }
                    }
                }
                if let art=Self.art {Image(nsImage:art).resizable().scaledToFit().accessibilityHidden(true)}
            }.frame(minHeight:95,maxHeight:230)
            VStack(spacing:0){
                HStack {
                    Text(Headphones.item(m.profile.headphoneID)?.model ?? (m.profile == .hd ? "HD 660S2":"Headphones")).font(.title3.bold())
                    Spacer()
                    Text("PROFILE").font(.system(size:10,weight:.bold,design:.monospaced)).tracking(1).foregroundStyle(p.accent)
                }.padding(.vertical,10)
                line("Tuning",m.profile.name)
                p.line.frame(height:1)
                line("Output",m.device)
                p.line.frame(height:1)
                line("Sample rate",rateLabel(m))
                p.line.frame(height:1)
                line("DSP delay",m.pathDelay)
                p.line.frame(height:1)
                if m.showLevels {StudioLevels(m:m,p:p,compact:true).id(m.meterIdentity).padding(.vertical,10)}
            }.padding(.horizontal,16)
            Spacer(minLength:0)
        }.foregroundStyle(p.ink).background(p.panel).buttonStyle(StudioKey(p:p,flat:true))
    }
}

// Popovers are separate presentation roots. Set the surface and text together.
extension View {
    @ViewBuilder func studioSheet(_ m:Model) -> some View {
        if m.studio {self.studioPopup(StudioPalette(dark:m.studioDark))}
        else {self}
    }
    func studioPopup(_ p:StudioPalette) -> some View {
        self.lineLimit(nil).foregroundStyle(p.ink).background(p.panel)
            .buttonStyle(StudioKey(p:p,small:true))
            .toggleStyle(StudioSwitch(p:p))
            .tint(p.accent).environment(\.colorScheme,p.dark ? .dark:.light)
            .preferredColorScheme(p.dark ? .dark:.light)
    }
}

struct StudioChoice:View {
    let p:StudioPalette
    let name:String
    let labels:[String]
    @Binding var first:Bool
    var body:some View {
        HStack(spacing:2){
            ForEach(0..<2,id:\.self){ i in
                let chosen = first == (i==0)
                Button {first = i==0} label:{Text(labels[i]).frame(maxWidth:.infinity)}
                    .buttonStyle(StudioKey(p:p,active:chosen,flat:!chosen,small:true))
                    .accessibilityLabel(name+" · "+labels[i])
                    .accessibilityAddTraits(chosen ? .isSelected:[])
            }
        }.padding(3).background(p.inset,in:RoundedRectangle(cornerRadius:9))
    }
}

struct StudioTrack:ViewModifier {
    let p:StudioPalette
    let amount:Double
    @Environment(\.isEnabled) private var enabled
    func body(content:Content)->some View {
        content.tint(p.hot).overlay {
            GeometryReader { box in
                Capsule().fill(enabled ? p.hot:p.soft.opacity(0.45))
                    .frame(width:max(0,box.size.width-20)*min(1,max(0,amount)),height:5)
                    .frame(maxHeight:.infinity,alignment:.leading)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
