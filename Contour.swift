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
    static var working:Profile {
        let stored = load("working", hd)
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
let settings=UserDefaults(suiteName:qaDomain)!
#else
let settings=CommandLine.arguments.contains("--test") ? UserDefaults(suiteName:"local.contour.test."+UUID().uuidString)! : UserDefaults.standard
#endif
func load<T:Decodable>(_ key:String,_ fallback:T)->T {
    guard let data = settings.data(forKey:key) else {return fallback}
    return (try? JSONDecoder().decode(T.self,from:data)) ?? fallback
}
func save<T:Encodable>(_ key:String,_ value:T){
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

class Model:ObservableObject {
    #if QA
    @Published var studio = load("ui.hybrid",false) {didSet {save("ui.hybrid",studio)}}
    #else
    @Published var studio = load("ui.hybrid",true) {didSet {save("ui.hybrid",studio)}}
    #endif
    @Published var studioPage:StudioPage = .personal
    @Published var studioDark = load("ui.graphite",false) {didSet {save("ui.graphite",studioDark)}}
    @Published var blind:BlindSession?
    @Published var showListening=false
    @Published var inspectorStage = StudioStage.input
    @Published var showPath=false
    @Published var blindResult:BlindResult?
    var sleepObserver:AnyCancellable?
    var listening:Bool {blind != nil || showListening}

    @Published var workspace = Workspace.initial {
        didSet { persist("workspace", workspace) }
    }
    @Published var showGuide = !Workspace.returning
    @Published var listenGraph = false
    var compactListen: Bool { workspace == .listen && !listenGraph && !expanded }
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
    // Only the gesture that owns this audition can release its dry override.
    var canHearOriginal: Bool {
        guard let preview = audition else { return false }
        return live && !listening && !bypassed && soloID == nil && inspecting == nil
            && preview.route == route && preview.key == key(usingB)
    }
    func beginOriginal() -> UUID? {
        guard canHearOriginal, audition?.original == nil, currentPreviewRoute else { return nil }
        let token = UUID()
        audition?.original = token
        setMatchedBypass(1)
        return token
    }
    func endOriginal(_ token: UUID) {
        guard audition?.original == token else { return }
        audition?.original = nil
        guard !listening else { return }
        guard canHearOriginal, currentPreviewRoute else { endAudition(); return }
        setMatchedBypass(0)
    }
    func beginAudition(_ entry: HeadphoneEntry) {
        guard !listening, soloID == nil else {return}
        if live && !currentPreviewRoute {
            endAudition()
            library=nil
            message="Output changed. Reopen Headphones to audition on the new output."
            return
        }
        cancelEdit()
        endInspect()
        audition = Audition(candidate: entry.profile, key: key(usingB), route: route)
        sendAudio()
    }
    func endAudition(keep: Bool = false) {
        guard let preview = audition else { return }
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
    @Published private(set) var bypassed=false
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
            bypassed = false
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
            listenGraph = false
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
    private var filterPeak=0.0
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
    weak var sliderInUse: PersonalGainSlider.Control?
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
        guard blind==nil else {return}
        endAudition()
        endInspect()
        if soloID != nil {solo(nil)}
        bypassed.toggle()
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
            configureStereoEQ(tuning.filters, Int32(tuning.filters.count), tuning.trim,
                              min(0,tuning.level), adaptiveMatch ? 0:1, tuning.mix)
            setMatchedBypass(bypassed || preview.original != nil ? 1:0)
            return
        }
        let filters=baseFilters+toneFilters
        configureStereoEQ(filters,Int32(filters.count),playbackTrim,dryGain,adaptiveMatch ? 0:1,stereoMix)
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
        if id != nil {endAudition();bypassed=false;selected=id;showSum=true}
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
    @Published var library:LibrarySearch?
    func openLibrary(){
        if studio {showStudio(.headphones);return}
        endAudition()
        library=LibrarySearch(selected:profile.headphoneID)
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
            if !preserveBypass {bypassed=false}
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
        if audition != nil && oldValue != profile { audition = nil }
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
    weak var curveSurface:Tracking.Surface?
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
        if !CommandLine.arguments.contains("--everyday") { workspace = .expert; showGuide = false }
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
        library=nil
        cancelEdit()
        calibrating=false
        let interrupted=blind != nil
        let wasLive=live && !interrupted
        if wasLive {stoppedManually=false}
        stopLive();route=id;rate=max(32000,sr);device=name
        stoppedReason=nil
        if uid != deviceUID {
            editingFit=false
            recallDevice(uid)
        }
        remember(uid,name:name)
        refreshFit();reconcileHistory();selected=profile.bands.first?.id;update()
        if id==0 || sr<32000 {stoppedReason="Choose an available stereo output at 32 kHz or higher"}
        else if interrupted {stoppedReason="Output changed during Blind ABX. Check the output before restarting Live EQ."}
        else if wasLive && currentAssignment != nil {startLive()}
    }
    func tick(){
        let current=readRoute()
        let id=current.id, sr=current.rate, uid=current.uid
        if id != route || uid != deviceUID || max(32000,sr) != rate || ((live || failure != nil) && current != intendedRoute) {
            changeOutput(id:id,sr:sr,name:String(cString:outputName()),uid:uid)
        }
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
struct Tracking: NSViewRepresentable {
    let scale:PlotScale
    let model:Model
    var end:()->Void
    var track:(CGPoint,Bool,NSEvent.ModifierFlags)->Void
    class Surface:HoverSurface {
        var gesture:ToneGesture?

        var modifiers:NSEvent.ModifierFlags=[]
        var hit:Int?
        private func finishTone(){
            guard gesture != nil else {return}
            gesture=nil
            model?.dragAxis=nil
            model?.toneEditing(false)
            model?.objectWillChange.send()
            needsDisplay=true
        }
        override func viewWillMove(toWindow newWindow:NSWindow?){
            if newWindow==nil {finishTone()}
            super.viewWillMove(toWindow:newWindow)
        }
        override func draw(_ dirtyRect:NSRect){
            if !drawCurveHelp() {super.draw(dirtyRect)}
        }
        var end:(()->Void)?
        override func mouseMoved(with event:NSEvent){
            super.mouseMoved(with:event)
            updateHit(event.modifierFlags)
        }
        override func mouseExited(with event:NSEvent){
            super.mouseExited(with:event)
            updateHit([])
        }
        override func menu(for event:NSEvent)->NSMenu? {
            bandMenu(convert(event.locationInWindow,from:nil))
        }
        override func mouseUp(with event:NSEvent){
            if gesture != nil {finishTone();mouseMoved(with:event)} else {end?()}
        }
        var track:((CGPoint,Bool,NSEvent.ModifierFlags)->Void)?
        override func mouseDown(with event:NSEvent){
            finishTone()
            let point=convert(event.locationInWindow,from:nil)
            guard let m=model,m.toneCurvesActive,let scale else {
                window?.makeFirstResponder(nil)
                track?(point,true,event.modifierFlags)
                if event.clickCount==2, let m=model,let i=m.profile.bands.firstIndex(where:{$0.id==m.dragging}) {
                    if m.profile.bands[i].kind != 1 {m.profile.bands[i].gain=0}
                    end?()
                }
                return
            }
            guard let hit=scale.toneHit(point,m) else {return}
            window?.makeFirstResponder(nil)
            m.endInspect()
            m.selectedTone=hit
            guard let band=m.toneBand(hit) else {return}
            if event.clickCount==2 {
                var reset=band
                reset.gain=0
                m.replaceTone(hit,reset)
                return
            }
            m.dragAxis=scale.axis
            m.toneEditing(true)
            gesture=ToneGesture(index:hit,band:band,start:point,scale:scale,five:m.profile.toneSettings.usePersonal,flags:event.modifierFlags)
            needsDisplay=true
        }
        override func mouseDragged(with event:NSEvent){
            super.mouseMoved(with:event)
            let point=convert(event.locationInWindow,from:nil)
            if let gesture {if let model {gesture.apply(point,model)}}
            else if model?.toneCurvesActive != true {track?(point,false,event.modifierFlags)}
        }

    }
    func makeNSView(context:Context)->Surface{Surface()}
    func updateNSView(_ view:Surface,context:Context){
        view.end=end;view.track=track;view.scale=scale;view.model=model
        view.opaqueHelp = context.environment.accessibilityReduceTransparency
        model.curveSurface=view
        if !model.toneCurvesActive {view.hit=nil}
        if view.cursorPoint != nil || model.toneCurvesActive {view.needsDisplay=true}
    }
}
private struct GridKey:Equatable {
    let size:CGSize
    let axis:DBAxis
    let revision:Int
    let selection:UUID?
    let filters:Bool
    let measured:Bool
    let emphasizeMeasurement:Bool
    let spectrum:Bool
    let differentiate:Bool
    let contrast:Bool
}
struct Plot:View,Equatable {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorSchemeContrast) private var contrast
    let emphasized:GraphCurve?
    let listening:Band?
    let focusedTone:Int?
    let preview:Band?
    let m:Model
    let revision:Int
    let selection:UUID?
    let layers:[Bool]
    let lock:DBAxis?
    let zoom:Int
    init(m:Model){
        self.m=m
        emphasized=m.emphasis
        listening=m.inspecting
        focusedTone=m.toneCurvesActive ? m.hoveredTone ?? m.selectedTone:nil
        preview=m.toneCurvesActive ? nil:m.previewTone
        revision=m.plotRevision
        selection=m.selected
        layers=[m.toneCurvesActive,m.showFilters,m.showSum,m.showMeasured,m.showPrediction,m.showTarget,m.showSpectrum,m.live]
        zoom=m.zoom
        lock=m.dragAxis
    }
    static func ==(a:Self,b:Self)->Bool {
        a.m === b.m && a.listening==b.listening && a.focusedTone==b.focusedTone && a.emphasized==b.emphasized && a.preview==b.preview && a.revision==b.revision && a.selection==b.selection && a.layers==b.layers && a.lock==b.lock && a.zoom==b.zoom
    }
    var body:some View{
        GeometryReader{geo in
            let w=max(1,geo.size.width-76),h=max(1,geo.size.height-48)
            let axis=m.plotAxis
            let top=max(20000,m.maxHz)
            let scale=PlotScale(size:geo.size,axis:axis,top:top)
            func x(_ hz:Double)->Double {44+w*log(hz/10)/log(top/10)}
            func y(_ db:Double)->Double {18+h*axis.position(db)}
            func location(_ b:Band)->CGPoint {CGPoint(x:x(min(m.maxHz,b.hz)),y:y(b.kind==1 ? 0:b.gain))}
            func trace(_ value:(Int)->Double)->Path {
                var path=Path()
                for (j,hz) in m.frequencies.enumerated() {
                    let a=CGPoint(x:x(hz),y:y(value(j)))
                    if j==0 { path.move(to:a) } else { path.addLine(to:a) }
                }
                return path
            }
            let key=GridKey(size:geo.size,axis:axis,revision:m.baseRevision,selection:m.selected,filters:m.showFilters && !m.toneCurvesActive,measured:m.showMeasured,emphasizeMeasurement:emphasized == .measured,spectrum:m.showSpectrum && m.live,differentiate:differentiate,contrast:contrast == .increased)
            let background=SectionView(key:key) {
                Canvas{ctx,size in
                    func grid(_ a:CGPoint,_ b:CGPoint,_ opacity:Double){
                        var p=Path();p.move(to:a);p.addLine(to:b)
                        ctx.stroke(p,with:.color(.white.opacity(key.contrast ? min(1,opacity*1.6):opacity)),lineWidth:1)
                    }
                    func label(_ s:String,_ a:CGPoint){
                        ctx.draw(Text(s).font(.system(size:11,design:.monospaced)).foregroundColor(key.contrast ? .white:.secondary),at:a)
                    }
                    // Multiples 1...9 in every decade share the same log transform as the handles.
                    for base in [10.0,100,1000,10000] {
                        for n in 1...9 {
                            let f=base*Double(n)
                            guard f<=top else { break }
                            let major = n==1 || n==2 || n==5
                            grid(CGPoint(x:x(f),y:18),CGPoint(x:x(f),y:18+h),n==1 ? 0.23 : major ? 0.15 : 0.045)
                            if major {
                                label(f>=1000 ? "\(Int(f/1000))k":"\(Int(f))",CGPoint(x:x(f),y:h+36))
                            }
                        }
                    }
                    for i in axis.ticks {
                        let v=Double(i*axis.step)
                        grid(CGPoint(x:44,y:y(v)),CGPoint(x:w+44,y:y(v)),i==0 ? 0.52:0.12)
                        label((v>0 ? "+":"")+"\(Int(v))",CGPoint(x:19,y:y(v)))
                    }
                    if key.spectrum {
                        for db in [0,-30,-60,-90] {
                            label(String(db),CGPoint(x:w+60,y:18-h*Double(db)/90))
                        }
                    }
                    ctx.clip(to:Path(scale.rect))
                    if key.filters {
                        for i in m.profile.bands.indices {
                            guard let gains=m.shapes[i] else {continue}
                            let selected=m.profile.bands[i].id==m.selected
                            let color=colors[i%colors.count]
                            var line=trace{gains[$0]}
                            ctx.stroke(line,with:.color(color.opacity(selected ? 1:0.9)),lineWidth:selected ? 2.1:1.3)
                            line.addLine(to:CGPoint(x:x(m.maxHz),y:y(0)))
                            line.addLine(to:CGPoint(x:44,y:y(0)))
                            line.closeSubpath()
                            ctx.fill(line,with:.color(color.opacity(selected ? 0.38:0.23)))
                        }
                    }
                    if m.showMeasured {
                        var raw=Path()
                        for pair in m.samples where m.measuredRange.contains(pair.0) {
                            let a=CGPoint(x:x(pair.0),y:y(pair.1))
                            if raw.isEmpty {raw.move(to:a)} else {raw.addLine(to:a)}
                        }
                        ctx.stroke(raw,with:.color(.white.opacity(0.88)),style:StrokeStyle(lineWidth:key.emphasizeMeasurement ? 3.6:1.9,dash:GraphCurve.measured.dash(key.differentiate)))
                    }
                }
            }.equatable()
            return background.background {
                if key.spectrum {
                    SpectrumView(rate:m.rate,top:top).frame(width:max(1,w),height:max(1,h))
                        .clipped().position(x:44+w/2,y:18+h/2).allowsHitTesting(false)
                }
            }.overlay {
                Canvas{ctx,size in
                    let unclipped=ctx
                    ctx.clip(to:Path(scale.rect))
                    if m.showSum {
                        let split=m.splitOutput
                        for side in 0...(split ? 1:0) {
                            let line=trace{side==0 ? m.curves[$0].0:m.curves[$0].1}
                            ctx.stroke(line,with:.color(.black.opacity(0.45)),lineWidth:4)
                            ctx.stroke(line,with:.color(side==0 ? mint:.cyan),style:StrokeStyle(lineWidth:emphasized == .combined ? 4:2.4,dash:GraphCurve.combined.dash(key.differentiate,side)))
                        }
                    }
                    if m.showPrediction {
                        let split=m.splitOutput
                        for side in 0...(split ? 1:0) {
                            var line=Path()
                            for (j,pair) in m.prediction.enumerated() where m.measuredRange.contains(m.samples[j].0) {
                                let db=side==0 ? pair.0:pair.1
                                let a=CGPoint(x:x(m.samples[j].0),y:y(db))
                                if line.isEmpty {line.move(to:a)} else {line.addLine(to:a)}
                            }
                            ctx.stroke(line,with:.color(.black.opacity(0.65)),lineWidth:4)
                            ctx.stroke(line,with:.color(side==0 ? .yellow:.pink),style:StrokeStyle(lineWidth:emphasized == .predicted ? 4:2.2,dash:GraphCurve.predicted.dash(key.differentiate,side)))
                        }
                    }
                    if m.hasFit && m.showTarget {
                        var target=Path()
                        for (i,v) in m.targetValues.enumerated() {
                            let a=CGPoint(x:x(HDMeasurement.samples[i].0),y:y(v))
                            if i==0 {target.move(to:a)} else {target.addLine(to:a)}
                        }
                        ctx.stroke(target,with:.color(GraphCurve.target.color),style:StrokeStyle(lineWidth:emphasized == .target ? 3.8:2,dash:[6,4]))
                    }
                    if m.toneCurvesActive {
                        scale.drawTones(unclipped,m,focusedTone)
                        return
                    }
                    if let band=preview {
                        let filter=band.filter(m.rate)
                        let color=Color.cyan
                        var line=trace{response(filter,m.frequencies[$0],m.rate)}
                        ctx.stroke(line,with:.color(.black.opacity(0.65)),lineWidth:4)
                        ctx.stroke(line,with:.color(color),lineWidth:2)
                        line.addLine(to:CGPoint(x:x(m.maxHz),y:y(0)))
                        line.addLine(to:CGPoint(x:x(10),y:y(0)))
                        line.closeSubpath()
                        ctx.fill(line,with:.color(color.opacity(0.18)))
                        let point=CGPoint(x:x(band.hz),y:y(response(filter,band.hz,m.rate)))
                        ctx.fill(Path(ellipseIn:CGRect(x:point.x-4,y:point.y-4,width:8,height:8)),with:.color(color))
                    }
                    guard m.showFilters else {return}
                    ctx=unclipped
                    let bands=m.profile.bands
                    var handles=bands.indices.filter{bands[$0].id != m.selected && (m.soloID==nil || bands[$0].id==m.soloID)}
                    if let selected=bands.firstIndex(where:{$0.id==m.selected && (m.soloID==nil || $0.id==m.soloID)}) {handles.append(selected)}
                    // Draw crowded neighbors as small dots behind the numbered handles.
                    var drawn=[CGPoint]()
                    var large=Set<Int>()
                    for i in handles.reversed(){
                        let a=location(bands[i])
                        guard a.y>=18 && a.y<=18+h else {continue}
                        guard !drawn.contains(where:{hypot($0.x-a.x,$0.y-a.y)<21}) else {
                            ctx.fill(Path(ellipseIn:CGRect(x:a.x-3,y:a.y-3,width:6,height:6)),with:.color(bands[i].enabled ? colors[i%10]:.gray))
                            continue
                        }
                        large.insert(i)
                        drawn.append(a)
                    }
                    for i in handles where large.contains(i) {
                        let b=bands[i]
                        let a=location(b), c=b.enabled ? colors[i%10]:.gray
                        let rect=CGRect(x:a.x-10,y:a.y-10,width:20,height:20)
                        if b.id==m.selected {ctx.stroke(Path(ellipseIn:rect.insetBy(dx:-3,dy:-3)),with:.color(.white),lineWidth:1.5)}
                        ctx.fill(Path(ellipseIn:rect),with:.color(c))
                        ctx.draw(Text("\(i+1)").font(.system(size:11,weight:.bold)).foregroundColor(.black),at:a)
                    }
                }
            }.overlay(Tracking(scale:scale,model:m,end:{if m.dragging != nil {m.finishEdit()};m.dragging=nil;m.dragAxis=nil;m.objectWillChange.send()}){point,down,flags in
                guard m.showFilters else {return}
                if down {
                    m.dragging=nil
                    let a=point
                    func distance(_ b:Band)->Double {let p=location(b);return hypot(p.x-a.x,p.y-a.y)}
                    let candidates=m.profile.bands.filter{(m.soloID==nil || $0.id==m.soloID) && (18...18+h).contains(location($0).y)}
                    let selected=candidates.first{$0.id==m.selected && distance($0)<10}
                    guard let b=selected ?? candidates.min(by:{distance($0)<distance($1)}),distance(b)<17 else{return}
                    m.beginEdit("Move filter");m.dragAxis=axis;m.dragging=b.id;m.selected=b.id;return
                }
                guard let i=m.profile.bands.firstIndex(where:{$0.id==m.dragging}) else{return}
                var b=m.profile.bands[i]
                if flags.contains(.option),let original=m.transaction?.before.profile.bands.first(where:{$0.id==b.id}) {
                    let dy=point.y-location(original).y
                    b.q=min(30,max(0.1,(original.q*pow(2,-dy/48)*1000).rounded()/1000))
                    m.profile.bands[i]=b
                    return
                }
                if !flags.contains(.shift) {
                    b.hz=min(m.maxHz,max(10,scale.frequency(point.x).rounded()))
                }
                if b.kind != 1 {b.gain=min(24,max(-24,(scale.db(point.y)*10).rounded()/10))}
                m.profile.bands[i]=b
            })
        }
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

// A slider, preamp or meter change must not rebuild up to 96 native fields.
// Keep row identity in the comparison: Band equality intentionally ignores UUIDs.
struct BandTable:View,Equatable {
    let m:Model
    let bands:[Band]
    let selection:UUID?
    let octaves:Bool
    let solo:UUID?
    let ceiling:Double
    static func ==(lhs:Self,rhs:Self)->Bool {
        lhs.m === rhs.m && lhs.selection==rhs.selection && lhs.octaves==rhs.octaves &&
        lhs.solo==rhs.solo && lhs.ceiling==rhs.ceiling && lhs.bands.elementsEqual(rhs.bands,by:{$0.id==$1.id && $0==$1})
    }
    func row(_ i:Int,_ band:Binding<Band>)->some View {
        let b=band.wrappedValue
        let width=Binding<Double>(get:{octaves ? 2*asinh(0.5/b.q)/log(2):b.q},set:{band.q.wrappedValue=octaves ? 0.5/sinh($0*log(2)/2):$0})
        return HStack(spacing:15){
            Button{m.selected=b.id}label:{Text("\(i+1)").font(.system(size:11,weight:.bold)).foregroundStyle(.black).frame(width:21,height:21).background(b.enabled ? colors[i%10]:.gray,in:Circle())}.buttonStyle(.plain)
                .overlay(Circle().stroke(.white,lineWidth:selection==b.id ? 1.5:0).padding(-3).allowsHitTesting(false))
                .accessibilityLabel("Select filter \(i+1)")
                .accessibilityAddTraits(selection==b.id ? .isSelected : [])
            Button {m.solo(solo==b.id ? nil:b.id)} label:{
                Text("S").font(.system(size:11,weight:.bold)).frame(width:19,height:19)
                    .foregroundStyle(solo==b.id ? Color.black:Color.secondary)
                    .background(solo==b.id ? Color.orange:Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:4))
            }.buttonStyle(.plain).disabled(!b.enabled).help("Solo filter \(i+1)").accessibilityLabel("Solo filter \(i+1)").accessibilityValue(solo==b.id ? "On":"Off")
            Toggle("Enable filter \(i+1)",isOn:band.enabled).labelsHidden().toggleStyle(.checkbox)
            Picker("Filter \(i+1) type",selection:band.kind){ForEach(0..<4){Text(kinds[$0]).tag($0)}}.labelsHidden().frame(width:125)
            NumberBox(value:band.hz,limits:10...max(10,ceiling),step:1,label:"Filter \(i+1) frequency in Hz",defaultValue:1000,owner:m)
            NumberBox(value:band.gain,limits:-24...24,step:0.1,label:"Filter \(i+1) gain in dB",owner:m).disabled(b.kind==1).opacity(b.kind==1 ? 0.3:1)
            NumberBox(value:width,limits:octaves ? 0.05...5:0.1...30,step:0.01,label:"Filter \(i+1) " + (octaves ? "width in octaves":"Q factor"),defaultValue:octaves ? 2*asinh(0.5/1.414)/log(2):1.414,owner:m)
            Picker("Filter \(i+1) channel",selection:band.channel){ForEach(0..<3){Text(channels[$0]).tag($0)}}.labelsHidden().frame(width:102)
            Button{m.profile.bands.removeAll{$0.id==b.id}}label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).foregroundStyle(.secondary).help("Remove band").accessibilityLabel("Remove filter \(i+1)")
        }.padding(.horizontal,14).frame(height:39).background(selection==b.id ? mint.opacity(0.09):Color.clear)
    }
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:15){
                Text("Band   S   On").frame(width:88)
                Text("Filter").frame(width:125,alignment:.leading)
                Text("Frequency · Hz").frame(maxWidth:.infinity)
                Text("Gain · dB").frame(maxWidth:.infinity)
                Button(octaves ? "Octaves ⇄":"Q factor ⇄"){m.octaves.toggle()}.buttonStyle(.plain).frame(maxWidth:.infinity)
                Text("Channel").frame(width:102)
                Spacer().frame(width:14)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).padding(.horizontal,14).frame(height:34)
            Divider()
            LazyVStack(spacing:0){
                ForEach(Array(bands.enumerated()),id:\.element.id){i,b in
                    row(i,Binding(get:{m.profile.bands.first{$0.id==b.id} ?? b},set:{new in
                        if let j=m.profile.bands.firstIndex(where:{$0.id==new.id}){m.profile.bands[j]=new;m.selected=new.id}
                    })).id(b.id)
                    Divider()
                }
            }
        }.background(panel,in:RoundedRectangle(cornerRadius:12)).clipShape(RoundedRectangle(cornerRadius:12))
    }
}

