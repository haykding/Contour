import Foundation
import CryptoKit

private enum StorageError:Error { case unsafe }

extension Profile {
    var usable:Bool {
        guard toneSettings.shape.valid, headphoneMix.valid, !name.isEmpty, bands.count <= 32, Set(bands.map(\.id)).count == bands.count,
              bands.allSatisfy({ kinds.indices.contains($0.kind) && channels.indices.contains($0.channel)
                  && (1...96000).contains($0.hz) && (0.001...1000).contains($0.q)
                  && abs($0.gain)<=100 }), abs(trim)<=180,
              (fitRate.map{(32000...1_536_000).contains($0)} ?? true),
              [toneSettings.bass,toneSettings.mid,toneSettings.treble].allSatisfy({abs($0)<=100}),
              (1...96000).contains(toneSettings.midHz) else {return false}
        if let c=correction {
            if let file=c.calibration?.imported {
                guard file.valid(headphoneID),c.target == .harman,
                      c.calibration?.consensus.isEmpty==true else {return false}
            }
            if let regions=c.calibration?.regions {
                guard regions.count==RegionLimits.names.count,
                      regions.allSatisfy({(0...12).contains($0.tolerance)}) else {return false}
            }
            guard c.custom.count == Correction.anchors.count,
                  c.options.weights.count == FitOptions.anchors.count,
                  (c.custom+c.options.weights+[c.strength,c.limit,c.cutLimit ?? 0]).allSatisfy({abs($0)<=1000}),
                  (1...96000).contains(c.options.low), (1...96000).contains(c.options.high),
                  (c.calibration?.points ?? []).allSatisfy({(1...96000).contains($0.hz) && abs($0.db)<=180}) else {return false}
        }
        return true
    }
}

// Foundation validates the document. Retain slices of its UTF-8 source so
// unknown records never pass through NSNumber or lose precision on a save.
private func records(_ data:Data, keyed:Bool) throws -> [Data] {
    let json=try JSONSerialization.jsonObject(with:data)
    guard keyed ? json is [String:Any] : json is [Any],
          String(data:data,encoding:.utf8) != nil else {throw StorageError.unsafe}
    // JSONSerialization collapses duplicate object keys. Reject ambiguity
    // anywhere in the document before decoding individual profiles.
    func fieldCount(_ value:Any)->Int {
        if let object=value as? [String:Any] {
            return object.values.reduce(object.count){$0+fieldCount($1)}
        }
        if let list=value as? [Any] {return list.reduce(0){$0+fieldCount($1)}}
        return 0
    }
    var fields=0
    var result=[Data]()
    var depth=0, start=0, quoted=false, escaped=false
    for i in data.indices {
        let byte=data[i]
        if escaped {escaped=false;continue}
        if quoted && byte == 92 {escaped=true;continue}
        if byte == 34 {quoted.toggle();continue}
        if quoted {continue}
        if byte == 58 {fields+=1}
        if byte == 91 || byte == 123 {
            depth+=1
            if depth == 1 {start=i+1}
        } else if byte == 93 || byte == 125 || byte == 44 {
            if depth == 1 {
                let slice=data[start..<i]
                if slice.contains(where:{$0>32}) {result.append(Data(slice))}
                start=i+1
            }
            if byte != 44 {depth-=1}
        }
    }
    let count=(json as? [String:Any])?.count ?? (json as? [Any])?.count
    guard depth == 0, result.count == count, fields == fieldCount(json) else {throw StorageError.unsafe}
    return result
}

// Codable ignores extra keys. Avoid silently stripping newer settings from
// otherwise decodable records, including nested filters and corrections.
private func understood(_ original:Any, _ encoded:Any)->Bool {
    if let fields=original as? [String:Any] {
        guard let known=encoded as? [String:Any] else {return false}
        return fields.allSatisfy { key,value in
            if let other=known[key] {return understood(value,other)}
            return value is NSNull
        }
    }
    if let list=original as? [Any] {
        guard let known=encoded as? [Any], known.count==list.count else {return false}
        return zip(list,known).allSatisfy(understood)
    }
    return true
}

func decodeRecord<T:Codable>(_ data:Data)->T? {
    guard let record=try? JSONDecoder().decode(T.self,from:data),
          let original=try? JSONSerialization.jsonObject(with:data),
          let known=try? JSONSerialization.jsonObject(with:JSONEncoder().encode(record)),
          understood(original,known) else {return nil}
    return record
}

final class PresetStorage {
    let key:String
    private let defaults:UserDefaults
    private var expected:Data?
    private var opaque=[Data]()
    private var protectedUIDs=Set<String>()
    private(set) var profiles=[Profile]()
    private(set) var outputs=[String:OutputPreset]()
    private(set) var blocked=false
    private(set) var backup:URL?
    private var original:Data?
    var replaceable:Bool {
        let value=defaults.object(forKey:key)
        return !blocked && opaque.isEmpty && (value == nil || value is Data) && value as? Data == expected
    }
    var notice:String? {
        let title=key=="saved" ? "Presets":"Output assignments"
        if blocked {return title+" are read-only. Export the original data for repair."}
        if !opaque.isEmpty {return title+" · \(opaque.count) unsupported or duplicate entries preserved."}
        return nil
    }

