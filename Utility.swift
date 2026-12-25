import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class UtilityDelegate:NSObject,NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { Updates.shared.start() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
}

// A window-local hold gesture. Never install a global shortcut or intercept typing.
struct InspectKeys:NSViewRepresentable {
    let model:Model
    final class Listener:NSView {
        weak var model:Model?
        var monitor:Any?
        var heldCode:UInt16?
        func cancel(){
            heldCode=nil
            model?.endInspect()
        }
        @objc func lostFocus(_ note:Notification){cancel();model?.cancelEdit()}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            let center=NotificationCenter.default
            center.removeObserver(self)
            if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil;cancel()}
            guard let window else {return}
            for name in [NSWindow.didResignKeyNotification,NSWindow.willCloseNotification,NSWindow.willMiniaturizeNotification,NSWindow.willBeginSheetNotification] {
                center.addObserver(self,selector:#selector(lostFocus),name:name,object:window)
            }
            for name in [NSApplication.willResignActiveNotification,NSMenu.didBeginTrackingNotification] {
                center.addObserver(self,selector:#selector(lostFocus),name:name,object:nil)
            }
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.leftMouseDown,.rightMouseDown,.flagsChanged]){[weak self] event in
                guard let self else {return event}
                return self.handle(event) ? nil:event
            }
        }
        func handle(_ event:NSEvent)->Bool {
            if event.type == .flagsChanged {
                if window?.isKeyWindow==true {model?.curveSurface?.updateHit(event.modifierFlags)}
                return false
            }
            if event.type == .keyDown,event.keyCode==kVK_Escape,window===event.window {
                if model?.transaction != nil || model?.scrollingField != nil {model?.cancelEdit();return true}
                if model?.menuPreview != nil {cancel();return true}
            }
            if event.type == .keyUp {
                guard event.keyCode==heldCode else {return false}
                cancel()
                return true
            }
            guard event.type == .keyDown else {
                if heldCode != nil || model?.menuPreview != nil {cancel()}
                return false
            }
            if let heldCode {
                if event.keyCode==heldCode {return true}
                cancel()
                if event.keyCode==kVK_Escape {return true}
            }
            guard !event.isARepeat,event.charactersIgnoringModifiers?.lowercased()=="i",
                  event.modifierFlags.intersection([.command,.control,.option,.shift,.function]).isEmpty,
                  let window,window.isKeyWindow,event.window===window,window.attachedSheet==nil,
                  !(window.firstResponder is NSText),model?.beginInspect()==true else {return false}
            heldCode=event.keyCode
            return true
        }
    }
    func makeNSView(context:Context)->Listener {Listener()}
    func updateNSView(_ view:Listener,context:Context){view.model=model}
}

struct OutputPreset:Codable {
    let device:String
    let profile:Profile
}

extension Model {
    var currentAssignment:OutputPreset? {assignments[deviceUID]}
    @discardableResult func assign(_ profile:Profile?) -> Bool {
        return audition == nil && assign(profile,to:deviceUID,name:device)
    }
    @discardableResult func recallDevice(_ uid:String)->Bool {
        if uid != deviceUID {
            endAudition()
            cancelEdit()
            deviceUID=uid
            defer { reconcileHistory() }
            guard !uid.isEmpty, let assignment=assignments[uid] else {return false}
            withoutHistory {choose(assignment.profile)}
            return true
        }
        guard !uid.isEmpty,let assignment=assignments[uid] else {return false}
        choose(assignment.profile)
        return true
    }
    // Keep device checks and audio health independent of editor visibility.
    func startMonitoring(){
        guard monitoring==nil else {return}
        monitoring=Timer.publish(every:0.25,on:.main,in:.common).autoconnect()
            .sink { [weak self] _ in self?.tick() }
        sleepObserver=NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.interruptBlind() }
        termination=NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.flushWorking();self?.stopLive() }
    }
}

struct OutputMenu:View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var m:Model
    var body:some View {
        Button("Devices…"){
            NSApp.activate(ignoringOtherApps:true)
            if m.studio {openWindow(id:"editor");m.showStudio(.devices)} else {openWindow(id:"devices")}
        }
        Menu("Automatic preset"){
            Text(m.device)
            if let entry=m.currentAssignment {
                Text("Assigned: "+entry.profile.name)
                Button("Recall assigned tuning"){m.recallDevice(m.deviceUID)}
                Button("Remove assignment"){m.assign(nil)}
            } else {Text("No assignment")}
            Divider()
            Button("Use current tuning"){m.assign(m.profile)}
                .disabled(m.deviceUID.isEmpty || (m.hasFit && m.pending))
            Menu("Assign a preset"){
                ForEach(m.presets,id:\.name){p in
                    Button(p.name){if m.assign(p) && !m.studio {m.choose(p)}}
                }
            }.disabled(m.deviceUID.isEmpty)
        }.disabled(m.audition != nil || m.deviceUID.isEmpty || m.assignmentsBlocked)
    }
}

