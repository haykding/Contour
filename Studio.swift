import SwiftUI
import AppKit
private typealias StudioState<T> = SwiftUI.State<T>

// Localize display values only. File formats and DSP inputs stay locale-independent.
func studioText(_ format:String,_ arguments:CVarArg...) -> String {
    String(format:format,locale:Locale.current,arguments:arguments)
}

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
                        Circle().fill(configuration.isOn && p.dark ? p.reverse : Color.white).frame(width:14,height:14).padding(2)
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
    var canEditStudioBand:Bool { studioPage == .personal || studioPage == .parametric }
    var studioPreview:Bool { studioPage == .flat }
    var preventSave:Bool { audition != nil || studioPreview || (hasFit && pending) }

    func showStudio(_ page:StudioPage) {
        guard !listening, page != studioPage, page != .flat || soloID == nil else { return }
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
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var m:Model
    @Environment(\.colorSchemeContrast) private var contrast
    @StudioState private var shortcuts=false
    @StudioState private var headroom=false
    @StudioState private var showMix=true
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
            let pathMinimum:CGFloat = m.studioPage == .parametric ? 940:840
            let showsPath = m.studioPage == .personal ? h>=680 && !focusGraph : h>=pathMinimum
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
                        HStack(spacing:wide ? 18:10){
                            personal(w,h,compact,wide)
                            if !focusGraph || compact {
                                Group {
                                    if showMix { StudioMixPanel(m:m,p:p) }
                                    else if h<800 {
                                        ScrollView {StudioSummary(m:m,p:p).frame(height:520)}
                                    } else {StudioSummary(m:m,p:p)}
                                }.frame(width:min(365,max(272,w*0.272))).studioPanel(p)
                            }
                        }
                    }
                    if showsPath {StudioPath(m:m,p:p,wide:wide && h>=800).studioPanel(p)}
                }.padding(.horizontal,inset).padding(.vertical,compact ? 6:wide ? 16:12).background(p.window)
                footer(compact,showsPath).padding(.horizontal,inset).frame(height:32)
            }
            .lineLimit(1).font(.system(size:13)).foregroundStyle(p.ink)
            .background(p.panel).tint(p.accent)
            .onChange(of:m.studioPage){_,_ in focusGraph=false}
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
                Text(failure.summary).foregroundStyle(p.accent).lineLimit(nil);Spacer()
                Button("Restart Audio"){m.restartAudio(failure.id)}
                Button("Keep Audio Off"){if m.failure?.id==failure.id {m.stopLive()}}
            }.padding(8)
        }
        ForEach([m.libraryStore,m.assignmentStore],id:\.key){store in
            if let notice=store.notice {
                HStack{Text(notice).lineLimit(nil);Spacer();Button("Preset Recovery…"){store.exportOriginal()}}.padding(8)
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
            MatchedBypassButton(m:m,p:p,long:long)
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
                HStack(spacing:w<920 ? 3:9){
                    if compact {
                        Menu {
                            ForEach(StudioPage.allCases) { page in
                                Button {m.showStudio(page)} label:{
                                    Label(page.rawValue,systemImage:page.icon)
                                }
                                .disabled(page == .flat && m.soloID != nil)
                            }
                        } label:{
                            HStack(spacing:6) {
                                Label(m.studioPage.rawValue,systemImage:m.studioPage.icon)
                                Image(systemName:"chevron.down").font(.caption.bold())
                            }.font(.headline).padding(.horizontal,8).frame(height:27)
                                .background(p.inset,in:RoundedRectangle(cornerRadius:7))
                        }
                        .menuIndicator(.hidden).fixedSize().accessibilityLabel("Switch workspace")
                        .accessibilityValue(m.studioPage.rawValue)
                        .help("Switch workspace")
                    } else {
                        Text("Personal EQ").font(.system(size:wide ? 21:18,weight:.bold)).tracking(-0.6)
                    }
                    if wide {
                        p.line.frame(width:1,height:20)
                        Circle().fill(p.hot).frame(width:7,height:7)
                        Text(m.bypassed || t.bypass || m.soloID != nil ? "Tone inactive":"Tone response").foregroundStyle(p.soft)
                    }
                    Spacer(minLength:2)
                    if !compact {
                        Button("Predicted"){m.personalPrediction.toggle()}
                            .buttonStyle(StudioKey(p:p,active:m.personalPrediction,small:true))
                            .foregroundStyle(p.measuredBlue)
                            .disabled(m.prediction.isEmpty)
                            .help("Blue shows the measured response plus both EQ stages. Orange shows personal tone.")
                            .accessibilityValue(m.personalPrediction ? "On":"Off")
                        Toggle("Spectrum",isOn:$m.showSpectrum).toggleStyle(StudioSwitch(p:p,spectrum:true))
                            .help(m.live ? "Show the measured spectrum":"The spectrum appears during Live EQ")
                        p.line.frame(width:1,height:20)
                    }
                    Button {m.travel(redo:false)} label:{Image(systemName:"arrow.uturn.backward")}
                        .disabled(m.history.past.isEmpty).help("Undo (⌘Z)").accessibilityLabel("Undo")
                    Button {m.travel(redo:true)} label:{Image(systemName:"arrow.uturn.forward")}
                        .disabled(m.history.future.isEmpty).help("Redo (⇧⌘Z)").accessibilityLabel("Redo")
                    Button("Zero gains"){m.zeroStudioGains()}.disabled(m.soloID != nil)
                    Button {
                        if compact {NSApp.keyWindow?.setContentSize(NSSize(width:w,height:870))}
                        else {focusGraph.toggle()}
                    } label:{Image(systemName:focusGraph && !compact ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")}
                        .accessibilityLabel(focusGraph && !compact ? "Restore controls":"Expand graph")
                        .help(focusGraph && !compact ? "Restore dials and inspector":"Expand graph")
                }.buttonStyle(StudioKey(p:p,flat:true,small:true)).padding(.horizontal,w<920 ? 8:14).frame(height:compact ? 38:wide ? 55:46)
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
                        StudioSectionHelp(title:"Personal EQ",text:"Drag to adjust gain. Hold Shift for fine steps. In Five bands, Option-drag a point to adjust Q. Double-click a dial to reset its gain. Hold I to inspect the selected band.",p:p)
                        Button(showMix ? "Audio inspector →":"Tone & mix →") {
                            m.cancelEdit()
                            showMix.toggle()
                        }.accessibilityValue(showMix ? "Tone and mix visible":"Audio inspector visible")
                        Button(t.bypass ? "Enable tone":"Bypass tone"){m.profile.toneSettings.bypass.toggle()}
                            .buttonStyle(StudioKey(p:p,active:t.bypass,small:true))
                    }.padding(.horizontal,14).frame(height:40).buttonStyle(StudioKey(p:p,small:true)).disabled(m.soloID != nil)
                }
            }.frame(width:area.size.width,height:area.size.height)
        }.studioPanel(p)
    }
    private func footer(_ compact:Bool,_ showsPath:Bool)->some View {
        HStack(spacing:10){
            if compact {
                Button {m.showStudio(.devices)} label:{Image(systemName:"hifispeaker")}
                    .accessibilityLabel("Devices").accessibilityValue(m.device).help(m.device)
                Button {m.openLibrary()} label:{Image(systemName:"headphones")}
                    .accessibilityLabel("Headphones").help("Headphones")
            }
            if !showsPath {
                Button {m.studioProbe.stop();m.showPath=true} label:{
                    if compact {Image(systemName:"scope")}
                    else {Label("Signal path",systemImage:"scope")}
                }
                .fixedSize()
                .help("Inspect the signal path and stage levels")
                .accessibilityLabel("Signal path inspector")
            }
            Text(m.liveStatus.hasPrefix("Live EQ off · No automatic") ? "Live EQ off · No preset assigned":m.liveStatus)
                .lineLimit(1).help(m.liveStatus).accessibilityLabel(m.liveStatus)
                .foregroundStyle(m.live ? p.signal:p.soft)
            if m.excess>0.05 && !m.bypassed {
                Button(studioText("Clip risk +%.1f dB",m.excess)){headroom=true}
                    .help("Estimated risk at full scale. Review automatic preamp.").foregroundStyle(p.accent)
                    .popover(isPresented:$headroom) {
                        VStack(alignment:.leading,spacing:12){
                            Text("Predicted clip risk").font(.headline)
                            Text(studioText("Preamp %+.1f → %+.1f dB",m.preamp,m.recommendedTrim))
                            Text("Auto follows EQ changes. Undo restores manual gain.").font(.caption).foregroundStyle(p.soft)
                            HStack {
                                Button("Cancel"){headroom=false}.keyboardShortcut(.cancelAction)
                                Button("Use Auto"){m.studioHeadroom();headroom=false}
                                    .disabled(m.soloID != nil || m.audition != nil || m.studioPreview || m.profile.auto)
                            }
                        }.padding().foregroundStyle(p.ink).background(p.panel)
                    }
            }
            Spacer()
            Toggle("Match A/B",isOn:$m.matchAB).toggleStyle(StudioSwitch(p:p)).disabled(m.soloID != nil)
            Button {openWindow(id:"analyzer")} label:{
                if compact {Image(systemName:"chart.bar.xaxis")}
                else {Label("Analyzer",systemImage:"chart.bar.xaxis")}
            }
            .fixedSize().accessibilityLabel("Audio Analyzer")
            .help("Open Audio Analyzer (⌘2)").disabled(m.listening)
            Button {shortcuts.toggle()} label:{Image(systemName:"keyboard")}
                .keyboardShortcut("?",modifiers:[]).help("Shortcuts (?)").accessibilityLabel("Shortcuts")
                .popover(isPresented:$shortcuts) {
                    VStack(alignment:.leading,spacing:10){
                        Text("Shortcuts").font(.headline)
                        ForEach(["⌘2    Audio Analyzer","Hold O    Original while Matched bypass is focused","Hold I    Inspect frequency","Shift-drag    Fine gain · lock frequency","Option-drag    Adjust Q","Space / Esc    Stop generator","Control-click    Add bell","Shift-click    Select range","⌘-click    Toggle row","⌘Z / ⇧⌘Z    Undo / redo","Esc    Cancel or stop"],id:\.self){Text($0)}
                        Button("Done"){shortcuts=false}.keyboardShortcut(.cancelAction)
                    }.padding().foregroundStyle(p.ink).background(p.panel)
                }
            Button {m.showHistory=true} label:{Label("History",systemImage:"clock.arrow.circlepath")}.disabled(m.studioPreview)
        }.font(.caption).foregroundStyle(p.soft).buttonStyle(StudioKey(p:p,flat:true,small:true))
    }
}

