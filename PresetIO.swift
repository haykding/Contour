import AppKit
import UniformTypeIdentifiers

struct PresetError:LocalizedError {
    let reason:String
    init(_ reason:String){self.reason=reason}
    var errorDescription:String? {reason}
}

extension FileHandle {
    static func openImport(_ url:URL)throws->FileHandle {
        // On macOS even forReadingFrom: can report a write-permission error (513).
        do {return try FileHandle(forReadingFrom:url)}
        catch let error as CocoaError where error.code == .fileReadNoPermission || error.code == .fileWriteNoPermission {
            throw PresetError("Contour doesn’t have permission to read “\(url.lastPathComponent)”. Choose a readable copy.")
        }
    }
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
        var shapeSuffix:(ToneShape,Double)?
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
            if raw.hasPrefix("# Contour tone v1 ") {
                let fields=raw.split(separator:" ").dropFirst(4).compactMap{Double($0)}
                if fields.count==4,(32000...768000).contains(fields[3]) {
                    let shape=ToneShape(tilt:fields[0],pivot:fields[1],contrast:fields[2])
                    if shape.valid {shapeSuffix=(shape,fields[3])}
                }
            }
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
                guard points.isEmpty,bands.count<51,t.count>=5,["on","off"].contains(t[0]),t[2]=="fc",t[4]=="hz" else {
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
        // Only restore editable controls if every generated shelf still matches.
        // Otherwise treat edited lines as ordinary filters, never apply both.
        if let (shape,sourceRate)=shapeSuffix,points.isEmpty {
            let shelves=shape.bands(at:sourceRate)
            if !shelves.isEmpty,bands.count>=shelves.count,
               zip(bands.suffix(shelves.count),shelves).allSatisfy({ a,b in
                   a.enabled && a.channel==0 && a.kind==b.kind &&
                   abs(a.gain-b.gain)<1e-7 && abs(a.hz-b.hz)<1e-7 && abs(a.q-b.q)<1e-7
               }) {
                bands.removeLast(shelves.count)
                tone.shape=shape
            }
        }
        // Extra exported filters occupy the five personal slots in shape order.
        if bands.count>32 {
            var slots=tone.personalBands
            var start=0
            for band in bands.dropFirst(32) {
                guard let i=slots.indices.first(where:{$0>=start && slots[$0].kind==band.kind}) else {
                    throw problem("Maximum 32 filters plus five personal bands.")
                }
                slots[i]=band
                start=i+1
            }
            guard Tone.valid(slots) else {throw problem("Invalid extra personal filters.")}
            tone.personal=slots
            tone.usePersonal=true
            bands=Array(bands.prefix(32))
        }
        var profile=Profile(name:name,bands:bands,auto:preamp==nil,trim:preamp ?? 0)
        profile.toneSettings=tone
        return PresetFile(profile:profile,approximate:!points.isEmpty)
    }