// Only expand native controls when the values they display have changed.
private struct SectionView<Key:Equatable,Content:View>:View,Equatable {
    let key:Key
    @ViewBuilder let content:()->Content
    static func ==(a:Self,b:Self)->Bool {a.key==b.key}
    var body:some View {content()}
}
private struct CorrectionKey:Equatable {
    let draft:Correction
    let pending:Bool
    let editing:Bool
}
private struct HeaderKey:Equatable {
    let name:String
    let saved:[Profile]
    let dirty:Bool
    let pending:Bool
    let live:Bool
    let usingB:Bool
    let hasOther:Bool
    let confirmCopy:Bool
    let bypassed:Bool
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

// Resize only the fill layer. A SwiftUI ProgressView schedules layout work
// across the hosting window even when its value is observed locally.
private struct MatchLabel:NSViewRepresentable {
    let peak:PeakMeter
    final class Label:NSTextField {var observer:AnyCancellable?}
    func makeNSView(context:Context)->Label {
        let field=Label(labelWithString:"")
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        field.textColor = .systemOrange
        field.toolTip="IEC fixed keeps a constant offset. Adaptive LUFS follows the music and holds during quiet passages. Choose in Audio → Bypass matching."
        field.observer=peak.$matchText.sink { [weak field] in field?.stringValue=$0 }
        return field
    }
    func updateNSView(_ field:Label,context:Context){}
}

private struct OutputMeter:NSViewRepresentable {
    let peak:PeakMeter
    final class Bar:NSView {
        let fill=CALayer()
        var subscription:AnyCancellable?
        func displayPeak(_ percent:Int){
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.frame=CGRect(x:0,y:0,width:percent,height:4)
            fill.backgroundColor=(percent==100 ? NSColor.systemRed:NSColor(mint)).cgColor
            CATransaction.commit()
            setAccessibilityValue(percent)
        }
    }
    func makeNSView(context:Context)->Bar {
        let bar=Bar(frame:CGRect(x:0,y:0,width:100,height:4))
        bar.wantsLayer=true
        bar.layer?.backgroundColor=NSColor.white.withAlphaComponent(0.16).cgColor
        bar.layer?.cornerRadius=2
        bar.layer?.masksToBounds=true
        bar.layer?.addSublayer(bar.fill)
        bar.setAccessibilityElement(true)
        bar.setAccessibilityRole(.progressIndicator)
        bar.setAccessibilityLabel("Output peak")
        bar.setAccessibilityMinValue(0)
        bar.setAccessibilityMaxValue(100)
        bar.subscription=peak.$percent.sink { [weak bar] in bar?.displayPeak($0) }
        return bar
    }
    func updateNSView(_ bar:Bar,context:Context){}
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

// The popover lives in a separate window. Let AppKit track the pointer directly
// while the graph and numeric controls catch up at most once per frame.
struct PersonalGainSlider:NSViewRepresentable {
    @Binding var gain:Double
    let label:String
    let editing:(Bool)->Void
    var owner:Model?