    @MainActor init(_ key:String, defaults:UserDefaults?=nil, directory:URL?=nil) {
        self.key=key
        let defaults=defaults ?? settings
        self.defaults=defaults
        #if QA
        let directory=directory ?? FileManager.default.temporaryDirectory.appendingPathComponent(qaDomain)
        #else
        let storageRoot = switch Bundle.main.bundleIdentifier {
        case "local.haykding.Contour.StudioInternal113": "Contour Studio 110113 Internal"
        case "local.haykding.Contour.StudioAnalyzerInternal110": "Contour Studio Analyzer 110110 Internal"
        case "local.haykding.Contour.StudioAnalyzerInternal109": "Contour Studio Analyzer 110109 Internal"
        case "local.haykding.Contour.StudioCombinedInternal108": "Contour Combined 110108 Internal"
        case "local.haykding.Contour.StudioCombinedInternal": "Contour Combined Internal"
        case "local.haykding.Contour.StudioMixInternal": "Contour Mix Internal"
        case "local.haykding.Contour.StudioToolbarInternal": "Contour Toolbar Internal"
        case "local.haykding.Contour.StudioListenInternal": "Contour Listen Internal"
        case "local.haykding.Contour.StudioGeneratorInternal": "Contour Generator Internal"
        case "local.haykding.Contour.StudioPEQInternal": "Contour Studio PEQ Internal"
        case "local.haykding.Contour.StudioInternal": "Contour Studio Internal"
        default: "Contour"
        }
        let directory=directory ?? URL.applicationSupportDirectory.appendingPathComponent(storageRoot+"/Recovery")
        #endif
        guard let object=defaults.object(forKey:key) else {return}
        guard let data=object as? Data else {blocked=true;return}
        expected=data
        do {
            var names=Set<String>()
            for raw in try records(data,keyed:key=="outputPresets") {
                if key=="saved" {
                    if let p:Profile=decodeRecord(raw), p.usable, names.insert(p.name).inserted {
                        profiles.append(p)
                    } else {opaque.append(raw)}
                } else {
                    let wrapped=Data([123])+raw+Data([125])
                    guard let entry=try JSONSerialization.jsonObject(with:wrapped) as? [String:Any],
                          let uid=entry.keys.first else {throw StorageError.unsafe}
                    if let value:[String:OutputPreset]=decodeRecord(wrapped),
                       let link=value[uid], !uid.isEmpty, link.profile.usable {
                        outputs[uid]=link
                    } else {opaque.append(raw);protectedUIDs.insert(uid)}
                }
            }
            if !opaque.isEmpty {
                try FileManager.default.createDirectory(at: directory,withIntermediateDirectories:true,
                                                       attributes:[.posixPermissions:0o700])
                let digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
                let url=directory.appendingPathComponent(key+"-"+digest+".json")
                if !FileManager.default.fileExists(atPath:url.path) {
                    try data.write(to:url,options:.atomic)
                }
                guard try Data(contentsOf:url)==data else {throw StorageError.unsafe}
                backup=url
                original=data
            }
        } catch {blocked=true}
    }

    func adaptProfiles(_ transform:(Profile)->Profile){
        profiles=profiles.map(transform)
    }

    func recoveryCopy() throws -> Data {
        if let original {return original}
        guard let value=defaults.object(forKey:key) else {throw StorageError.unsafe}
        if let data=value as? Data {return data}
        return try PropertyListSerialization.data(fromPropertyList:value,format:.binary,options:0)
    }

    func write(_ items:[Profile])->Bool {
        guard key=="saved", items.allSatisfy({$0.usable}), persist(items) else {return false}
        profiles=items
        return true
    }

    func write(_ links:[String:OutputPreset])->Bool {
        guard key=="outputPresets", links.values.allSatisfy({$0.profile.usable}), protectedUIDs.isDisjoint(with:links.keys), persist(links) else {return false}
        outputs=links
        return true
    }

    private func persist<T:Encodable>(_ value:T)->Bool {
        guard !blocked else {return false}
        do {
            let current=defaults.object(forKey:key)
            guard current == nil || current is Data, current as? Data == expected,
                  let encoded=try? JSONEncoder().encode(value) else {throw StorageError.unsafe}
            var data=encoded
            if !opaque.isEmpty {
                guard let backup, try Data(contentsOf:backup)==original else {throw StorageError.unsafe}
                let end=data.removeLast()
                for record in opaque {
                    if data.count>1 {data.append(44)}
                    data.append(record)
                }
                data.append(end)
            }
            defaults.set(data,forKey:key)
            guard defaults.data(forKey:key)==data else {throw StorageError.unsafe}
            expected=data
            return true
        } catch {blocked=true;return false}
    }
}
