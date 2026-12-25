import SwiftUI

private typealias LocalState<Value> = SwiftUI.State<Value>

enum ManualGain: Codable, Equatable {
    case unknown, low, high, db(Double)

    var label:String {
        switch self {
        case .unknown: "Unknown"
        case .low: "Low"
        case .high: "High"
        case .db(let value): "\(ManualDAC.display(value)) dB"
        }
    }
}

struct ManualDAC: Codable, Equatable {
    var volume:Double?
    var gain:ManualGain?

    static func display(_ value:Double) -> String {
        value.formatted(.number.grouping(.never).precision(.significantDigits(1...17)))
    }

    static func number(_ input:String) -> Double? {
        try? EQNumberFormat().parse(input)
    }
}

struct RememberedOutput: Codable, Equatable {
    var name:String
    var manual=ManualDAC()
}

// Leave the 1.5 snapshot format intact. Refuse writes on decode failure and
// preserve unedited records, including fields unknown to this version.
enum DeviceStore {
    static let notes="deviceNotes.v1"
    static let snapshots="outputPresets"

    static func read<T:Decodable>(_ key:String, as:T.Type) -> [String:T]? {
        guard settings.object(forKey:key) != nil else {return [:]}
        guard let data=settings.data(forKey:key) else {return nil}
        return try? JSONDecoder().decode([String:T].self,from:data)
    }

    static func write<T:Codable>(_ value:T?, uid:String, key:String) -> [String:T]? {
        guard !uid.isEmpty else {return nil}
        do {
            var records=[String:Any]()
            if settings.object(forKey:key) != nil {
                guard let data=settings.data(forKey:key),
                      let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {return nil}
                _ = try JSONDecoder().decode([String:T].self,from:data)
                records=raw
            }
            records[uid]=try value.map {try JSONSerialization.jsonObject(with:JSONEncoder().encode($0))}
            let data=try JSONSerialization.data(withJSONObject:records)
            let result=try JSONDecoder().decode([String:T].self,from:data)
            settings.set(data,forKey:key)
            return result
        } catch {return nil}
    }
}

struct ManagedOutput:Identifiable {
    let id:String
    let name:String
    let state:String

    static func connected() -> [String:String] {
        var result=[String:String]()
        enumerateOutputs {uid,name in
            if let uid,let name {result[String(cString:uid)]=String(cString:name)}
        }
        return result
    }

    // Only suggest a normalized catalog model or its brandless model code.
    private static let models:Set<String> = Set(Headphones.entries.flatMap { entry -> [String] in
        let model=Headphones.key(entry.model),brand=Headphones.key(entry.brand)
        return model.hasPrefix(brand) ? [model,String(model.dropFirst(brand.count))] : [model]
    })
    static func suggestion(_ name:String) -> String? {
        let key=Headphones.key(name)
        guard key.count>=5,!key.contains("dac"),!key.contains("speaker"),
              models.contains(key) else {return nil}
        return key
    }
}

extension Model {
    func outputs(connected:[String:String]) -> [ManagedOutput] {
        var names=assignments.mapValues(\.device)
        names.merge(deviceNotes.mapValues(\.name)){_,new in new}
        names.merge(connected){_,new in new}
        if !deviceUID.isEmpty {names[deviceUID]=device}
        return names.keys.filter{!$0.isEmpty}.map { uid in
            ManagedOutput(id:uid,name:names[uid]!,state:uid==deviceUID ? "Current" :
                          connected[uid] != nil ? "Connected":"Disconnected")
        }.sorted { a,b in
            if a.state != b.state {return a.state=="Current" || b.state=="Disconnected"}
            let order=a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id<b.id : order == .orderedAscending
        }
    }

    @discardableResult func remember(_ uid:String, name:String, manual:ManualDAC?=nil) -> Bool {
        guard !uid.isEmpty else {return false}
        let entry=RememberedOutput(name:name,manual:manual ?? deviceNotes[uid]?.manual ?? ManualDAC())
        if deviceNotes[uid]==entry {return true}
        guard let result=DeviceStore.write(entry,uid:uid,key:DeviceStore.notes) else {
            notesBlocked=true
            return false
        }
        deviceNotes=result
        return true
    }

    @discardableResult func assign(_ profile:Profile?, to uid:String, name:String) -> Bool {
        guard blind==nil, audition == nil, !uid.isEmpty else {return false}
        let snapshot=profile.map {OutputPreset(device:name,profile:$0)}
        var links=assignmentStore.outputs
        links[uid]=snapshot
        objectWillChange.send()
        guard assignmentStore.write(links) else {
            message="Assignment protected. Open Preset Recovery to export the original data."
            return false
        }
        remember(uid,name:name)
        return true
    }

