import Combine
import SwiftUI
import AppKit

/// Groove 01B. Coordinates follow the 80-unit crop of the Porcelain artwork.
struct ContourMark: View {
    var ink: Color = .primary
    var point: Color = Color(red: 1, green: 0.45, blue: 0.21)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 80
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            for radius: CGFloat in [30, 15] {
                var groove = Path()
                groove.addArc(center: CGPoint(x: -1, y: 0), radius: radius,
                              startAngle: .degrees(35), endAngle: .degrees(325), clockwise: false)
                context.stroke(groove, with: .color(ink), lineWidth: 10)
            }
            let dot = CGRect(x: 16.8, y: -7.2, width: 14.4, height: 14.4)
            context.fill(Path(ellipseIn: dot), with: .color(point))
        }
        .accessibilityHidden(true)
    }
}

let mint = Color(red:0.36,green:0.92,blue:0.78)
let colors:[Color] = [mint,.cyan,.blue,.indigo,.purple,.pink,.teal,.brown,.green,.gray]
let kinds = ["Peaking","Notch","Low shelf","High shelf"]
let channels = ["Stereo","Left","Right"]
let panel = Color(white:0.115)
struct Band: Codable,Identifiable,Equatable {
    static func ==(a:Band,b:Band)->Bool {
        a.hz==b.hz && a.gain==b.gain && a.q==b.q && a.kind==b.kind && a.enabled==b.enabled && a.channel==b.channel
    }
    var id = UUID()
    var hz:Double
    var gain:Double = 0
    var q:Double = 1.414
    var kind = 0
    var channel = 0
    var enabled = true
    func filter(_ rate:Double)->Filter { design(Int32(kind),hz,gain,q,rate,Int32(channel)) }
}
struct Tone: Codable, Equatable {
    var bass = 0.0
    var mid = 0.0
    var midHz = 1000.0
    var treble = 0.0
    var bypass = false
    var personal:[Band]?
    var usePersonal=false
    // Separate slots for Simple and Five bands. Missing in older presets.
    var mutedSlots:Int?
    var contourShape:ToneShape?
    func muted(_ i:Int)->Bool {((mutedSlots ?? 0) & (1 << (i + (usePersonal ? 5:0)))) != 0}
    mutating func toggleMute(_ i:Int){
        let mask=(mutedSlots ?? 0) ^ (1 << (i + (usePersonal ? 5:0)))
        mutedSlots=mask == 0 ? nil:mask
    }
    var personalBands:[Band] {
        personal ?? [
            Band(hz:bass==0 ? 55:120,gain:bass,q:0.707,kind:2),
            Band(hz:220,q:1),
            Band(hz:midHz,gain:mid,q:0.8),
            Band(hz:3000,q:1),
            Band(hz:treble==0 ? 9500:4000,gain:treble,q:0.707,kind:3)
        ]
    }
    static func valid(_ bands:[Band])->Bool {
        bands.map{$0.kind} == [2,0,0,0,3] && bands.allSatisfy {
            $0.channel==0 && $0.enabled && (20...20000).contains($0.hz) &&
            (-9...9).contains($0.gain) && (0.1...10).contains($0.q)
        }
    }
    var filters:[Band] {filters(at:48000)}
    var layoutFilters: [Band] {
        if bypass { return [] }
        if usePersonal {return personalBands.enumerated().compactMap{!muted($0.offset) && $0.element.gain != 0 ? $0.element:nil}}
        var result = [Band]()
        if !muted(0) && bass != 0 { result.append(Band(hz:120,gain:bass,q:0.707,kind:2)) }
        if !muted(2) && mid != 0 { result.append(Band(hz:midHz,gain:mid,q:0.8)) }
        if !muted(4) && treble != 0 { result.append(Band(hz:4000,gain:treble,q:0.707,kind:3)) }
        return result
    }
}

extension Tone {
    init(from decoder:Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        if let shape=try values.decodeIfPresent(ToneShape.self,forKey:.contourShape) {
            guard shape.valid else {throw DecodingError.dataCorruptedError(forKey:.contourShape,in:values,debugDescription:"Invalid tone shape")}
            self.shape=shape
        }
        mutedSlots=try values.decodeIfPresent(Int.self,forKey:.mutedSlots)
        personal=try values.decodeIfPresent([Band].self,forKey:.personal)
        usePersonal=try values.decodeIfPresent(Bool.self,forKey:.usePersonal) ?? false
        guard personal.map(Tone.valid) ?? !usePersonal else {
            throw DecodingError.dataCorruptedError(forKey:.personal,in:values,debugDescription:"Invalid personal EQ")
        }
        bass = try values.decode(Double.self,forKey:.bass)
        treble = try values.decode(Double.self,forKey:.treble)
        bypass = try values.decode(Bool.self,forKey:.bypass)
        mid = try values.decodeIfPresent(Double.self,forKey:.mid) ?? 0
        midHz = try values.decodeIfPresent(Double.self,forKey:.midHz) ?? 1000
    }
}

enum TargetCurve:String,Codable,CaseIterable {
    case flat="Flat", harman="Harman 2018", neutral="Neutral", warm="Warm", custom="Custom"
}

enum FitMode:String,Codable,CaseIterable {
    case precise="Precise", natural="Natural", conservative="Conservative"
    var defaults:FitOptions {
        switch self {
        case .precise: return FitOptions()
        case .natural: return FitOptions(low:20,high:12000,smoothing:.variable,weights:[100,100,90,80,50,20])
        case .conservative: return FitOptions(low:30,high:8000,smoothing:.third,weights:[80,80,65,50,25,0])
        }
    }
}
enum Smoothing:String,Codable,CaseIterable {
    case none="None",fine="1/24 octave",twelfth="1/12 octave",sixth="1/6 octave",third="1/3 octave",variable="Variable"
    func width(_ hz:Double)->Double {
        switch self {
        case .none:return 0
        case .fine:return 1/24
        case .twelfth:return 1/12
        case .sixth:return 1/6
        case .third:return 1/3
        case .variable:
            let t=min(1,max(0,log2(hz/500)/4))
            return (1+7*t)/24
        }
    }
}
struct FitOptions:Codable,Equatable {
    static let anchors=[30.0,120,600,2500,6000,12000]
    static let names=["Sub-bass","Bass","Midrange","Upper mids","Treble","Air"]
    var low=20.0
    var high=20000.0
    var smoothing=Smoothing.none
    var weights=[100.0,100,100,100,100,100]
    var preset:FitMode? {FitMode.allCases.first{$0.defaults==self}}
    func amount(_ hz:Double)->Double {
        guard hz>=low,hz<=high else {return 0}
        let a=Self.anchors
        let i=a.firstIndex(where:{$0>=hz}) ?? (a.count-1)
        var value=weights[i]
        if i>0 && hz<a[i] {
            let t=log(hz/a[i-1])/log(a[i]/a[i-1])
            value=weights[i-1]+t*(value-weights[i-1])
        }
        // Fade the requested gain to zero inside each user-defined edge.
        let distance=min(low>20 ? log2(hz/low):1, high<20000 ? log2(high/hz):1)
        let t=min(1,distance/min(1/3,log2(high/low)/2))
        return value/100*t*t*(3-2*t)
    }
    func measurement(_ samples:[(Double,Double)]=HDMeasurement.samples,coverage:ClosedRange<Double>?=nil)->[Double] {
        guard smoothing != .none else {return samples.map{$0.1}}
        // Gaussian kernel in log frequency, with the chosen octave width at half height.
        let x=samples.map{log2($0.0)}
        return samples.indices.map { i in
            let width=smoothing.width(samples[i].0)
            var sum=0.0,total=0.0
            var j=i
            while j>0 && x[i]-x[j-1]<=2*width {j-=1}
            while j<x.count && x[j]-x[i]<=2*width {
                if let coverage,!coverage.contains(samples[j].0) {j+=1;continue}
                let d=(x[j]-x[i])/width
                let w=exp(-4*log(2.0)*d*d)
                sum+=samples[j].1*w
                total+=w
                j+=1
            }
            return total>0 ? sum/total:0
        }
    }
}

struct Correction:Codable,Equatable {
    var target=TargetCurve.flat
    var strength=100.0
    var limit=6.0
    var custom=[0.0,0,0,0,0]
    var advanced:FitOptions?
    // Missing in earlier presets. Zero permits boosts only.
    var cutLimit:Double?
    var calibration:Calibration?
    var limitsText:String {
        let format=EQNumberFormat()
        let lower=cutLimit.map{" / −"+format.format($0)} ?? ""
        return "Limits  +"+format.format(limit)+lower+" dB"
    }
    var options:FitOptions {advanced ?? FitOptions()}
    static let legacy=Correction(limit:15)
    static let anchors=[50.0,250,1000,4000,12000]
    func values(_ id:String?=nil)->[Double] {
        let raw=HDMeasurement.samples
        if target == .flat { return Array(repeating:0,count:raw.count) }
        let reference=calibration == nil ? HDMeasurement.harman : (CalibrationCatalog.shared.target(id) ?? HDMeasurement.harman)
        if target == .harman {return reference}
        if target == .custom,let points=calibration?.points,points.count>=2 {
            return raw.map{Anchor.curve(points,$0.0)}
        }
        let levels:[Double]
        switch target {
        case .neutral: levels=[0,0,0,0,0]
        case .warm: levels=[4,2,0,-1,-2]
        default: levels=custom
        }
        // Neutral uses the Harman ear-gain region with its bass lift removed.
        // Warm adds a low shelf and a gentle tilt to that reference.
        return raw.enumerated().map{index,pair in
            let hz=pair.0
            let i=Self.anchors.firstIndex(where:{$0>=hz}) ?? 4
            let j=max(0,i-1)
            let t=i==0 ? 0 : min(1,log(hz/Self.anchors[j])/log(Self.anchors[i]/Self.anchors[j]))
            let adjustment=levels[j]+t*(levels[i]-levels[j])
            if target == .custom {return adjustment}
            let bass=4.0/(1+pow(hz/130,4))
            return reference[index]-bass+adjustment
        }
    }
}

