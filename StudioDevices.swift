import SwiftUI

private typealias DeviceState<T> = SwiftUI.State<T>

struct StudioDevices: View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @DeviceState private var connected:[String:String]=[:]
    @DeviceState private var selection:String?
    @DeviceState var showApps=false

    var body:some View {
        let rows=m.outputs(connected:connected)
        let selected=selection ?? (m.deviceUID.isEmpty ? rows.first?.id:m.deviceUID)
        GeometryReader { box in
            let wide=box.size.width>=1080
            HStack(spacing:wide ? 18:12) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Text("Devices").font(.system(size:20,weight:.bold))
                        StudioSectionHelp(title:"Devices",text:"Select a device to inspect an output. Switch the active output in macOS Sound. Remembered outputs keep their assignments while disconnected.",p:p)
                    }
                    AppEQEntry(r:m.routing,p:p,selected:showApps){showApps.toggle()}
                    ScrollViewReader {scroll in
                        ScrollView {
                            VStack(alignment:.leading,spacing:0) {
                                group("Connected",rows.filter{$0.state != "Disconnected"},selected)
                                group("Remembered",rows.filter{$0.state == "Disconnected"},selected)
                            }
                        }.accessibilityLabel("Audio outputs")
                            .onChange(of:selected,initial:true){_,id in if let id {scroll.scrollTo(id)}}
                    }
                }.padding(wide ? 18:12).frame(width:wide ? min(328,box.size.width*0.26):218).studioPanel(p)
                if showApps {
                    StudioRoutingGuide(m:m,r:m.routing,p:p)
                        .padding(wide ? 18:12).studioPanel(p)
                } else if let row=rows.first(where:{$0.id==selected}) {
                    StudioOutput(m:m,p:p,row:row,wide:wide)
                        .id(row.id).studioPanel(p)
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            ContentUnavailableView(rows.isEmpty ? "No identified outputs":"Select an output",
                                                   systemImage:"speaker.wave.2",
                                                   description:Text(m.liveStatus))
                        }.padding(wide ? 18:12)
                    }.studioPanel(p)
                }
            }
        }
        .buttonStyle(StudioKey(p:p,small:true))
        .onChange(of:rows.map(\.id),initial:true){_,ids in
            // Keep a valid explicit selection across system route changes.
            if let selection,ids.contains(selection) {return}
            selection=ids.first
        }
        .task {
            while !Task.isCancelled {
                let next=ManagedOutput.connected()
                for (id,name) in next where !m.notesBlocked && m.deviceNotes[id]?.name != name {
                    m.remember(id,name:name)
                }
                if next != connected {connected=next}
                do {try await Task.sleep(for:.seconds(2))} catch {return}
            }
        }
    }

    @ViewBuilder private func group(_ title:String,_ rows:[ManagedOutput],_ selected:String?) -> some View {
        if !rows.isEmpty {
            Text(title.uppercased()).font(.system(size:10,weight:.bold)).tracking(1.1)
                .foregroundStyle(p.soft).padding(.vertical,10)
            ForEach(rows) { row in
                let active = !showApps && row.id==selected
                let current=row.id==m.deviceUID
                let assigned=m.assignments[row.id] != nil
                Button { showApps=false;selection=row.id } label:{
                    HStack(spacing:7) {
                        Image(systemName:current ? "speaker.wave.2":"hifispeaker")
                            .foregroundStyle(current ? p.signal:p.soft)
                        VStack(alignment:.leading,spacing:4) {
                            Text(row.name).fontWeight(.semibold).truncationMode(.middle)
                            let matches=rows.filter{$0.name==row.name}.map(\.id).sorted()
                            if matches.count>1,let index=matches.firstIndex(of:row.id) {
                                Text("Device \(index+1) of \(matches.count)").font(.caption).foregroundStyle(p.soft)
                            }
                            HStack(spacing:4) {
                                Text(row.state).foregroundStyle(current ? p.signal:p.soft)
                                Text(assigned ? "· Assigned":"· Unassigned").foregroundStyle(assigned ? p.signal:p.soft)
                            }.font(.caption)
                        }
                        Spacer(minLength:0)
                    }.padding(9).background(active ? p.selected:p.panel)
                        .overlay(alignment:.leading){if active {Rectangle().fill(p.hot).frame(width:3)}}
                        .contentShape(Rectangle())
                }.id(row.id).buttonStyle(.plain).help(row.name+" · "+row.id)
                    .accessibilityAddTraits(active ? .isSelected:[])
                    .accessibilityValue(assigned ? "Assigned":"Unassigned")
                Rectangle().fill(p.line).frame(height:1)
            }
        }
    }
}

