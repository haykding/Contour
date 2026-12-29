import SwiftUI

struct MeasurementInfo:Decodable {
    let rig,form,family,fingerprint:String
    var specific:Bool {rig != "711" && rig != "unknown"}
}
struct CalibrationCatalog:Decodable {
    let entries:[String:MeasurementInfo]
    let targets:[String:[Double]]
    static let starter="oratory1990/over-ear/Sennheiser HD 660S2"
    static let shared:CalibrationCatalog = {
        guard let url=Bundle.main.url(forResource:"Calibration",withExtension:"json"),
              let data=try? Data(contentsOf:url),
              let db=try? JSONDecoder().decode(Self.self,from:data),
              db.targets.values.allSatisfy({$0.count==HDMeasurement.samples.count}) else {
            return CalibrationCatalog(entries:[:],targets:[:])
        }
        return db
    }()
    static let rigs=Set(shared.entries.values.filter{$0.specific}.map{$0.rig}).sorted()
    static let groups=Dictionary(grouping:Headphones.entries.filter{$0.offset != nil},by: \.model)
    func target(_ id:String?)->[Double]? {
        guard let meta=entries[id ?? Self.starter] else {return nil}
        return targets[meta.family]
    }
}

struct Anchor:Codable,Equatable {
    var hz,db:Double
    static func curve(_ points:[Anchor],_ hz:Double)->Double {
        guard let last=points.last else {return 0}
        guard let i=points.firstIndex(where:{$0.hz>=hz}) else {return last.db}
        if i==0 {return points[0].db}
        let a=points[i-1],b=points[i]
        return a.db+(b.db-a.db)*log(hz/a.hz)/log(b.hz/a.hz)
    }
}

struct RegionLimits:Codable,Equatable {
    static let edges=[20.0,60,250,2000,6000,20001]
    static let names=["20–60","60–250","250–2k","2–6k","6–20k"]
    var tolerance=0.0
    var noBoost=false
    static func index(_ hz:Double)->Int {
        min(names.count-1,max(0,(edges.firstIndex{$0>hz} ?? edges.count)-1))
    }
}

struct Calibration:Codable,Equatable {
    var imported:ImportedMeasurement?
    var preserveBass:Bool?
    var regions:[RegionLimits]?
    var rules:[RegionLimits] {
        get {regions?.count==RegionLimits.names.count ? regions! : Array(repeating:RegionLimits(),count:RegionLimits.names.count)}
        set {regions=newValue.allSatisfy{$0==RegionLimits()} ? nil:newValue}
    }
    var adaptive=true
    var protect=true
    var reliability=true
    var smart=true
    var budget=20
    var consensus=[String]()
    var points=[Anchor]()
}

struct SourceCurve:Identifiable {
    let entry:HeadphoneEntry
    let info:MeasurementInfo
    var id:String {entry.id}
    let raw:[Double]
    let reference:[Double]
    static func load(_ id:String?)->[SourceCurve] {
        let key=id ?? CalibrationCatalog.starter, db=CalibrationCatalog.shared
        guard let item=Headphones.item(key) else {return []}
        let group=CalibrationCatalog.groups[item.model] ?? []
        return ([item]+group.filter{$0.id != key}).compactMap { e in
            guard let info=db.entries[e.id],let ref=db.target(e.id) else {return nil}
            let raw=Headphones.samples(e.id).map{$0.1}
            guard raw.count==ref.count,!raw.isEmpty else {return nil}
            return SourceCurve(entry:e,info:info,raw:raw,reference:ref)
        }
    }
    // Distinct records can still be different revisions of the same model.
    // Require listener confirmation in addition to these conservative gates.
    func exclusion(_ other:SourceCurve)->String? {
        if entry.model != other.entry.model || info.form != other.info.form {return "Different variant"}
        if entry.source==other.entry.source || info.fingerprint==other.info.fingerprint {return "Repeated source"}
        if info.family != other.info.family {return "Different target"}
        if !info.specific || !other.info.specific {return "Rig unverified"}
        if info.rig != other.info.rig {return "Different rig"}
        let a=aligned,b=other.aligned
        var total=0.0,n=0
        for i in a.indices where (40...5000).contains(CalibrationGrid.hz[i]) {
            total+=pow(a[i]-b[i],2);n+=1
        }
        return n==0 || total>Double(n)*4 ? "Mismatch > 2 dB RMS":nil
    }
    var aligned:[Double] {
        let shift=CalibrationGrid.mean(raw)
        return raw.map{$0-shift}
    }
    static func validated(_ sources:[SourceCurve],_ selected:[String])->[SourceCurve] {
        guard let primary=sources.first else {return []}
        var accepted=[primary]
        for peer in sources.dropFirst() where selected.contains(peer.id) {
            if accepted.allSatisfy({$0.exclusion(peer)==nil}) {accepted.append(peer)}
        }
        return accepted
    }
}