let isMixPreview=["local.haykding.Contour.StudioInternal113","local.haykding.Contour.StudioMixInternal","local.haykding.Contour.StudioCombinedInternal","local.haykding.Contour.StudioCombinedInternal108","local.haykding.Contour.StudioAnalyzerInternal109","local.haykding.Contour.StudioAnalyzerInternal110"].contains(Bundle.main.bundleIdentifier ?? "") && !CommandLine.arguments.contains("--test")
let isPEQPreview=["local.haykding.Contour.StudioPEQInternal","local.haykding.Contour.StudioGeneratorInternal","local.haykding.Contour.StudioListenInternal","local.haykding.Contour.StudioToolbarInternal"].contains(Bundle.main.bundleIdentifier ?? "") && !CommandLine.arguments.contains("--test")

struct Profile:Codable,Equatable {
    var correction:Correction?
    // Missing values decode as neutral in presets from earlier releases.
    // A saved, unedited Auto Flat base can be refitted at another sample rate.
    var fitRate:Double?
    var crossfeed:HeadphoneMix?
    var tone:Tone?
    var toneSettings:Tone {
        get { tone ?? Tone() }
        set { tone = newValue == Tone() ? nil : newValue }
    }
    var processingBands:[Band] { processingBands(at:48000) }

    var name:String
    var bands:[Band]
    var auto = true
    var trim = 0.0
    var headphoneID:String?
    var fitTitle:String {Self.fitTitle(headphoneID)}
    static func fitTitle(_ id:String?)->String {
        guard let item=Headphones.item(id) else {return fitName}
        return item.model+" · Auto Flat"
    }
    // AutoEq, oratory1990 over-ear measurements. Ordered as in eqMac Expert.
    static var studioReferenceExample:Profile {
    var demo=Profile.hd
    demo.name="Studio reference"
    demo.bands=[Band(hz:85,gain:2,q:0.8,kind:2),Band(hz:460,gain:-1.4,q:1),Band(hz:3200,gain:-2,q:2),Band(hz:2150,gain:4.2,q:1),Band(hz:5100,gain:1.4,q:1.2),Band(hz:11000,gain:-1,q:0.8,kind:3)]
        demo.auto=true
        return demo
    }
    static let hd = Profile(name:"HD 660S2 · oratory1990", bands:[
        Band(hz:98, gain:-3.5, q:0.31),
        Band(hz:105, gain:7.6, q:0.70, kind:2),
        Band(hz:115, gain:0.1, q:1.26),
        Band(hz:1206, gain:-2.0, q:2.46),
        Band(hz:2218, gain:1.1, q:3.75),
        Band(hz:3206, gain:-1.2, q:3.51),
        Band(hz:4367, gain:1.3, q:6.00),
        Band(hz:5567, gain:-6.6, q:3.92),
        Band(hz:8089, gain:4.7, q:0.53),
        Band(hz:10000, gain:-3.8, q:0.70, kind:3)
    ], auto:false, trim:-6.4)

    // Upgrade only untouched copies of the original starter curve.
    @MainActor static var working:Profile {
        var starter = (isPEQPreview || isMixPreview) ? studioReferenceExample:hd
        if isMixPreview {starter.toneSettings.usePersonal=true}
        let stored = load("working", starter)
        return stored == previousHD ? hd : stored
    }
    static let previousHD = Profile(name:"HD 660S2 · Approx.",bands:zip([32.0,64,125,250,500,1000,2000,4000,8000,16000],[6.8,2.4,-0.7,-2.9,0.1,-1.9,1.2,0,3.7,-4.3]).map{Band(hz:$0,gain:$1)})
    static let fitName = "HD 660S2 · Auto Flat"
    static func fitted(_ rate:Double,_ config:Correction?=nil,headphoneID:String?=nil,plan:FitPlan?=nil) -> Profile {
        let samples = Headphones.samples(headphoneID)
        let options=config ?? .legacy
        var result=Profile(correction:config,fitRate:rate,name:fitTitle(headphoneID),bands:[],headphoneID:headphoneID)
        guard options.strength>0,!samples.isEmpty else {return result}
        let tuning=options.options
        let desired:[Double]
        var input=plan
        var low=tuning.low, high=tuning.high
        var bins=samples.indices
        if let calibration=options.calibration {
            if let file=calibration.imported {
                guard file.valid(headphoneID),options.target == .harman else {return result}
                low=max(low,file.coverage.lowerBound)
                high=min(high,file.coverage.upperBound)
                guard let first=file.levels.firstIndex(where:{$0 != nil}),
                      let last=file.levels.lastIndex(where:{$0 != nil}),low<high else {return result}
                bins=first..<(last+1)
            }
            if input==nil {
                let sources=SourceCurve.load(headphoneID)
                guard !sources.isEmpty else {return result}
                input=FitPlan.make(options,sources)
            }
            desired=input!.desired
        } else {
            let measured=tuning.measurement(samples)
            let target=options.values()
            desired=config==nil ? measured : samples.indices.map { i in
                let correction=(target[i]-measured[i])*options.strength/100
                let requested=correction*tuning.amount(samples[i].0)
                return -max(-(options.cutLimit ?? .infinity),min(options.limit,requested))
            }
        }
        let capacity=Int32(min(20,max(2,options.calibration?.budget ?? 20)))
        var bands = Array(repeating:EQBand(),count:Int(capacity))
        let fit=options.calibration?.smart==true ? fitSmart:fitFlat
        let frequencies=samples[bins].map{$0.0}
        let requested=Array(desired[bins])
        let n:Int32
        if let input,options.calibration?.regions != nil || options.calibration?.preserveBass==true {
            n=fitRegional(frequencies,requested,Int32(bins.count),rate,&bands,capacity,low,high,
                          options.calibration?.smart==true ? 1:0,Array(input.tolerance[bins]),Array(input.noBoost[bins]))
        } else {
            n=fit(frequencies,requested,Int32(bins.count),rate,&bands,capacity,low,high)
        }
        if config != nil {limitFit(&bands,n,rate,options.limit,options.cutLimit ?? -1)}
        result.bands=bands.prefix(Int(n)).filter{config==nil || $0.gain != 0}.map {
            Band(hz:$0.hz,gain:$0.gain,q:$0.q,kind:Int($0.kind))
        }
        return result
    }
    static let flat = Profile(name:"Flat",bands:[60.0,250,1000,4000,12000].map{Band(hz:$0)})
}
#if QA
let qaDomain="local.contour.qa."+UUID().uuidString
@MainActor let settings=UserDefaults(suiteName:qaDomain)!
#else
@MainActor let settings=CommandLine.arguments.contains("--test") ? UserDefaults(suiteName:"local.contour.test."+UUID().uuidString)! : UserDefaults.standard
#endif
@MainActor func load<T:Decodable>(_ key:String,_ fallback:T)->T {
    guard let data = settings.data(forKey:key) else {return fallback}
    return (try? JSONDecoder().decode(T.self,from:data)) ?? fallback
}
@MainActor func save<T:Encodable>(_ key:String,_ value:T){
    if let data=try? JSONEncoder().encode(value) {settings.set(data,forKey:key)}
}
enum HDMeasurement {
    static func read(_ name:String)->[(Double,Double)] {
        guard let url = Bundle.main.url(forResource:name,withExtension:"csv"),
              let csv = try? String(contentsOf:url,encoding:.utf8) else { return [] }
        return csv.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let fields = line.split(separator:",")
            guard fields.count == 2, let hz = Double(fields[0]), let db = Double(fields[1]) else { return nil }
            return (hz,db)
        }
    }
    static let samples=read("HD660S2")
    static let harman:[Double] = {
        let data=read("Harman2018")
        guard data.map({$0.0})==samples.map({$0.0}) else {return Array(repeating:0,count:samples.count)}
        return data.map{$0.1}
    }()
}

struct DBAxis:Equatable {
    let ticks:ClosedRange<Int>
    let step:Int
    var upper:Double {Double(ticks.upperBound*step)}
    var lower:Double {Double(ticks.lowerBound*step)}
    init(ticks:ClosedRange<Int>,step:Int){self.ticks=ticks;self.step=step}
    init(zoom:Int){
        step=zoom%4==0 ? zoom/4:zoom/3
        let n=zoom/step
        ticks=(-n)...n
    }
    init(low:Double,high:Double){
        let pad=max(0.5,(high-low)*0.04)
        let bottom=min(-3,low-pad), top=max(3,high+pad)
        let interval=[1,2,3,4,5,6,8,10,12,15,20,25,30,40,50,60,80,100,150,200,300,500,1000].first {
            ceil(top/Double($0))-floor(bottom/Double($0))<=8
        } ?? 2000
        step=interval
        ticks=Int(floor(bottom/Double(interval)))...Int(ceil(top/Double(interval)))
    }
    func position(_ db:Double)->Double {(upper-db)/(upper-lower)}
    func gain(_ position:Double)->Double {upper-position*(upper-lower)}
}

// Keep positive levels until both slots have been compared. Only the
// resulting playback offset and the dry bypass reference are capped at unity.
func referenceLevelDB(_ response:[(Double,Double)],preamp:Double,weights:[Double])->Double {
    precondition(response.count==weights.count)
    var power=0.0,reference=0.0
    for (i,pair) in response.enumerated() {
        power += weights[i]*(pow(10,pair.0/10)+pow(10,pair.1/10))
        reference += weights[i]
    }
    guard reference>0 else {return preamp}
    return preamp + 10*log10(max(1e-30,power/(2*reference)))
}

