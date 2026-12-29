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

    @MainActor static func read<T:Decodable>(_ key:String, as:T.Type) -> [String:T]? {
        guard settings.object(forKey:key) != nil else {return [:]}
        guard let data=settings.data(forKey:key) else {return nil}
        return try? JSONDecoder().decode([String:T].self,from:data)
    }

    @MainActor static func write<T:Codable>(_ value:T?, uid:String, key:String) -> [String:T]? {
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

enum DACEditor {
    enum Mode:String,CaseIterable {case unset="Unset",unknown="Unknown",low="Low",high="High",numeric="Numeric"}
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
}