    var liveStatus:String {
        if live {return bypassed ? "Live EQ on · Matched bypass":"Live EQ on"}
        if let failure {return failure.summary}
        if let stoppedReason {return "Live EQ off · "+stoppedReason}
        if stoppedManually {return "Live EQ off · Stopped manually"}
        if deviceUID.isEmpty {return "Live EQ off · No identifiable output"}
        if assignmentsBlocked {return "Live EQ off · Assignments unavailable"}
        if currentAssignment==nil {return "Live EQ off · No automatic preset for this output"}
        return "Live EQ off · Start manually to listen"
    }
}

struct DevicesView:View {
    @ObservedObject var m:Model
    @LocalState<[String:String]> private var connected=[String:String]()
    @LocalState<Bool> private var inspectPath=false
    @LocalState<String?> private var selection:String?

    var body:some View {
        let rows=m.outputs(connected:connected)
        VStack(alignment:.leading,spacing:0){
            VStack(alignment:.leading,spacing:4){
                Label("Current output · "+m.device,systemImage:"speaker.wave.2").font(.headline)
                HStack {
                    Text(m.liveStatus).foregroundStyle(.secondary)
                    Button("Signal Path…"){inspectPath=true}
                        .sheet(isPresented:$inspectPath){SignalPath(m:m,meter:m.peakMeter)}
                }
                if m.notesBlocked || m.assignmentsBlocked {
                    Text("Some device data could not be read. Affected edits are disabled to protect your settings.")
                        .foregroundStyle(.orange)
                }
            }.padding(16)
            Divider()
            HStack(spacing:0){
                List(rows,selection:$selection){ row in
                    VStack(alignment:.leading,spacing:4){
                        Text(row.name).font(.headline).lineLimit(2)
                        Text(row.state).font(.callout)
                        Text(row.id).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                        Text(m.assignments[row.id]?.profile.name ?? "Unassigned").lineLimit(1)
                            .foregroundStyle(.secondary)
                    }.padding(.vertical,6).help(row.id)
                }.listStyle(.sidebar).frame(width:250).accessibilityLabel("Outputs")
                Divider()
                if let row=rows.first(where:{$0.id==selection}) {
                    ScrollView {OutputDetails(m:m,row:row).id(row.id).padding(20)}
                        .frame(maxWidth:.infinity)
                } else {
                    ContentUnavailableView(rows.isEmpty ? "No identified outputs":"Select an output",
                                           systemImage:"speaker.wave.2").frame(maxWidth:.infinity)
                }
            }
        }
        .frame(minWidth:710,minHeight:500)
        .background(.background)
        .onAppear {selection=selection ?? rows.first?.id}
        .task {
            while !Task.isCancelled {
                let next=ManagedOutput.connected()
                for (uid,name) in next where m.deviceNotes[uid]?.name != name {
                    if !m.notesBlocked {m.remember(uid,name:name)}
                }
                if next != connected {connected=next}
                if selection==nil {selection=m.outputs(connected:next).first?.id}
                do {try await Task.sleep(for:.seconds(2))} catch {return}
            }
        }
    }
}

private struct OutputDetails:View {
    @ObservedObject var m:Model
    let row:ManagedOutput
    @LocalState<LibrarySearch?> private var search:LibrarySearch?
    @LocalState<Bool> private var editing=false
    @LocalState<Bool> private var removing=false
    @LocalState<Profile?> private var replacement:Profile?

    func propose(_ profile:Profile){
        if m.assignments[row.id] != nil {replacement=profile}
        else {m.assign(profile,to:row.id,name:row.name)}
    }