enum CalibrationGrid {
    static let hz=HDMeasurement.samples.map{$0.0}
    static let mid=hz.indices.filter{(300...1000).contains(hz[$0])}
    static func mean(_ values:[Double])->Double {mid.reduce(0){$0+values[$1]}/Double(mid.count)}
    static let octaves=hz.map{log2($0)}
    static func smooth(_ values:[Double],coverage:ClosedRange<Double>?=nil,_ width:(Int)->Double)->[Double] {
        let x=octaves
        return values.indices.map { i in
            let w=width(i)
            var l=i,sum=0.0,total=0.0
            while l>0 && x[i]-x[l-1]<1.5*w {l-=1}
            while l<x.count && x[l]-x[i]<1.5*w {
                if let coverage,!coverage.contains(hz[l]) {l+=1;continue}
                let d=(x[i]-x[l])/w
                let weight=exp(-2.77258872224*d*d)
                sum+=values[l]*weight;total+=weight;l+=1
            }
            return total>0 ? sum/total:0
        }
    }
}

struct FitPlan {
    let desired:[Double], scale:[Double], protected:[Bool], baseline:[Double]
    let tolerance:[Double], noBoost:[Int32]
    static func make(_ config:Correction,_ sources:[SourceCurve])->FitPlan {
        let primary=sources[0], hz=CalibrationGrid.hz, prefs=config.calibration!
        let file=prefs.imported
        let coverage=file?.coverage
        let selected=SourceCurve.validated(sources,file==nil ? prefs.consensus:[])
        let aligned=selected.map{$0.aligned}
        let offset=CalibrationGrid.mean(primary.raw)
        var base=file?.raw ?? primary.raw, spread=hz.map{_ in 0.0}
        if selected.count>1 {
            for i in hz.indices {
                let values=aligned.map{$0[i]}.sorted()
                base[i]=offset+(values[(values.count-1)/2]+values[values.count/2])/2
            }
        }
        // Cross-rig agreement can temper strength but never sets the baseline.
        var seen:Set<String>=[primary.info.fingerprint]
        let peers=sources.dropFirst().filter {
            file==nil && $0.info.form==primary.info.form && $0.info.family==primary.info.family &&
            $0.entry.source != primary.entry.source && seen.insert($0.info.fingerprint).inserted
        }
        let a=aligned[0]
        for peer in peers {
            let b=peer.aligned
            for i in hz.indices {spread[i]+=abs(a[i]-b[i])/Double(peers.count)}
        }
        spread=CalibrationGrid.smooth(spread){_ in 1/6}
        let widths=[Anchor(hz:2000,db:1/12),Anchor(hz:5000,db:1/6),Anchor(hz:8000,db:1/3),
                    Anchor(hz:12000,db:0.5),Anchor(hz:20000,db:1)]
        let measured=prefs.adaptive ? CalibrationGrid.smooth(base,coverage:coverage) { i in
            min(1,Anchor.curve(widths,hz[i])*(1+min(1,spread[i]/6)))
        } : config.options.measurement(Array(zip(hz,base)),coverage:coverage)
        let broad=CalibrationGrid.smooth(base,coverage:coverage){_ in 0.5}
        let prior=[Anchor(hz:20,db:0.75),Anchor(hz:100,db:1),Anchor(hz:2000,db:1),
                   Anchor(hz:5000,db:0.7),Anchor(hz:8000,db:0.4),Anchor(hz:16000,db:0.1),Anchor(hz:20000,db:0)]
        let target=config.values(primary.id)
        let rules=prefs.rules
        var tolerance=[Double](), noBoost=[Int32]()
        var gain=[Double](), scales=[Double](), flags=[Bool]()
        for i in hz.indices {
            let weight=prefs.reliability ? Anchor.curve(prior,hz[i])/(1+pow(spread[i]/4,2)):1
            let region=rules[RegionLimits.index(hz[i])]
            let preserve=prefs.preserveBass==true && hz[i]<250
            let covered=coverage?.contains(hz[i]) ?? true
            let scale=preserve || !covered ? 0:config.options.amount(hz[i])*weight*config.strength/100
            tolerance.append(min(12,max(0,region.tolerance))*scale)
            noBoost.append(region.noBoost ? 1:0)
            var delta=target[i]-measured[i]
            let depth=broad[i]-base[i]
            // Only suppress extra boost into local depressions, preserving a broad bass shelf.
            let cap=max(0,target[i]-broad[i])+0.5
            let protect=prefs.protect && depth>2 && delta>cap && scale>0
            if protect {delta-=min(1,(depth-2)/2)*(delta-cap)}
            flags.append(protect)
            if region.noBoost {delta=min(0,delta)}
            if file != nil {delta=min(24,max(-24,delta))}
            gain.append(-max(-(config.cutLimit ?? .infinity),min(config.limit,delta*scale)))
            scales.append(scale)
        }
        return FitPlan(desired:gain,scale:scales,protected:flags,baseline:base,tolerance:tolerance,noBoost:noBoost)
    }
}