private func automaticTrim(peak:Double,reserve:Double)->Double {
    -ceil((peak+reserve)*10-0.000001)/10
}

private func peakGrid(_ upper:Double)->[Double] {
    (0...1024).map{10*pow(upper/10,Double($0)/1024)}
}

func stereoResponse(_ filters:[Filter],_ hz:Double,_ rate:Double)->(Double,Double){
    var l=0.0,r=0.0
    for f in filters {
        let g=response(f,hz,rate)
        if f.channel != 2 {l+=g}
        if f.channel != 1 {r+=g}
    }
    return (l,r)
}

struct ComparisonSlot:Codable {
    var profile:Profile
    var previous:Profile
}

@MainActor class Model:ObservableObject {
    @Published var personalPrediction=false
    let studioProbe=StudioProbeState()
    @Published var studioSelection=StudioSelection()
    @Published var studioLayers=StudioLayers()
    @Published var studioPage:StudioPage = .personal
    @Published var referencePreset:Profile? {didSet {referenceOffset=0}}
    @Published var referenceOffset=0.0
    var studioReference:Profile? {referencePreset ?? other?.profile}
    @Published private(set) var studioHold:UUID?
    private(set) var referenceTrim=0.0
    func beginStudioHold(original:Bool)->UUID? {
        guard studioPage == .parametric,live,!listening,!bypassed,soloID==nil,
              audition==nil,inspecting==nil,transaction==nil,currentPreviewRoute else{return nil}
        guard let candidate=original ? profile:studioReference else{return nil}
        let token=UUID()
        studioHold=token
        audition=Audition(candidate:candidate,key:key(usingB),route:route,original:original ? token:nil)
        if original {setMatchedBypass(1)} else {sendAudio()}
        return token
    }
    func endStudioHold(_ token:UUID) {
        guard studioHold==token else{return}
        studioHold=nil
        endAudition()
    }
    @Published var studioDark = load("ui.graphite",false) {didSet {save("ui.graphite",studioDark)}}
    @Published var blind:BlindSession?
    @Published var showListening=false {didSet {if showListening {cancelBypassHold()}}}
    @Published var inspectorStage = StudioStage.input
    @Published var showPath=false
    @Published var blindResult:BlindResult?
    var sleepObserver:AnyCancellable?
    var listening:Bool {blind != nil || showListening}

    @Published var workspace = Workspace.initial {
        didSet { persist("workspace", workspace) }
    }
    @Published var showGuide = !Workspace.returning
    @Published var favorites = load("headphoneFavorites", Set<String>()) {
        didSet { persist("headphoneFavorites", favorites) }
    }
    @Published private(set) var audition: Audition?
    func pin(_ id: String) {
        guard Headphones.item(id) != nil else { return }
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
    }
    private var currentPreviewRoute: Bool {
        route != 0 && route == outputID() && deviceUID == String(cString: outputUID()) && rate == outputRate()
    }
    // A press owns only its temporary dry override. A later command, edit
    // or preview change invalidates it before any delayed release can land.
    @Published private var latchedBypass=false
    @Published private(set) var bypassHold:UUID?
    var bypassed:Bool {latchedBypass || bypassHold != nil}

    func beginOriginal()->UUID? {
        guard studioHold==nil, live, !listening, !dryPath, soloID==nil, inspecting==nil,
              currentPreviewRoute else {return nil}
        if let preview=audition {
            guard preview.route==route, preview.key==key(usingB) else {return nil}
        }
        let token=UUID()
        bypassHold=token
        setMatchedBypass(1)
        return token
    }
    func endOriginal(_ token:UUID, latch:Bool=false) {
        guard bypassHold==token else {return}
        bypassHold=nil
        if live && !currentPreviewRoute {
            if audition != nil {endAudition()} else {setMatchedBypass(0)}
            return
        }
        if latch && !listening {latchedBypass=true}
        setMatchedBypass(bypassed ? 1:0)
    }
    private func cancelBypassHold() {
        guard bypassHold != nil else {return}
        bypassHold=nil
        setMatchedBypass(latchedBypass ? 1:0)
    }
    func beginAudition(_ entry: HeadphoneEntry) {
        guard !listening, soloID == nil else {return}
        if live && !currentPreviewRoute {
            endAudition()
            message="Output changed. Reopen Headphones to audition on the new output."
            return
        }
        cancelEdit()
        endInspect()
        cancelBypassHold()
        audition = Audition(candidate: entry.profile, key: key(usingB), route: route)
        sendAudio()
    }
    func endAudition(keep: Bool = false) {
        cancelBypassHold()
        guard let preview = audition else { return }
        studioHold=nil
        audition = nil
        if keep && preview.key == key(usingB) && preview.route == route && currentPreviewRoute {
            edit("Keep headphones") { choose(preview.candidate, preserveBypass:true) }
        } else {
            if keep { message = "Output changed. Audition cancelled." }
            sendAudio()
        }
    }
    @Published private(set) var usingB=load("usingB",false)
    @Published private(set) var other=load("otherSlot",Optional<ComparisonSlot>.none)
    private(set) var otherDraft:Correction?
    // Loading triggers property observers. Keep the verified record bytes intact
    // until a user edit, including fields this build doesn't know how to encode.
    private var reloading = false
    private func persist<T: Encodable>(_ key: String, _ value: T) {
        if !reloading { save(key, value) }
    }
    func reloadTunings(_ copy: TuningBackup?) {
        reloading = true
        defer {
            reloading = false
            if copy == nil { flushWorking() }
        }
        withoutHistory {
            endInspect()
            confirmCopy = false
            toneDialog = nil
            editingTarget = false
            soloID = nil
            cancelBypassHold()
            latchedBypass = false
            histories.removeAll()
            inactiveLevel = nil
            other = load("otherSlot", Optional<ComparisonSlot>.none)
            otherDraft = copy?.inactiveDraft
            otherFit = nil
            usingB = load("usingB", false)
            previous = load("beforeFlat", Profile.hd)
            libraryStore = PresetStorage("saved")
            assignmentStore = PresetStorage("outputPresets")
            failure = nil
            favorites = load("headphoneFavorites", Set<String>())
            workspace = load("workspace", Workspace.listen)
            editingPersonal = load("inlinePersonal", false)
            parametricOpen = load("parametricOpen", false)
            showLevels = load("showLevels", true)
            meterPre = load("meterPre", false)
            meterGR = load("meterGR", true)
            matchAB = load("matchAB", false)
            adaptiveMatch = load("adaptiveMatch", false)
            let restored = Profile.working
            headroom = load("extraHeadroom", 0.0)
            limiterEnabled = load("limiterEnabled", false)
            truePeak = load("truePeak", false)
            ceilingDB = load("limiterCeiling", -0.5)
            choose(restored)
            refreshFit()
            draft = copy?.draft ?? applied
            editToneCurves = false
            zoom = 0
            showSpectrum = false
        }
    }
    private var otherFit:Profile?
    private(set) var dryGain=0.0
    // Off by default. The offset belongs to playback, never to a Profile.
    @Published var matchAB=load("matchAB",false) {
        didSet {
            guard matchAB != oldValue else {return}
            persist("matchAB",matchAB)
            updateComparison()
            sendAudio()
        }
    }
    private(set) var referenceDB=0.0
    private(set) var comparisonDB=0.0
    var playbackTrim:Double {preamp+comparisonDB}
    private var inactiveLevel:(rate:Double,reserve:Double,db:Double)?
    private(set) var filterPeak=0.0
    func setAutomaticPreamp(_ enabled:Bool){
        guard soloID==nil,profile.auto != enabled else {return}
        var next=profile
        if !enabled {next.trim=max(-48,preamp)}
        next.auto=enabled
        profile=next
    }
    var comparisonHelp:String {
        if soloID != nil {return "A/B matching is suspended while a filter is soloed."}
        if other == nil {return "Switch to "+otherName+" to create a second tuning. Matching lowers the louder side."}
        return "Lower the louder slot to the quieter IEC K-weighted estimate. Saved preamps are unchanged."
    }
    private var iecWeights=[Double]()
    private var iecRate=0.0
    @Published var adaptiveMatch=load("adaptiveMatch",false) {
        didSet {
            guard oldValue != adaptiveMatch else {return}
            persist("adaptiveMatch",adaptiveMatch)
            sendAudio()
        }
    }
    var slotName:String {usingB ? "B":"A"}
    var otherName:String {usingB ? "A":"B"}

    var histories = [EditKey: EditHistory]()
    var recording = false
    var transaction: (name: String, before: EditState, continuous: Bool)?
    weak var scrollingField: PrecisionField.Field?
    @Published var showHistory = false