enum StudioAssignmentSource {
    case current, preset(String), catalog(String)

    var title:String {
        switch self {
        case .current:return "Current tuning"
        case .preset(let name):return name
        case .catalog(let id):return Headphones.item(id)?.model ?? "Unavailable"
        }
    }

    @MainActor func resolve(_ m:Model)->Profile? {
        switch self {
        case .current:return m.preventSave ? nil:m.profile
        case .preset(let name):return m.presets.first{$0.name==name}
        case .catalog(let id):return Headphones.item(id)?.profile
        }
    }
}

private struct StudioOutput:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let row:ManagedOutput
    let wide:Bool
    @DeviceState private var source=StudioAssignmentSource.current
    @DeviceState private var search:LibrarySearch?
    @DeviceState private var expected:Profile?
    @DeviceState private var owner:EditKey?
    @DeviceState private var original:EditState?
    private func capture() {
        expected=snapshot
        owner=m.key(m.usingB)
        original=m.state
    }
    private var unchanged:Bool {
        expected==snapshot && owner==m.key(m.usingB) && original==m.state &&
        !m.listening && !m.assignmentsBlocked && m.audition==nil
    }
    @DeviceState private var replacement:Profile?
    @DeviceState private var removing=false
    @DeviceState private var recalling=false

    private var current:Bool {row.id==m.deviceUID}
    private var snapshot:Profile? {m.assignments[row.id]?.profile}
    private var candidate:Profile? {
        source.resolve(m)
    }
    private var status:String {
        if current {return m.liveStatus}
        return "Current output · "+m.device+"   ·   "+m.liveStatus
    }
    private func propose(_ profile:Profile) {
        capture();replacement=profile
    }
    private func recall() {
        guard current, !m.listening, m.audition==nil, !m.assignmentsBlocked else {return}
        m.recallDevice(row.id)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:wide ? 14:9) {
            HStack {
                Text("Output").font(.system(size:wide ? 20:17,weight:.bold))
                Spacer()
                Button("Diagnostics…"){m.previewDiagnostics()}
                Button("Signal path…"){m.showPath=true}
            }
            ScrollView {
                VStack(alignment:.leading,spacing:wide ? 16:10) {
                    banner
                    Text(status).font(.callout).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                        .foregroundStyle(p.soft).padding(9).frame(maxWidth:.infinity,alignment:.leading)
                        .background(p.inset,in:RoundedRectangle(cornerRadius:6))
                    if m.notesBlocked || m.assignmentsBlocked {
                        Text("Unreadable device data is protected. Affected settings are read-only.")
                            .lineLimit(nil).foregroundStyle(p.accent)
                    }
                    assignment
                    DisclosureGroup("DAC notes") {
                        StudioNotes(m:m,p:p,row:row,initial:m.deviceNotes[row.id]?.manual ?? ManualDAC())
                            .padding(.vertical,8)
                    }
                    DisclosureGroup("Output ID") {
                        Text(row.id).font(.callout.monospaced()).textSelection(.enabled)
                            .lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(8)
                    }
                }
            }
        }.padding(wide ? 18:12)
        .confirmationDialog("Remove the assigned snapshot for "+row.name+"?",isPresented:$removing,titleVisibility:.visible){
            Button("Remove snapshot",role:.destructive){guard unchanged else {return};m.assign(nil,to:row.id,name:row.name)}
        }
        .alert(expected==nil ? "Assign preset?":"Replace assigned snapshot?",isPresented:Binding(get:{replacement != nil},set:{if !$0 {replacement=nil}}),
               presenting:replacement){profile in
            Button(expected==nil ? "Assign":"Replace"){
                guard unchanged,candidate==profile else {m.message="Assignment changed. Review the output and try again.";return}
                m.assign(profile,to:row.id,name:row.name)
            }
            Button("Cancel",role:.cancel){}
        } message:{profile in
            Text("Recall “"+profile.name+"” automatically when switching to "+row.name+"?"+(expected.map{" Replaces “"+$0.name+"”."} ?? ""))
        }
        .confirmationDialog("Replace unsaved edits in slot "+m.slotName+" with the assigned snapshot?",isPresented:$recalling,titleVisibility:.visible){
            Button("Recall now",role:.destructive){if unchanged {recall()}}
        }
        .sheet(item:$search){browser in
            DeviceProfilePicker(search:browser,m:m,close:{search=nil},actionTitle:"Preview"){profile in
                search=nil
                if let id=profile.headphoneID {source = .catalog(id)}
            }
        }
    }

    private var banner:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                Text(row.state.uppercased()).tracking(1).font(.caption.bold()).foregroundStyle(Color(red:1,green:0.55,blue:0.33))
                Text(row.name).font(.system(size:wide ? 26:21,weight:.bold)).truncationMode(.middle)
                Text(snapshot.map{"On switch · "+$0.name} ?? "No preset · Manual start").font(.callout).lineLimit(1)
            }.foregroundStyle(Color.white)
            Spacer(minLength:0)
            HStack(spacing:14) {
                if current && m.rate>0 { Text(studioText("%.1f kHz",m.rate/1000))
                    .font(.system(size:wide ? 15:13,weight:.medium,design:.monospaced))
                    .foregroundStyle(Color(red:1,green:0.55,blue:0.33))
                    .padding(8).background(.black,in:RoundedRectangle(cornerRadius:5)) }
                Image(systemName:current ? "speaker.wave.2":"hifispeaker")
                    .font(.title2).foregroundStyle(.white).accessibilityHidden(true)
            }.padding(12).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(0.28)))
        }.padding(wide ? 24:16).frame(height:wide ? 110:96)
            .background(Color(red:0.11,green:0.13,blue:0.14),in:RoundedRectangle(cornerRadius:9))
    }

    private var assignment:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Automatic preset").font(.headline)
                StudioSectionHelp(title:"Automatic preset",text:"Assign saves a copy for this output and leaves slots A and B unchanged. Recall now loads the copy into the current slot.",p:p)
            }
            if let snapshot {
                HStack {
                    Text(Headphones.item(snapshot.headphoneID)?.model ?? snapshot.name)
                        .fontWeight(.semibold).foregroundStyle(p.signal).truncationMode(.middle).help(snapshot.name)
                    Spacer()
                    if current {
                        Button("Recall now"){if m.dirty || m.preventSave {capture();recalling=true} else {recall()}}
                    }
                    Button("Remove…",role:.destructive){capture();removing=true}
                }
            }
            HStack {
                Menu {
                    Button("Current tuning"){source = .current}
                    Divider()
                    ForEach(m.presets,id:\.name){profile in Button(profile.name){source = .preset(profile.name)}}
                } label: {
                    HStack {
                        Text(source.title).truncationMode(.middle)
                        Spacer()
                        Image(systemName:"chevron.down").font(.caption)
                    }
                }
                .frame(maxWidth:.infinity).accessibilityLabel("Assignment source")
                Button("Find headphones…"){
                    let browser=LibrarySearch(selected:candidate?.headphoneID ?? snapshot?.headphoneID)
                    browser.query=ManagedOutput.suggestion(row.name) ?? ""
                    search=browser
                }
                Button(snapshot==nil ? "Assign…":"Replace…"){if let candidate {propose(candidate)}}
                    .buttonStyle(StudioKey(p:p,active:true,small:true)).disabled(candidate==nil || candidate==snapshot)
            }
            if let candidate {
                HStack {
                    Text("Preview · "+candidate.name).fontWeight(.semibold).truncationMode(.middle).help(candidate.name)
                    Spacer()
                    Text("\(candidate.bands.filter(\.enabled).count) filters · "+(candidate.auto ? "Auto preamp":studioText("%+.1f dB",candidate.trim)))
                        .monospacedDigit().foregroundStyle(p.soft)
                }.font(.callout)
                if let info=Headphones.item(candidate.headphoneID) {
                    Text(info.model+" · "+info.source+" · "+info.fixture).font(.caption).foregroundStyle(p.soft)
                }
                StudioProfilePlot(profile:candidate,rate:m.rate,p:p).frame(height:wide ? 132:100)
                Text(studioText("Filter response · %.1f kHz",m.rate/1000)).font(.caption).foregroundStyle(p.soft)
            } else {
                Text("Source unavailable · Choose another preset").foregroundStyle(p.accent)
            }
        }.disabled(m.assignmentsBlocked || m.audition != nil || m.listening)
    }
}

