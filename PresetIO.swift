import AppKit
import UniformTypeIdentifiers

struct PresetError:LocalizedError {
    let reason:String
    init(_ reason:String){self.reason=reason}
    var errorDescription:String? {reason}
}

enum PresetFormat:String,CaseIterable {
    case apo="Equalizer APO",autoEQ="AutoEq ParametricEQ",graphic="AutoEq GraphicEQ"
    var suffix:String {switch self {case .apo:return " EQ";case .autoEQ:return " ParametricEQ";case .graphic:return " GraphicEQ"}}
}

struct PresetFile {
    let profile:Profile
    let approximate:Bool

    static func parse(_ text:String,name:String,rate:Double)throws->PresetFile {
        guard text.utf8.count<=1_048_576 else {throw PresetError("Preset exceeds 1 MB.")}
        var bands=[Band](),channel=0,preamp:Double?
        var points=[(Double,Double)]()
        var line=0
        func problem(_ reason:String)->PresetError {PresetError("Line \(line) — \(reason)")}
        func number(_ token:String,_ range:ClosedRange<Double>)throws->Double {
            guard let value=try? EQNumberFormat().parse(token),range.contains(value) else {
                throw problem("Expected a number between \(range.lowerBound) and \(range.upperBound).")
            }
            return value
        }
        for raw in text.replacingOccurrences(of:"\u{FEFF}",with:"").split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
            line+=1
            let row=raw.prefix{$0 != "#"}.trimmingCharacters(in:.whitespaces).lowercased()
            if row.isEmpty {continue}
            guard let colon=row.firstIndex(of:":") else {throw problem("Expected a preset directive.")}
            let key=row[..<colon].trimmingCharacters(in:.whitespaces)
            let body=row[row.index(after:colon)...]
            let t=body.split(whereSeparator:{$0.isWhitespace}).map(String.init)
            switch key {
            case "channel":
                switch t.joined(separator:" "){
                case "l","left":channel=1
                case "r","right":channel=2
                case "all","l r","r l":channel=0
                default:throw problem("Only stereo, L and R channels are supported.")
                }
            case "preamp":
                guard channel==0,preamp==nil,t.count==2,t[1]=="db" else {throw problem("Use one stereo preamp in dB.")}
                preamp=try number(t[0],-48...12)
            case "graphiceq":
                guard channel==0,bands.isEmpty,points.isEmpty else {throw problem("Use one stereo GraphicEQ curve without other filters.")}
                for pair in body.split(separator:";"){
                    let values=pair.split(whereSeparator:{$0.isWhitespace}).map(String.init)
                    if values.isEmpty {continue}
                    guard values.count==2,points.count<8192 else {throw problem("Expected frequency and gain pairs.")}
                    let hz=try number(values[0],1...96000)
                    guard hz>(points.last?.0 ?? 0) else {throw problem("Frequencies must increase.")}
                    points.append((hz,try number(values[1],-180...48)))
                }
                guard points.count>=2 else {throw problem("GraphicEQ requires at least two points.")}
            default:
                let label=key.split(separator:" ")
                guard label.first=="filter",label.count==1 || (label.count==2 && Int(label[1]) != nil) else {
                    throw problem("Unsupported directive “\(key.prefix(48))”. Only EQ settings can be imported.")
                }
                guard points.isEmpty,bands.count<35,t.count>=5,["on","off"].contains(t[0]),t[2]=="fc",t[4]=="hz" else {
                    throw problem("Expected a parametric filter with Fc in Hz.")
                }
                let kind:Int
                switch t[1] {
                case "pk","peq":kind=0
                case "no","notch":kind=1
                case "ls","lsc":kind=2
                case "hs","hsc":kind=3
                default:throw problem("Unsupported filter “\(t[1])”.")
                }
                var gain:Double?,q:Double?
                var i=5
                while i<t.count {
                    if t[i]=="gain",gain==nil,i+2<t.count,t[i+2]=="db" {
                        gain=try number(t[i+1],-24...24);i+=3
                    } else if t[i]=="q",q==nil,i+1<t.count {
                        q=try number(t[i+1],0.1...30);i+=2
                    } else {throw problem("Expected Gain in dB or Q.")}
                }
                guard kind==1 || gain != nil,kind != 0 || q != nil else {throw problem("Missing filter gain or Q.")}
                bands.append(Band(hz:try number(t[3],10...24000),gain:gain ?? 0,q:q ?? (kind==1 ? 30:0.70710678),kind:kind,channel:channel,enabled:t[0]=="on"))
            }
        }
        guard !bands.isEmpty || !points.isEmpty || preamp != nil else {throw PresetError("The file contains no EQ settings.")}
        if !points.isEmpty {
            // GraphicEQ is a sampled dB curve. Fit its shape on a dense log grid.
            let grid=(0...768).map{20*pow(min(20000,rate*0.499)/20,Double($0)/768)}
            var next=1
            let gains=grid.map { hz -> Double in
                while next<points.count-1 && points[next].0<hz {next+=1}
                let a=points[next-1],b=points[next]
                let u=min(1,max(0,log(hz/a.0)/log(b.0/a.0)))
                return a.1+u*(b.1-a.1)
            }
            let offset=gains.sorted()[gains.count/2]
            let trim=offset+(preamp ?? 0)
            guard (-48...12).contains(trim) else {throw PresetError("GraphicEQ level is outside the preamp range.")}
            preamp=trim
            var fit=Array(repeating:EQBand(),count:20)
            let n=fitFlat(grid,gains.map{offset-$0},Int32(grid.count),rate,&fit,20,20,20000)
            bands=fit.prefix(Int(n)).filter{abs($0.gain)>0.000001}.map{Band(hz:$0.hz,gain:$0.gain,q:$0.q,kind:Int($0.kind))}
            guard bands.allSatisfy({abs($0.gain)<=24}) else {throw PresetError("GraphicEQ requires filter gains beyond ±24 dB.")}
        }
        var tone=Tone()
        // Contour can export 32 numbered filters plus its three tone controls.
        if bands.count>32 {
            for b in bands.dropFirst(32){
                guard b.channel==0,b.enabled,abs(b.gain)<=9 else {throw problem("Maximum 32 numbered filters.")}
                if b.kind==2 && b.hz==120 && b.q==0.707 && tone.bass==0 {tone.bass=b.gain}
                else if b.kind==3 && b.hz==4000 && b.q==0.707 && tone.treble==0 {tone.treble=b.gain}
                else if b.kind==0 && b.q==0.8 && (200...4000).contains(b.hz) && tone.mid==0 {tone.mid=b.gain;tone.midHz=b.hz}
                else {throw problem("Maximum 32 numbered filters.")}
            }
            bands=Array(bands.prefix(32))
        }
        var profile=Profile(name:name,bands:bands,auto:preamp==nil,trim:preamp ?? 0)
        profile.toneSettings=tone
        return PresetFile(profile:profile,approximate:!points.isEmpty)
    }

    static func encode(_ p:Profile,preamp:Double,rate:Double,format:PresetFormat)throws->String {
        let bands=p.processingBands.filter{format == .apo || $0.enabled}
        guard preamp.isFinite else {throw PresetError("Invalid preamp value.")}
        if format != .graphic && !(-48...12).contains(preamp) {
            throw PresetError("The preamp is outside the supported text preset range of −48 to +12 dB.")
        }
        guard format == .apo || bands.allSatisfy({$0.channel==0}) else {throw PresetError("Choose Equalizer APO to preserve split-channel filters.")}
        func decimal(_ x:Double)->String {String(format:"%.8f",locale:Locale(identifier:"en_US_POSIX"),x)}
        if format == .graphic {
            let filters=bands.map{$0.filter(rate)}
            var frequencies=(0...126).map{20*pow(1000,Double($0)/126)}
            frequencies+=bands.map{$0.hz}
            let hz=Set(frequencies.map{Int($0.rounded())}.filter{$0<=min(20000,Int(rate*0.499))}).sorted()
            let points=hz.map{f in
                let db=filters.reduce(preamp){$0+response($1,Double(f),rate)}
                return "\(f) "+decimal(max(-180,db))
            }
            return "GraphicEQ: "+points.joined(separator:"; ")+"\n"
        }
        guard format != .autoEQ || !bands.contains(where:{$0.kind==1}) else {throw PresetError("Choose Equalizer APO for notches or GraphicEQ for an approximate curve.")}
        var lines=["Preamp: "+decimal(preamp)+" dB"]
        var channel=0
        for (i,b) in bands.enumerated(){
            if b.channel != channel {channel=b.channel;lines.append("Channel: "+["all","L","R"][channel])}
            let type=["PK","NO","LSC","HSC"][b.kind]
            let gain=b.kind==1 ? "":" Gain "+decimal(b.gain)+" dB"
            lines.append("Filter \(i+1): "+(b.enabled ? "ON ":"OFF ")+type+" Fc "+decimal(b.hz)+" Hz"+gain+" Q "+decimal(b.q))
        }
        if channel != 0 {lines.append("Channel: all")}
        return lines.joined(separator:"\n")+"\n"
    }
}