    func copyToOther(){
        guard blind==nil else {return}
        endAudition()
        cancelEdit()
        if let other {
            let before = EditState(profile: other.profile, previous: other.previous,
                                   draft: otherDraft ?? other.profile.correction ?? .legacy, fitted: otherFit ?? .flat)
            if before != state {
                histories[key(!usingB), default: EditHistory()].append(EditEntry(name: "Copy " + slotName, before: before, after: state))
            }
        }
        storeSnapshot()
        if matchAB {updateComparison();sendAudio()}
    }
    private func storeSnapshot(){
        let snapshot=ComparisonSlot(profile:profile,previous:previous)
        other=snapshot
        // Reuse the outgoing full tuning, never its attenuated playback level.
        inactiveLevel=soloID==nil ? (rate,reservedDB,referenceDB):nil
        otherDraft=draft
        otherFit=fitted
        persist("otherSlot",snapshot)
    }
    func switchSlot(){
        guard blind==nil else {return}
        endAudition()
        cancelEdit()
        withoutHistory { exchangeSlots() }
        reconcileHistory()
    }
    private func exchangeSlots(){
        endInspect()
        if soloID != nil {solo(nil)}
        confirmCopy=false
        let incoming=other
        let pendingDraft=otherDraft
        let reference=otherFit
        storeSnapshot()
        usingB.toggle()
        persist("usingB",usingB)
        guard let incoming else {
            if bypassed {toggleBypass()}
            return
        }
        previous=incoming.previous
        persist("beforeFlat",previous)
        choose(incoming.profile)
        if let pendingDraft {draft=pendingDraft}
        if let reference,reference.fitRate==rate,reference.headphoneID==profile.headphoneID,reference.correction==profile.correction {
            fitted=reference
        } else if hasFit {
            fitted=Profile.fitted(rate,profile.correction,headphoneID:profile.headphoneID)
        }
    }
    func toggleBypass(){
        guard studioHold==nil, !listening else {return}
        if live, audition != nil, !currentPreviewRoute {endAudition();return}
        let next = !bypassed
        bypassHold=nil
        endInspect()
        if soloID != nil {solo(nil)}
        latchedBypass=next
        setMatchedBypass(bypassed ? 1:0)
        if bypassed && live {peakMeter.showMatch(matchReading())}
    }
    // On reload or a device/protection change the other side may not have
    // rendered yet. Evaluate it once, using the same grids as the active side.
    private func levelForOther(_ source:Profile)->Double {
        if let cache=inactiveLevel,cache.rate==rate,cache.reserve==reservedDB {return cache.db}
        let db=frozen(source).level
        inactiveLevel=(rate,reservedDB,db)
        return db
    }
    func frozen(_ source:Profile)->FrozenTuning {
        let p=adapted(source)
        let mix=p.headphoneMix.dsp(at:rate)
        let bands=p.processingBands(at:rate).filter{$0.enabled}
        let filters=bands.map{$0.filter(rate)}
        var peak=0.0
        func sample(_ hz:Double)->(Double,Double){
            let pair=stereoResponse(filters,hz,rate)
            let matrix=mixResponse(mix,hz,rate)
            peak=max(peak,max(pair.0,pair.1)+matrix.peakDB)
            return (pair.0+matrix.powerDB,pair.1+matrix.powerDB)
        }
        let measured=HDMeasurement.samples.prefix(iecWeights.count).map{sample($0.0)}
        if p.auto {
            for hz in peakGrid(maxHz) {_=sample(hz)}
            for b in p.bands where b.enabled {_=sample(min(maxHz,b.hz))}
            for b in p.toneSettings.filters(at:rate) {_=sample(b.hz)}
            _=sample(0)
            _=sample(rate/2)
        }
        let trim=p.auto ? automaticTrim(peak:peak,reserve:reservedDB):p.trim
        let db=referenceLevelDB(measured,preamp:trim,weights:iecWeights)
        return FrozenTuning(filters:filters,mix:mix,trim:trim,level:db)
    }
    private func updateComparison(){
        comparisonDB=0
        if matchAB,soloID==nil,let other {
            comparisonDB=min(0,levelForOther(other.profile)-referenceDB)
        }
        dryGain=min(0,referenceDB+comparisonDB)
        excess=max(0,filterPeak+playbackTrim)
    }
    private var stereoMix:CrossfeedDSP {
        soloID == nil ? profile.headphoneMix.dsp(at:rate) : CrossfeedDSP()
    }
    private func sendAudio(){
        // Catalog entries have fixed manual preamps. Never load them into
        // either working slot until Keep succeeds on the original route.
        if let preview = audition {
            let tuning = frozen(preview.candidate)
            let gain=studioHold==nil ? tuning.trim:tuning.gain(to:referenceDB+comparisonDB)+min(0,referenceOffset)
            if studioHold != nil {referenceTrim=gain}
            let toneCount = preview.candidate.toneSettings.filters(at:rate).filter { $0.enabled }.count
            configureStagedEQ(tuning.filters, Int32(tuning.filters.count), Int32(tuning.filters.count-toneCount), gain,
                              min(0,tuning.level), adaptiveMatch ? 0:1, tuning.mix)
            setMatchedBypass(dryPath ? 1:0)
            return
        }
        let filters=baseFilters+toneFilters
        configureStagedEQ(filters,Int32(filters.count),Int32(baseFilters.count),playbackTrim,dryGain,adaptiveMatch ? 0:1,stereoMix)
        setMatchedBypass(bypassed ? 1:0)
    }

    @Published var showLevels=load("showLevels",true) {
        didSet {persist("showLevels",showLevels);enableLevels(showLevels ? 1:0)}
    }
    @Published var meterPre=load("meterPre",false) {didSet {persist("meterPre",meterPre)}}
    @Published var meterGR=load("meterGR",true) {didSet {persist("meterGR",meterGR)}}
    @Published var showSpectrum=false
    @Published var zoom=0
    @Published var expanded=false
    var enteredFullScreen=false
    func toggleExpanded(){
        guard let window=NSApp.keyWindow else {return}
        expanded.toggle()
        if expanded {
            enteredFullScreen = !window.styleMask.contains(.fullScreen)
            if enteredFullScreen {window.toggleFullScreen(nil)}
        } else if enteredFullScreen && window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }
    @Published private(set) var soloID:UUID?
    var splitOutput:Bool {baseFilters.contains{$0.channel != 0}}
    var soloIndex:Int? {profile.bands.firstIndex{$0.id==soloID && $0.enabled}}
    private var cachedSolo:UUID?
    func solo(_ id:UUID?){
        guard blind==nil else {return}
        guard id==nil || profile.bands.contains(where:{$0.id==id && $0.enabled}) else {return}
        if id != nil {endAudition();latchedBypass=false;selected=id;showSum=true}
        soloID=id
        update()
    }
    func eqAt(_ hz:Double)->(Double,Double){
        var (l,r)=basePoint(hz)
        for filter in toneFilters {
            let g=response(filter,hz,rate)
            l+=g;r+=g
        }
        return (l,r)
    }
    func openLibrary(){
        showStudio(.headphones)
    }
    private(set) var samples=HDMeasurement.samples
    private(set) var measuredRange=20.0...20000.0
    private var loadedHeadphone:String?
    private var catalogProfile:Profile?
    var measurementHelp:String {
        if let file=applied.calibration?.imported {
            return [file.name,file.channel,file.rig,file.family].joined(separator:" · ")
        }
        if let item=Headphones.item(profile.headphoneID){return item.model+" · "+item.source+" · "+item.fixture}
        return "HD 660S2 · oratory1990"
    }
    @Published var showFilters = false
    @Published var showMeasured = false
    @Published var showSum = false
    @Published var showPrediction = false
    var prediction = [(Double,Double)]()
    var rms = 0.0
    @Published var draft=Correction() {
        didSet {
            if audition != nil && draft != oldValue { endAudition() }
            if recording && transaction == nil && draft != oldValue {
                var before = state
                before.draft = oldValue
                record("Change target", from: before)
            }
        }
    }
    @Published var showTarget=true
    @Published var editingPersonal=load("inlinePersonal",false) {
        didSet {persist("inlinePersonal",editingPersonal)}
    }
    @Published var parametricOpen=load("parametricOpen",false) {
        didSet {persist("parametricOpen",parametricOpen)}
    }
    @Published var hoveredTone:Int?
    var previewTone:Band? {hoveredTone.flatMap(toneBand)}
    func toneBand(_ i:Int)->Band? {
        let t=profile.toneSettings
        guard (0..<5).contains(i),soloID==nil,!t.bypass else {return nil}
        if t.usePersonal {return t.personalBands[i]}
        switch i {
        case 0:return Band(hz:120,gain:t.bass,q:0.707,kind:2)
        case 2:return Band(hz:t.midHz,gain:t.mid,q:0.8)
        case 4:return Band(hz:4000,gain:t.treble,q:0.707,kind:3)
        default:return nil
        }
    }
    @Published var emphasis:GraphCurve?
    @Published var preampOpen=false
    private var isolation:(curve:GraphCurve,previous:Set<GraphCurve>,filters:Bool)?
    var visibleCurves:Set<GraphCurve> {
        get {Set(GraphCurve.allCases.filter{self[keyPath:$0.flag]})}
        set {
            for curve in GraphCurve.allCases where self[keyPath:curve.flag] != newValue.contains(curve) {
                self[keyPath:curve.flag]=newValue.contains(curve)
            }
        }
    }
    func selectCurve(_ curve:GraphCurve,isolate:Bool){
        if isolate {
            if let saved=isolation,saved.curve==curve {
                visibleCurves=saved.previous
                showFilters=saved.filters
                isolation=nil
                return
            }
            isolation=(curve,isolation?.previous ?? visibleCurves,isolation?.filters ?? showFilters)
            showFilters=false
            visibleCurves=[curve]
        } else {
            isolation=nil
            self[keyPath:curve.flag].toggle()
        }
    }
    func resetGraph(){
        editToneCurves=false
        defaultCurves()
        if soloID != nil {showSum=true}
        zoom=0
        showSpectrum=false
        showLevels=true
    }
    @Published var editingTarget=false
    @Published var editingFit=false
    @Published var calibrating=false
    var calibrationPage=CalPage.sources
    func openCalibration(_ page:CalPage){
        calibrationPage=page
        calibrating=true
    }
    let fitDraft=FitDraft()
    func openAdvanced(){
        fitDraft.showingLimits=false
        fitDraft.limits=draft
        fitDraft.tuning=draft.options
        editingFit=true
    }
    func applyAdvanced(){
        edit("Refit") {
            draft.limit=fitDraft.limits.limit
            draft.cutLimit=fitDraft.limits.cutLimit
            let options=fitDraft.tuning
            draft.advanced=options==FitOptions() ? nil:options
            editingFit=false
            applyCorrection()
        }
    }
    var targetValues=[Double]()
    var fitted = Profile.flat
    var previous = load("beforeFlat",Profile.hd)
    var isFlat:Bool {profile.name == profile.fitTitle}
    var hasFit:Bool {isFlat || profile.fitRate != nil || profile.correction != nil}
    var applied:Correction {profile.correction ?? .legacy}
    var pending:Bool {draft != applied}
    func switchFlat(){
        edit("Auto Flat") {
            guard !samples.isEmpty else {return}
            if isFlat {
                choose(previous)
            } else {
                previous=profile
                persist("beforeFlat",previous)
                draft=load("correction",Correction())
                applyCorrection(newSession:true)
            }
        }
    }
    func applyCorrection(newSession:Bool=false,preview:Profile?=nil){
        if let file=draft.calibration?.imported {
            guard file.valid(profile.headphoneID),draft.target == .harman,
                  file.coverage.overlaps(draft.options.low...draft.options.high) else {return}
        }
        edit("Refit") {
            guard !samples.isEmpty else {return}
            var next=preview ?? Profile.fitted(rate,draft,headphoneID:profile.headphoneID)
            fitted=next
            next.tone=profile.tone
            next.crossfeed=profile.crossfeed
            if !newSession && !isFlat {next.name=profile.name}
            if draft.calibration==nil {persist("correction",draft)}
            profile=next
            if newSession {defaultCurves()}
            selected=profile.bands.first?.id
        }
    }
    func adapted(_ source:Profile)->Profile {
        guard let oldRate=source.fitRate,oldRate != rate else {return source}
        var copy=source
        if source.bands==Profile.fitted(oldRate,source.correction,headphoneID:source.headphoneID).bands {
            copy.bands=Profile.fitted(rate,source.correction,headphoneID:source.headphoneID).bands
            copy.fitRate=rate
        } else { copy.fitRate=nil }
        return copy
    }
    func defaultCurves(){
        isolation=nil
        emphasis=nil
        showFilters=false
        showMeasured=false
        showTarget=hasFit
        showPrediction = !samples.isEmpty
        showSum=samples.isEmpty
    }
    func choose(_ p:Profile, preserveBypass:Bool=false){
        guard blind==nil else {return}
        endAudition()
        edit("Replace preset") {
            soloID=nil
            if !preserveBypass {latchedBypass=false}
            profile=adapted(p)
            draft=applied
            selected=profile.bands.first?.id
            defaultCurves()
        }
    }
    func savePreset(_ title:String){
        guard audition == nil, !preventSave else { return }
        edit("Save As") {
            let clean=title.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !clean.isEmpty, ![Profile.flat.name,Profile.hd.name,Profile.fitName,profile.fitTitle].contains(clean) else {return}
            var copy=profile
            copy.name=clean
            guard storeProfiles(saved.filter{$0.name != clean}+[copy]) else {return}
            profile=copy
            flushWorking()
            naming=false
        }
    }
    func refreshFit(){ withoutHistory { refreshForRate() } }
    private func refreshForRate(){
        let oldFit=load("lastFit",Profile.flat)
        if isFlat && profile.fitRate==nil && profile.correction==nil && profile.bands==oldFit.bands {
            profile.fitRate=oldFit.fitRate
        }
        profile=adapted(profile)
        fitted=Profile.fitted(rate,profile.correction,headphoneID:profile.headphoneID)
        if saved.contains(where:{$0.fitRate != nil && $0.fitRate != rate}) {
            libraryStore.adaptProfiles(adapted)
        }
        persist("lastFit",fitted)
    }
    var shapes = [Int:[Double]]()
    var frequencies = [Double]()
    @Published var profile = Profile.working {didSet {
        if oldValue != profile {
            cancelBypassHold()
            if audition != nil {studioHold=nil; audition=nil}
        }
        if recording && transaction == nil && oldValue != profile {
            var before = state
            before.profile = oldValue
            record(oldValue.crossfeed != profile.crossfeed ? "Crossfeed" :
                   oldValue.tone != profile.tone ? "Personal EQ" :
                   oldValue.bands != profile.bands ? "Edit filters" : "Preamp", from: before)
        }
        if oldValue.toneSettings.usePersonal != profile.toneSettings.usePersonal || profile.toneSettings.bypass {
            selectedTone=nil
            hoveredTone=nil
        }
        update()
    }}
    var libraryStore=PresetStorage("saved")
    var assignmentStore=PresetStorage("outputPresets")
    var saved:[Profile] {
        get {libraryStore.profiles}
        set {_ = storeProfiles(newValue)}
    }
    func storeProfiles(_ items:[Profile])->Bool {
        objectWillChange.send()
        guard libraryStore.write(items) else {
            message="Couldn’t save presets. Open Preset Recovery to export the original data."
            return false
        }
        return true
    }
    var toneSession = UUID()
    @Published var showingToneShape=false
    func openToneShape() {
        cancelEdit()
        toneSession = UUID()
        showingToneShape = true
    }
    @Published var editToneCurves=false {didSet {if !editToneCurves {hoveredTone=nil;endInspect()}}}
    @Published var toneDialog:ToneDialog?
    var menuPreview:DispatchWorkItem?