struct LoginControl:View {
    @ObservedObject var m:Model
    var body:some View {
        Toggle("Launch at Login",isOn:Binding(get:{m.loginEnabled},set:{enabled in
            do {
                if enabled {try SMAppService.mainApp.register()}
                else {try SMAppService.mainApp.unregister()}
                m.refreshLogin()
                if m.loginPending {SMAppService.openSystemSettingsLoginItems()}
            } catch {
                m.refreshLogin()
                NSAlert(error:error).runModal()
            }
        }))
        if m.loginPending {
            Button("Approve in Login Items…"){SMAppService.openSystemSettingsLoginItems()}
        }
    }
}
extension Model {
    func refreshLogin(){
        let status=SMAppService.mainApp.status
        let pending=status == .requiresApproval
        let enabled=status == .enabled || pending
        if loginEnabled != enabled {loginEnabled=enabled}
        if loginPending != pending {loginPending=pending}
    }
}

struct FileActions:View {
    @ObservedObject var m:Model
    var body:some View {
        Button("Import EQ Preset…"){m.importPreset()}.keyboardShortcut("i",modifiers:[.command,.shift])
        Button("Paste EQ…"){m.pasteEQ()}
        Button("Refit a Copy at Output Rate…"){m.refitCopy()}
        Menu("Backup and Restore") {
            Button("Back Up Tunings…"){m.manageBackup()}
            Button("Restore Tunings…"){m.manageBackup(restore:true)}
            Button("Factory Reset…"){m.manageBackup(reset:true)}
        }
        Menu("Export EQ Preset"){
            ForEach(PresetFormat.allCases,id:\.self){format in
                Button(format.rawValue+"…"){m.exportPreset(format)}
            }
        }
    }
}

enum RunningCopy {
    static var identity:String {
        let info=Bundle.main.infoDictionary ?? [:]
        let version=info["CFBundleShortVersionString"] as? String ?? "?"
        let build=info["CFBundleVersion"] as? String ?? "?"
        let channel=info["ContourChannel"] as? String ?? "Local"
        return "Contour " + version + " (" + build + ") · " + channel
    }
    static func reveal(){NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])}
}

struct StatusControls:View {
    @ObservedObject var m:Model
    @Environment(\.openWindow) var openWindow
    func showEditor(){
        NSApp.activate(ignoringOtherApps:true)
        openWindow(id:"editor")
    }
    var body:some View {
        if m.listening {
            Button("Show Contour"){showEditor()}
            if m.blind != nil {Button("Cancel blind test"){m.cancelBlind()}}
        } else {
            Text(RunningCopy.identity)
            Button("Reveal Running Copy in Finder",action:RunningCopy.reveal)
            Button("Show Contour"){showEditor()}
            Text(m.device+" · "+String(format:"%.1f kHz",m.rate/1000))
            Text(m.slotName+" · "+m.profile.name)
            if !m.message.isEmpty {Button("View Contour message…"){showEditor()}}
            Divider()
            RecoveryActions(m:m)
            Toggle("Live EQ",isOn:Binding(get:{m.live},set:{_ in m.toggle()}))
            Toggle("Matched bypass",isOn:Binding(get:{m.bypassed},set:{_ in m.toggleBypass()}))
            BypassMatchingMenu(m:m)
            Toggle("Match A/B",isOn:$m.matchAB).disabled(m.soloID != nil)
            Button("Switch to "+m.otherName){m.switchSlot()}.disabled(m.editingFit)
            if m.soloID != nil {Button("End solo"){m.solo(nil)}}
            Button("Headphone presets…"){showEditor();m.openLibrary()}
            Menu("Presets"){
                ForEach(m.presets,id:\.name){p in
                    Button(p.name){m.choose(p)}
                }
            }
            Button("Audio Analyzer"){openWindow(id:"analyzer")}
            MeterOptions(m:m)
            OutputMenu(m:m)
            Divider()
            FileActions(m:m)
            LoginControl(m:m)
            ShortcutMenu(m:m)
            Divider()
            UpdateControls(model:m)
        }
        Button("Quit Contour"){NSApp.terminate(nil)}
    }
}