extension Model {
    func importedName(_ proposed:String)->String {
        let taken=Set(presets.map{$0.name}+[Profile.fitName])
        let base=proposed.isEmpty ? "Imported EQ":proposed
        var candidate=base,n=2
        while taken.contains(candidate){candidate="\(base) (\(n))";n+=1}
        return candidate
    }
    @MainActor func importPreset(){
        NSApp.activate(ignoringOtherApps:true)
        let panel=NSOpenPanel()
        panel.title="Import Equalizer APO or AutoEq"
        panel.allowedContentTypes=[.plainText,UTType(filenameExtension:"cfg") ?? .plainText]
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            let file=try FileHandle(forReadingFrom:url)
            defer {try? file.close()}
            let data=try file.read(upToCount:1_048_577) ?? Data()
            guard let text=String(data:data,encoding:.utf8) else {throw PresetError("Choose a UTF-8 text preset.")}
            let name=importedName(url.deletingPathExtension().lastPathComponent)
            let item=try PresetFile.parse(text,name:name,rate:rate)
            let alert=NSAlert()
            alert.messageText="Import “\(name)”?"
            var info="\(item.profile.processingBands.count) filters. "
            if item.approximate {info+="GraphicEQ will be approximated with parametric filters. "}
            if item.profile.bands.contains(where:{$0.hz>maxHz}) {info+="Frequencies above \(Int(maxHz)) Hz are limited during playback. "}
            info+="Save adds the preset without changing playback. Save and Select replaces the current tuning."
            alert.informativeText=info
            alert.addButton(withTitle:"Save")
            alert.addButton(withTitle:"Save and Select")
            alert.addButton(withTitle:"Cancel")
            let result=alert.runModal()
            guard result == .alertFirstButtonReturn || result == .alertSecondButtonReturn else {return}
            saved.append(item.profile)
            if result == .alertSecondButtonReturn {choose(item.profile)}
        } catch {NSAlert(error:error).runModal()}
    }
    @MainActor func exportPreset(_ format:PresetFormat){
        NSApp.activate(ignoringOtherApps:true)
        do {
            guard soloID==nil else {throw PresetError("End solo before exporting the entire tuning.")}
            let text=try PresetFile.encode(profile,preamp:preamp,rate:rate,format:format)
            let panel=NSSavePanel()
            panel.allowedContentTypes=[.plainText]
            panel.title="Export "+format.rawValue
            panel.nameFieldStringValue=profile.name.replacingOccurrences(of:"/",with:"-")+format.suffix+".txt"
            if panel.runModal() == .OK,let url=panel.url {try text.write(to:url,atomically:true,encoding:.utf8)}
        } catch {NSAlert(error:error).runModal()}
    }
}