    var toneCurvesActive:Bool {editToneCurves && soloID==nil && !profile.toneSettings.bypass}
    var dragging:UUID?
    var dragAxis:DBAxis?
    var plotAxis:DBAxis {
        if let locked=dragAxis {return locked}
        if zoom>0 {return DBAxis(zoom:toneCurvesActive ? max(12,zoom):zoom)}
        var low=0.0,high=0.0
        func include(_ v:Double){low=min(low,v);high=max(high,v)}
        if toneCurvesActive {include(-9);include(9)}
        else if showFilters {
            for band in profile.bands where band.kind != 1 && (soloID==nil || soloID==band.id) {include(band.gain)}
            for gains in shapes.values {for v in gains {include(v)}}
        }
        if showMeasured {for sample in samples {include(sample.1)}}
        if hasFit && showTarget {for v in targetValues {include(v)}}
        if showSum {for (l,r) in curves {include(l);include(r)}}
        if showPrediction {for (l,r) in prediction {include(l);include(r)}}
        return DBAxis(low:low,high:high)
    }
    @Published var confirmCopy=false
    @Published var naming=false
    @Published var name=""
    @Published var octaves=false
    @Published private(set) var inspecting:Band?
    // Tone slots are independent of parametric UUIDs, including at zero gain.
    @Published var selectedTone:Int?
    private(set) var inspectingTone:Int?
    func toneName(_ index:Int)->String {
        profile.toneSettings.usePersonal ? ["Sub-bass","Bass","Mid","Presence","Air"][index] : ["Bass","","Mid","","Treble"][index]
    }
    func beginInspect()->Bool {
        guard canEditStudioBand,blind==nil,live,!bypassed,inspecting==nil,audition==nil else {return false}
        return previewInspect(hoveredTone ?? selectedTone)
    }
    @discardableResult func previewInspect(_ index:Int?)->Bool {
        guard blind==nil,audition == nil else {return false}
        let target:Band?
        if let index {target=toneBand(index)}
        else {target=profile.bands.first{$0.id==selected && $0.enabled}}
        guard let band=target,band.hz>=10,band.hz<=rate*0.499,(0.1...100).contains(band.q) else {
            endInspect()
            return false
        }
        if inspectingTone==index,inspecting==band {return true}
        setFrequencyInspect(band.hz,band.q,rate)
        inspectingTone=index
        inspecting=band
        return true
    }
    func endInspect(){
        menuPreview?.cancel();menuPreview=nil
        guard inspecting != nil else {return}
        setFrequencyInspect(0,0,0)
        inspectingTone=nil
        inspecting=nil
    }
    @Published var selected:UUID? {didSet {
        if selectedTone != nil {selectedTone=nil}
        if oldValue != selected {endInspect()}
    }}
    @Published var live=false {
        didSet {if !live {endAudition();endInspect();peakMeter.reset();if soloID != nil {solo(nil)}}}
    }
    @Published var message=""
    @Published var device=String(cString:outputName())
    @Published var deviceUID=String(cString:outputUID())
    var assignments:[String:OutputPreset] {
        get {assignmentStore.outputs}
        set {
            objectWillChange.send()
            if !assignmentStore.write(newValue) {
                message="Couldn’t save this assignment. Open Preset Recovery to export the original data."
            }
        }
    }
    var assignmentsBlocked:Bool {assignmentStore.blocked}
    @Published var deviceNotes=DeviceStore.read(DeviceStore.notes,as:RememberedOutput.self) ?? [:]
    @Published var notesBlocked=DeviceStore.read(DeviceStore.notes,as:RememberedOutput.self)==nil
    @Published var stoppedReason:String?
    var stoppedManually=false
    let hotkeys=AudioHotkeys()
    @Published var globalKeys=false
    @Published var loginEnabled=false
    @Published var loginPending=false
    var monitoring:AnyCancellable?
    var termination:AnyCancellable?
    var activation:AnyCancellable?
    @Published var rate=max(32000,outputRate())
    @Published var preamp=0.0
    @Published var showingProtection=false
    @Published var headroom=min(6,max(0,load("extraHeadroom",0.0))) {
        didSet {persist("extraHeadroom",headroom);update()}
    }
    @Published var limiterEnabled=load("limiterEnabled",false) {
        didSet {persist("limiterEnabled",limiterEnabled);update()}
    }
    @Published var truePeak=load("truePeak",false) {
        didSet {persist("truePeak",truePeak);update()}
    }
    var limiterDelay:Double {
        let frames=(rate*0.002).rounded()+(truePeak ? Double(truePeakDelayFrames()) : 0)
        return 1000*frames/rate
    }
    @Published var ceilingDB=min(0,max(-3,load("limiterCeiling",-0.5))) {
        didSet {persist("limiterCeiling",ceilingDB);update()}
    }
    // Reserve at least the limiter ceiling, without charging the margin twice.
    var reservedDB:Double {max(headroom,limiterEnabled ? -ceilingDB+(truePeak ? truePeakGuardDB():0) : 0)}
    let peakMeter=PeakMeter()
    var route=outputID()
    var readRoute:()->AudioRoute = { .current }
    let routing=AppRouting()
    var monitor=AudioMonitor()
    @Published var failure:AudioFailure?
    #if QA
    var simulatedStart:(()->Int32)?
    #endif
    var excess=0.0
    var recommendedTrim=0.0
    var curves=[(Double,Double)]()
    var presets:[Profile]{[.flat,.hd]+saved}
    var dirty:Bool { profile != catalogProfile && profile != fitted && !presets.contains(profile) }
    init(){
        #if QA
        if !CommandLine.arguments.contains("--everyday") { showGuide = false }
        #endif
        #if !QA
        remember(deviceUID,name:device)
        Updates.shared.model = self
        if let link=currentAssignment {profile=adapted(link.profile)}
        refreshLogin()
        activation=NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshLogin() }
        enableLevels(showLevels ? 1:0)
        startMonitoring()
        if load("globalAudioKeys",false){setGlobalKeys(true)}
        #endif
        refreshFit()
        draft=applied
        selected=profile.bands.first?.id
        update()
        defaultCurves()
        if isMixPreview {
            showGuide=false
        }
        if !load("ui.hybrid",true), settings.object(forKey:"workspace") != nil {
            studioPage = Workspace.initial.destination
        }
        if isPEQPreview {
            showGuide=false
            studioPage = .parametric
            if profile.bands.count>2 {selected=profile.bands[2].id}
            studioLayers.target=true;studioLayers.predicted=true;studioLayers.combined=samples.isEmpty
            studioProbe.expanded=Bundle.main.bundleIdentifier != "local.haykding.Contour.StudioToolbarInternal";studioProbe.hz=3200;studioProbe.start=2000;studioProbe.end=5000
        }
        recording = true
    }
    var maxHz:Double{min(24000,floor(rate*0.499))}
    private(set) var plotRevision=0
    // Cache the numbered filters on both the plot and measurement grids.
    // Tone edits only need to evaluate the active personal filters.
    private var baseBands=[Band]()
    private var baseRate=0.0
    private var baseFilters=[Filter]()
    private var toneFilters=[Filter]()
    private var baseCurve=[(Double,Double)]()
    private var baseMeasured=[(Double,Double)]()
    private var baseEdges=[(Double,Double)]()
    private var cachedTarget:Correction?
    // Slider callbacks bracket a drag. Audio and the graph update continuously,
    // but persistence only needs the final value. Keyboard edits save immediately.
    func toneEditing(_ active:Bool){
        if active { beginEdit("Personal EQ") }
        else if transaction?.name == "Personal EQ" { finishEdit() }
    }
    func flushWorking(){
        persist("working",profile)
    }
    private(set) var baseRevision=0
    private func rebuildBase(){
        baseRevision &+= 1
        baseBands=profile.bands
        baseRate=rate
        let upper=maxHz, sampleRate=rate
        cachedSolo=soloID
        let active=baseBands.indices.filter{baseBands[$0].enabled && (soloID==nil || baseBands[$0].id==soloID)}
        baseFilters=active.map{baseBands[$0].filter(sampleRate)}
        var grid=peakGrid(upper)
        grid += active.map{min(upper,baseBands[$0].hz)}
        grid.sort()
        frequencies=grid
        var sum=Array(repeating:(0.0,0.0),count:grid.count)
        shapes.removeAll(keepingCapacity:true)
        for (index,f) in zip(active,baseFilters) {
            let gains=grid.map{response(f,$0,sampleRate)}
            shapes[index]=gains
            for j in grid.indices {
                if f.channel != 2 {sum[j].0+=gains[j]}
                if f.channel != 1 {sum[j].1+=gains[j]}
            }
        }
        baseCurve=sum
        baseMeasured=HDMeasurement.samples.prefix{$0.0<=upper}.map{basePoint($0.0)}
        baseEdges=[basePoint(0),basePoint(sampleRate/2)]
    }
    private func basePoint(_ hz:Double)->(Double,Double){
        stereoResponse(baseFilters,hz,baseRate)
    }
    func update(){
        endInspect()
        if loadedHeadphone != profile.headphoneID || cachedTarget?.calibration?.imported != applied.calibration?.imported {
            cachedTarget=nil
            loadedHeadphone=profile.headphoneID
            if let file=applied.calibration?.imported {
                samples=file.valid(loadedHeadphone) ? Array(zip(CalibrationGrid.hz,file.raw)):[]
                measuredRange=samples.isEmpty ? 0...0:file.coverage
            } else {
                samples=Headphones.samples(loadedHeadphone)
                measuredRange=20...20000
            }
            catalogProfile=Headphones.item(loadedHeadphone)?.profile
            baseRevision &+= 1
        }
        plotRevision &+= 1
        if transaction == nil {flushWorking()}
        if soloID != nil && soloIndex==nil {soloID=nil}
        if cachedSolo != soloID || baseRate != rate || baseBands != profile.bands {rebuildBase()}
        if cachedTarget != applied {
            cachedTarget=applied
            targetValues=applied.values(profile.headphoneID)
        }
        let sampleRate=rate
        let mix=stereoMix
        let tone=soloID == nil ? profile.toneSettings.filters(at:sampleRate):[]
        let extra=tone.map{$0.filter(sampleRate)}
        var peak=0.0
        func combined(_ base:(Double,Double),_ hz:Double)->(Double,Double){
            var (l,r)=base
            for f in extra {
                let g=response(f,hz,sampleRate)
                l+=g;r+=g
            }
            peak=max(peak,max(l,r)+mixResponse(mix,hz,sampleRate).peakDB)
            return (l,r)
        }
        curves=zip(baseCurve,frequencies).map{combined($0,$1)}
        var errorSum=0.0,errorCount=0
        var measuredGains=[(Double,Double)]()
        measuredGains.reserveCapacity(baseMeasured.count)
        // Every profile uses the same frequency grid for level matching.
        // Prediction additionally requires that source's actual measurement.
        prediction=baseMeasured.enumerated().compactMap{index,base in
            let (l,r)=combined(base,HDMeasurement.samples[index].0)
            // The graph shows EQ alone. Fixed matching assumes uncorrelated stereo.
            let power=mixResponse(mix,HDMeasurement.samples[index].0,sampleRate).powerDB
            measuredGains.append((l+power,r+power))
            guard index<samples.count else {return nil}
            let raw=samples[index].1
            let left=raw+l, right=raw+r
            let target=targetValues[index]
            guard measuredRange.contains(samples[index].0) else {return (left,right)}
            errorCount+=1
            errorSum += ((left-target)*(left-target)+(right-target)*(right-target))/2
            return (left,right)
        }
        rms=sqrt(errorSum/Double(max(1,errorCount)))
        _=combined(baseEdges[0],0)
        _=combined(baseEdges[1],sampleRate/2)
        for b in tone { _=combined(basePoint(b.hz),b.hz) }
        recommendedTrim=automaticTrim(peak:peak,reserve:reservedDB)
        let trim=profile.auto ? recommendedTrim : (soloID==nil ? profile.trim:min(profile.trim,recommendedTrim))
        if preamp != trim {preamp=trim}
        filterPeak=peak
        toneFilters=extra
        // Use filter gains only, before adding the raw headphone response.
        if iecRate != sampleRate || iecWeights.count != measuredGains.count {
            let grid=HDMeasurement.samples.prefix(measuredGains.count).map{$0.0}
            iecWeights=Array(repeating:0,count:grid.count)
            iecReferenceWeights(grid,Int32(grid.count),sampleRate,&iecWeights)
            iecRate=sampleRate
        }
        referenceDB=referenceLevelDB(measuredGains,preamp:trim,weights:iecWeights)
        updateComparison()
        sendAudio()
    }
    func toggle(){
        guard blind==nil else {return}
        if live {stopLive();stoppedManually=true;stoppedReason=nil;return}
        tick()
        if !live {startLive()}
    }
    func changeOutput(id:UInt32,sr:Double,name:String,uid:String){
        endAudition()
        cancelEdit()
        calibrating=false
        let interrupted=blind != nil
        let wasLive=live && !interrupted
        let pausedUID=routing.interruptedUID
        let priorUID=deviceUID
        routing.updateFormat(id)
        if wasLive {stoppedManually=false}
        stopLive();route=id;rate=max(32000,sr);device=name
        stoppedReason=nil
        if uid != deviceUID {
            editingFit=false
            recallDevice(uid)
        }
        remember(uid,name:name)
        refreshFit();reconcileHistory();selected=profile.bands.first?.id;update()
        if routing.voice || pausedUID != nil {
            if !interrupted && !stoppedManually && (wasLive || pausedUID != nil) && uid==priorUID && !uid.isEmpty {
                routing.interruptedUID=uid
            }
            stoppedReason=routing.voice ? "Bluetooth voice mode. Live EQ needs stereo." : "Check the output before restarting Live EQ."
        }
        else if id==0 || sr<32000 {stoppedReason="Choose an available stereo output at 32 kHz or higher"}
        else if interrupted {stoppedReason="Output changed during blind listening. Check the output before restarting Live EQ."}
        else if wasLive && currentAssignment != nil && routing.selected.isEmpty {startLive()}
    }
    func tick(){
        let current=readRoute()
        let id=current.id, sr=current.rate, uid=current.uid
        if id != route || uid != deviceUID || max(32000,sr) != rate || ((live || failure != nil) && current != intendedRoute) {
            changeOutput(id:id,sr:sr,name:String(cString:outputName()),uid:uid)
        }
        #if CONTOUR_CALLBACK_TRACE
        drainCallbackTrace()
        #endif
        let wasVoice=routing.voice
        routing.updateFormat(id)
        if wasVoice && !routing.voice && routing.interruptedUID==nil && stoppedReason?.hasPrefix("Bluetooth voice mode")==true {
            stoppedReason=nil
        }
        if live && routing.voice {
            let canResume=blind==nil && !stoppedManually
            stopLive()
            if canResume {routing.interruptedUID=uid}
            stoppedReason="Bluetooth voice mode. Live EQ needs stereo."
        } else if !routing.voice && routing.interruptedUID != nil && stoppedReason != "Stereo is back. Resume in Devices → EQ by app." {
            stoppedReason="Stereo is back. Resume in Devices → EQ by app."
        }
        if live {routing.monitor(self,now:ProcessInfo.processInfo.systemUptime)}
        checkStream(renderedBlocks(),health:health(),now:ProcessInfo.processInfo.systemUptime)
        pollBlind()
        if live {
            // Always drain the peak, even when the window is completely covered.
            let visible=NSApp.occlusionState.contains(.visible)
            peakMeter.update(meter(),visible:visible)
            peakMeter.protection(takeMinimumGain(),clippedFrames(),truePeakMaximum())
            if visible && bypassed {peakMeter.showMatch(matchReading())}
        }
    }
    func add(_ hz:Double=1000,_ gain:Double=0){
        guard profile.bands.count<32 else{return}
        let b=Band(hz:hz,gain:gain)
        profile.bands.append(b);selected=b.id;showFilters=true
    }
}
// Accept both decimal conventions used in published EQ settings, and require
// a complete, finite number rather than silently accepting a numeric prefix.
struct EQNumberFormat: ParseableFormatStyle, ParseStrategy {
    var parseStrategy: Self { self }
    func format(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }
    enum InputError: Error { case invalidNumber }
    func parse(_ value: String) throws -> Double {
        let normalized=value.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:",",with:".")
            .replacingOccurrences(of:"−",with:"-")
        guard normalized.allSatisfy({ "0123456789.+-".contains($0) }),
              let number=Double(normalized), number.isFinite else {throw InputError.invalidNumber}
        return number
    }
}