@MainActor func rateLabel(_ m:Model)->String {
    m.deviceUID.isEmpty ? "No output":studioText("%g kHz",m.rate/1000)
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
        self.studioPopup(StudioPalette(dark:m.studioDark))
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

// Keep the native button for keyboard and accessibility activation. The
// pointer overlay owns the entire click so release cannot toggle a second time.
struct MatchedBypassButton:View {
    @ObservedObject var m:Model
    var p:StudioPalette?
    var long=false
    @FocusState private var focused:Bool
    @StudioState private var keyToken:UUID?
    private var title:String {
        if m.bypassHold != nil {return "Original"}
        if !m.bypassed {return "Matched bypass"}
        return m.audition != nil ? "Return to preset":"Return to "+m.slotName
    }

    private func releaseKey() {
        if let token=keyToken {m.endOriginal(token);keyToken=nil}
    }
    private var button:some View {
        Button {m.toggleBypass()} label:{
            HStack(spacing:6) {
                if long {Image(systemName:"shuffle")}
                // Reserve a constant hit target across changes in the label.
                ZStack {
                    Text("Matched bypass").hidden().accessibilityHidden(true)
                    Text(title)
                }
            }
        }
    }
    var body:some View {
        Group {
            if let p {button.buttonStyle(StudioKey(p:p,active:m.bypassed))}
            else {button.foregroundStyle(m.bypassed ? Color.orange:Color.primary).fixedSize()}
        }
        .overlay {BypassPointer(m:m).allowsHitTesting(m.studioHold == nil)}
        .disabled(m.studioHold != nil || m.listening)
        .focusable()
        .focused($focused)
        .onKeyPress("o",phases:[.down,.repeat,.up]) {key in
            if key.phase == .down {
                guard key.modifiers.isEmpty else {return .ignored}
                if keyToken==nil {keyToken=m.beginOriginal()}
            } else if key.phase == .up, let token=keyToken {
                m.endOriginal(token)
                keyToken=nil
            }
            return .handled
        }
        .onChange(of:m.audition?.candidate.headphoneID,initial:true) {
            if m.audition != nil && m.studioHold == nil {focused=true}
        }
        .onChange(of:focused) {if !focused {releaseKey()}}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) {_ in releaseKey()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)) {_ in releaseKey()}
        .onReceive(NotificationCenter.default.publisher(for:NSMenu.didBeginTrackingNotification)) {_ in releaseKey()}
        .onDisappear {releaseKey()}
        .accessibilityLabel("Matched bypass")
        .accessibilityValue(m.bypassHold != nil ? "Temporary":m.bypassed ? "On":"Off")
        .accessibilityHint("Activate to toggle. Hold O to hear the original while Live EQ is on.")
        .help("Click to toggle matched bypass (⇧⌘B). Hold here or hold O while focused to compare. Release to return.")
    }
}

