import SwiftUI

private typealias DeviceState<T> = SwiftUI.State<T>

struct StudioDevices: View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @DeviceState private var connected:[String:String]=[:]
    @DeviceState private var selection:String?

    var body:some View {
        let rows=m.outputs(connected:connected)
        let selected=selection ?? (m.deviceUID.isEmpty ? rows.first?.id:m.deviceUID)
        GeometryReader { box in
            let wide=box.size.width>=1080
            HStack(spacing:wide ? 18:12) {
                VStack(alignment:.leading,spacing:12) {
                    Text("Devices").font(.system(size:20,weight:.bold))
                    Text("Choose a device to edit. Switch outputs in macOS.")
                        .font(.callout).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                        .padding(10).foregroundStyle(p.soft).background(p.inset,in:RoundedRectangle(cornerRadius:7))
                    ScrollView {
                        VStack(alignment:.leading,spacing:0) {
                            group("Connected",rows.filter{$0.state != "Disconnected"},selected)
                            group("Remembered",rows.filter{$0.state == "Disconnected"},selected)
                        }
                    }.accessibilityLabel("Audio outputs")
                }.padding(wide ? 18:12).frame(width:wide ? min(328,box.size.width*0.26):218).studioPanel(p)
                if let row=rows.first(where:{$0.id==selected}) {
                    StudioOutput(m:m,p:p,row:row,wide:wide)
                        .id(row.id).studioPanel(p)
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            ContentUnavailableView(rows.isEmpty ? "No identified outputs":"Select an output",
                                                   systemImage:"speaker.wave.2",
                                                   description:Text(m.liveStatus))
                            StudioRoutingGuide(p:p)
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
                let active=row.id==selected
                let current=row.id==m.deviceUID
                let assigned=m.assignments[row.id] != nil
                Button { selection=row.id } label:{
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
                                if assigned {Label("Assigned",systemImage:"checkmark").labelStyle(.iconOnly).foregroundStyle(p.signal)}
                            }.font(.caption)
                        }
                        Spacer(minLength:0)
                    }.padding(9).background(active ? p.selected:p.panel)
                        .overlay(alignment:.leading){if active {Rectangle().fill(p.hot).frame(width:3)}}
                        .contentShape(Rectangle())
                }.id([row.id,row.state]).buttonStyle(.plain).help(row.name+" · "+row.id)
                    .accessibilityAddTraits(active ? .isSelected:[])
                    .accessibilityValue(assigned ? "Assigned":"Unassigned")
                Rectangle().fill(p.line).frame(height:1)
            }
        }
    }
}