// Only the meter observes playback peaks. Publishing them on Model invalidates
// the editor and all of its band controls four times a second.
final class PeakMeter:ObservableObject {
    @Published private(set) var percent=0
    @Published private(set) var matchText="Measuring…"
    func showMatch(_ value:MatchReading){
        let mode=value.mode==4 ? "IEC fixed" : value.mode==2 ? "LUFS match" : value.mode==3 ? "Hold" : "Measuring"
        let text=mode+String(format:" · %.1f dB",value.gainDB)
        if text != matchText {matchText=text}
    }
    @Published private(set) var reduction=0.0
    @Published private(set) var clipped:UInt32=0
    @Published private(set) var maxTruePeak="—"
    func protection(_ gain:Double,_ frames:UInt32,_ peak:Double=0){
        let label=peak>0 ? String(format:"%.2f dBTP",20*log10(peak)):"—"
        if maxTruePeak != label {maxTruePeak=label}
        let db=abs((-200*log10(max(gain,1e-15))).rounded()/10)
        if db != reduction {reduction=db}
        if frames != clipped {clipped=frames}
    }
    private(set) var pathPeak:Double?
    private var level=0.0
    func reset(){
        level=0
        pathPeak=nil
        protection(1,0)
        if percent != 0 {percent=0}
    }
    func update(_ peak:Double,visible:Bool){
        guard visible else {level=0;return}
        pathPeak=peak
        level=max(peak,level*0.75)
        // Match the 100-point bar and reserve 100 for actual clipping.
        let next=level>=1 ? 100 : min(99,Int((level*100).rounded()))
        if next != percent {percent=next}
    }
}