// Use event timestamps, independent of UI refresh rate. Mouse-up belongs
// to this view even after a drag leaves its bounds.
private struct BypassPointer:NSViewRepresentable {
    let m:Model
    func makeNSView(context:Context)->Surface {Surface()}
    func updateNSView(_ view:Surface,context:Context) {view.model=m}
    static func dismantleNSView(_ view:Surface,coordinator:()) {view.cancel()}

    final class Surface:NSView {
        weak var model:Model?
        private var press:(start:TimeInterval,token:UUID?,bypassed:Bool,live:Bool)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            cancel()
            let center=NotificationCenter.default
            center.removeObserver(self)
            guard let window else {return}
            for name in [NSWindow.didResignKeyNotification,NSWindow.willCloseNotification,NSWindow.willBeginSheetNotification] {
                center.addObserver(self,selector:#selector(interrupted(_:)),name:name,object:window)
            }
            for name in [NSApplication.willResignActiveNotification,NSMenu.didBeginTrackingNotification] {
                center.addObserver(self,selector:#selector(interrupted(_:)),name:name,object:nil)
            }
        }
        @objc private func interrupted(_ note:Notification) {cancel()}
        func cancel() {
            if let token=press?.token {model?.endOriginal(token)}
            press=nil
        }
        override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
        override func mouseDown(with event:NSEvent) {
            guard let m=model,press==nil,m.bypassHold==nil,!m.listening else {return}
            let prior=m.bypassed
            press=(event.timestamp,m.beginOriginal(),prior,m.live)
        }
        override func mouseDragged(with event:NSEvent) {
            if !bounds.contains(convert(event.locationInWindow,from:nil)) {cancel()}
        }
        override func mouseUp(with event:NSEvent) {
            guard let m=model,let start=press else {return}
            press=nil
            let click=event.timestamp-start.start<0.30 && bounds.contains(convert(event.locationInWindow,from:nil))
            if let token=start.token {
                m.endOriginal(token,latch:click)
            } else if click, start.bypassed==m.bypassed, start.live==m.live {
                m.toggleBypass()
            }
        }
    }
}