    static func encode(_ p:Profile,preamp:Double,rate:Double,format:PresetFormat)throws->String {
        let bands=p.processingBands(at:rate).filter{format == .apo || $0.enabled}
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
        let shape=p.toneSettings.shape
        if !p.toneSettings.bypass && (shape.tilt != 0 || shape.contrast != 0) {
            lines.append("# Contour tone v1 \(shape.tilt) \(shape.pivot) \(shape.contrast) \(rate)")
        }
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
            let file=try FileHandle.openImport(url)
            defer {try? file.close()}
            let data=try file.read(upToCount:1_048_577) ?? Data()
            guard let text=String(data:data,encoding:.utf8) else {throw PresetError("Choose a UTF-8 text preset.")}
            reviewText(text,name:url.deletingPathExtension().lastPathComponent)
        } catch {NSAlert(error:error).runModal()}
    }
    @MainActor func pasteEQ(from board:NSPasteboard = .general){
        NSApp.activate(ignoringOtherApps:true)
        guard let text=board.string(forType:.string) else {
            NSAlert(error:PresetError("Copy Equalizer APO or AutoEq text first.")).runModal()
            return
        }
        reviewText(text,name:"Pasted EQ")
    }

    @MainActor private func reviewText(_ text:String,name:String){
        do {
            let item=try PresetFile.parse(text,name:importedName(name),rate:rate)
            review(item)
        } catch {
            NSAlert(error:PresetError(error.localizedDescription+" Use Equalizer APO or AutoEq text. Open measurements in Calibrate → Sources.")).runModal()
        }
    }

    enum ImportChoice {case cancel,save,select}
    func finishImport(_ item:PresetFile,_ choice:ImportChoice){
        guard choice != .cancel else {return}
        var copy=item.profile
        copy.name=importedName(copy.name)
        guard storeProfiles(saved+[copy]) else {return}
        if choice == .select {choose(copy)}
    }

    @MainActor private func review(_ item:PresetFile,conversion:RateConversion?=nil){
        let original=profile,slot=usingB,sr=rate
        let alert=NSAlert()
        alert.messageText="Save “"+item.profile.name+"”?"
        let bands=item.profile.processingBands(at:rate)
        var info=item.profile.auto ? "Automatic preamp":String(format:"Preamp %+.2f dB",item.profile.trim)
        info+=" · \(bands.count) filters. "
        if item.approximate {info+="GraphicEQ is approximated with parametric filters. "}
        if bands.contains(where:{$0.hz>maxHz}) {info+="Playback limits frequencies to \(Int(maxHz)) Hz. "}
        if let conversion {info+="\n"+conversion.summary}
        info+="\nSave keeps both slots unchanged. Save and Select replaces the active tuning."
        alert.informativeText=info
        let stack=NSStackView()
        stack.orientation = .vertical
        if let conversion {
            let graph=ResidualGraph(frame:NSRect(x:0,y:0,width:450,height:105))
            graph.values=conversion.residual
            stack.addArrangedSubview(graph)
            graph.heightAnchor.constraint(equalToConstant:105).isActive=true
            graph.widthAnchor.constraint(equalToConstant:450).isActive=true
        }
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true
        let label=NSTextField(labelWithString:bands.enumerated().map { i,b in
            let state=b.enabled ? "On ":"Off"
            return "\(i+1) \(state) \(channels[b.channel]) \(kinds[b.kind]) "+String(format:"%.2f Hz  %+.2f dB  Q %.3f",b.hz,b.gain,b.q)
        }.joined(separator:"\n"))
        label.font = .monospacedSystemFont(ofSize:11,weight:.regular)
        label.sizeToFit()
        scroll.documentView=label
        let height=min(185,max(22,label.frame.height))
        stack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalToConstant:450).isActive=true
        scroll.heightAnchor.constraint(equalToConstant:height).isActive=true
        stack.frame.size=NSSize(width:450,height:height+(conversion==nil ? 0:115))
        alert.accessoryView=stack
        alert.addButton(withTitle:"Save")
        alert.addButton(withTitle:"Save and Select")
        alert.addButton(withTitle:"Cancel")
        let result=alert.runModal()
        guard profile==original,slot==usingB,sr==rate else {
            message="Tuning or rate changed. Review the preset again."
            return
        }
        finishImport(item,result == .alertFirstButtonReturn ? .save:result == .alertSecondButtonReturn ? .select:.cancel)
    }

    @MainActor func refitCopy(){
        let initial=profile,slot=usingB,sr=rate
        let prompt=NSAlert()
        prompt.messageText="Refit a copy at \(Int(rate)) Hz"
        prompt.informativeText="Enter the original design rate in Hz only if known. This approximates the filter response, keeping personal tone and preamp settings."
        let field=NSTextField(frame:NSRect(x:0,y:0,width:260,height:24))
        field.placeholderString="Unknown"
        if let known=profile.fitRate,(8000...768000).contains(known) {field.stringValue=String(Int(known))}
        prompt.accessoryView=field
        prompt.addButton(withTitle:"Preview")
        prompt.addButton(withTitle:"Cancel")
        guard prompt.runModal() == .alertFirstButtonReturn else {return}
        guard initial==profile,slot==usingB,sr==rate else {
            message="Tuning or rate changed. Review the preset again."
            return
        }
        do {
            let conversion=try RateConversion(profile,from:Double(field.stringValue),to:rate)
            review(PresetFile(profile:conversion.copy,approximate:false),conversion:conversion)
        } catch {NSAlert(error:error).runModal()}
    }
    @MainActor func exportPreset(_ format:PresetFormat){
        NSApp.activate(ignoringOtherApps:true)
        do {
            guard soloID==nil else {throw PresetError("End solo before exporting the entire tuning.")}
            let text=try PresetFile.encode(profile,preamp:preamp,rate:rate,format:format)
            let panel=NSSavePanel()
            panel.allowedContentTypes=[.plainText]
            if profile.headphoneMix.enabled {
                panel.message="This file includes EQ and preamp only. Headphone crossfeed requires stereo mixing and will be omitted."
            }
            panel.title="Export "+format.rawValue
            panel.nameFieldStringValue=profile.name.replacingOccurrences(of:"/",with:"-")+format.suffix+".txt"
            if panel.runModal() == .OK,let url=panel.url {try text.write(to:url,atomically:true,encoding:.utf8)}
        } catch {NSAlert(error:error).runModal()}
    }
}