// Keep draft slider events local to the sheet. Only Apply runs the fitter.
final class FitDraft:ObservableObject {
    @Published var tuning=FitOptions()
    @Published var limits=Correction()
    @Published var showingLimits=false
}
struct CorrectionLimits:View {
    var studio:StudioPalette? = nil
    @Binding var draft:Correction
    let done:()->Void
    @ViewBuilder var body:some View {
        if let studio {content.studioPopup(studio)} else {content.environment(\.colorScheme,.dark).tint(mint)}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Auto Flat limits").font(.headline)
            HStack {
                Text("Max boost")
                Spacer()
                Text("+").foregroundStyle(studio?.signal ?? mint)
                NumberBox(value:$draft.limit,limits:0...15,step:0.5,label:"Maximum boost",defaultValue:6).frame(width:80)
                    .accessibilityLabel("Maximum boost")
                Text("dB")
            }
            HStack {
                Toggle("Max cut",isOn:Binding(get:{draft.cutLimit != nil},set:{draft.cutLimit=$0 ? 10:nil}))
                    .toggleStyle(.checkbox)
                Spacer()
                if draft.cutLimit != nil {
                    Text("−").foregroundStyle(studio?.signal ?? mint)
                    NumberBox(value:Binding(get:{draft.cutLimit ?? 10},set:{if draft.cutLimit != nil {draft.cutLimit=$0}}),limits:0...15,step:0.5,magnitude:true,label:"Maximum cut",defaultValue:10)
                        .frame(width:80).accessibilityLabel("Maximum cut")
                    Text("dB")
                } else {Text("Unlimited").foregroundStyle(studio?.soft ?? .secondary)}
            }
            Text("Limits apply to the combined Auto Flat filters before preamp, personal tone and manual edits.")
                .foregroundStyle(studio?.soft ?? .secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text("Apply the fit to use these limits.").font(.caption).foregroundStyle(studio?.soft ?? .secondary)
                Spacer()
                Button("Done",action:done)
            }
        }.padding(16).frame(width:320)
    }
}

#if QA
struct AdvancedFitEditor:View {
    @ObservedObject var edit:FitDraft
    let strength:Double
    let rate:Double
    let cancel:()->Void
    let apply:()->Void
    var tuning:FitOptions {edit.tuning}
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            HStack {
                Text("Advanced Auto Flat").font(.title2.bold())
                Button(edit.limits.limitsText){edit.showingLimits=true}
                    .popover(isPresented:$edit.showingLimits){
                        CorrectionLimits(draft:$edit.limits){edit.showingLimits=false}
                    }
                Spacer()
                Text(tuning.preset?.rawValue ?? "Custom").foregroundStyle(mint)
            }
            HStack(spacing:8){
                ForEach(FitMode.allCases,id:\.self){mode in
                    Button {edit.tuning=mode.defaults} label:{
                        Text(mode.rawValue).fontWeight(.medium)
                            .frame(maxWidth:.infinity,minHeight:30)
                            .foregroundStyle(tuning.preset==mode ? Color.black:Color.primary)
                            .background(tuning.preset==mode ? mint:panel,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Text("Correction range").fontWeight(.medium)
                Spacer()
                NumberBox(value:$edit.tuning.low,limits:20...floor(tuning.high/1.1),step:10,label:"Low frequency in Hz",defaultValue:20).frame(width:92).accessibilityLabel("Low frequency")
                Text("to").foregroundStyle(.secondary)
                NumberBox(value:$edit.tuning.high,limits:ceil(tuning.low*1.1)...20000,step:100,label:"High frequency",defaultValue:20000).frame(width:92).accessibilityLabel("High frequency")
                Text("Hz")
            }
            HStack {
                Text("Measurement smoothing").fontWeight(.medium)
                Spacer()
                Picker("Measurement smoothing",selection:$edit.tuning.smoothing){
                    ForEach(Smoothing.allCases,id:\.self){s in Text(s.rawValue).tag(s)}
                }.labelsHidden().frame(width:190)
            }
            Text(tuning.smoothing == .variable ? "Variable widens from 1/24 octave below 500 Hz to 1/3 above 8 kHz." : "Smoothing affects the fit. The graph keeps the original measurement.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("Correction strength by frequency").font(.headline)
                Spacer()
                Text("Global \(Int(strength))%").foregroundStyle(.secondary)
            }
            ForEach(0..<6){i in
                HStack {
                    Text(FitOptions.names[i]).frame(width:90,alignment:.leading)
                    Text("\(Int(FitOptions.anchors[i])) Hz").monospacedDigit().foregroundStyle(.secondary).frame(width:78,alignment:.trailing)
                    Slider(value:$edit.tuning.weights[i],in:0...100,step:1)
                        .accessibilityLabel(FitOptions.names[i])
                    Text("\(Int(tuning.weights[i]))%").monospacedDigit().frame(width:42,alignment:.trailing)
                }
            }
            Text("These percentages multiply global strength. Correction tapers at the range edges. Filters can extend slightly beyond them.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if tuning.high>rate*0.499 {
                Text("Usable range ends at \(Int(rate*0.499)) Hz at this sample rate.").foregroundStyle(.orange)
            }
            HStack {
                Text("Applying replaces the filters and keeps your tone settings.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel",action:cancel).keyboardShortcut(.cancelAction)
                Button("Apply",action:apply).keyboardShortcut(.defaultAction).disabled(tuning.low>=rate*0.499)
            }
        }.padding(22).frame(width:540).background(Color(white:0.085)).environment(\.colorScheme,.dark).preferredColorScheme(.dark).tint(mint)
    }
}

#endif
struct OutputProtection:View {
    @ObservedObject var m:Model
    @ObservedObject var meter:PeakMeter
    var studio:StudioPalette? = nil
    @ViewBuilder var body:some View {
        if let studio {content.studioPopup(studio)} else {content.background(Color(white:0.085)).preferredColorScheme(.dark).environment(\.colorScheme,.dark).tint(mint)}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:10){
            Text("Output protection").font(.headline)
            HStack {
                Text("Extra headroom")
                Spacer()
                Text(String(format:"%.1f dB",m.headroom)).monospacedDigit()
            }
            Group {
                if let studio {
                    Slider(value:Binding(get:{m.headroom},set:{m.headroom=($0*2).rounded()/2}),in:0...6)
                        .modifier(StudioTrack(p:studio,amount:m.headroom/6))
                        .accessibilityAdjustableAction { direction in
                            m.headroom=min(6,max(0,m.headroom+(direction == .increment ? 0.5 : -0.5)))
                        }
                } else {Slider(value:$m.headroom,in:0...6,step:0.5)}
            }
                .accessibilityLabel("Extra headroom in decibels")
                .help("Headroom reserves space for boosts by reducing automatic preamp gain.")
            Text(String(format:"Recommended preamp  %.1f dB",m.recommendedTrim))
                .monospacedDigit().foregroundStyle(studio?.signal ?? mint)
            if !m.profile.auto {
                Text("Switch to Automatic to use the recommended gain.")
                    .foregroundStyle(studio?.accent ?? .orange)
            }
            Divider()
            if studio != nil {
                Toggle("Stereo lookahead limiter",isOn:$m.limiterEnabled).disabled(m.live)
            } else {
                Toggle("Stereo lookahead limiter",isOn:$m.limiterEnabled).toggleStyle(.switch).disabled(m.live)
            }
            HStack {
                Group {
                if let studio { StudioChoice(p:studio,name:"Detection",labels:["Sample","True Peak 8×"],first:Binding(get:{!m.truePeak},set:{m.truePeak = !$0})) }
                else { Picker("Detection",selection:$m.truePeak){
                    Text("Sample").tag(false)
                    Text("True Peak 8×").tag(true)
                }.pickerStyle(.segmented) }
            }.disabled(m.live || !m.limiterEnabled)
            }
            HStack {
                Text(m.truePeak ? "True-peak ceiling":"Sample ceiling")
                Spacer()
                Stepper(String(format:m.truePeak ? "%.1f dBTP":"%.1f dBFS",m.ceilingDB),value:$m.ceilingDB,in:-3...0,step:0.1)
                    .monospacedDigit().disabled(m.live || !m.limiterEnabled)
            }
            if m.truePeak {
                Text(String(format:"8× detection includes a %.1f dB safety margin for peaks between samples.",truePeakGuardDB()))
                    .font(.caption).foregroundStyle(studio?.soft ?? .secondary)
            }
            Text(String(format:"%.2f ms delay · 100 ms release · Includes matched bypass",m.limiterDelay))
                .font(.caption).foregroundStyle(studio?.soft ?? .secondary)
            if m.live {Text("Turn off Live EQ to edit the limiter.").font(.callout)}
            Divider()
            HStack {
                Text("Reduction")
                Spacer()
                Text(String(format:"%.1f dB",meter.reduction)).monospacedDigit()
            }
            HStack {
                Text("Clipped frames")
                Spacer()
                Text(String(meter.clipped)).monospacedDigit()
            }
            if m.limiterEnabled && m.truePeak {
                HStack {
                    Text("Session peak")
                    Spacer()
                    Text(meter.maxTruePeak).monospacedDigit().foregroundStyle(studio?.signal ?? mint)
                }.help("Highest estimated output true peak since starting Live EQ")
            }
            Text("Protection applies to all presets.")
                .font(.caption).foregroundStyle(studio?.soft ?? .secondary)
        }.fixedSize(horizontal:false,vertical:true).padding(20).frame(width:380)

    }
}

