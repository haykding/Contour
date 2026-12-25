import Foundation

/// A comparison on the display grid. Never used as input to FitPlan or consensus.
struct MeasurementOverlay: Sendable {
    let name:String
    let levels:[Double?]
    let shift:Double
    let coverage:String
    let channels:[String]
    let metadata:[String:String]
    let right:[Double?]?
    let rightShift:Double?

    func selecting(_ channel:String)->Self {
        guard channel=="Right",let right,let rightShift else {return self}
        return Self(name:name,levels:right,shift:rightShift,coverage:coverage,
                    channels:["Right"],metadata:metadata,right:nil,rightShift:nil)
    }

    static func replacement(_ result:Result<Self,Error>,pending:URL?,url:URL,cancelled:Bool)throws->Self? {
        guard !cancelled,pending==url else {return nil}
        return try result.get()
    }

    static func read(_ url:URL, primary:[Double]) throws -> Self {
        let scoped=url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        guard try url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else {
            throw PresetError("Choose a regular text or CSV file.")
        }
        let file=try FileHandle.openImport(url)
        defer {try? file.close()}
        let data=try file.read(upToCount:4_194_305) ?? Data()
        guard data.count<=4_194_304,let text=String(data:data,encoding:.utf8) else {
            throw PresetError("Choose a UTF-8 file up to 4 MB.")
        }
        return try parse(text,name:url.lastPathComponent,primary:primary)
    }

    static func parse(_ text:String,name:String,primary:[Double]) throws -> Self {
        var samples=[(hz:Double,db:Double)]()
        var phase=false, header=false, stereo=false
        var other=[Double]()
        var metadata=[String:String]()
        var channels=["Left","Right","Average","Mono"]
        for (index,row) in text.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline).enumerated() {
            let line=row.trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"\u{feff}")))
            if line.isEmpty {continue}
            if line.first==";",line.dropFirst().first?.isNumber==true {
                throw PresetError("Line \(index+1) — missing frequency.")
            }
            let comment="*#;/".contains(line.first!)
            let body=String(line.drop(while:{"*#;/ \t".contains($0)}))
            if comment,let colon=body.firstIndex(of:":") {
                let key=body[..<colon].lowercased().trimmingCharacters(in:.whitespaces)
                if ["fixture","rig","channel","source","target"].contains(key) {
                    let field=key=="rig" ? "fixture":key
                    let value=body[body.index(after:colon)...].trimmingCharacters(in:.whitespaces)
                    guard !value.isEmpty,value.count<=160,metadata[field]==nil else {
                        throw PresetError("Line \(index+1) — ambiguous measurement metadata.")
                    }
                    metadata[field]=value
                }
                continue
            }
            if samples.isEmpty && (body.lowercased().hasPrefix("freq") || body.lowercased().hasPrefix("hz,")) {
                let h=body.lowercased()
                guard !header,!h.contains("khz"),!h.contains("mhz"),!h.contains("rad/s"),
                      h.contains("db") || h.contains("spl") || h.contains("level") || h.contains("raw") else {
                    throw PresetError("Use a single frequency response in Hz and dB.")
                }
                header=true
                phase=h.contains("phase")
                let left=h.range(of:"left"),right=h.range(of:"right")
                if let left,let right {
                    guard left.lowerBound<right.lowerBound,!phase else {throw PresetError("Export Left then Right in dB.")}
                    stereo=true
                    channels=["Left","Right"]
                } else if left != nil {channels=["Left"]}
                else if right != nil {channels=["Right"]}
                continue
            }
            if comment {continue}
            let fields:[String]
            if let separator=[Character(";"),"\t",","].first(where:{line.contains($0)}) {
                fields=line.split(separator:separator,omittingEmptySubsequences:false).map{
                    let value=$0.trimmingCharacters(in:.whitespaces)
                    return separator=="," ? value:value.replacingOccurrences(of:",",with:".")
                }
            } else {
                fields=line.split(whereSeparator:\.isWhitespace).map(String.init)
            }
            guard fields.count == (phase || stereo ? 3:2),
                  let hz=Double(fields[0]),(0...1_000_000).contains(hz),
                  let db=Double(fields[1]),(-500...500).contains(db) else {
                throw PresetError("Line \(index+1) — expected one frequency in Hz and one level in dB. Export channels separately.")
            }
            if phase || stereo {
                guard let value=Double(fields[2]),value.isFinite,!stereo || abs(value)<=500 else {
                    throw PresetError("Line \(index+1) — invalid phase or right channel.")
                }
                if stereo && hz>0 {other.append(value)}
            }
            if hz==0 && samples.isEmpty {continue}
            guard hz>(samples.last?.hz ?? 0) else {
                throw PresetError("Line \(index+1) — frequencies must increase without duplicates.")
            }
            samples.append((hz,db))
        }
        guard samples.count>=10,let first=samples.first,let last=samples.last,
              first.hz<=300,last.hz>=1000 else {
            throw PresetError("Include at least 10 points spanning 300–1,000 Hz for level alignment.")
        }
        func aligned(_ data:[Double])->([Double?],Double) {
            var cursor=1
            let values:[Double?]=CalibrationGrid.hz.map { hz in
                guard hz>=first.hz,hz<=last.hz else {return nil}
                while samples[cursor].hz<hz {cursor+=1}
                let a=samples[cursor-1],b=samples[cursor]
                let fraction=log(hz/a.hz)/log(b.hz/a.hz)
                return data[cursor-1]+(data[cursor]-data[cursor-1])*fraction
            }
            let mid=CalibrationGrid.mid
            let shift=mid.reduce(0.0){$0+(primary[$1]-values[$1]!)}/Double(mid.count)
            return (values.map{$0.map{$0+shift}},shift)
        }
        if let label=metadata["channel"]?.lowercased() {
            let key=["l":"left","r":"right","avg":"average"][label] ?? label
            channels=channels.filter{$0.lowercased()==key}
        }
        let firstChannel=aligned(samples.map{$0.db})
        let second=stereo ? aligned(other):nil
        return Self(name:name,levels:firstChannel.0,shift:firstChannel.1,
                    coverage:String(format:"%g–%g Hz",first.hz,last.hz),channels:channels,metadata:metadata,right:second?.0,rightShift:second?.1)
    }
}