/// Keep topology and channel routing. Minimize stereo magnitude error against
/// the original digital filters. The starting point is always a candidate.
struct RateConversion {
    let copy:Profile
    let residual:[(Double,Double)]
    let before,after:Double
    let summary:String

    init(_ source:Profile,from reference:Double?,to output:Double)throws {
        guard let reference,(8000...768000).contains(reference),output.isFinite,output>=8000,output != reference else {
            throw PresetError("Use a known reference rate different from the output rate.")
        }
        guard source.bands.contains(where:{$0.enabled}) else {throw PresetError("Enable a numbered filter to refit.")}
        let upper=min(20000,min(reference,output)*0.499)
        let hz=(0...512).map{20*pow(upper/20,Double($0)/512)}
        func curve(_ bands:[Band],_ rate:Double)->[(Double,Double)] {
            let filters=bands.filter{$0.enabled}.map{$0.filter(rate)}
            return hz.map { f in
                var l=0.0,r=0.0
                for filter in filters {
                    let db=response(filter,f,rate)
                    if filter.channel != 2 {l+=db}
                    if filter.channel != 1 {r+=db}
                }
                return (l,r)
            }
        }
        let goal=curve(source.processingBands(at:reference),reference)
        var result=source
        result.name+=" · \(Int(output)) Hz"
        // Keep calibration provenance and the measured graph, but a converted
        // copy must not be automatically regenerated on the next rate change.
        result.fitRate=nil
        func errors(_ p:Profile)->[(Double,Double)] {
            zip(curve(p.processingBands(at:output),output),goal).map{($0.0-$1.0,$0.1-$1.1)}
        }
        func rms(_ values:[(Double,Double)])->Double {
            sqrt(values.reduce(0){$0+$1.0*$1.0+$1.1*$1.1}/Double(values.count*2))
        }
        let baseline=rms(errors(result))
        for step in [0.2,0.1,0.05,0.025,0.0125,0.00625] {
            for i in result.bands.indices where result.bands[i].enabled {
                var band=result.bands[i]
                result.bands[i].enabled=false
                let rest=errors(result)
                func loss(_ b:Band)->Double {
                    let filter=b.filter(output)
                    var cost=0.0
                    for j in hz.indices {
                        let db=response(filter,hz[j],output)
                        let l=rest[j].0+db,r=rest[j].1+db
                        if b.channel != 2 {cost+=l*l}
                        if b.channel != 1 {cost+=r*r}
                    }
                    return cost
                }
                var best=loss(band)
                for param in 0..<3 {
                    for sign in [-1.0,1] {
                        var trial=band
                        let delta=step*sign
                        switch param {
                        case 0:trial.q=min(30,max(0.1,trial.q*exp(delta)))
                        case 1:trial.hz=min(upper,max(10,trial.hz*exp(delta/max(1,trial.q))))
                        default:if trial.kind != 1 {trial.gain=min(24,max(-24,trial.gain+delta*4))}
                        }
                        let cost=loss(trial)
                        if cost<best {band=trial;best=cost}
                    }
                }
                result.bands[i]=band
            }
        }
        let final=errors(result),err=rms(final)
        copy=result;residual=final;before=baseline;after=err
        let peak=final.reduce(0.0){max($0,abs($1.0),abs($1.1))}
        summary=String(format:"%.0f → %.0f Hz · 20–%.0f Hz log scale\nResidual L/R · %.3f → %.3f dB RMS · peak %.3f dB\nEQ shape only. Check headroom before listening.",reference,output,upper,baseline,err,peak)
    }
}

private final class ResidualGraph:NSView {
    var values=[(Double,Double)]()
    override func draw(_ dirtyRect:NSRect){
        guard values.count>1 else {return}
        NSColor.secondaryLabelColor.setStroke()
        NSBezierPath.strokeLine(from:NSPoint(x:0,y:bounds.midY),to:NSPoint(x:bounds.width,y:bounds.midY))
        let limit=values.reduce(0.01){max($0,abs($1.0),abs($1.1))}
        for side in 0...1 {
            let path=NSBezierPath()
            for (i,v) in values.enumerated(){
                let point=NSPoint(x:bounds.width*Double(i)/Double(values.count-1),y:bounds.midY*(1+(side==0 ? v.0:v.1)/limit))
                if i==0 {path.move(to:point)} else {path.line(to:point)}
            }
            (side==0 ? NSColor.systemTeal:NSColor.systemOrange).setStroke()
            path.stroke()
        }
    }
}