struct Editor:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var m:Model
    var body:some View{
        ZStack {
            if m.listening {ListeningPanel(m:m)}
            else {editorContent}
        }
        .frame(minWidth:845,minHeight:!m.listening && m.studioPage == .personal ? 380:695)
        .background(StudioPalette(dark:m.studioDark).window).preferredColorScheme(m.studioDark ? .dark:.light).tint(StudioPalette(dark:m.studioDark).accent)
        .onDisappear {m.cancelBlind();m.showListening=false}
        .sheet(isPresented:$m.showPath){
            StudioInspector(m:m)
        }
    }
    private var editorContent:some View {
        Group {
            StudioEditor(m:m)
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willExitFullScreenNotification)){_ in
            m.expanded=false;m.enteredFullScreen=false
        }
        .transaction { if reduceMotion { $0.animation=nil; $0.disablesAnimations=true } }
        .background(InspectKeys(model:m).frame(width:0,height:0))
        .onDisappear {m.endInspect();m.cancelEdit();m.endAudition()}
        .sheet(isPresented:$m.showGuide){GettingStarted(m:m).studioSheet(m)}
        .alert("Contour",isPresented:Binding(get:{!m.message.isEmpty},set:{_ in m.message=""})){Button("OK"){} }message:{Text(m.message)}
        .sheet(isPresented:$m.showHistory){HistoryPanel(m:m).studioSheet(m)}
        .sheet(item:$m.toneDialog){ToneEditor(m:m,dialog:$0)}
        .sheet(isPresented:$m.naming){
            VStack(alignment:.leading,spacing:18){
                Text("Save preset").font(.title2)
                TextField("Headphone or preset name",text:$m.name)
                HStack{Spacer();Button("Cancel"){m.naming=false}.keyboardShortcut(.cancelAction)
                    Button(m.saved.contains{$0.name==m.name.trimmingCharacters(in:.whitespacesAndNewlines)} ? "Replace":"Save"){
                        m.savePreset(m.name)
                    }.keyboardShortcut(.defaultAction).disabled(m.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || [Profile.flat.name,Profile.hd.name,Profile.fitName,m.profile.fitTitle].contains(m.name.trimmingCharacters(in:.whitespacesAndNewlines)))
                }
            }.padding(24).frame(width:360).studioSheet(m)
        }
    }
}
@main struct Contour:App {
    init(){
        #if QA
        if CommandLine.arguments.contains("--qa") {runQA();exit(0)}
        #endif
        if CommandLine.arguments.contains("--test"){
            let samples=HDMeasurement.samples
            precondition(samples.count==695 && samples.first?.0==20 && samples.last?.0==19955.54)
            precondition(zip(samples,samples.dropFirst()).allSatisfy{$0.0.0<$0.1.0 && $0.0.1.isFinite})
            precondition(HDMeasurement.harman.count==samples.count && HDMeasurement.harman.first==3.86 && HDMeasurement.harman.last == -22.92)
            let legacy=Data(#"{"bass":4,"treble":-3,"bypass":false}"#.utf8)
            let oldTone=try! JSONDecoder().decode(Tone.self,from:legacy)
            precondition(oldTone == Tone(bass:4,treble:-3))
            for rate in [32000.0,44100,48000,96000] {
                let fit=Profile.fitted(rate)
                var taste=fit
                taste.toneSettings=Tone(bass:4,treble:-3)
                let encoded=try! JSONEncoder().encode(taste)
                let decoded=try! JSONDecoder().decode(Profile.self,from:encoded)
                precondition(decoded == taste && decoded.bands == fit.bands)
                let added=taste.processingBands.dropFirst(fit.bands.count).map{$0.filter(rate)}
                func delta(_ hz:Double)->Double {added.reduce(0){$0+response($1,hz,rate)}}
                precondition(added.count==2 && abs(delta(20)-4)<0.05 && abs(delta(1000))<0.05 && abs(delta(15000)+3)<0.05)
                for hz in [200.0,1000,2500,4000] {
                    for gain in [-9.0,3.5,9.0] {
                        taste.toneSettings=Tone(bass:4,mid:gain,midHz:hz,treble:-3)
                        let extra=taste.processingBands.dropFirst(fit.bands.count)
                        precondition(extra.count==3 && taste.bands==fit.bands)
                        let mid=extra[extra.startIndex+1].filter(rate)
                        precondition(abs(response(mid,hz,rate)-gain)<0.00001)
                        let saved=try! JSONEncoder().encode(taste)
                        let loaded=try! JSONDecoder().decode(Profile.self,from:saved)
                        precondition(loaded==taste)
                    }
                }
                taste.toneSettings.bypass=true
                precondition(taste.processingBands==fit.bands)
                taste.tone=nil
                precondition(taste==fit)
                let filters=fit.bands.map{$0.filter(rate)}
                let residual=samples.prefix{$0.0<=rate*0.499}.map{hz,db in
                    filters.reduce(db){$0+response($1,hz,rate)}
                }
                let rms=sqrt(residual.reduce(0){$0+$1*$1}/Double(residual.count))
                let worst=residual.map{abs($0)}.max()!
                print(rate,fit.bands.count,rms,worst)
                precondition(fit.auto && rms<0.3 && worst<1.0)
            }
            let result=testEQ();print("DSP test result: \(result)");exit(result)}
        NSApplication.shared.setActivationPolicy(.regular)
    }
    @NSApplicationDelegateAdaptor(UtilityDelegate.self) var delegate
    @StateObject private var model=Model()
    var body:some Scene{Window("Contour",id:"editor"){Editor(m:model)}.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).defaultSize(width:isMixPreview ? 1280:isPEQPreview ? 1280:930,height:isMixPreview ? 960:isPEQPreview ? 1479:870)
        .commands {UtilityCommands(m:model)}
        Window("Audio Analyzer",id:"analyzer"){AnalyzerWindow(m:model)}
            .defaultSize(width:1030,height:690).windowResizability(.contentMinSize)
        Window("Keyboard Shortcuts",id:"shortcuts"){if model.listening {Text("Listening Lab").padding()} else {ShortcutGuide(dark:model.studioDark)}}.windowResizability(.contentSize)
        MenuBarExtra("Contour",systemImage:"slider.horizontal.3"){
            StatusControls(m:model)
        }
    }
}