private struct StudioNotes:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let row:ManagedOutput
    @DeviceState private var volume:String
    @DeviceState private var mode:DACEditor.Mode
    @DeviceState private var gain:String
    @DeviceState private var baseline:ManualDAC

    init(m:Model,p:StudioPalette,row:ManagedOutput,initial:ManualDAC) {
        self.m=m
        self.p=p
        self.row=row
        _baseline=DeviceState(initialValue:initial)
        _volume=DeviceState(initialValue:initial.volume.map(ManualDAC.display) ?? "")
        let selected:DACEditor.Mode
        var numeric=""
        switch initial.gain {
        case nil:selected = .unset
        case .unknown:selected = .unknown
        case .low:selected = .low
        case .high:selected = .high
        case .db(let value):selected = .numeric;numeric=ManualDAC.display(value)
        }
        _mode=DeviceState(initialValue:selected)
        _gain=DeviceState(initialValue:numeric)
    }

    var body:some View {
        let draft=DACEditor.validated(volume:volume,mode:mode,gain:gain)
        let latest=m.deviceNotes[row.id]?.manual ?? ManualDAC()
        VStack(alignment:.leading,spacing:10) {
            Text("Notes only · Volume unchanged")
                .foregroundStyle(p.soft).font(.callout).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
            HStack(alignment:.top,spacing:8) {
                VStack(alignment:.leading,spacing:4) {
                    Text("Volume · dB").font(.caption).foregroundStyle(p.soft)
                    TextField("Manual volume in dB",text:$volume,prompt:Text("Unset"))
                        .monospacedDigit().accessibilityLabel("Manual volume in dB")
                }
                VStack(alignment:.leading,spacing:4) {
                    Text("Gain").font(.caption).foregroundStyle(p.soft)
                    Picker("Manual gain",selection:$mode) {
                        ForEach(DACEditor.Mode.allCases,id:\.self){Text($0.rawValue)}
                    }.labelsHidden()
                }
            }
            if mode == .numeric {
                TextField("Gain in dB",text:$gain,prompt:Text("Gain in dB")).monospacedDigit().accessibilityLabel("Manual gain in dB")
            }
            HStack {
                Button("Save notes"){
                    if let draft,m.remember(row.id,name:row.name,manual:draft){baseline=draft}
                }.buttonStyle(StudioKey(p:p,active:true,small:true))
                    .disabled(draft==nil || draft==latest || baseline != latest)
                Button("Clear"){volume="";mode = .unset;gain=""}
                    .help("Clear the fields, then save to remove both notes.")
            }
            if baseline != latest {
                Text("Notes changed elsewhere. Reopen this device to reload.").foregroundStyle(p.accent).lineLimit(nil)
            } else if draft==nil {
                Text("Enter a decimal value without units.").foregroundStyle(p.accent).lineLimit(nil)
            } else if draft != latest {
                Text("Unsaved notes · Save before leaving.").foregroundStyle(p.soft).font(.caption).lineLimit(nil)
            }
        }.disabled(m.notesBlocked)
    }
}