/// An explicit snapshot, independent of the transient overlay and file access.
/// Only the selected channel is retained. The catalog key pins the target convention.
struct ImportedMeasurement: Codable, Equatable {
    let name, channel, rig, family, referenceID:String
    let source:String?
    let shift:Double
    let levels:[Double?]

    static func confirmed(_ file:MeasurementOverlay, channel:String, rig:String,
                          primary:SourceCurve, verified:Bool)->Self? {
        guard verified,file.channels.contains(channel),
              file.metadata["fixture"].map({$0.caseInsensitiveCompare(rig) == .orderedSame}) ?? true,
              file.metadata["target"].map({$0.caseInsensitiveCompare(primary.info.family) == .orderedSame}) ?? true else {return nil}
        let selected=file.selecting(channel)
        let item=Self(name:file.name,channel:channel,rig:rig,family:primary.info.family,
                      referenceID:primary.id,source:file.metadata["source"],shift:selected.shift,levels:selected.levels)
        return item.valid(primary.id) ? item:nil
    }

    func valid(_ id:String?)->Bool {
        guard referenceID == (id ?? CalibrationCatalog.starter),
              let info=CalibrationCatalog.shared.entries[referenceID],info.specific,
              info.rig==rig,info.family==family,CalibrationCatalog.shared.target(referenceID) != nil,
              ["Left","Right","Average","Mono"].contains(channel),
              shift.isFinite,levels.count==CalibrationGrid.hz.count,
              let start=levels.firstIndex(where:{$0 != nil}),
              let end=levels.lastIndex(where:{$0 != nil}),
              CalibrationGrid.mid.allSatisfy({(start...end).contains($0)}) else {return false}
        return levels[start...end].allSatisfy{abs($0 ?? .infinity)<=150}
    }
    var coverage:ClosedRange<Double> {
        let hz=CalibrationGrid.hz
        return hz[levels.firstIndex(where:{$0 != nil})!]...hz[levels.lastIndex(where:{$0 != nil})!]
    }
    // Preserve full-grid indexing. Missing bins are masked for smoothing, fitting and plotting.
    var raw:[Double] {levels.map{$0 ?? 0}}
}