private struct StudioOutput:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let row:ManagedOutput
    let wide:Bool
    @DeviceState private var source:String?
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
        guard let source else {return m.preventSave ? nil:m.profile}
        return m.presets.first{$0.name==source}
    }
    private var status:String {
        if current {return m.liveStatus}
        return "Current output · "+m.device+"   ·   "+m.liveStatus
    }
    private func propose(_ profile:Profile) {
        if snapshot==nil {m.assign(profile,to:row.id,name:row.name)}
        else {capture();replacement=profile}
    }
    private func recall() {
        guard current, !m.listening, m.audition==nil, !m.assignmentsBlocked else {return}
        m.recallDevice(row.id)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:wide ? 14:9) {
            HStack {
                Text("Output management").font(.system(size:wide ? 20:17,weight:.bold))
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
                    HStack(alignment:.top,spacing:wide ? 24:14) {
                        assignment.frame(maxWidth:.infinity,alignment:.leading)
                        StudioNotes(m:m,p:p,row:row,initial:m.deviceNotes[row.id]?.manual ?? ManualDAC())
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                    DisclosureGroup("Device details") {
                        Text(row.id).font(.callout.monospaced()).textSelection(.enabled)
                            .lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(8)
                    }
                    StudioRoutingGuide(p:p)
                }
            }
        }.padding(wide ? 18:12)
        .confirmationDialog("Remove the assigned snapshot for "+row.name+"?",isPresented:$removing,titleVisibility:.visible){
            Button("Remove snapshot",role:.destructive){guard unchanged else {return};m.assign(nil,to:row.id,name:row.name)}
        }
        .alert("Replace assigned snapshot?",isPresented:Binding(get:{replacement != nil},set:{if !$0 {replacement=nil}}),
               presenting:replacement){profile in
            Button("Replace"){guard unchanged else {return};m.assign(profile,to:row.id,name:row.name)}
            Button("Cancel",role:.cancel){}
        } message:{profile in Text("Use “"+profile.name+"” for "+row.name+"?")}
        .confirmationDialog("Replace unsaved edits in slot "+m.slotName+" with the assigned snapshot?",isPresented:$recalling,titleVisibility:.visible){
            Button("Recall now",role:.destructive){if unchanged {recall()}}
        }
        .sheet(item:$search){browser in
            LibraryBrowser(search:browser,m:m,close:{search=nil},actionTitle:"Assign snapshot"){profile in
                search=nil
                propose(profile)
            }
        }
    }

    private var banner:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                Text(row.state.uppercased()).tracking(1).font(.caption.bold()).foregroundStyle(Color(red:1,green:0.55,blue:0.33))
                Text(row.name).font(.system(size:wide ? 26:21,weight:.bold)).truncationMode(.middle)
                Text(snapshot?.name ?? "No automatic preset").font(.callout).lineLimit(1)
            }.foregroundStyle(Color.white)
            Spacer(minLength:0)
            HStack(spacing:14) {
                if current && m.rate>0 { Text(String(format:"%.1f kHz",m.rate/1000))
                    .font(.system(size:wide ? 15:13,weight:.medium,design:.monospaced))
                    .foregroundStyle(Color(red:1,green:0.55,blue:0.33))
                    .padding(8).background(.black,in:RoundedRectangle(cornerRadius:5)) }
                Image(systemName:current ? "speaker.wave.2":"hifispeaker")
                    .font(.title2).foregroundStyle(.white).accessibilityHidden(true)
            }.padding(12).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(0.28)))
        }.padding(wide ? 24:16).frame(height:wide ? 146:110)
            .background(Color(red:0.11,green:0.13,blue:0.14),in:RoundedRectangle(cornerRadius:9))
    }

    private var assignment:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Automatic preset").font(.headline)
            Text("Load a copy when you use this output. A and B stay unchanged.")
                .foregroundStyle(p.soft).font(.callout).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
            if let snapshot {
                Text(snapshot.name).fontWeight(.semibold).foregroundStyle(p.signal).truncationMode(.middle).help(snapshot.name)
                Text("\(snapshot.bands.count) filters · "+(snapshot.auto ? "Auto preamp":String(format:"%+.1f dB",snapshot.trim)))
                    .font(.caption).foregroundStyle(p.soft)
            } else {Text("Unassigned").foregroundStyle(p.soft)}
            HStack {
                Menu {
                    Button("Current tuning"){source=nil}
                    Divider()
                    ForEach(m.presets,id:\.name){profile in Button(profile.name){source=profile.name}}
                } label: {HStack {Text(source ?? "Current tuning").truncationMode(.middle);Spacer();Image(systemName:"chevron.down").font(.caption)}}
                .frame(maxWidth:.infinity).accessibilityLabel("Assignment source")
                Button(snapshot==nil ? "Assign":"Replace…"){if let candidate {propose(candidate)}}
                    .buttonStyle(StudioKey(p:p,active:true,small:true)).disabled(candidate==nil)
            }
            if snapshot != nil {
                HStack {
                    if current {
                        Button("Recall now"){if m.dirty || m.preventSave {capture();recalling=true} else {recall()}}
                    }
                    Button("Remove…",role:.destructive){capture();removing=true}
                }
            }
            if let query=ManagedOutput.suggestion(row.name) {
                Button("Search headphone presets…"){
                    let browser=LibrarySearch(selected:nil)
                    browser.query=query
                    search=browser
                }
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
            Text("DAC / amp notes").font(.headline)
            Text("For reference only. These notes won’t change your volume.")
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

private struct StudioRoutingGuide:View {
    let p:StudioPalette
    var body:some View {
        DisclosureGroup("Bluetooth call help") {
            Text("If a call pauses EQ, check the microphone in your call app or Sound settings. Restart Live EQ when stereo returns.")
                .foregroundStyle(p.soft).lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading).padding(8)
        }
    }
}