private struct AppEQEntry:View {
    @ObservedObject var r:AppRouting
    let p:StudioPalette
    let selected:Bool
    let action:()->Void

    var body:some View {
        Button(action:action) {
            HStack(spacing:7) {
                Image(systemName:"slider.horizontal.3")
                Text("EQ by app")
                Spacer(minLength:0)
                if r.interruptedUID != nil {
                    Image(systemName:"pause.circle").accessibilityLabel("Live EQ paused")
                } else if !r.selected.isEmpty {
                    Text("\(r.selected.count) skipped")
                }
                Image(systemName:selected ? "chevron.down":"chevron.right").font(.caption)
            }
        }
        .buttonStyle(StudioKey(p:p,active:selected,small:true))
        .accessibilityAddTraits(selected ? .isSelected:[])
        .help(selected ? "Return to output settings":"Choose which apps use Live EQ")
    }
}

private struct StudioRoutingGuide:View {
    @ObservedObject var m:Model
    @ObservedObject var r:AppRouting
    let p:StudioPalette
    @DeviceState private var loaded=false

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("EQ by app").font(.system(size:20,weight:.bold)).accessibilityAddTraits(.isHeader)
                StudioSectionHelp(title:"EQ by app",text:"Music, video, browser and call apps appear here when macOS reports their audio. Other apps use Live EQ by default. Contour remembers Skip EQ when you reopen an app. Choose Use EQ to clear it. If app audio changes during playback, restart Live EQ to apply your choices.",p:p)
                Spacer()
                Text(m.live ? "Live EQ on":r.interruptedUID != nil ? "Live EQ paused":"Live EQ off")
                    .fontWeight(.semibold).foregroundStyle(m.live ? p.signal:p.soft)
            }
            Label("Current output · "+m.device,systemImage:"speaker.wave.2")
                .lineLimit(1).truncationMode(.middle).help(m.device)
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    recovery
                    if m.live {
                        Label("Turn off Live EQ to change these settings.",systemImage:"lock")
                    }
                    Text("Your choices are saved automatically.").font(.headline)
                    appList
                    Divider()
                    HStack(spacing:6) {
                        Label("Mac microphone",systemImage:"mic").fontWeight(.medium)
                        StudioSectionHelp(title:"Microphone",text:"This is the input selected in macOS Sound settings. Your call app may use another microphone. Contour never switches it.",p:p)
                        Spacer()
                        Text(r.input).foregroundStyle(p.soft).multilineTextAlignment(.trailing)
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .lineLimit(nil).padding(.vertical,3).padding(.trailing,6)
            }
            Label("Skip EQ also turns off limiter protection for that app.",systemImage:"exclamationmark.triangle")
                .foregroundStyle(p.accent).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
        }
        .foregroundStyle(p.ink)
        .task {
            while !Task.isCancelled {
                await r.updateDevices()
                if Task.isCancelled {return}
                loaded=true
                do {try await Task.sleep(for:.seconds(2))} catch {return}
            }
        }
    }

    @ViewBuilder private var recovery:some View {
        if r.voice || r.interruptedUID != nil {
            let ready = !r.voice && r.interruptedUID==m.deviceUID && !m.stoppedManually && m.intendedRoute.supported
            VStack(alignment:.leading,spacing:8) {
                Label(r.voice ? "Bluetooth voice mode" : ready ? "Stereo is back" : "Check your output",
                      systemImage:ready ? "checkmark.circle":"pause.circle")
                    .font(.headline).foregroundStyle(ready ? p.signal:p.accent)
                if r.voice {
                    Text("Live EQ needs stereo. Wait until the call ends or use a different microphone.")
                }
                if r.interruptedUID != nil {
                    HStack {
                        if ready {
                            Button("Resume Live EQ"){m.resumeRouting()}.buttonStyle(StudioKey(p:p,active:true))
                        }
                        Button("Keep EQ off"){m.cancelRoutingResume()}
                    }
                }
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                .background(p.inset,in:RoundedRectangle(cornerRadius:8))
        }
    }

    @ViewBuilder private var appList:some View {
        let names=r.apps.mapValues(\.name).merging(r.selected){name,_ in name}
        let counts=Dictionary(grouping:names.values,by:{$0}).mapValues(\.count)
        let ids=names.keys.sorted { a,b in
            let order=(names[a] ?? "").localizedStandardCompare(names[b] ?? "")
            return order == .orderedSame ? a < b : order == .orderedAscending
        }
        if !loaded {
            ProgressView("Looking for audio apps…").controlSize(.small)
        } else {
            if r.clients==nil {
                Text("Can’t read the app list. Contour will try again.").foregroundStyle(p.accent)
            } else if ids.isEmpty {
                Text("Play music or a video, or open a call app to see it here.").foregroundStyle(p.soft)
            }
            VStack(spacing:0) {
                ForEach(ids,id:\.self) { id in
                    let name=names[id] ?? "App"
                    let duplicate=(counts[name] ?? 0)>1
                    Divider()
                    appRow(id,duplicate ? "\(name) (\(id))":name,available:r.apps[id] != nil)
                }
            }
        }
    }

    private func choice(_ id:String,_ name:String,skip:Bool)->some View {
        let chosen=(r.selected[id] != nil)==skip
        let label=skip ? "Skip EQ":"Use EQ"
        return Button {
            guard !m.live,let app=r.apps[id] else {return}
            r.choose(id,name:app.name,exclude:skip)
        } label:{
            HStack(spacing:5) {
                Image(systemName:"checkmark").opacity(chosen ? 1:0).accessibilityHidden(true)
                Text(label)
            }.frame(width:74)
        }
        .buttonStyle(StudioKey(p:p,active:chosen,small:true))
        .accessibilityLabel(label+" for "+name)
        .accessibilityAddTraits(chosen ? .isSelected:[])
    }

    private func appRow(_ id:String,_ name:String,available:Bool)->some View {
        HStack(spacing:12) {
            Group {
                if let icon=r.apps[id]?.icon {
                    Image(nsImage:icon).resizable().interpolation(.high).scaledToFit()
                } else {
                    Image(systemName:"app.dashed").font(.title2).foregroundStyle(p.soft)
                }
            }.frame(width:32,height:32).accessibilityHidden(true)
            Text(name).fontWeight(.medium).lineLimit(2).truncationMode(.middle).help(name)
            Spacer(minLength:4)
            if available {
                choice(id,name,skip:false)
                choice(id,name,skip:true)
            } else {
                Text("Skip EQ · Saved").foregroundStyle(p.soft)
                Button("Use EQ"){if !m.live {r.choose(id,name:name,exclude:false)}}
                    .accessibilityLabel("Use EQ next time for "+name)
            }
        }.disabled(m.live).padding(.vertical,10)
    }
}