    final class Control:NSSlider {
        weak var owner:Model?
        func abort(){timer?.invalidate();timer=nil;dragging=false}
        var write:((Double)->Void)?
        var edit:((Bool)->Void)?
        private(set) var dragging=false
        private var timer:Timer?
        @objc func changed(){
            // Keyboard and accessibility adjustments have no mouse-up event.
            guard dragging else {write?(doubleValue);return}
            guard timer==nil else {return}
            let clock=Timer(timeInterval:1.0/60,target:self,selector:#selector(publish),userInfo:nil,repeats:false)
            timer=clock
            RunLoop.main.add(clock,forMode:.common)
        }
        @objc private func publish(){
            timer?.invalidate()
            timer=nil
            write?(doubleValue)
        }
        private var grabOffset:CGFloat=0
        override func mouseDown(with event:NSEvent){
            guard isEnabled, let cell=cell as? NSSliderCell else {return}
            window?.makeFirstResponder(self)
            if event.clickCount==2 {
                doubleValue=0
                write?(0)
                return
            }
            let x=convert(event.locationInWindow,from:nil).x
            let knob=cell.knobRect(flipped:isFlipped)
            let onKnob=(knob.minX...knob.maxX).contains(x)
            let travel=max(1,bounds.width-knob.width)
            let center=bounds.minX+knob.width/2+travel*(doubleValue-minValue)/(maxValue-minValue)
            grabOffset=onKnob ? x-center : 0
            dragging=true
            owner?.sliderInUse=self
            edit?(true)
            if !onKnob {mouseDragged(with:event)}
        }
        override func mouseDragged(with event:NSEvent){
            guard dragging, let cell=cell as? NSSliderCell else {return}
            let knob=cell.knobRect(flipped:isFlipped)
            let x=convert(event.locationInWindow,from:nil).x-grabOffset
            let fraction=(x-bounds.minX-knob.width/2)/max(1,bounds.width-knob.width)
            let value=minValue+min(1,max(0,fraction))*(maxValue-minValue)
            if doubleValue != value {
                doubleValue=value
                changed()
            }
        }
        override func mouseUp(with event:NSEvent){
            mouseDragged(with:event)
            finish()
        }
        override func viewWillMove(toWindow next:NSWindow?){
            if next==nil {finish()}
            super.viewWillMove(toWindow:next)
        }
        func finish(){
            guard dragging else {return}
            if timer != nil {publish()}
            dragging=false
            owner?.sliderInUse=nil
            edit?(false)
        }
    }
    func makeNSView(context:Context)->Control {
        let slider=Control()
        slider.minValue = -9
        slider.maxValue=9
        slider.isContinuous=true
        slider.numberOfTickMarks=0
        slider.trackFillColor=NSColor(mint)
        slider.target=slider
        slider.action=#selector(Control.changed)
        slider.setAccessibilityLabel(label)
        return slider
    }
    func updateNSView(_ slider:Control,context:Context){
        slider.isEnabled=context.environment.isEnabled
        slider.setAccessibilityLabel(label)
        // AppKit exposes the slider cell as the AXSlider child of NSSlider.
        slider.cell?.setAccessibilityLabel(label)
        slider.cell?.setAccessibilityValueDescription(String(format:"%+.2f dB",gain))
        slider.owner=owner
        slider.write={gain=$0}
        slider.edit=editing
        // Never feed the rounded model value back into an active mouse drag.
        if !slider.dragging && slider.doubleValue != gain {slider.doubleValue=gain}
    }
    static func dismantleNSView(_ slider:Control,coordinator:()){
        slider.finish()
        slider.write=nil
        slider.edit=nil
    }
}

private struct PanelToggle:View {
    let title:String
    @Binding var open:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        Button {
            withAnimation(reduceMotion ? nil:.easeInOut(duration:0.18)){open.toggle()}
        } label:{
            HStack(spacing:8){
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(mint)
                    .rotationEffect(.degrees(open ? 90:0)).frame(width:12)
                Text(title).font(.headline)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(open ? "Expanded":"Collapsed")
        .help((open ? "Collapse ":"Expand ")+title)
    }
}

// Five-band settings stay with the profile. Switching layouts recalls each
// layout's last tuning without ever stacking the two sets of filters.
struct PersonalPanel:View {
    @ObservedObject var m:Model
    let names=["Sub-bass","Bass","Mid","Presence","Air"]
    var tone:Tone {m.profile.toneSettings}
    func binding(_ index:Int,_ key:WritableKeyPath<Band,Double>,_ scale:Double)->Binding<Double>{
        Binding(get:{tone.personalBands[index][keyPath:key]},set:{value in
            guard value.isFinite, m.soloID == nil else {return}
            var next=tone
            var bands=next.personalBands
            bands[index][keyPath:key]=(value*scale).rounded()/scale
            next.personal=bands
            next.usePersonal=true
            next.bypass=false
            if m.selectedTone != index {m.selectedTone=index}
            if next != tone {m.profile.toneSettings=next}
            if !m.samples.isEmpty && !m.showPrediction {m.showPrediction=true}
        })
    }
    func slider(_ gain:Binding<Double>,_ label:String)->some View {
        PersonalGainSlider(gain:gain,label:label+" gain",editing:m.toneEditing,owner:m)
            .frame(maxWidth:.infinity).frame(height:22)
            .overlay(alignment:.bottom){
                Rectangle().fill(.white.opacity(0.42)).frame(width:1,height:5).allowsHitTesting(false)
            }.help("Double-click to reset "+label+" to 0 dB")
    }
    func hover(_ i:Int,_ inside:Bool){
        if inside {
            m.hoveredTone=i
            if m.inspecting != nil {m.previewInspect(i)}
        }
        else if m.hoveredTone==i {m.hoveredTone=nil}
    }
    func toneLabel(_ index:Int)->some View {
        Button {
            NSApp.keyWindow?.makeFirstResponder(nil)
            m.selectedTone=index
        } label:{
            HStack(spacing:4){
                if m.toneCurvesActive {
                    Circle().fill(toneColors[index]).frame(width:8,height:8)
                }
                Text(m.toneName(index)).strikethrough(tone.muted(index)).underline(m.selectedTone==index)
            }
        }.buttonStyle(.plain)
        .accessibilityLabel(m.toneName(index))
        .accessibilityValue(tone.muted(index) ? "Disabled" : String(format:"%+.2f dB",m.toneBand(index)?.gain ?? 0))
        .accessibilityAddTraits(m.selectedTone==index ? .isSelected : [])

        .foregroundStyle(m.hoveredTone==index ? Color.cyan:m.selectedTone==index ? mint:.primary)
        .help("Select this band or hover and hold I to inspect its frequency range.")
    }
    var layoutPicker:some View {
        Picker("Layout",selection:Binding(get:{tone.usePersonal},set:{enabled in
            var next=tone
            if enabled && next.personal == nil {next.personal=next.personalBands}
            next.usePersonal=enabled
            m.hoveredTone=nil
            m.profile.toneSettings=next
        })){
            Text("Simple").tag(false)
            Text("Five bands").tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width:196)
    }
    var editor:some View {
        let bands=tone.personalBands
        return Grid(horizontalSpacing:16,verticalSpacing:2){
            GridRow {
                Text("Band");Text("Shape");Text("Hz");Text("Gain");Text("dB");Text("Q")
            }.font(.callout).foregroundStyle(.secondary)
            ForEach(0..<5,id:\.self){i in
                let band=bands[i]
                GridRow {
                    toneLabel(i).font(.headline).gridColumnAlignment(.leading)
                    Text(i==0 ? "Low shelf":i==4 ? "High shelf":"Bell").foregroundStyle(.secondary)
                    SectionView(key:band.hz){
                        NumberBox(value:binding(i,\.hz,10),limits:20...20000,step:1,label:names[i]+" Hz",defaultValue:Tone().personalBands[i].hz,owner:m).frame(width:98)
                    }.equatable()
                    slider(binding(i,\.gain,10),names[i])
                    SectionView(key:band.gain){
                        NumberBox(value:binding(i,\.gain,100),limits:-9...9,step:0.1,label:names[i]+" gain in dB",owner:m).frame(width:80)
                    }.equatable()
                    SectionView(key:band.q){
                        NumberBox(value:binding(i,\.q,1000),limits:0.1...10,step:0.01,label:names[i]+" Q factor",defaultValue:Tone().personalBands[i].q,owner:m).frame(width:86)
                    }.equatable()
                }.contentShape(Rectangle()).onHover{hover(i,$0)}
            }
        }
    }
    func toneControl(_ title:String,_ frequency:String?,_ key:WritableKeyPath<Tone,Double>)->some View {
        let gain=Binding<Double>(get:{m.profile.toneSettings[keyPath:key]},set:{value in
            var tone=m.profile.toneSettings
            let index=key == \.bass ? 0:key == \.mid ? 2:4
            if m.selectedTone != index {m.selectedTone=index}
            tone[keyPath:key]=(value*100).rounded()/100
            tone.bypass=false
            guard tone != m.profile.toneSettings else {return}
            m.profile.toneSettings=tone
            if !m.showPrediction {m.showPrediction = !m.samples.isEmpty}
        })
        return VStack(spacing:4){
            HStack(spacing:5){
                toneLabel(key == \.bass ? 0:key == \.mid ? 2:4).font(.headline)
                Spacer()
                if let frequency {
                    Text(frequency).foregroundStyle(.secondary)
                } else {
                    NumberBox(value:Binding(get:{m.profile.toneSettings.midHz},set:{hz in
                        var tone=m.profile.toneSettings
                        m.selectedTone=2
                        tone.midHz=hz.rounded()
                        tone.bypass=false
                        m.profile.toneSettings=tone
                        m.showPrediction = !m.samples.isEmpty
                    }),limits:200...4000,step:10,label:"Mid frequency in Hz",defaultValue:1000,owner:m)
                    .frame(width:78)
                    .help("Midrange center frequency, 200 to 4000 Hz. Double-click for 1000 Hz. Shift-Option-scroll for fine steps.")
                    Text("Hz").foregroundStyle(.secondary)
                }
            }.frame(height:25)
            HStack(spacing:6){
                slider(Binding(get:{gain.wrappedValue},set:{gain.wrappedValue=($0*10).rounded()/10}),title)
                NumberBox(value:gain,limits:-9...9,step:0.1,label:title+" gain in dB",owner:m).frame(width:75)
                Text("dB").foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity)
    }
    var compact:some View {
        HStack(spacing:14){
            if tone.usePersonal {
                let bands=tone.personalBands
                ForEach(0..<5,id:\.self){i in
                    let band=bands[i]
                    VStack(spacing:2){
                        HStack{
                            toneLabel(i).font(.callout.bold())
                            Spacer()
                            Text(String(format:"%+.1f",band.gain)).monospacedDigit().foregroundStyle(mint)
                        }
                        slider(binding(i,\.gain,10),names[i])
                    }.contentShape(Rectangle()).onHover{hover(i,$0)}
                }
            } else {
                toneControl("Bass","120 Hz",\.bass).onHover{hover(0,$0)}
                Divider().frame(height:44)
                toneControl("Mid",nil,\.mid).onHover{hover(2,$0)}
                Divider().frame(height:44)
                toneControl("Treble","4 kHz",\.treble).onHover{hover(4,$0)}
            }
        }
    }
    var body:some View {
        VStack(spacing:8){
            HStack(spacing:12){
                PanelToggle(title:"Personal EQ",open:$m.editingPersonal)
                if m.editingPersonal {layoutPicker}
                else {Text(tone.usePersonal ? "Five bands":"Simple").foregroundStyle(.secondary)}
                Spacer()
                let active=m.profile.headphoneMix.enabled || (!tone.bypass && (tone.shape.tilt != 0 || tone.shape.contrast != 0))
                Button {m.openToneShape()} label:{
                    Label("Tone & mix",systemImage:"slider.horizontal.3")
                        .foregroundStyle(active ? mint:Color.primary)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("Tone and mix")
                .help("Tilt, pivot, contrast and headphone crossfeed")
                .accessibilityValue(active ? "Active":"Neutral")
                .popover(isPresented:$m.showingToneShape){AdvancedControls(m:m, session:m.toneSession)}
                Toggle("Edit curves",isOn:Binding(get:{m.editToneCurves},set:{if $0 {m.listenGraph=true};m.editToneCurves=$0})).toggleStyle(.button)
                    .disabled(tone.bypass && !m.editToneCurves)
                    .help("Drag a letter on the graph to adjust Personal EQ. Double-click resets gain. Shift locks frequency. Option adjusts Q in Five bands. Option-scroll fields, adding Shift for fine steps.")
                if m.live && !m.bypassed && !tone.bypass && m.soloID==nil && !m.editingPersonal && !m.compactListen {
                    Label("Hold I to inspect",systemImage:"ear").font(.callout)
                        .foregroundStyle(m.inspectingTone != nil ? mint:Color.secondary)
                        .help("Hover a band or click its name. Hold I and move between bands to compare.")
                }
                Button(tone.bypass ? "Enable tone":"Bypass tone"){
                    m.profile.toneSettings.bypass.toggle()
                    m.showPrediction = !m.samples.isEmpty
                }.disabled(m.profile.tone==nil)
                Button {
                    var next=tone
                    for i in 0..<5 where next.muted(i) {next.toggleMute(i)}
                    if next.usePersonal {next.personal=Tone().personalBands}
                    else {next.bass=0;next.mid=0;next.midHz=1000;next.treble=0}
                    next.bypass=false
                    next.shape=ToneShape()
                    m.profile.toneSettings=next
                } label:{Label("Reset",systemImage:"arrow.counterclockwise")}
                .labelStyle(.iconOnly).help("Reset current tone layout")
            }
            if m.editingPersonal && tone.usePersonal {editor.transition(.opacity)}
            else {compact.transition(.opacity)}
        }.padding(.horizontal,14).padding(.vertical,8)
        .background(panel,in:RoundedRectangle(cornerRadius:12))
        .onDisappear {m.hoveredTone=nil}
        .onChange(of:m.editingPersonal){m.hoveredTone=nil}
    }
}

struct Editor:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var m:Model
    private var controls:some View {
        ScrollViewReader{proxy in
            ScrollView{
                VStack(spacing:10){
                    if m.compactListen {
                        HStack {
                            Label(Headphones.item(m.profile.headphoneID)?.model ?? "Sennheiser HD 660S2",systemImage:"headphones")
                                .font(.headline).lineLimit(1)
                            Spacer()
                            Text(m.slotName + " · " + m.profile.name).lineLimit(1).foregroundStyle(.secondary)
                        }.padding(.horizontal,14)
                    }
                    PersonalPanel(m:m).disabled(m.soloID != nil).id("personal")
                    if m.compactListen && !m.favorites.isEmpty {
                        HStack {
                            Label("Pinned",systemImage:"star.fill")
                            ForEach(m.favorites.sorted().prefix(3),id:\.self) { id in
                                if let item=Headphones.item(id) {
                                    Button(item.model) {m.library=LibrarySearch(selected:id)}.lineLimit(1)
                                        .help(item.profile.name)
                                }
                            }
                            Spacer()
                        }.padding(.horizontal,14)
                    }
                    if m.workspace == .expert {
                    VStack(spacing:8){
                        HStack{
                            PanelToggle(title:"Parametric EQ",open:$m.parametricOpen)
                            Text(m.profile.bands.count==1 ? "1 band":"\(m.profile.bands.count) bands").foregroundStyle(.secondary)
                            Spacer()
                            if m.parametricOpen {
                                Label("Hold I to inspect",systemImage:"ear")
                                    .foregroundStyle(m.inspecting != nil ? mint:Color.secondary)
                                    .help("Select a band number and hold I with Live EQ on. Release to return to full-range playback.")
                                Button("Zero gains"){
                                    var p=m.profile
                                    for i in p.bands.indices {
                                        p.bands[i].gain=0
                                        if p.bands[i].kind==1 {p.bands[i].enabled=false}
                                    }
                                    m.profile=p
                                }
                                Button{m.add()}label:{Label("Add band",systemImage:"plus")}.disabled(m.profile.bands.count>=32)
                            }
                        }.padding(.horizontal,14).frame(height:26)
                        if m.parametricOpen {
                            BandTable(m:m,bands:m.profile.bands,selection:m.selected,octaves:m.octaves,solo:m.soloID,ceiling:m.maxHz)
                                .equatable().transition(.opacity)
                        }
                    }.padding(.vertical,5).background(panel,in:RoundedRectangle(cornerRadius:12))
                    .id("parametric")
                    }
                }
            }.onChange(of:m.selected){_,id in
                if m.parametricOpen,let id {proxy.scrollTo(id)}
            }.onChange(of:m.parametricOpen){_,open in
                proxy.scrollTo(open ? "parametric":"personal",anchor:.top)
            }.onChange(of:m.editingPersonal){_,open in
                proxy.scrollTo("personal",anchor:.top)
            }
        }
    }
    var header:some View {
        HStack(spacing:8){
            ContourMark().frame(width:36,height:36)
            Text("Contour").font(.system(size:23,weight:.semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength:0)
            HStack(spacing:5) {
                Picker("Comparison",selection:Binding(get:{m.usingB},set:{if $0 != m.usingB {m.switchSlot()}})){
                    Text("A").tag(false)
                    Text("B").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:82)
                    .help("Switch tunings (⌘⇧X). B starts as a copy of A. Switching returns to filtered audio.")
                Button {
                    if m.other == nil {m.copyToOther()} else {m.confirmCopy=true}
                } label: {Image(systemName:m.usingB ? "arrow.left.to.line":"arrow.right.to.line")}
                .accessibilityLabel("Copy "+m.slotName+" to "+m.otherName)
                .help("Copy "+m.slotName+" to "+m.otherName)
                .confirmationDialog("Replace tuning "+m.otherName+" with "+m.slotName+"?",isPresented:$m.confirmCopy,titleVisibility:.visible){
                    Button("Replace "+m.otherName,role:.destructive){m.copyToOther()}
                    Button("Cancel",role:.cancel){}
                }
            }
            Menu{
                Button("Headphone presets…"){m.openLibrary()}
                Divider()
                ForEach(m.presets,id:\.name){p in
                    Button(p.name){m.choose(p)}
                }
                Divider()
                OutputMenu(m:m)
                FileActions(m:m)
                if !m.saved.isEmpty {
                    Menu("Delete preset"){ForEach(m.saved,id:\.name){p in Button(p.name){m.saved.removeAll{$0.name==p.name}}}}
                }
            } label:{Text(m.profile.name+(m.dirty ? "  •":"")).lineLimit(1)}.frame(minWidth:148,idealWidth:207,maxWidth:230)
            Button("Save As…"){m.name="";m.naming=true}
                .disabled(m.hasFit && m.pending)
                .help(m.hasFit && m.pending ? "Apply your new correction settings before saving." : "Save this tuning and its correction settings.")
            Divider().frame(height:22)
            Button(m.bypassed ? "Return to "+m.slotName : "Matched bypass"){m.toggleBypass()}
                .foregroundStyle(m.bypassed ? Color.orange:Color.primary).fixedSize()
                .help("Compare with unfiltered audio. Adaptive LUFS estimates perceived loudness. Choose a method in Audio → Bypass matching.")
            Toggle("Live EQ",isOn:Binding(get:{m.live},set:{_ in m.toggle()})).toggleStyle(.switch).tint(mint).fixedSize()
        }
    }
    var correctionPanel:some View {
        HStack(spacing:7) {
            Text("Auto Flat").font(.headline)
            Picker("Target",selection:$m.draft.target){
                ForEach(TargetCurve.allCases,id:\.self){t in Text(t == .harman && m.draft.calibration != nil ? "Fixture":t.rawValue).tag(t)}
            }.labelsHidden().frame(width:120).disabled(m.draft.calibration?.imported != nil)
            if m.draft.target == .custom {
                Button {if m.draft.calibration != nil {m.openCalibration(.design)} else {m.editingTarget=true}} label:{Image(systemName:"pencil")}
                    .help("Edit custom target")
                    .popover(isPresented:$m.editingTarget) {
                        VStack(alignment:.leading,spacing:10){
                            Text("Custom target").font(.headline)
                            ForEach(0..<5){i in
                                HStack{
                                    Text("\(Int(Correction.anchors[i])) Hz").frame(width:80,alignment:.leading)
                                    NumberBox(value:$m.draft.custom[i],limits:-15...15,step:0.5,label:"Target gain in dB",owner:m).frame(width:95)
                                    Text("dB")
                                }
                            }
                            Button("Done"){m.editingTarget=false}
                        }.padding()
                    }
            }
            Divider().frame(height:16).padding(.horizontal,4)
            Text("Strength")
            Slider(value:Binding(get:{m.draft.strength},set:{if m.draft.strength != $0.rounded() {m.draft.strength=$0.rounded()}}),in:0...100,onEditingChanged:{ active in if active {m.beginEdit("Strength")} else {m.finishEdit()} }).accessibilityLabel("Correction strength")
            Text("\(Int(m.draft.strength.rounded()))%").monospacedDigit().frame(width:37)
            Divider().frame(height:20)
            Button {
                if m.draft.calibration != nil {m.openCalibration(.fit)} else {m.openAdvanced()}
            } label:{Label("Advanced",systemImage:"slider.horizontal.3")}
                .fixedSize().help("Mode: "+(m.draft.options.preset?.rawValue ?? "Custom")+" · "+m.draft.limitsText)
                .accessibilityLabel("Advanced Auto Flat")
            Button {m.applyCorrection()} label:{
                Text("Refit").fontWeight(.semibold)
                    .frame(width:60,height:26)
                    .foregroundStyle(m.pending ? Color.black:Color.primary)
                    .background(m.pending ? mint:Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
            }
                .help("Replace the numbered filters, retain personal tone and enable automatic preamp.")
                .buttonStyle(.plain)
        }.font(.callout).padding(.horizontal,16).frame(height:38)
    }
    private var graph:some View {
        VStack(spacing:6){
            if m.workspace != .listen { GraphHeader(m:m) }
            if m.workspace != .listen || m.expanded { PlotTools(m:m) }
            HStack(spacing:0){
                Plot(m:m).equatable()
                    .overlay(alignment:.top) {
                        if let band=m.inspecting {
                            Label((m.inspectingTone.map(m.toneName) ?? "Inspecting")+String(format:" · %.1f Hz · Q %.3g",band.hz,band.q),systemImage:"ear.fill")
                                .font(.callout.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(.black).padding(.horizontal,12).padding(.vertical,5)
                                .background(mint,in:Capsule()).padding(.top,6).allowsHitTesting(false)
                        }
                    }
                if m.showLevels {
                    let gr=m.limiterEnabled && m.meterGR
                    Divider().padding(.vertical,10).padding(.trailing,4)
                    StereoMeterView(live:m.live,pre:m.meterPre,reduction:gr)
                        .frame(width:gr ? 111:84).padding(.trailing,12)
                }
            }
            if m.toneCurvesActive {CurveBar(m:m)}
            if m.hasFit && !m.expanded && m.workspace != .listen {
                SectionView(key:CorrectionKey(draft:m.draft,pending:m.pending,editing:m.editingTarget)){correctionPanel}.equatable()
            }
        }.padding(.vertical,10).background(panel,in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View{
        ZStack {
            if m.listening {ListeningPanel(m:m)}
            else {editorContent}
        }
        .frame(minWidth:845,minHeight:m.studio && !m.listening ? (m.studioPage == .personal ? 380:695):m.compactListen ? 380:695)
        .background(Color(white:0.068)).preferredColorScheme(m.studio && !m.studioDark ? .light:.dark).tint(m.studio ? StudioPalette(dark:m.studioDark).accent:mint)
        .onDisappear {m.cancelBlind();m.showListening=false}
        .sheet(isPresented:$m.showPath){
            if m.studio {StudioInspector(m:m)}
            else {SignalPath(m:m,meter:m.peakMeter)}
        }
    }
    private var editorContent:some View {
        Group {
            if m.studio {StudioEditor(m:m)}
            else {classic}
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willExitFullScreenNotification)){_ in
            m.expanded=false;m.enteredFullScreen=false
        }
        .transaction { if reduceMotion { $0.animation=nil; $0.disablesAnimations=true } }
        .background(InspectKeys(model:m).frame(width:0,height:0))
        .onDisappear {m.endInspect();m.cancelEdit();m.endAudition()}
        .onChange(of:m.workspace) { _,_ in
            if m.compactListen && m.editToneCurves {m.listenGraph=true}
        }
        .sheet(isPresented:$m.showGuide){GettingStarted(m:m).studioSheet(m)}
        .alert("Contour",isPresented:Binding(get:{!m.message.isEmpty},set:{_ in m.message=""})){Button("OK"){} }message:{Text(m.message)}
        .sheet(isPresented:$m.showHistory){HistoryPanel(m:m).studioSheet(m)}
        .sheet(item:$m.toneDialog){ToneEditor(m:m,dialog:$0)}
        .sheet(item:$m.library,onDismiss:{m.endAudition()}){browser in
            LibraryBrowser(search:browser,m:m)
        }
        .sheet(isPresented:$m.calibrating){
            CalibrationEditor(model:m,start:m.calibrationPage)
        }
        .sheet(isPresented:$m.editingFit){
            AdvancedFitEditor(edit:m.fitDraft,strength:m.draft.strength,rate:m.rate,cancel:{m.editingFit=false},apply:m.applyAdvanced)
        }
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
    private var classic:some View {
        VStack(spacing:9){
            if let failure=m.failure {
                HStack {
                    Text(failure.summary).font(.callout).foregroundStyle(.orange)
                    Spacer()
                    Button("Restart Audio"){m.restartAudio(failure.id)}
                    Button("Keep Audio Off"){if m.failure?.id==failure.id {m.stopLive()}}
                }
            }
            ForEach([m.libraryStore,m.assignmentStore],id:\.key){ store in
                if let notice=store.notice {
                    HStack {
                        Text(notice).font(.callout).foregroundStyle(.orange)
                        Spacer()
                        Button("Preset Recovery…"){store.exportOriginal()}
                    }
                }
            }
            SectionView(key:HeaderKey(name:m.profile.name,saved:m.saved,dirty:m.dirty,pending:m.hasFit && m.pending,live:m.live,usingB:m.usingB,hasOther:m.other != nil,confirmCopy:m.confirmCopy,bypassed:m.bypassed)){header}.equatable()
            WorkspaceBar(m:m)
            GeometryReader{area in
                // Reserve the same graph space for every disclosure state.
                let height=max(m.hasFit ? 324.0:282.0,min(area.size.height-288,area.size.height*0.62))
                VStack(spacing:8){
                    if m.compactListen {
                        HStack(alignment:.top,spacing:12) {
                            controls
                            if m.showLevels {
                                StereoMeterView(live:m.live,pre:m.meterPre,reduction:m.limiterEnabled && m.meterGR)
                                    .frame(width:110,height:240)
                            }
                        }
                    } else {
                        graph.frame(height:m.expanded ? area.size.height:height)
                        if !m.expanded {controls}
                    }
                }
            }
            HStack{
                Image(systemName:"headphones")
                Text(m.device).lineLimit(1).truncationMode(.middle)
                Text(String(format:"  %.1f kHz",m.rate/1000)).foregroundStyle(.secondary)
                Divider().frame(height:16)
                Toggle("Match A/B",isOn:$m.matchAB).toggleStyle(.checkbox)
                    .help(m.comparisonHelp).disabled(m.soloID != nil)
                if m.matchAB && !m.bypassed {
                    if m.soloID != nil {Text("Paused").foregroundStyle(.secondary)}
                    else if m.other == nil {Text("Select "+m.otherName).foregroundStyle(.secondary)}
                    else {
                        Text(m.slotName+String(format:" %.2f dB",m.comparisonDB))
                            .monospacedDigit().foregroundStyle(mint).fixedSize()
                            .help("Playback offset for this slot, applied after its preamp.")
                    }
                }
                Spacer()
                if m.bypassed && m.live {
                    MatchLabel(peak:m.peakMeter).frame(width:178,height:18)
                } else if m.bypassed {
                    Text("Bypass ready").foregroundStyle(.orange)
                } else if m.excess>0.05 {
                    Text(String(format:"Clipping risk · try %.1f dB preamp",m.recommendedTrim)).foregroundStyle(.orange)
                }
                Button {m.showingProtection=true} label:{
                    Label(m.limiterEnabled ? (m.truePeak ? "True Peak 8×":"Limiter on"):"Protection",systemImage:m.limiterEnabled ? "shield.fill":"shield")
                        .foregroundStyle(m.limiterEnabled ? mint:Color.primary)
                }.help("Auto preamp headroom, peak limiter and clipping statistics")
                    .popover(isPresented:$m.showingProtection){OutputProtection(m:m,meter:m.peakMeter)}
                if m.live {OutputMeter(peak:m.peakMeter).frame(width:100,height:4)}
                Text(m.live ? (m.bypassed ? "Unfiltered":"Processing"):m.device.contains("eqMac") ? "Quit eqMac to use Live EQ":"EQ off").foregroundStyle(m.live ? mint:.secondary)
            }.font(.callout)
        }.padding(.horizontal,20).padding(.vertical,12).frame(minWidth:845,idealWidth:930,minHeight:m.compactListen ? 380:695,idealHeight:m.compactListen ? 410:890,maxHeight:m.compactListen ? 440:.infinity)
        .background(Color(white:0.068)).preferredColorScheme(.dark).tint(mint)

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
    var body:some Scene{Window("Contour",id:"editor"){Editor(m:model)}.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).defaultSize(width:930,height:!model.studio && model.compactListen ? 410:870)
        .commands {UtilityCommands(m:model)}
        Window("Audio Analyzer",id:"analyzer"){AnalyzerWindow(m:model)}
            .defaultSize(width:560,height:430).windowResizability(.contentMinSize)
        Window("Devices",id:"devices"){if !model.listening {DevicesView(m:model)} else {Text("Blind ABX in progress")}}.defaultSize(width:770,height:570)
        Window("Keyboard Shortcuts",id:"shortcuts"){if model.listening {Text("Listening Lab").padding()} else {ShortcutGuide(studio:model.studio,dark:model.studioDark)}}.windowResizability(.contentSize)
        MenuBarExtra("Contour",systemImage:"slider.horizontal.3"){
            StatusControls(m:model)
        }
    }
}