    var body:some View {
        let snapshot=m.assignments[row.id]?.profile
        let manual=m.deviceNotes[row.id]?.manual ?? ManualDAC()
        VStack(alignment:.leading,spacing:12){
            Text(row.name).font(.title2.bold())
            Text(row.id).font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
            Divider()
            Text("Automatic preset").font(.headline)
            if let p=snapshot {
                Text(p.name).textSelection(.enabled)
                Text("\(p.bands.count) filters · "+(p.auto ? "Automatic preamp":"Preamp \(p.trim.formatted()) dB"))
                    .foregroundStyle(.secondary)
            } else {Text("Unassigned").foregroundStyle(.secondary)}
            HStack {
                Menu(snapshot==nil ? "Assign…":"Replace…"){
                    Button("Use current tuning"){propose(m.profile)}.disabled(m.hasFit && m.pending)
                    Divider()
                    ForEach(m.presets,id:\.name){p in Button(p.name){propose(p)}}
                }.fixedSize()
                if snapshot != nil {
                    Button("Remove…",role:.destructive){removing=true}
                    if row.id==m.deviceUID {
                        Button("Recall now"){if row.id==m.deviceUID {m.recallDevice(row.id)}}
                            .help("Load this snapshot into the active slot")
                    }
                }
            }.disabled(m.assignmentsBlocked)
            if let query=ManagedOutput.suggestion(row.name) {
                Button("Search headphone presets…"){
                    let browser=LibrarySearch(selected:nil)
                    browser.query=query
                    search=browser
                }.disabled(m.assignmentsBlocked)
            }
            Text("Snapshots load at launch or when this output becomes current. Saving one leaves A and B unchanged.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            Text("External DAC / Amp").font(.headline)
            Grid(alignment:.leading,horizontalSpacing:18,verticalSpacing:8){
                GridRow {
                    Text("Manual volume").foregroundStyle(.secondary)
                    Text(manual.volume.map{"\(ManualDAC.display($0)) dB"} ?? "Unset")
                }
                GridRow {
                    Text("Manual gain").foregroundStyle(.secondary)
                    Text(manual.gain?.label ?? "Unset")
                }
            }.monospacedDigit()
            Text("Update these values manually after turning a knob or switching gain. They never change audio or digital meters.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Edit settings…"){editing=true}.disabled(m.notesBlocked)
        }.frame(maxWidth:.infinity,alignment:.leading)
        .confirmationDialog("Remove this snapshot?",isPresented:$removing,titleVisibility:.visible){
            Button("Remove",role:.destructive){m.assign(nil,to:row.id,name:row.name)}
        }
        .alert("Replace assigned snapshot?",isPresented:Binding(get:{replacement != nil},set:{if !$0 {replacement=nil}}),
               presenting:replacement){p in
            Button("Replace"){m.assign(p,to:row.id,name:row.name)}
            Button("Cancel",role:.cancel){}
        } message:{p in Text("Use “\(p.name)” for \(row.name)?")}
        .sheet(item:$search){browser in
            LibraryBrowser(search:browser,m:m,close:{search=nil},actionTitle:"Assign snapshot"){p in
                search=nil
                propose(p)
            }
        }
        .sheet(isPresented:$editing){
            DACEditor(name:row.name,initial:manual){m.remember(row.id,name:row.name,manual:$0)}
        }
    }
}

struct DACEditor:View {
    enum Mode:String,CaseIterable {case unset="Unset",unknown="Unknown",low="Low",high="High",numeric="Numeric"}
    @Environment(\.dismiss) private var dismiss
    let name:String
    let save:(ManualDAC)->Bool
    @LocalState<String> private var volume:String
    @LocalState<Mode> private var mode:Mode
    @LocalState<String> private var gain:String
    @LocalState<Bool> private var failed=false

    init(name:String,initial:ManualDAC,save:@escaping (ManualDAC)->Bool){
        self.name=name
        self.save=save
        _volume=LocalState(initialValue:initial.volume.map{ManualDAC.display($0)} ?? "")
        var numeric=""
        let selected:Mode
        switch initial.gain {
        case nil:selected = .unset
        case .unknown:selected = .unknown
        case .low:selected = .low
        case .high:selected = .high
        case .db(let value):selected = .numeric;numeric=ManualDAC.display(value)
        }
        _mode=LocalState(initialValue:selected)
        _gain=LocalState(initialValue:numeric)
    }

    var draft:ManualDAC? {Self.validated(volume:volume,mode:mode,gain:gain)}

    static func validated(volume:String,mode:Mode,gain:String)->ManualDAC? {
        let v=ManualDAC.number(volume)
        guard volume.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || v != nil else {return nil}
        var result=ManualDAC(volume:v)
        switch mode {
        case .unset: break
        case .low:result.gain = .low
        case .high:result.gain = .high
        case .unknown:result.gain = .unknown
        case .numeric:
            guard let db=ManualDAC.number(gain) else {return nil}
            result.gain = .db(db)
        }
        return result
    }

    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("External DAC / Amp").font(.title2.bold())
            Text(name).lineLimit(2)
            Form {
                TextField("Manual volume (dB)",text:$volume,prompt:Text("Unset")).monospacedDigit()
                Picker("Manual gain",selection:$mode){
                    ForEach(Mode.allCases,id:\.self){Text($0.rawValue)}
                }
                if mode == .numeric {TextField("Gain (dB)",text:$gain).monospacedDigit()}
            }
            if failed {Text("Couldn’t save. Existing settings were preserved.").foregroundStyle(.orange)}
            else if draft==nil {Text("Enter a decimal number such as −18.5 without units.").foregroundStyle(.orange)}
            else {Text("Leave volume empty for an unknown reading.").foregroundStyle(.secondary)}
            HStack {
                Button("Clear values"){volume="";mode = .unset;gain=""}
                Spacer()
                Button("Cancel"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("Save"){
                    if let draft {
                        if save(draft){dismiss()} else {failed=true}
                    }
                }.keyboardShortcut(.defaultAction).disabled(draft==nil)
            }
        }.padding(20).frame(width:410)
    }
}