struct Deviation {
    let name:String
    let count:Int
    let before,after,left,right:Double
    static func report(raw:[Double],target:[Double],prediction:[(Double,Double)],range:ClosedRange<Double>)->[Deviation] {
        let regions:[(String,Double,Double)]=[("Selected range",0,21000),("Sub-bass",20,60),("Bass",60,250),
            ("Midrange",250,2000),("Presence",2000,6000),("Treble",6000,20001)]
        return regions.compactMap { name,lo,hi in
            var n=0,b=0.0,l=0.0,r=0.0
            for i in prediction.indices {
                let hz=CalibrationGrid.hz[i]
                guard range.contains(hz),hz>=lo,hz<hi else {continue}
                n+=1
                b+=pow(raw[i]-target[i],2)
                l+=pow(prediction[i].0-target[i],2)
                r+=pow(prediction[i].1-target[i],2)
            }
            guard n>0 else {return nil}
            let d=Double(n)
            return Deviation(name:name,count:n,before:sqrt(b/d),after:sqrt((l+r)/(2*d)),left:sqrt(l/d),right:sqrt(r/d))
        }
    }
}

struct CalibrationPreview {
    let profile:Profile
    let plan:FitPlan
    let predicted:[Double]
    let stats:[Deviation]
    let withTone:Double
    init(config:Correction,sources:[SourceCurve],id:String?,rate:Double,tone:Tone) {
        let input=FitPlan.make(config,sources)
        let fit=Profile.fitted(rate,config,headphoneID:id,plan:input)
        self.init(config:config,sources:sources,id:id,rate:rate,tone:tone,input:input,fit:fit)
    }

    // Check cancellation between the expensive stages, outside the DSP routines.
    static func preview(config:Correction,sources:[SourceCurve],id:String?,rate:Double,tone:Tone) throws -> Self {
        try Task.checkCancellation()
        let input=FitPlan.make(config,sources)
        try Task.checkCancellation()
        let fit=Profile.fitted(rate,config,headphoneID:id,plan:input)
        try Task.checkCancellation()
        return Self(config:config,sources:sources,id:id,rate:rate,tone:tone,input:input,fit:fit)
    }

    private init(config:Correction,sources:[SourceCurve],id:String?,rate:Double,tone:Tone,input:FitPlan,fit:Profile) {
        let base=fit.bands.map{$0.filter(rate)},extra=tone.filters(at:rate).map{$0.filter(rate)}
        let hz=CalibrationGrid.hz,raw=config.calibration?.imported?.raw ?? sources[0].raw,target=config.values(id)
        let range=config.options.low...config.options.high
        let coverage=config.calibration?.imported?.coverage ?? range
        let curve=hz.indices.prefix{hz[$0]<=rate*0.499}.map { i in
            base.reduce(raw[i]){$0+response($1,hz[i],rate)}
        }
        let playback=curve.indices.map { i in extra.reduce(curve[i]){$0+response($1,hz[i],rate)} }
        func errors(_ values:[Double])->[Deviation] {
            let low=max(range.lowerBound,coverage.lowerBound), high=min(range.upperBound,coverage.upperBound)
            guard low<=high else {return []}
            return Deviation.report(raw:raw,target:target,prediction:values.map{($0,$0)},range:low...high)
        }
        profile=fit;plan=input;predicted=curve;stats=errors(curve)
        withTone=errors(playback).first?.after ?? 0
    }
}