private struct BypassMatchingMenu:View {
    @ObservedObject var m:Model
    var body:some View {
        Menu("Bypass matching"){
            Picker("Reference",selection:$m.adaptiveMatch){
                Text("Fixed · IEC 60268-1").tag(false)
                Text("Adaptive · Short-term LUFS").tag(true)
            }.pickerStyle(.inline)
        }
    }
}

struct MeterOptions:View {
    @ObservedObject var m:Model
    var title="Stereo Meters"
    var body:some View {
        Menu(title){
            Toggle("Show Meters",isOn:$m.showLevels)
            Divider()
            Picker("Meter position",selection:$m.meterPre){
                Text("Pre-limiter").tag(true)
                Text("Post-limiter").tag(false)
            }.pickerStyle(.inline)
            Divider()
            Toggle("Gain reduction",isOn:$m.meterGR).disabled(!m.limiterEnabled)
            Button("Reset peaks"){resetLevels()}.disabled(!m.showLevels || !m.live)
        }
    }
}

struct UtilityCommands:Commands {
    @ObservedObject var m:Model
    @Environment(\.openWindow) var openWindow
    static func performEdit(_ redo:Bool, model m:Model, window:NSWindow?) {
        guard let window else { return }
        if let text = window.firstResponder as? NSText {
            if redo {text.undoManager?.redo()} else {text.undoManager?.undo()}
        } else if (window.sheetParent == nil || m.showHistory) && window.attachedSheet == nil {
            m.travel(redo:redo)
        }
    }
    var body:some Commands {
        CommandGroup(replacing:.undoRedo) {
            if !m.listening && !m.calibrating && !m.studioPreview && m.audition == nil {
                Button("Undo " + (m.history.past.last?.name ?? "")) { Self.performEdit(false,model:m,window:NSApp.keyWindow) }.keyboardShortcut("z")
                Button("Redo " + (m.history.future.last?.name ?? "")) { Self.performEdit(true,model:m,window:NSApp.keyWindow) }.keyboardShortcut("z",modifiers:[.command,.shift])
                Button("Reset Selected Gain") {
                    if let i=m.selectedTone,var b=m.toneBand(i) {
                        b.gain=0
                        m.replaceTone(i,b)
                    } else if let i=m.profile.bands.firstIndex(where:{$0.id==m.selected && $0.kind != 1}) {
                        m.profile.bands[i].gain=0
                    }
                }.disabled(!m.canEditStudioBand || m.library != nil || m.editingFit || m.toneDialog != nil)
                Button("Edit History…"){openWindow(id:"editor");m.showHistory=true}.keyboardShortcut("h",modifiers:[.command,.option,.shift])
            }
        }
        CommandGroup(replacing:.appInfo) {
            Button("About Contour") {
                NSApp.orderFrontStandardAboutPanel(options:[.applicationName:RunningCopy.identity])
            }
            Button("Reveal Running Copy in Finder",action:RunningCopy.reveal)
        }
        CommandGroup(after:.appInfo){UpdateControls(model:m)}
        CommandGroup(after:.help){
            if !m.listening {
                Button("Getting Started…"){openWindow(id:"editor");m.showGuide=true}
                Button("Keyboard Shortcuts"){openWindow(id:"shortcuts")}.keyboardShortcut("/",modifiers:.command)
            }
        }
        CommandGroup(after:.newItem){
            if !m.listening {
                Button("Save As…"){openWindow(id:"editor");m.name="";m.naming=true}
                    .disabled(m.preventSave).keyboardShortcut("s",modifiers:[.command,.shift])
                FileActions(m:m)
                Button("Export Equalizer APO…"){m.exportPreset(.apo)}.keyboardShortcut("e",modifiers:[.command,.shift])
            }
        }
        CommandGroup(after:.toolbar){
            if !m.listening {
                Button(m.studio ? "Use Classic Editor":"Use Hybrid Studio"){
                    m.changeEditor(!m.studio)
                }.keyboardShortcut("e",modifiers:[.command,.option])
                Divider()
                if m.studio {
                    Picker("Hybrid workspace",selection:Binding(get:{m.studioPage},set:{m.showStudio($0)})) {
                        ForEach(StudioPage.allCases){ page in
                            Text(page.rawValue).tag(page).disabled(page == .flat && m.soloID != nil)
                        }
                    }
                }
                Picker("Classic workspace",selection:Binding(get:{m.workspace},set:{m.changeEditor(false);m.workspace=$0})) {
                    ForEach(Workspace.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }
                MeterOptions(m:m)
            }
        }
        CommandMenu("Audio"){
            if m.listening {
                Button("Show Contour"){openWindow(id:"editor")}
                if m.blind != nil {Button("Cancel blind test"){m.cancelBlind()}}
            } else {
                Button("Blind ABX…"){openWindow(id:"editor");m.blindResult=nil;m.showListening=true}
                    .disabled(m.studioPreview || m.audition != nil || m.showPath || m.library != nil || m.calibrating || m.editingFit || m.naming || m.showHistory || m.showGuide || m.toneDialog != nil)
                Button("Audio Analyzer"){openWindow(id:"analyzer")}
                Button("Signal Path Inspector…"){openWindow(id:"editor");m.showPath=true}
                Divider()
                Button("Headphone presets…"){openWindow(id:"editor");m.openLibrary()}.keyboardShortcut("h",modifiers:[.command,.shift])
                Button("Show Contour"){openWindow(id:"editor")}.keyboardShortcut("1")
                Divider()
                RecoveryActions(m:m)
                Button(m.live ? "Stop Live EQ":"Start Live EQ"){m.toggle()}.keyboardShortcut("l",modifiers:[.command,.shift])
                Button(m.bypassed ? "Return to EQ":"Matched bypass"){m.toggleBypass()}.keyboardShortcut("b",modifiers:[.command,.shift])
                BypassMatchingMenu(m:m)
                Toggle("Match A/B",isOn:$m.matchAB).disabled(m.soloID != nil)
                Button("Switch A/B"){m.switchSlot()}.disabled(m.editingFit).keyboardShortcut("x",modifiers:[.command,.shift])
                Button(m.showSpectrum ? "Hide spectrum":"Show spectrum"){m.showSpectrum.toggle()}.keyboardShortcut("s",modifiers:[.command,.option])
                Divider()
                OutputMenu(m:m)
                LoginControl(m:m)
                ShortcutMenu(m:m)
            }
        }
    }
}

// Only these explicit chords are registered. No keyboard event monitor.

final class AudioHotkeys {
    private var handler:EventHandlerRef?
    private var keys=[EventHotKeyRef]()
    private weak var model:Model?
    private func perform(_ index:UInt32){
        guard let m=model,!m.listening,!m.editingFit,!m.naming,NSApp.modalWindow==nil else {return}
        switch index {
        case 1:m.toggle()
        case 2:m.toggleBypass()
        case 3:m.switchSlot()
        default:break
        }
    }
    func stop(){
        for key in keys {UnregisterEventHotKey(key)}
        keys.removeAll()
        if let handler {RemoveEventHandler(handler)}
        handler=nil
    }
    deinit {stop()}
    func start(_ m:Model)->Bool {
        stop()
        model=m
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let result=InstallEventHandler(GetApplicationEventTarget(),{_,event,context in
            guard let context,let event else {return OSStatus(eventNotHandledErr)}
            var key=EventHotKeyID()
            let status=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard status==noErr,key.signature==0x43544551 else {return OSStatus(eventNotHandledErr)}
            Unmanaged<AudioHotkeys>.fromOpaque(context).takeUnretainedValue().perform(key.id)
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard result==noErr else {return false}
        for (i,code) in [kVK_ANSI_L,kVK_ANSI_B,kVK_ANSI_X].enumerated(){
            var key:EventHotKeyRef?
            let id=EventHotKeyID(signature:0x43544551,id:UInt32(i+1))
            let result=RegisterEventHotKey(UInt32(code),UInt32(controlKey|optionKey|cmdKey),id,GetApplicationEventTarget(),0,&key)
            guard result==noErr,let key else {stop();return false}
            keys.append(key)
        }
        return true
    }
}

extension Model {
    func setGlobalKeys(_ enabled:Bool){
        if enabled && !hotkeys.start(self) {
            message="A global shortcut is unavailable. Contour’s app shortcuts still work."
            globalKeys=false
        } else {
            if !enabled {hotkeys.stop()}
            globalKeys=enabled
        }
        save("globalAudioKeys",globalKeys)
    }
}

struct ShortcutMenu:View {
    @ObservedObject var m:Model
    var body:some View {
        Menu("Global shortcuts"){
            Toggle("Enable global shortcuts",isOn:Binding(get:{m.globalKeys},set:m.setGlobalKeys))
            Divider()
            Text("Live EQ    ⌃⌥⌘L")
            Text("Matched bypass    ⌃⌥⌘B")
            Text("Switch A/B    ⌃⌥⌘X")
        }
    }
}

struct ShortcutGuide:View {
    var studio=false
    var dark=true
    private var palette:StudioPalette {StudioPalette(dark:dark)}

    private func group(_ title:String,_ rows:[(String,String)])->some View {
        VStack(alignment:.leading,spacing:7){
            Text(title).font(.headline).foregroundStyle(studio ? palette.accent:mint)
            ForEach(rows.indices,id:\.self){i in
                HStack {
                    Text(rows[i].0)
                    Spacer()
                    Text(rows[i].1).font(.system(size:12,weight:.medium,design:.rounded))
                        .padding(.horizontal,7).padding(.vertical,3)
                        .background(studio ? palette.inset:Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:5))
                }
            }
        }.padding(14).background(studio ? palette.panel:panel,in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View {
        HStack(alignment:.top,spacing:14){
            VStack(spacing:14){
                group("Personal EQ · Edit curves",[("Gain","↕ Drag"),("Frequency","↔ Drag"),("Lock frequency","⇧ Drag"),("Q · Five bands","⌥ ↕ Drag"),("Band options","Right-click"),("Inspect · Live EQ","Hold I"),("Cancel drag or preview","Esc")])
                if studio {
                    group("Listening Lab",[("Monitor","A / B / X"),("Choose answer","1 / 2"),("Submit","Return"),("Cancel","Esc")])
                }
                group("Playback",[("Live EQ","⇧⌘L"),("Matched bypass","⇧⌘B"),("Switch A/B","⇧⌘X"),("Spectrum","⌥⌘S")])
            }
            VStack(spacing:14){
                group("Windows and presets",[("Show Contour","⌘1"),("Keyboard shortcuts","⌘/"),("Headphone presets","⇧⌘H"),("Import preset","⇧⌘I"),("Export Equalizer APO","⇧⌘E")])
                group("Editing",[("Undo","⌘Z"),("Redo","⇧⌘Z"),("History","⇧⌥⌘H"),("Adjust field","⌥ Scroll"),("Fine adjustment","⇧⌥ Scroll"),("Reset gain or field","Double-click")])
                group("Optional global shortcuts",[("Live EQ","⌃⌥⌘L"),("Matched bypass","⌃⌥⌘B"),("Switch A/B","⌃⌥⌘X")])
            }
        }.frame(width:610).padding(20).background(studio ? palette.window:Color(white:0.068)).preferredColorScheme(studio && !dark ? .light:.dark)
    }
}

struct CurveBar:View {
    @ObservedObject var m:Model
    @Environment(\.openWindow) var openWindow
    func hint(_ keys:String,_ label:String)->some View {
        HStack(spacing:4){
            Text(keys).fontWeight(.semibold).padding(.horizontal,5).padding(.vertical,2)
                .background(.white.opacity(0.1),in:RoundedRectangle(cornerRadius:4))
            Text(label).foregroundStyle(.secondary)
        }.fixedSize()
    }
    var body:some View {
        HStack(spacing:10){
            if let i=m.hoveredTone ?? m.selectedTone,let b=m.toneBand(i){
                Text(m.toneName(i)+String(format:"  %.0f Hz  %+.1f dB  Q %.3g",b.hz,b.gain,b.q))
                    .monospacedDigit().foregroundStyle(toneColors[i]).lineLimit(1).minimumScaleFactor(0.8)
            } else {Text("Personal EQ").foregroundStyle(mint)}
            Spacer(minLength:0)
            hint("↕","Gain")
            hint("↔",m.profile.toneSettings.usePersonal ? "Hz":"Mid Hz")
            hint("⇧","Lock Hz")
            hint("⇧⌥ Scroll","Fine")
            if m.profile.toneSettings.usePersonal {hint("⌥ Drag","Q")}
            hint("Hold I",m.live && !m.bypassed ? "Inspect":"Inspect · EQ off")
            Button{openWindow(id:"shortcuts")}label:{Image(systemName:"questionmark.circle")}
                .help("Keyboard Shortcuts (⌘/)").accessibilityLabel("Keyboard Shortcuts")
            Button("Done"){m.editToneCurves=false}
        }.font(.caption).padding(.horizontal,18)
    }
}

extension PresetStorage {
    @MainActor func exportOriginal(){
        let panel=NSSavePanel()
        panel.title="Export original data for recovery"
        panel.message="Keep this file private. It can include preset names and output identifiers."
        panel.nameFieldStringValue=key+"-original.data"
        guard panel.runModal() == .OK, let url=panel.url else {return}
        do {try recoveryCopy().write(to:url,options:.atomic)}
        catch {NSAlert(error:error).runModal()}
    }
}
