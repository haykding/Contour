#if QA
import SwiftUI
import AppKit

// Report test failures as ordinary nonzero exits, never macOS crash dialogs.
private func checkQA(_ condition: @autoclosure () -> Bool, line:Int = #line) {
    guard condition() else {
        fputs("QA failed at QATests.swift line \(line)\n",stderr)
        settings.removePersistentDomain(forName:qaDomain)
        exit(1)
    }
}

@MainActor private func importQA(_ file:MeasurementOverlay,_ hd:[SourceCurve]) {
    let primary=hd[0],hz=CalibrationGrid.hz
    let url=Bundle.main.url(forResource:"HD660S2",withExtension:"csv")!
    let real=try! MeasurementOverlay.read(url,primary:primary.raw)
    checkQA(abs(real.shift)<0.01)
    var current=file
    func finish(_ result:Result<MeasurementOverlay,Error>,_ pending:URL?,_ cancelled:Bool) {
        if let value=try? MeasurementOverlay.replacement(result,pending:pending,url:url,cancelled:cancelled){current=value}
    }
    finish(.failure(CocoaError(.fileReadNoPermission)),url,false)
    finish(.success(real),nil,false)
    finish(.success(real),url,true)
    checkQA(current.name==file.name && current.levels==file.levels)
    finish(.success(real),url,false)
    checkQA(current.name==real.name)
    let stereo="Frequency (Hz);Left dB;Right dB\n"+(1...12).map{"\($0*100);80,5;\(80+$0),5"}.joined(separator:"\n")
    let mismatch=try! MeasurementOverlay.parse("# Fixture: HMS II.3\n# Channel: L\n"+stereo,name:"Declared",primary:primary.raw)
    checkQA(mismatch.channels==["Left"])
    checkQA(ImportedMeasurement.confirmed(mismatch,channel:"Left",rig:primary.info.rig,primary:primary,verified:true)==nil)
    let pair=try! MeasurementOverlay.parse(stereo,name:"Stereo",primary:primary.raw)
    checkQA(pair.channels==["Left","Right"] && pair.levels != pair.selecting("Right").levels)
    checkQA((try? MeasurementOverlay.parse(stereo+"\n1300;81;",name:"Bad",primary:primary.raw))==nil)
    func confirm(_ channel:String,_ rig:String,_ verified:Bool)->ImportedMeasurement? {
        ImportedMeasurement.confirmed(file,channel:channel,rig:rig,primary:primary,verified:verified)
    }
    checkQA(confirm("Unknown",primary.info.rig,true)==nil && confirm("Mono","711",true)==nil)
    checkQA(confirm("Mono",primary.info.rig,false)==nil && confirm("Mono","HMS II.3",true)==nil)
    let imported=confirm("Mono",primary.info.rig,true)!
    checkQA(!imported.valid(hd[1].id))
    var c=Correction(target:.harman,strength:50,limit:3,cutLimit:6,calibration:Calibration(imported:imported))
    let limited=CalibrationPreview(config:c,sources:hd,id:nil,rate:48000,tone:Tone())
    checkQA(limited.stats.first?.count==file.levels.compactMap{$0}.count)
    checkQA(!limited.profile.bands.isEmpty && limited.profile.bands.allSatisfy{imported.coverage.contains($0.hz)})
    checkQA(hz.indices.allSatisfy{limited.plan.scale[$0]<=0.5 && (file.levels[$0] != nil || limited.plan.desired[$0]==0)})
    let data=try! JSONEncoder().encode(limited.profile)
    let reload=try! JSONDecoder().decode(Profile.self,from:data)
    checkQA(reload==limited.profile && Profile.fitted(48000,reload.correction).bands==reload.bands)
    let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:directory)}
    let suite="local.contour.mixed."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    let future=Data(#"{"future":101}"#.utf8)
    var mixed=Data("[".utf8)
    mixed.append(data);mixed.append(44);mixed.append(future);mixed.append(93)
    defaults.set(mixed,forKey:"saved")
    let store=PresetStorage("saved",defaults:defaults,directory:directory)
    checkQA(store.profiles==[reload] && (try? store.recoveryCopy())==mixed)
    checkQA(store.write([reload,.flat]) && defaults.data(forKey:"saved")?.range(of:future) != nil)
    let reopened=PresetStorage("saved",defaults:defaults,directory:directory)
    checkQA(reopened.profiles==[reload,.flat])
    let model=Model()
    model.rate=48000;model.choose(reload)
    checkQA(model.measuredRange==imported.coverage && model.samples[300].1==imported.raw[300])
    checkQA(model.measurementHelp.contains(imported.name))
    let converted=try! RateConversion(reload,from:48000,to:96000)
    checkQA(converted.copy.correction==reload.correction && converted.copy.fitRate==nil)
    model.choose(.hd)
    checkQA(model.samples.first?.1==HDMeasurement.samples.first?.1)
    c.target = .flat
    checkQA(Profile.fitted(48000,c).bands.isEmpty)
    c.target = .harman
    c.advanced=FitOptions(low:10000,high:18000)
    checkQA(CalibrationPreview(config:c,sources:hd,id:nil,rate:48000,tone:Tone()).stats.isEmpty)
    model.copyToOther()
    model.assignments=["test":OutputPreset(device:"QA",profile:.flat)]
    let eq="Preamp: -4 dB\nFilter 1: ON PK Fc 9000 Hz Gain 3 dB Q 2"
    let paste=try! PresetFile.parse(eq,name:"QA",rate:48000)
    let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:path)}
    try! eq.write(to:path,atomically:true,encoding:.utf8)
    let disk=try! PresetFile.parse(String(contentsOf:path,encoding:.utf8),name:"QA",rate:48000)
    checkQA(disk.profile==paste.profile)
    let saved=model.saved
    model.finishImport(paste,.cancel)
    checkQA((try? PresetFile.parse(stereo,name:"Bad",rate:48000))==nil && model.saved==saved)
    model.finishImport(paste,.save)
    checkQA(model.saved.last==paste.profile && model.profile == .hd && model.other?.profile == .hd && model.assignments["test"]?.profile == .flat)
    model.finishImport(disk,.select)
    checkQA(model.profile.bands==disk.profile.bands && model.other?.profile == .hd && model.assignments["test"]?.profile == .flat)
    let before=model.profile,original=settings.data(forKey:"saved")
    settings.set(mixed,forKey:"saved")
    model.finishImport(PresetFile(profile:.flat,approximate:false),.select)
    checkQA(model.profile==before && model.libraryStore.blocked && settings.data(forKey:"saved")==mixed)
    settings.set(original,forKey:"saved")
    print("PASS: mixed-version measurement recovery, stale write prevents selection.")
    print("PASS: measured CSV, stereo, decimal commas, cancellation, denied replacement, compatibility, limited fit reload, paste/file decisions.")
}

private func regionalQA(_ hd:[SourceCurve]) {
    let hz=CalibrationGrid.hz
    let rules=Array(repeating:RegionLimits(tolerance:1),count:5)
    let source=hd[0]
    let near=SourceCurve(entry:source.entry,info:source.info,raw:source.reference.map{$0+0.7},reference:source.reference)
    var c=Correction(target:.harman,cutLimit:10,calibration:Calibration(regions:rules,adaptive:false))
    checkQA(CalibrationPreview(config:c,sources:[near],id:nil,rate:48000,tone:Tone()).profile.bands.isEmpty)
    c.calibration!.adaptive=true
    c.calibration!.preserveBass=true
    c.calibration!.rules[4].noBoost=true
    let plan=FitPlan.make(c,hd)
    checkQA(hz.indices.allSatisfy{hz[$0]>=250 || plan.desired[$0]==0})
    checkQA(hz.indices.allSatisfy{hz[$0]<6000 || plan.desired[$0]>=0})
    let constrained=Profile.fitted(48000,c)
    checkQA(!constrained.bands.isEmpty)
    let other=Headphones.entries.first{$0.model=="Sony WH-1000XM5" && $0.offset != nil}!
    for sources in [hd,SourceCurve.load(other.id)] {
        let id=sources[0].id
        for option in 0...2 {
            var config=Correction(target:.harman,cutLimit:10,calibration:Calibration())
            if option==1 {config.calibration!.rules=rules}
            if option==2 {config=c}
            let preview=CalibrationPreview(config:config,sources:sources,id:id,rate:48000,tone:Tone())
            let filters=preview.profile.bands.map{$0.filter(48000)}
            let peak=(0...8192).map{j in filters.reduce(0.0){$0+response($1,24000*Double(j)/8192,48000)}}.max()!
            checkQA(peak<=6.001)
            let excess=hz.indices.map{max(0,abs(preview.predicted[$0]-sources[0].reference[$0])-1)}
            let rms=sqrt(excess.reduce(0){$0+$1*$1}/Double(hz.count))
            print("Regional",id,option,"RMS",preview.stats[0].after,"outside ±1",rms,"bands",filters.count,"peak",peak,"trim (0 reserve)",-ceil(max(0,peak)*10)/10)
        }
    }
    let original=Profile(name:"Treble",bands:[Band(hz:14500,gain:6,q:2),Band(hz:17000,gain:-4,q:0.7,kind:3,channel:1)])
    checkQA((try? RateConversion(original,from:nil,to:48000))==nil)
    for rate in [44100.0,48000,96000,192000] {
        let conversion=try! RateConversion(original,from:rate==44100 ? 96000:44100,to:rate)
        checkQA(conversion.after<conversion.before && conversion.copy.fitRate==nil && original.bands[0].gain==6)
        let filters=Profile.fitted(rate,c).bands.map{$0.filter(rate)}
        var worst=0.0
        for f in [20.0,100,300,1000,3200,8000,14000,19000] {
            let expected=filters.reduce(0.0){$0+response($1,f,rate)}
            let actual=impulseMagnitude(filters,Int32(filters.count),f,rate)
            checkQA(abs(expected-actual)<0.00001)
            worst=max(worst,abs(expected-actual))
        }
        print("Rate conversion",rate,"RMS",conversion.before,conversion.after,"bank max error",worst)
    }
}

@MainActor private func calibrationQA() {
    let db=CalibrationCatalog.shared
    checkQA(db.entries.count==6814 && db.targets.count==9)
    for e in Headphones.entries {
        checkQA((e.offset != nil) == (db.target(e.id)?.count==695))
    }
    var candidates=0,validated=0
    for group in CalibrationCatalog.groups.values where group.count>1 {
        for a in group {
            let ma=db.entries[a.id]!
            for b in group where a.id<b.id {
                let mb=db.entries[b.id]!
                guard ma.specific,ma.rig==mb.rig,ma.form==mb.form,ma.family==mb.family,a.source != b.source else {continue}
                candidates+=1
                let list=SourceCurve.load(a.id)
                if SourceCurve.validated(list,[b.id]).count==2 {
                    validated+=1
                    if validated==1 {
                        let options=Correction(target:.harman,calibration:Calibration(consensus:[b.id]))
                        let plan=FitPlan.make(options,list)
                        checkQA(plan.baseline != list[0].raw && plan.baseline.allSatisfy{$0.isFinite})
                    }
                }
            }
        }
    }
    checkQA(candidates==38 && validated>0)
    print("Consensus pairs passing 2 dB gate",validated,"of",candidates)
    let hd=SourceCurve.load(nil)
    let freqs=[100,200,300,400,500,600,800,1000,2000,4000,8000]
    let rows=freqs.map{"\($0),\(80+3*log2(Double($0)/1000))"}.joined(separator:"\r\n")
    let csv="\u{feff}Frequency (Hz),Level (dB)\r\n"+rows
    let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".csv")
    try! csv.write(to:tmp,atomically:true,encoding:.utf8)
    defer {try? FileManager.default.removeItem(at:tmp)}
    let overlay=try! MeasurementOverlay.read(tmp,primary:hd[0].raw)
    // Restrict only this disposable file. Privileged test runners can still read mode 000.
    try! FileManager.default.setAttributes([.posixPermissions:0],ofItemAtPath:tmp.path)
    if !FileManager.default.isReadableFile(atPath:tmp.path) {
        do {
            _=try MeasurementOverlay.read(tmp,primary:hd[0].raw)
            checkQA(false)
        } catch {
            checkQA(error.localizedDescription.contains("permission to read"))
            print("PASS: unreadable measurement reports read permission.")
        }
    }
    let aligned=CalibrationGrid.mid.map{overlay.levels[$0]!-hd[0].raw[$0]}
    checkQA(abs(aligned.reduce(0,+))<1e-7)
    for (i,f) in CalibrationGrid.hz.enumerated() {
        if (100...8000).contains(f) {
            checkQA(abs(overlay.levels[i]! - (80+3*log2(f/1000)+overlay.shift))<1e-7)
        } else {checkQA(overlay.levels[i]==nil)}
    }
    let rew="* Measurement\n* Freq(Hz) SPL(dB) Phase(degrees)\n"+freqs.map{"\($0) 82.5 -23"}.joined(separator:"\n")
    // Match the structure of exported data without bundling third-party measurements.
    let sweep="* Source: QA: input 1\n* Frequency Step: 1/48 octave\n* Freq(Hz)\tSPL(dB)\tPhase(degrees)\n"
        + freqs.map{"\($0).000000\t82.500\t-23.0524"}.joined(separator:"\n")
    let graph=(0...480).map { i in
        let f=20*pow(2.0,Double(i)/48)
        return "\(f)\t\(92.5+Double(i)/240)"
    }.joined(separator:"\n")
    let parsedSweep=try! MeasurementOverlay.parse(sweep,name:"REW",primary:hd[0].raw)
    let parsedGraph=try! MeasurementOverlay.parse(graph,name:"Squiglink",primary:hd[0].raw)
    checkQA(parsedSweep.metadata["source"]=="QA: input 1" && parsedSweep.levels.first! == nil)
    checkQA(parsedGraph.levels.allSatisfy{$0 != nil})
    checkQA((try? PresetFile.parse(graph,name:"Measurement",rate:48000))==nil)
    for file in [rew,rows.replacingOccurrences(of:",",with:"\t"),rows.replacingOccurrences(of:",",with:";")] {
        checkQA((try? MeasurementOverlay.parse(file,name:"test",primary:hd[0].raw)) != nil)
    }
    for file in ["",rows+"\n8000,10",rows+"\n9000,NaN",rows+"\n9000,1,3",rows+"\n9000,,2","Frequency (kHz),dB\n"+rows,"Preamp: -5 dB",freqs.map{"\($0+1000) 12"}.joined(separator:"\n")] {
        checkQA((try? MeasurementOverlay.parse(file,name:"test",primary:hd[0].raw)) == nil)
    }
    print("PASS: measurement file, log interpolation, coverage, alignment, REW, text and invalid rows.")
    checkQA(hd.count==4 && hd[0].entry.source=="oratory1990")
    checkQA(SourceCurve.validated(hd,hd.map{$0.id}).count==1)
    let rt=hd.first{$0.entry.source=="Rtings"}!
    var config=Correction(target:.harman,cutLimit:10,calibration:Calibration())
    let original=Correction(target:.harman).values(rt.id)
    checkQA(original==HDMeasurement.harman && config.values(rt.id)==rt.reference)
    checkQA(zip(original,rt.reference).contains{abs($0-$1)>2.8})
    var samples=hd[0].raw.map{_ in 0.0}
    samples[446] = -12
    let dip=SourceCurve(entry:hd[0].entry,info:hd[0].info,raw:samples,reference:hd[0].reference)
    var experiment=Correction(target:.flat,calibration:Calibration(adaptive:false,reliability:false))
    let guarded=FitPlan.make(experiment,[dip])
    checkQA(guarded.protected[446] && abs(guarded.desired[446])<1.1)
    experiment.calibration!.protect=false
    checkQA(FitPlan.make(experiment,[dip]).desired[446] == -6)
    experiment.calibration!.adaptive=true
    checkQA(abs(FitPlan.make(experiment,[dip]).desired[446])<3)
    let fit=CalibrationPreview(config:config,sources:hd,id:nil,rate:44100,tone:Tone(bass:2))
    let stats=fit.stats.first!
    checkQA(stats.before>stats.after && stats.count==695 && stats.after != fit.withTone)
    checkQA(fit.plan.scale[390]>fit.plan.scale[600])
    checkQA(fit.profile.bands==Profile.fitted(44100,config).bands)
    checkQA(fit.profile.bands.count==8 && abs(stats.after-1.8628279771142917)<1e-7)
    print("HD 660S2 fixture reference",fit.profile.bands.count,"bands RMS",stats.before,stats.after)
    let editorModel=Model()
    editorModel.rate=44100;editorModel.choose(.hd)
    for page in CalPage.allCases {
        var copy=config
        if page == .design {copy.target = .custom;copy.custom=[4,2,0,3,-5]}
        let preview=CalibrationPreview(config:copy,sources:hd,id:nil,rate:44100,tone:Tone())
        editorModel.choose(preview.profile)
        let view=NSHostingView(rootView:CalibrationEditor(model:editorModel,start:page,initial:preview,comparison:page == .sources ? overlay:nil))
        let window=NSWindow(contentRect:CGRect(origin:.zero,size:view.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=view
        view.layoutSubtreeIfNeeded()
        let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:image)
        try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-calibration-\(page).png"))
    }
    editorModel.choose(.hd)
    editorModel.draft=config
    editorModel.applyCorrection(newSession:true,preview:fit.profile)
    checkQA(editorModel.targetValues==hd[0].reference)
    var rtFit=Profile.fitted(44100,config,headphoneID:rt.id)
    editorModel.choose(rtFit)
    checkQA(editorModel.targetValues==rt.reference)
    rtFit.tone=Tone(mid:2)
    editorModel.choose(rtFit)
    editorModel.rate=32000
    let adapted=editorModel.adapted(rtFit)
    checkQA(adapted.tone==rtFit.tone && adapted.fitRate==32000)
    config.calibration?.budget=5
    let small=Profile.fitted(32000,config)
    checkQA(!small.bands.isEmpty && small.bands.count<=5)
    var anchors=[Anchor(hz:20,db:-1),Anchor(hz:2000,db:5)]
    checkQA(abs(Anchor.curve(anchors,200)-2)<0.0001)
    checkQA(Anchor.insert(Anchor(hz:200,db:3),into:&anchors)==1)
    checkQA(Anchor.insert(Anchor(hz:200,db:4),into:&anchors)==nil)
    config.target = .custom
    config.calibration!.points=anchors
    let encoded=try! JSONEncoder().encode(config)
    checkQA((try! JSONDecoder().decode(Correction.self,from:encoded))==config)
    checkQA(config.values().last==5)
    importQA(overlay,hd)
    regionalQA(hd)
    print("PASS: calibration metadata, consensus, adaptive smoothing, dip protection, statistics, smart budget and target design.")
}

@MainActor private func storageQA(){
    let domain="local.contour.recovery."+UUID().uuidString
    let prefs=UserDefaults(suiteName:domain)!
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(domain)
    defer {
        prefs.removePersistentDomain(forName:domain)
        try? FileManager.default.removeItem(at:dir)
    }
    func open(_ name:String)->PresetStorage {PresetStorage(name,defaults:prefs,directory:dir)}
    let future=#"{"name":"Flat","unknown":[12345678901234567890,",}\\\""]}"#
    let flat=String(decoding:try! JSONEncoder().encode(Profile.flat),as:UTF8.self)
    let source=Data(" [ \(flat),\(future),\(flat),null ] ".utf8)
    prefs.set(source,forKey:"saved")
    let store=open("saved")
    checkQA(store.profiles == [.flat] && store.backup != nil)
    var edit=Profile.flat
    edit.trim = -5
    checkQA(store.write([edit]))
    checkQA(open("saved").profiles == [edit])
    checkQA(prefs.data(forKey:"saved")!.range(of:Data(future.utf8)) != nil)
    checkQA((try! JSONSerialization.jsonObject(with:prefs.data(forKey:"saved")!) as! [Any]).count==4)
    prefs.set(try! store.recoveryCopy(),forKey:"saved")
    checkQA(prefs.data(forKey:"saved")==source)
    let link=OutputPreset(device:"QA",profile:.hd)
    let item=String(decoding:try! JSONEncoder().encode(link),as:UTF8.self)
    let links=Data("{\"ok\":\(item),\"future\":\(future)}".utf8)
    prefs.set(links,forKey:"outputPresets")
    let routes=open("outputPresets")
    checkQA(routes.outputs["ok"]?.profile == .hd && !routes.write(["future":link]))
    checkQA(routes.write(["new":link]))
    checkQA(open("outputPresets").outputs["new"]?.profile == .hd)
    checkQA(prefs.data(forKey:"outputPresets")!.range(of:Data(future.utf8)) != nil)
    checkQA((try! routes.recoveryCopy())==links)
    let reopened=open("saved")
    checkQA(reopened.backup==store.backup)
    try! Data("truncated".utf8).write(to:store.backup!)
    checkQA(!reopened.write([edit]) && reopened.blocked && prefs.data(forKey:"saved")==source)
    checkQA((try! reopened.recoveryCopy())==source)
    let failed=PresetStorage("saved",defaults:prefs,directory:store.backup!)
    checkQA(failed.blocked && !failed.write([edit]) && prefs.data(forKey:"saved")==source)
    for (key,text) in [("saved","["),("saved","{}"),("saved",#"[{"x":1,"x":2}]"#),("outputPresets","[]"),("outputPresets",#"{"x":1,"x":2}"#)] {
        let bad=Data(text.utf8)
        prefs.set(bad,forKey:key)
        let locked=open(key)
        let attempted=key=="saved" ? locked.write([edit]):locked.write(["new":link])
        checkQA(locked.blocked && !attempted && prefs.data(forKey:key)==bad)
        checkQA((try! locked.recoveryCopy())==bad)
    }
    prefs.set("wrong type",forKey:"saved")
    checkQA(!open("saved").write([edit]) && prefs.string(forKey:"saved")=="wrong type")
    prefs.set(Data("[]".utf8),forKey:"saved")
    let stale=open("saved")
    prefs.set(source,forKey:"saved")
    checkQA(!stale.write([edit]) && prefs.data(forKey:"saved")==source)
    var unsafe=edit
    unsafe.bands[0].kind=Int.max
    let invalid=String(decoding:try! JSONEncoder().encode(unsafe),as:UTF8.self)
    let newer=String(flat.dropLast()) + #","extra":true}"#
    prefs.set(Data("[\(invalid),\(newer),\(flat)]".utf8),forKey:"saved")
    let safe=open("saved")
    checkQA(safe.profiles == [.flat] && safe.write([edit]))
    checkQA(prefs.data(forKey:"saved")!.range(of:Data(newer.utf8)) != nil)
    checkQA(prefs.data(forKey:"saved")!.range(of:Data(invalid.utf8)) != nil)
    print("PASS: mixed profiles and assignments, duplicate names, locked documents, backup failure and byte restoration.")
}

@MainActor private func recoveryQA(){
    let m=Model()
    let dac=AudioRoute(id:777,uid:"private-uid",rate:48000)
    var current=dac
    m.readRoute={current}
    m.device="private-device"
    m.route=dac.id;m.deviceUID=dac.uid;m.rate=dac.rate
    m.profile.name="private-preset"
    m.message="private-log"
    var starts=0
    var result:Int32=0
    for code:Int32 in [-61001,-61002] {
        m.simulatedStart={code}
        m.startLive()
        checkQA(!m.live && m.failure==nil && m.message==AudioFault.startup(code).explanation)
    }
    m.message="private-log"
    m.simulatedStart={starts+=1;return result}
    m.startLive()
    checkQA(starts==1 && m.live && m.failure==nil)
    m.monitor.begin(0,at:0)
    m.checkStream(1,health:1,now:1) // silent buffers
    m.checkStream(200,health:1,now:20) // delayed UI
    m.checkStream(200,health:1,now:23)
    checkQA(m.live && m.diagnosticText.contains("Advancing"))
    m.checkStream(200,health:1,now:23.01)
    checkQA(!m.live && m.failure?.fault == .stalled)
    let stalled=m.failure!.id
    checkQA(m.diagnosticText.contains("Stereo Float32") && !m.diagnosticText.contains("private"))
    m.restartAudio(stalled)
    m.restartAudio(stalled)
    checkQA(m.live && starts==2)
    m.checkStream(201,health:-1,now:24)
    checkQA(!m.live && m.failure?.fault == .invalid)
    result = -4
    let invalid=m.failure!.id
    m.restartAudio(invalid)
    m.restartAudio(invalid)
    for _ in 0..<10 {m.tick()}
    checkQA(!m.live && starts==3 && m.failure?.fault == .startup(-4))
    checkQA(m.diagnosticText.contains("Unconfirmed") && !m.diagnosticText.contains("private"))
    let failed=m.failure!.id
    m.stopLive()
    m.restartAudio(failed)
    checkQA(starts==3 && m.failure==nil && m.diagnosticText.contains("Stopped intentionally"))
    for changed in [AudioRoute(id:777,uid:"private-uid",rate:16000),
                    AudioRoute(id:777,uid:"other",rate:48000),
                    AudioRoute(id:0,uid:"",rate:0),
                    AudioRoute(id:778,uid:"speakers",rate:48000)] {
        current=dac
        m.startLive()
        let before=starts, token=m.failure!.id
        current=changed
        m.restartAudio(token)
        checkQA(starts==before && !m.live && m.failure==nil)
    }
    current=dac
    m.startLive()
    let token=m.failure!.id, before=starts
    current=AudioRoute(id:778,uid:"speakers",rate:44100)
    m.tick()
    m.restartAudio(token)
    checkQA(starts==before && !m.live && m.failure==nil && m.currentAssignment==nil)
    settings.set(Data("broken".utf8),forKey:"saved")
    settings.set(Data("broken".utf8),forKey:"outputPresets")
    let editor=Model()
    editor.device="Test Headphones"
    editor.profile.name=String(repeating:"Long preset ",count:5)
    editor.failure=AudioFailure(route:dac,fault:.stalled,output:editor.device)
    for size in [CGSize(width:845,height:695),CGSize(width:930,height:870)] {
        let host=NSHostingView(rootView:Editor(m:editor).frame(width:size.width,height:size.height))
        let window=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView=host
        host.layoutSubtreeIfNeeded()
        let image=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:image)
        let url=URL(fileURLWithPath:".build/qa-recovery-\(Int(size.width)).png")
        try! image.representation(using:.png,properties:[:])!.write(to:url)
    }
    print("PASS: silent progress, delayed poll, stall, invalid buffers, single retry, repeated failure, stop, call, removal, route change and redaction.")
}

@MainActor private func devicesQA(){
    let m=Model()
    let connected=ManagedOutput.connected()
    checkQA(connected.count==2 && m.deviceUID=="qa-main")
    checkQA(m.remember("offline",name:"WH-1000XM5"))
    checkQA(m.outputs(connected:connected).map(\.state)==["Current","Connected","Disconnected"])
    checkQA(ManagedOutput.suggestion("USB DAC")==nil && ManagedOutput.suggestion("WH-1000XM5")=="wh1000xm5")
    checkQA(!m.assign(.hd,to:"",name:"Missing"))
    m.choose(.hd)
    m.copyToOther()
    m.choose(.flat)
    m.matchAB=true
    m.limiterEnabled=true
    m.live=true
    let a=m.profile,b=m.other?.profile,working=Profile.working
    let trim=m.preamp,offset=m.comparisonDB,dry=m.dryGain,ceiling=m.ceilingDB
    let slot=settings.data(forKey:"otherSlot")
    checkQA(m.assign(.flat,to:"offline",name:"WH-1000XM5"))
    checkQA(m.assign(.hd,to:"offline",name:"WH-1000XM5"))
    checkQA(m.assign(nil,to:"offline",name:"WH-1000XM5"))
    checkQA(m.assignments["offline"]==nil && m.deviceNotes["offline"] != nil)
    checkQA(m.assign(.hd,to:"offline",name:"WH-1000XM5"))
    checkQA(m.assign(.flat,to:"qa-other",name:"QA Output"))
    checkQA(m.live && m.profile==a && m.other?.profile==b && Profile.working==working)
    checkQA(slot==settings.data(forKey:"otherSlot") && m.currentAssignment==nil)
    for bad in ["","-","nan","inf","1e9","0x1","1.2.3","1dB",String(repeating:"9",count:400)] {
        checkQA(ManualDAC.number(bad)==nil)
    }
    checkQA(ManualDAC.number("−18")==(-18) && ManualDAC.number(" +0,5 ")==0.5)
    func render(_ protection:Bool) -> ([Float],Double,UInt32,Double) {
        var out=[Float](repeating:0,count:8820)
        deviceTestRender(&out,protection ? 1:0,ceiling)
        return (out,meter(),clippedFrames(),takeMinimumGain())
    }
    let raw=render(false),limited=render(true)
    print("Device test peaks, reduction, A/B offset",raw.1,limited.1,limited.3,offset)
    checkQA(raw.2>0 && limited.2==0 && limited.3<1)
    let snapshots=settings.data(forKey:"outputPresets")
    for note in [ManualDAC(volume:-18,gain:.low),ManualDAC(volume:-6,gain:.high),
                 ManualDAC(volume:0,gain:.unknown),ManualDAC(gain:.db(0)),ManualDAC(),
                 ManualDAC(volume:-6,gain:.db(3.5))] {
        checkQA(m.remember(m.deviceUID,name:m.device,manual:note))
        checkQA(DeviceStore.read(DeviceStore.notes,as:RememberedOutput.self)?[m.deviceUID]?.manual==note)
        checkQA(render(false)==raw && render(true)==limited)
        checkQA(m.live && m.preamp==trim && m.comparisonDB==offset && m.dryGain==dry)
        checkQA(m.limiterEnabled && m.ceilingDB==ceiling && m.profile==a && m.other?.profile==b)
    }
    checkQA(snapshots==settings.data(forKey:"outputPresets"))
    checkQA(m.remember("qa-other",name:m.device,manual:ManualDAC(volume:-18,gain:.low)))
    let restored=Model()
    checkQA(restored.deviceNotes["qa-main"]?.manual==ManualDAC(volume:-6,gain:.db(3.5)))
    checkQA(restored.deviceNotes["qa-other"]?.manual==ManualDAC(volume:-18,gain:.low))
    checkQA(restored.deviceNotes["offline"]?.manual==ManualDAC())
    checkQA(restored.assignments["offline"]?.profile == .hd)
    m.readRoute={AudioRoute(id:2,uid:"offline",rate:44100)}
    m.changeOutput(id:2,sr:44100,name:"WH-1000XM5",uid:"offline")
    checkQA(m.profile == .hd && m.message.contains("QA build"))
    m.live=true
    m.toggle()
    m.message=""
    m.changeOutput(id:3,sr:44100,name:"QA Output",uid:"qa-other")
    checkQA(!m.live && m.message.isEmpty && m.profile == .flat && m.liveStatus.contains("manually"))
    m.live=true
    m.changeOutput(id:4,sr:48000,name:"Speakers",uid:"unknown")
    checkQA(!m.live && m.currentAssignment==nil && m.message.isEmpty && m.liveStatus.contains("No automatic preset"))
    checkQA(m.deviceNotes["unknown"]?.manual==ManualDAC())
    var longName=Profile.hd
    longName.name=String(repeating:"Long preset name ",count:8)
    checkQA(restored.assign(longName,to:"qa-main",name:restored.device))
    let view=NSHostingView(rootView:DevicesView(m:restored).frame(width:710,height:500))
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:710,height:500),styleMask:.titled,backing:.buffered,defer:false)
    window.title="Devices"
    window.contentView=view
    window.alphaValue=0
    window.orderBack(nil)
    RunLoop.main.run(until:Date().addingTimeInterval(0.25))
    view.layoutSubtreeIfNeeded()
    for (label,size) in [("minimum",CGSize(width:710,height:500)),("default",CGSize(width:770,height:570))] {
        view.rootView=DevicesView(m:restored).frame(width:size.width,height:size.height)
        window.setContentSize(size)
        view.layoutSubtreeIfNeeded()
        let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:image)
        try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-devices-\(label).png"))
    }
    window.orderOut(nil)
    var mixed=try! JSONSerialization.jsonObject(with:snapshots!) as! [String:Any]
    mixed["newer"]=["unknown":true]
    let invalid=try! JSONSerialization.data(withJSONObject:mixed)
    for key in [DeviceStore.notes,DeviceStore.snapshots] {settings.set(invalid,forKey:key)}
    let blocked=Model()
    checkQA(blocked.notesBlocked && !blocked.assignmentsBlocked && !blocked.assign(.flat,to:"newer",name:"Protected"))
    checkQA(!blocked.remember("old",name:"Old"))
    checkQA(settings.data(forKey:DeviceStore.notes)==invalid && settings.data(forKey:DeviceStore.snapshots)==invalid)
    checkQA(blocked.assign(.flat,to:"offline",name:"QA"))
    checkQA(Model().assignments["offline"]?.profile == .flat)
    checkQA(!Model().assign(.hd,to:"newer",name:"Protected"))
    print("PASS: device snapshots, stop policy, manual DAC, reload and protected bytes. Raw and limited 4410-frame renders identical. Peaks",raw.1,limited.1,"clips",raw.2,limited.2,"minimum gain",limited.3)
}

// Manual native-dialog smoke test. No editor, routing, update or live controls.
// Use a private AppKit pasteboard so testing never reads or replaces user data.
@MainActor private struct NativeImportQA:View {
    @ObservedObject var model:Model
    let board:NSPasteboard
    let measurement:String

    func seed(_ text:String) {
        board.clearContents()
        checkQA(board.setString(text,forType:.string))
    }
    var body:some View {
        VStack(spacing:14) {
            Text("Offline import QA · 48 kHz").font(.title2)
            Text("Library \(model.saved.count) · A \(model.profile.name) · B \(model.other?.profile.name ?? "none") · Assignments \(model.assignments.count)")
            HStack {
                Button("Compare files…"){model.calibrating=true}
                Button("Load EQ"){
                    seed("Preamp: -4 dB\nChannel: L\nFilter 1: ON PK Fc 9000 Hz Gain 3 dB Q 2\nChannel: R\nFilter 2: OFF PK Fc 1000 Hz Gain -2 dB Q 1")
                }
                Button("Load response"){seed(measurement)}
                Button("Paste EQ…"){model.pasteEQ(from:board)}
                Button("Finish"){
                    checkQA(!model.live && model.other?.profile == .hd && model.assignments.isEmpty)
                    print("Native import QA finished, saved",model.saved.count,"selected",model.profile.name)
                    NSApp.stop(nil)
                }
            }
        }.padding(24)
        .sheet(isPresented:$model.calibrating){CalibrationEditor(model:model)}
    }
}

@MainActor private func nativeImportQA(_ paths:[String]) {
    guard let first=paths.first else {
        fputs("Pass paths to local measurement exports after --imports.\n",stderr)
        exit(2)
    }
    let primary=SourceCurve.load(nil)[0].raw
    for path in paths {
        do {
            let file=try MeasurementOverlay.read(URL(fileURLWithPath:path),primary:primary)
            let mid=CalibrationGrid.mid
            let offset=mid.reduce(0.0){$0+file.levels[$1]!-primary[$1]}/Double(mid.count)
            let bins=file.levels.compactMap{$0}
            checkQA(abs(offset)<1e-7 && bins.allSatisfy{$0.isFinite})
            print("PASS:",file.name,file.coverage,"grid bins",bins.count,"shift",file.shift)
        } catch {fputs("Import failed: \(error.localizedDescription)\n",stderr);exit(1)}
    }
    let board=NSPasteboard.withUniqueName()
    defer {board.releaseGlobally()}
    let model=Model()
    model.rate=48000
    model.choose(.hd)
    model.copyToOther()
    guard let measurement=try? String(contentsOfFile:first,encoding:.utf8) else {
        fputs("The first fixture is no longer readable.\n",stderr)
        exit(1)
    }
    let root=NativeImportQA(model:model,board:board,measurement:measurement)
    let window=NSWindow(contentViewController:NSHostingController(rootView:root))
    window.title="Contour Import QA"
    window.styleMask=[.titled,.miniaturizable]
    window.center()
    NSApp.setActivationPolicy(.regular)
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps:true)
    NSApp.run()
    window.orderOut(nil)
}

@MainActor private func advancedQA() {
    let m=Model()
    m.matchAB=false
    if m.bypassed {m.toggleBypass()}
    var worst=0.0
    for rate in [44100.0,48000,96000] {
        m.rate=rate
        for tilt in [-1.5,-0.3,0.7,1.5] {
            for pivot in [200.0,1000,4000] {
                var p=Profile.flat
                p.toneSettings.shape=ToneShape(tilt:tilt,pivot:pivot)
                m.choose(p)
                checkQA(abs(m.eqAt(pivot).0)<0.00001)
                let slope=(m.eqAt(4000).0-m.eqAt(250).0)/4
                checkQA(abs(slope-tilt)<0.05)
                p.toneSettings.shape.contrast=tilt>0 ? 6 : -6
                m.choose(p)
                let grid=[20.0,40,100,250,500,1000,pivot,2000,4000,8000,12000,16000,19900]
                var measured=grid.map{_ in 0.0}
                measureEQ(rate,grid,Int32(grid.count),&measured)
                for (f,g) in zip(grid,measured) {
                    worst=max(worst,abs(g-m.eqAt(f).0-m.preamp))
                    checkQA(g<0.001)
                }
            }
        }
    }
    print("Advanced EQ worst impulse error",worst,"dB")
    checkQA(worst<0.001)
    var p=Profile.flat
    p.bands=(0..<32).map{Band(hz:100+Double($0)*100)}
    var t=Tone()
    t.personal=t.personalBands.map{var b=$0;b.gain=1;return b}
    t.usePersonal=true
    t.shape=ToneShape(tilt:1.2,pivot:350,contrast:3)
    p.toneSettings=t
    p.headphoneMix.enabled=true
    m.choose(p)
    checkQA(Profile.working==p && p.processingBands(at:m.rate).count==51)
    let host=NSHostingView(rootView:AdvancedControls(m:m,session:m.toneSession))
    let window=NSWindow(contentRect:CGRect(origin:.zero,size:host.fittingSize),styleMask:.titled,backing:.buffered,defer:false)
    window.contentView=host
    host.layoutSubtreeIfNeeded()
    let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
    host.cacheDisplay(in:host.bounds,to:bitmap)
    try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-tone-mix.png"))

    let frequencies=[30.0,350,1000,10000,18000]
    var rendered=frequencies.map{_ in 0.0}
    measureEQ(m.rate,frequencies,Int32(frequencies.count),&rendered)
    for (hz,gain) in zip(frequencies,rendered) {
        checkQA(abs(gain-m.eqAt(hz).0-m.preamp)<0.001)
    }
    let graphic=try! PresetFile.encode(p,preamp:m.preamp,rate:m.rate,format:.graphic)
    let pairs=graphic.dropFirst("GraphicEQ: ".count).split(separator:";")
    for pair in pairs {
        let fields=pair.split(whereSeparator:{$0.isWhitespace}).compactMap{Double($0)}
        checkQA(fields.count==2 && abs(fields[1]-m.eqAt(fields[0]).0-m.preamp)<0.00001)
    }
    for format in [PresetFormat.apo,.autoEQ] {
        let text=try! PresetFile.encode(p,preamp:m.preamp,rate:m.rate,format:format)
        let back=try! PresetFile.parse(text,name:"Test",rate:m.rate).profile
        checkQA(back.toneSettings.shape==t.shape && !back.headphoneMix.enabled)
        checkQA(back.processingBands(at:m.rate)==p.processingBands(at:m.rate))
    }
    m.copyToOther()
    m.profile.toneSettings.bypass=true
    checkQA(m.profile.headphoneMix.enabled && m.profile.processingBands(at:m.rate)==p.bands)
    m.profile.headphoneMix=HeadphoneMix()
    m.matchAB=true
    let quieter=m.referenceDB+m.comparisonDB
    let restored=Model()
    restored.rate=m.rate
    restored.update()
    checkQA(restored.other?.profile==p && abs(restored.referenceDB+restored.comparisonDB-quieter)<0.00001)
    m.switchSlot()
    checkQA(m.profile==p && abs(m.referenceDB+m.comparisonDB-quieter)<0.00001)
    m.applyCorrection(newSession:true)
    checkQA(m.profile.tone==p.tone && m.profile.crossfeed==p.crossfeed)
    checkQA(m.profile.bands==Profile.fitted(m.rate,m.draft).bands)
    let base=m.profile.bands
    m.profile.toneSettings.shape=ToneShape()
    checkQA(m.profile.bands==base && m.profile.headphoneMix.enabled && m.profile.toneSettings.filters.count==5)
    m.switchSlot()
    checkQA(!m.profile.headphoneMix.enabled && m.profile.toneSettings.bypass)
    print("PASS: tilt, pivot, contrast, 51 filters, save, reset, export, refit and matched slots.")
}

// Offline accessibility checks. The QA host injects display preferences into
// its SwiftUI environment only. Never change the user's macOS settings.
@MainActor private func accessibilityQA(_ m:Model) {
    func descendants<T:NSView>(_ root:NSView, _:T.Type) -> [T] {
        if let view=root as? T { return [view] }
        return root.subviews.flatMap { descendants($0,T.self) }
    }
    func luminance(_ color:NSColor) -> Double {
        let rgb=color.usingColorSpace(.sRGB)!
        func linear(_ c:CGFloat) -> Double { c<=0.04045 ? c/12.92 : pow((c+0.055)/1.055,2.4) }
        return 0.2126*linear(rgb.redComponent)+0.7152*linear(rgb.greenComponent)+0.0722*linear(rgb.blueComponent)
    }
    let background=luminance(NSColor(panel))
    for color in toneColors+[mint] {
        checkQA((luminance(NSColor(color))+0.05)/(background+0.05)>=4.5)
    }
    let patterns=GraphCurve.allCases.map{$0.dash(true)}+[GraphCurve.predicted.dash(true,1),GraphCurve.combined.dash(true,1)]
    checkQA(Set(patterns).count==patterns.count)
    m.device="Test headphones"
    m.profile.toneSettings.bass=2
    m.showMeasured=true
    m.showSum=true
    m.showPrediction=true
    m.showLevels=true
    m.parametricOpen=false
    m.editingPersonal=false
    for mode in Workspace.allCases {
        m.workspace=mode
        let size=CGSize(width:845,height:m.compactListen ? 380:695)
        let view=NSHostingView(rootView:Editor(m:m)
            .environment(\.accessibilityEnabled,true)
            .environment(\._accessibilityReduceMotion,true)
            .environment(\._accessibilityReduceTransparency,true)
            .environment(\._accessibilityDifferentiateWithoutColor,true)
            .environment(\._colorSchemeContrast,.increased)
            .frame(width:size.width,height:size.height))
        let window=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.appearance=NSAppearance(named:.accessibilityHighContrastDarkAqua)
        window.contentView=view
        view.layoutSubtreeIfNeeded()
        window.recalculateKeyViewLoop()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.08))
        let fields=descendants(view,PrecisionField.Field.self)
        let sliders=descendants(view,PersonalGainSlider.Control.self)
        checkQA(fields.count==4 && sliders.count==3)
        checkQA(Set(fields.compactMap{$0.accessibilityLabel()}).count==4)
        for field in fields {
            checkQA(field.accessibilityRole() == .textField && field.accessibilityValue() != nil && field.accessibilityHelp() != nil)
            checkQA(field.isEnabled && field.acceptsFirstResponder)
        }
        for control in sliders {
            guard let cell=control.accessibilityChildren()?.first as? NSSliderCell else {checkQA(false);return}
            checkQA(cell.accessibilityRole() == .slider && cell.accessibilityLabel() == control.accessibilityLabel())
            checkQA(cell.accessibilityValueDescription() == String(format:"%+.2f dB",control.doubleValue))
        }
        // AppKit walks the upper frequency row, then the three gains left to right.
        func keyLoop(backwards: Bool) -> [String] {
            var order=[String]()
            var next:NSView?=fields[0]
            for _ in 0..<256 {
                guard let item=next else { break }
                if let field=item as? PrecisionField.Field { order.append(field.config.label) }
                next=backwards ? item.previousKeyView : item.nextKeyView
                if next === fields[0] { break }
            }
            return order
        }
        let order=keyLoop(backwards:false)
        print("Tab order",mode.rawValue,order)
        checkQA(order==["Bass gain in dB","Mid gain in dB","Treble gain in dB","Mid frequency in Hz"])
        checkQA(keyLoop(backwards:true)==[order[0]]+order.dropFirst().reversed())
        let original=m.state
        checkQA(window.makeFirstResponder(fields[0]))
        guard let editor=window.firstResponder as? NSTextView else {checkQA(false);return}
        checkQA(editor.allowsUndo)
        editor.selectAll(nil)
        editor.insertText("4",replacementRange:editor.selectedRange())
        UtilityCommands.performEdit(false,model:m,window:window)
        checkQA(m.state==original && editor.string != "4")
        UtilityCommands.performEdit(true,model:m,window:window)
        checkQA(m.state==original && editor.string=="4")
        checkQA(fields[0].control(fields[0],textView:editor,doCommandBy:#selector(NSResponder.cancelOperation(_:))))
        window.makeFirstResponder(nil)
        checkQA(m.state==original)
        guard let meter=descendants(view,StereoMeterView.Display.self).first else {checkQA(false);return}
        checkQA(meter.accessibilityRole() == .button && meter.accessibilityLabel() != nil)
        checkQA(meter.accessibilityValue() as? String == "No signal")
        var reading=LevelReading()
        reading.post.left=ChannelLevel(peak:1,power:0.4,truePeak:1.1,maximum:1.1,overload:1)
        meter.consume(reading,1)
        checkQA((meter.accessibilityValue() as? String)?.contains("overload")==true)
        meter.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
            windowNumber:window.windowNumber,context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!)
        checkQA(meter.accessibilityValue() as? String=="No signal")
        if mode != .listen {
            let legends=descendants(view,LegendControl.Button.self)
            checkQA(legends.count>=3 && legends.allSatisfy{$0.accessibilityLabel() != nil && $0.accessibilityValue() != nil})
            checkQA(descendants(view,Tracking.Surface.self).first?.opaqueHelp==true)
            let visible=m.visibleCurves
            legends[0].performClick(nil)
            checkQA(m.visibleCurves != visible)
            legends[0].performClick(nil)
            checkQA(m.visibleCurves == visible && m.state == original)
        }
        let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/ax-"+mode.rawValue+".png"))
        window.contentView=nil
    }
    print("PASS: accessible names, values, Tab traversal, text undo/redo, Escape, meter state, contrast and differentiated graph lines in three views.")
}

@MainActor private func integrationQA() {
    let m = Model()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:folder) }
    m.changeOutput(id:101,sr:44100,name:"Offline",uid:"test-one")
    m.profile.headphoneMix.enabled=true
    checkQA(m.history.past.last?.name == "Crossfeed")
    m.profile.toneSettings.shape=ToneShape(tilt:1.3,pivot:350,contrast:2)
    m.savePreset("Integrated")
    let original=m.profile
    checkQA(m.assign(original,to:"test-two",name:"Offline"))
    checkQA(Model().assignments["test-two"]?.profile==original)
    m.copyToOther()
    for routeChange in [false,true] {
        m.openToneShape()
        let controls=AdvancedControls(m:m,session:m.toneSession)
        let binding=controls.guarded(Binding(get:{m.profile.headphoneMix.percent},set:{m.profile.headphoneMix.percent=$0}))
        m.beginEdit("Feed adjustment")
        binding.wrappedValue=21
        checkQA(m.profile.headphoneMix.percent==21)
        if routeChange {m.changeOutput(id:102,sr:96000,name:"Offline",uid:"test-two")}
        else {m.switchSlot()}
        binding.wrappedValue=27
        checkQA(m.profile==original && m.transaction==nil && !m.showingToneShape)
    }
    let converted=try! RateConversion(original,from:44100,to:96000)
    func gain(_ p:Profile,_ rate:Double,_ f:Double)->Double {
        p.processingBands(at:rate).filter{$0.enabled}.reduce(0){$0+response($1.filter(rate),f,rate)}
    }
    for (i,pair) in converted.residual.enumerated() {
        let hz=20*pow(1000,Double(i)/512)
        let db=gain(converted.copy,96000,hz)-gain(original,44100,hz)
        checkQA(abs(db-pair.0)<1e-8 && abs(db-pair.1)<1e-8)
    }
    m.flushWorking()
    let before=try! TuningBackup.capture(m)
    for badShape in [true,false] {
        var bad=original
        if badShape {bad.toneSettings.shape.tilt=10} else {bad.headphoneMix.percent=95}
        let data=try! JSONEncoder().encode(bad)
        checkQA((try? JSONDecoder().decode(Profile.self,from:data))==nil)
        checkQA(!m.libraryStore.write([bad]))
        var records=before.records
        records["working"]=data
        checkQA((try? TuningBackup(version:1,records:records,draft:m.draft,inactiveDraft:nil).validate())==nil)
    }
    var newer=before.records
    var working=try! JSONSerialization.jsonObject(with:newer["working"]!) as! [String:Any]
    working["futureSetting"]=true
    newer["working"]=try! JSONSerialization.data(withJSONObject:working)
    checkQA((try? TuningBackup(version:1,records:newer,draft:m.draft,inactiveDraft:nil).validate())==nil)
    TuningBackup.simulateWriteFailure=true
    let safety=folder.appendingPathComponent("safety")
    checkQA((try? TuningBackup.replace(m,with:nil,safety:safety))==nil)
    TuningBackup.simulateWriteFailure=false
    checkQA((try? TuningBackup.read(safety).records)==before.records)
    checkQA((try? TuningBackup.capture(m).records)==before.records)
    let note=settings.data(forKey:DeviceStore.notes)
    m.failure=AudioFailure(route:m.intendedRoute,fault:.stalled,output:"Offline")
    try! TuningBackup.replace(m,with:nil,safety:folder.appendingPathComponent("reset"))
    checkQA(m.failure==nil && m.assignments.isEmpty && settings.data(forKey:DeviceStore.notes)==note)
    try! TuningBackup.replace(m,with:before,safety:folder.appendingPathComponent("restore"))
    checkQA(m.profile==original && m.other?.profile==original && m.saved==[original])
    checkQA(m.assign(original,to:"test-three",name:"Offline"))
    let mixed=Data(#"[{"future":1}]"#.utf8)
    settings.set(mixed,forKey:"saved")
    let protected=Model()
    checkQA((try? TuningBackup.replace(protected,with:nil,safety:folder.appendingPathComponent("blocked")))==nil)
    checkQA(settings.data(forKey:"saved")==mixed)
    print("PASS: interrupted crossfeed, 513 rate residuals, protected settings, rollback, retry cancellation and restored UID writes.")
}

@MainActor func runQA() {
    if CommandLine.arguments.contains("--recovery") {
        defer {settings.removePersistentDomain(forName:qaDomain)}
        storageQA()
        recoveryQA()
        return
    }
    defer { settings.removePersistentDomain(forName:qaDomain) }
    if CommandLine.arguments.contains("--stage3"){stageThreeQA();return}
    if CommandLine.arguments.contains("--adoption"){adoptionQA();return}
    if CommandLine.arguments.contains("--stage4"){stageFourQA();return}
    if CommandLine.arguments.contains("--studio"){studioQA();return}
    if CommandLine.arguments.contains("--integration"){integrationQA();return}
    if CommandLine.arguments.contains("--devices"){devicesQA();return}
    if let i=CommandLine.arguments.firstIndex(of:"--imports") {
        nativeImportQA(Array(CommandLine.arguments.dropFirst(i+1)))
        return
    }
    let format=EQNumberFormat()
    for value in ["-2.5","−2,5"," -2,50 "] {
        checkQA((try? format.parse(value)) == -2.5)
    }
    for invalid in ["NaN","inf","-","3,4.5","2dB","1e6",""] {
        checkQA((try? format.parse(invalid)) == nil)
    }
    let m = Model()
    if CommandLine.arguments.contains("--accessibility") {accessibilityQA(m);return}
    var editorChanges=0, meterChanges=0
    let editorObserver=m.objectWillChange.sink {editorChanges+=1}
    let meterObserver=m.peakMeter.objectWillChange.sink {meterChanges+=1}
    let peak=m.peakMeter
    peak.update(0.5,visible:true)
    peak.update(0.501,visible:true)
    checkQA(peak.percent==50 && meterChanges==1)
    peak.update(0.9999,visible:true)
    checkQA(peak.percent==99)
    peak.update(1.2,visible:true)
    checkQA(peak.percent==100)
    peak.update(0,visible:true)
    checkQA(peak.percent==90)
    peak.update(1,visible:false)
    checkQA(meterChanges==4)
    peak.update(0,visible:true)
    checkQA(peak.percent==0 && editorChanges==0 && meterChanges==5)
    editorObserver.cancel();meterObserver.cancel()
    print("PASS: meter isolation, deduplication, clipping, decay and occlusion.")
    func benchmark(_ m:Model) {
        let view=NSHostingView(rootView:Editor(m:m).frame(width:930,height:870))
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:930,height:870),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=view
        view.layoutSubtreeIfNeeded()
        func trial(_ label:String,_ change:(Double)->Void){
            var model=[Double](),ui=[Double]()
            for i in 0..<36 {
                autoreleasepool {
                    let t=CFAbsoluteTimeGetCurrent()
                    change(Double(i))
                    let u=CFAbsoluteTimeGetCurrent()
                    view.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    if i>3 {
                        model.append((u-t)*1000)
                        ui.append((CFAbsoluteTimeGetCurrent()-t)*1000)
                    }
                }
            }
            print(label,"model avg ms",model.reduce(0,+)/32,"with layout avg ms",ui.reduce(0,+)/32,"p95",ui.sorted()[30])
        }
        let before=m.plotRevision,base=m.baseRevision
        trial("strength"){m.draft.strength=$0}
        checkQA(m.plotRevision==before && m.pending)
        m.toneEditing(true)
        trial("bass"){m.profile.toneSettings.bass=$0/10}
        trial("mid"){m.profile.toneSettings.mid = -$0/10}
        m.showFilters=true
        trial("treble + filters"){m.profile.toneSettings.treble=$0/10}
        var five=m.profile.toneSettings
        five.personal=five.personalBands
        five.personal![1].gain=1
        five.personal![3].gain=2
        five.usePersonal=true
        m.profile.toneSettings=five
        let gain=PersonalPanel(m:m).binding(1,\.gain,10)
        trial("five compact"){gain.wrappedValue=$0/10}
        m.editingPersonal=true
        trial("five editor"){gain.wrappedValue = -$0/10}
        m.toneEditing(false)
        checkQA(m.profile.toneSettings.personal?[1].gain == -3.5 && Profile.working==m.profile)
        checkQA(m.baseRevision==base && m.plotRevision>before)
        view.layoutSubtreeIfNeeded()
        let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:image)
        try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-after-drag.png"))
    }
    if CommandLine.arguments.contains("--drag") {
        // In-process AppKit events only. Exercise the inline editor and its
        // tracking loop without moving the system pointer or opening audio.
        m.switchFlat()
        var tone=Tone()
        tone.personal=tone.personalBands
        tone.usePersonal=true
        m.profile.toneSettings=tone
        let host=NSHostingView(rootView:Editor(m:m).frame(width:930,height:870))
        let window=NSWindow(contentRect:NSRect(x:40,y:50,width:930,height:870),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=host
        window.alphaValue=0
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        m.parametricOpen=false
        m.editingPersonal=true
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.5))
        typealias Gain=PersonalGainSlider.Control
        func controls(_ view:NSView)->[Gain]{
            if let slider=view as? Gain {return [slider]}
            return view.subviews.flatMap{controls($0)}
        }
        let sliders=NSApp.windows.compactMap{$0.contentView}.flatMap{controls($0)}
        checkQA(sliders.count==5)
        func fields(_ view:NSView)->[NSTextField]{
            if let field=view as? NSTextField,field.isEditable {return [field]}
            return view.subviews.flatMap{fields($0)}
        }
        func checkFields(){
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.08))
            let displayed=fields(sliders[0].window!.contentView!).map{try? format.parse($0.stringValue)}
            let expected=m.profile.toneSettings.personalBands.flatMap{[$0.hz,$0.gain,$0.q]}
            checkQA(displayed.count==15 && displayed.elementsEqual(expected.map{Optional($0)}))
        }
        let numbers=fields(host).compactMap{$0 as? PrecisionField.Field}
        checkQA(numbers.count==15 && numbers.allSatisfy{!($0.accessibilityLabel() ?? "").isEmpty && $0.isEditable})
        checkQA(numbers.map{$0.config.label}.prefix(3).elementsEqual(["Sub-bass Hz","Sub-bass gain in dB","Sub-bass Q factor"]))
        for (index,slider) in sliders.enumerated() {
            let start=m.state, count=m.history.past.count
            let response=m.prediction.map{$0.0}
            let before=m.profile.toneSettings.personalBands.map{$0.gain}
            let owner=slider.window!
            checkQA(owner === window && slider.isEnabled && slider.numberOfTickMarks==0)
            func mouse(_ type:NSEvent.EventType,_ fraction:Double,_ clicks:Int=1)->NSEvent {
                let location=slider.convert(NSPoint(x:slider.bounds.width*fraction,y:slider.bounds.midY),to:nil)
                return NSEvent.mouseEvent(with:type,location:location,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:owner.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
            }
            var intermediate=Set<Double>()
            owner.sendEvent(mouse(.leftMouseDown,0.5))
            for step in 1...24 {
                owner.sendEvent(mouse(.leftMouseDragged,0.5+Double(step)/80))
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.008))
                for (old,new) in zip(before,m.profile.toneSettings.personalBands.map({$0.gain})) where old != new {
                    intermediate.insert(new)
                }
            }
            owner.sendEvent(mouse(.leftMouseUp,0.83+0.01*Double(index)))
            checkFields()
            let after=m.profile.toneSettings.personalBands.map{$0.gain}
            let delta=zip(before,after).filter{$0 != $1}
            print("Distinct intermediate gains",intermediate.count,"final gains",after)
            checkQA(intermediate.count>=3 && delta.count==1 && delta[0].1>4 && !intermediate.contains(delta[0].1))
            checkQA(delta[0].1==(slider.doubleValue*10).rounded()/10 && Profile.working==m.profile)
            let final=m.state
            checkQA(m.history.past.count==count+1)
            m.travel(redo:false)
            checkQA(m.state==start && m.prediction.map{$0.0}==response)
            m.travel(redo:true)
            checkQA(m.state==final)
            if index==4 {
                owner.sendEvent(mouse(.leftMouseDown,0.5,2))
                owner.sendEvent(mouse(.leftMouseUp,0.5,2))
                checkFields()
                var expected=after
                expected[index]=0
                checkQA(m.profile.toneSettings.personalBands.map{$0.gain}==expected && Profile.working==m.profile)
            }
        }
        let panel=PersonalPanel(m:m)
        panel.binding(0,\.gain,10).wrappedValue=3.5
        panel.binding(1,\.gain,10).wrappedValue = -1.1
        panel.binding(2,\.hz,1).wrappedValue=925
        panel.binding(4,\.q,1000).wrappedValue=0.85
        checkFields()
        m.profile.toneSettings=tone
        checkFields()
        func surface(_ v:NSView)->Tracking.Surface? {
            if let plot=v as? Tracking.Surface {return plot}
            for child in v.subviews {if let found=surface(child) {return found}}
            return nil
        }
        m.editToneCurves=true
        m.showFilters=true
        m.zoom=3
        let original=m.profile.bands
        func dragTone(_ i:Int,_ dx:Double,_ dy:Double,_ flags:NSEvent.ModifierFlags=[],cancel:Bool=false){
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.07))
            let plot=surface(host)!,scale=plot.scale!
            let p=scale.tonePoint(m.toneBand(i)!)
            func send(_ type:NSEvent.EventType,_ point:CGPoint){
                let location=plot.convert(point,to:nil)
                window.sendEvent(NSEvent.mouseEvent(with:type,location:location,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
            }
            let editCount=m.history.past.count
            send(.leftMouseDown,p)
            checkQA(m.selectedTone==i && m.dragAxis==scale.axis)
            let end=CGPoint(x:p.x+dx,y:p.y+dy)
            send(.leftMouseDragged,end)
            if cancel {
                let listener=InspectKeys.Listener()
                listener.model=m
                host.addSubview(listener)
                let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!
                checkQA(listener.handle(escape))
                listener.removeFromSuperview()
            }
            send(.leftMouseUp,end)
            checkQA(m.dragAxis==nil && Profile.working==m.profile && m.profile.bands==original)
            checkQA(m.history.past.count==editCount+(cancel ? 0:1))
        }
        for i in 0..<5 {
            let old=m.profile.toneSettings.personalBands
            dragTone(i,12,i%2==0 ? -18:18)
            let new=m.profile.toneSettings.personalBands
            checkQA(new[i].hz>old[i].hz && new[i].gain != 0 && zip(old,new).filter{$0 != $1}.count==1)
            checkFields()
        }
        let mid=m.toneBand(2)!
        dragTone(2,20,-48,.option)
        checkQA(m.toneBand(2)?.q==2*mid.q && m.toneBand(2)?.hz==mid.hz && m.toneBand(2)?.gain==mid.gain)
        checkFields()
        let savedTone=m.profile.toneSettings
        dragTone(2,15,-12,cancel:true)
        checkQA(m.profile.toneSettings==savedTone)
        let graph=surface(host)!
        let center=graph.scale!.tonePoint(m.toneBand(2)!)
        let doubleClick=NSEvent.mouseEvent(with:.leftMouseDown,location:graph.convert(center,to:nil),
            modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:2,pressure:1)!
        let priorBand=m.toneBand(2)!
        graph.mouseDown(with:doubleClick)
        checkQA(m.toneBand(2)?.gain==0 && m.toneBand(2)?.q==priorBand.q && m.toneBand(2)?.hz==priorBand.hz)
        m.travel(redo:false)
        checkQA(m.profile.toneSettings==savedTone)
        graph.cursorPoint=center
        graph.updateHit([])
        checkQA(m.hoveredTone==2)
        let menu=graph.bandMenu(center)!
        checkQA(!menu.item(withTag:0)!.isEnabled)
        func action(_ tag:Int){graph.bandAction(menu.item(withTag:tag)!)}
        action(1)
        checkQA(m.toneDialog?.band==m.toneBand(2))
        m.toneDialog=nil
        action(4)
        checkQA(m.profile.toneSettings.muted(2) && Profile.working==m.profile && m.profile.toneSettings.filters.count==4)
        action(4)
        checkQA(m.profile.toneSettings==savedTone)
        action(2)
        checkQA(m.toneBand(2)?.gain==0 && m.toneBand(2)?.hz==mid.hz)
        action(3)
        checkQA(m.toneBand(2)==Tone().personalBands[2])
        m.profile.toneSettings=savedTone
        graph.cursorPoint=nil
        graph.updateHit([])
        checkQA(m.hoveredTone==nil)
        snapshot("personal-curves",840,830)
        snapshot("curve-help",845,695)
        let guide=NSHostingView(rootView:ShortcutGuide())
        let helpWindow=NSWindow(contentRect:CGRect(origin:.zero,size:guide.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
        helpWindow.contentView=guide
        guide.layoutSubtreeIfNeeded()
        let bitmap=guide.bitmapImageRepForCachingDisplay(in:guide.bounds)!
        guide.cacheDisplay(in:guide.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-shortcuts.png"))
        print("PASS: curve hover, menu actions, reversible mute, Escape drag rollback.")
        dragTone(2,40,-200,.shift)
        checkQA(m.toneBand(2)?.gain==9 && m.toneBand(2)?.hz==mid.hz)
        m.profile.toneSettings=Tone()
        dragTone(0,40,-12)
        checkQA(m.toneBand(0)?.hz==120 && m.profile.toneSettings.bass>0)
        dragTone(2,30,10)
        checkQA(m.profile.toneSettings.midHz>1000 && m.profile.toneSettings.mid<0)
        m.editToneCurves=false
        checkQA(m.showFilters && m.plotAxis==DBAxis(zoom:3))
        print("PASS: Personal graph drags, Q, Shift, Simple, saved settings and separate parametric controls.")
        m.editingPersonal=false
        window.orderOut(nil)
        print("PASS: five inline drags, persistence and all 15 displayed fields after edits and reset.")
        return
    }
    if CommandLine.arguments.contains("--bench") {
        m.switchFlat()
        benchmark(m)
        return
    }
    func snapshot(_ name:String,_ width:CGFloat,_ height:CGFloat) {
        let savedDevice=m.device
        m.device="Headphones"
        defer { m.device=savedDevice }
        let view=NSHostingView(rootView:Editor(m:m).frame(width:width,height:height))
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:height),styleMask:CommandLine.arguments.contains("--everyday") ? [.titled,.resizable]:[.borderless],backing:.buffered,defer:false)
        window.contentView=view
        view.layoutSubtreeIfNeeded()
        if name=="curve-help" {
            func hover(_ v:NSView){
                if let s=v as? Tracking.Surface {
                    s.cursorPoint=s.scale!.tonePoint(m.toneBand(2)!)
                    s.hit=2
                }
                v.subviews.forEach(hover)
            }
            hover(view)
        }
        if name.hasPrefix("visual-"){
            func inject(_ v:NSView){
                if let display=v as? StereoMeterView.Display {
                    var sample=LevelReading()
                    sample.post.left=ChannelLevel(peak:0.72,power:0.07,truePeak:0.83,maximum:0.91,overload:0)
                    sample.post.right=ChannelLevel(peak:0.5,power:0.033,truePeak:0.61,maximum:0.79,overload:0)
                    sample.pre.left=ChannelLevel(peak:1.12,power:0.12,truePeak:1.3,maximum:1.4,overload:1)
                    sample.pre.right=ChannelLevel(peak:0.92,power:0.08,truePeak:1.08,maximum:1.1,overload:0)
                    sample.gain=0.7
                    display.consume(sample,10)
                    checkQA(display.left.clipped==m.meterPre && display.right.maximum>display.right.hold)
                }
                if !name.hasPrefix("visual-meters"),let surface=v as? HoverSurface {surface.cursorPoint=CGPoint(x:width*0.43,y:surface.bounds.height*0.48)}
                if let trace=v as? SpectrumView.Trace {
                    trace.wantsLayer=true
                    trace.bins=trace.bins.indices.map{Float(-44+16*sin(Double($0)*0.1))}
                    trace.drawBins()
                }
                for child in v.subviews {inject(child)}
            }
            inject(view)
        }
        let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:image)
        let url=URL(fileURLWithPath:".build/qa-\(name).png")
        try! image.representation(using:.png,properties:[:])!.write(to:url)
    }
    if CommandLine.arguments.contains("--everyday") {
        checkQA(m.showGuide && m.workspace == .listen && !m.live)
        m.showGuide=false
        checkQA(!m.live && m.message.isEmpty)
        checkQA(Workspace.initial == .expert)
        checkQA(RunningCopy.identity.contains("1.10.0 (1100) · Preview"))
        func testPrecision() {
            let box = NumberBox(value:Binding(get:{m.profile.bands[0].gain},set:{m.profile.bands[0].gain=$0}),
                                limits:-24...24,step:0.1,label:"Gain",owner:m)
            let field = PrecisionField.Field()
            field.config = box
            let before=m.state
            let count=m.history.past.count
            func scroll(_ flags:CGEventFlags) {
                let event=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:1,wheel2:0,wheel3:0)!
                event.flags=flags
                field.scrollWheel(with:NSEvent(cgEvent:event)!)
            }
            scroll([])
            checkQA(field.pending==nil && m.state==before)
            for _ in 0..<12 {scroll([.maskAlternate,.maskShift])}
            checkQA(field.pending != nil && m.state==before)
            field.finishWheel()
            checkQA(abs(box.value-before.profile.bands[0].gain-0.12)<0.00001 && m.history.past.count==count+1)
            m.travel(redo:false)
            checkQA(m.state==before)
            scroll(.maskAlternate)
            checkQA((try? TuningBackup.capture(m)) == nil)
            m.travel(redo:false)
            field.finishWheel()
            checkQA(m.state==before && m.history.past.count==count)
            let notification=Notification(name:NSControl.textDidEndEditingNotification)
            field.controlTextDidBeginEditing(notification)
            field.stringValue="999"
            field.controlTextDidEndEditing(notification)
            checkQA(box.value==24 && m.history.past.count==count+1)
            field.resetValue()
            checkQA(box.value==0 && m.profile.bands[0].q==before.profile.bands[0].q)
            m.travel(redo:false)
            m.travel(redo:false)
            checkQA(m.state==before)
            print("PASS: ordinary scroll, fine Option-wheel grouping, cancellation, numeric commit, clamping and reset.")
        }
        testPrecision()
        let original=m.state
        let count=m.history.past.count
        m.beginEdit("Strength")
        m.draft.strength=44
        m.choose(.flat)
        m.finishEdit()
        checkQA(m.history.past.count==count+1 && m.profile == .flat)
        m.travel(redo:false)
        checkQA(m.state==original)
        m.device = "Synthetic headphones"
        m.workspace = .calibrate
        m.profile.toneSettings.bass=2
        m.draft.strength=78
        let a=m.state
        m.switchSlot()
        m.profile.toneSettings.mid=3
        let b=m.state
        let history=m.history.past.map(\.id)
        let otherHistory=m.histories[m.key(false)]?.past.map(\.id)
        let entry=Headphones.entries[42]
        m.pin(entry.id)
        checkQA(load("headphoneFavorites",Set<String>()).contains(entry.id))
        m.beginAudition(entry)
        checkQA(m.audition != nil && Profile.working==b.profile && m.state==b)
        m.endAudition()
        checkQA(m.state==b && m.history.past.map(\.id)==history && m.histories[m.key(false)]?.past.map(\.id)==otherHistory)
        m.beginAudition(entry)
        m.endAudition(keep:true)
        checkQA(m.profile==entry.profile && m.history.past.count==history.count+1)
        m.travel(redo:false)
        checkQA(m.state==b)
        m.beginEdit("No change")
        m.finishEdit()
        checkQA(m.history.future.count==1)
        m.profile.toneSettings.mid=4
        checkQA(m.history.future.isEmpty)
        m.toneEditing(true)
        m.profile.toneSettings.mid=8
        m.switchSlot()
        checkQA(m.state==a && m.other?.profile.toneSettings.mid==4)
        m.travel(redo:false)
        checkQA(m.draft.strength != 78 && m.profile==a.profile)
        m.travel(redo:true)
        checkQA(m.state==a)
        m.switchFlat()
        let flat=m.state
        m.draft.strength=55
        let pending=m.state
        m.applyCorrection()
        m.travel(redo:false)
        checkQA(m.state==pending)
        m.travel(redo:false)
        checkQA(m.state==flat)
        m.travel(redo:false)
        checkQA(m.state==a)
        m.beginAudition(entry)
        m.recallDevice("synthetic-B")
        checkQA(m.audition==nil && m.profile==a.profile && m.history.past.isEmpty)
        m.assign(.flat)
        m.beginAudition(entry)
        m.assign(nil)
        checkQA(m.currentAssignment?.profile == .flat)
        m.endAudition(keep:true)
        checkQA(m.state == a && m.audition == nil && !m.message.isEmpty)
        m.message=""
        m.beginAudition(entry)
        m.draft.strength=79
        checkQA(m.audition == nil)
        m.travel(redo:false)
        checkQA(m.state == a)
        m.beginAudition(entry)
        m.endAudition()
        checkQA(m.currentAssignment?.profile == .flat)
        m.profile.bands[0].enabled.toggle()
        m.setAutomaticPreamp(true)
        m.savePreset("Evening")
        m.headroom=2
        m.limiterEnabled=true
        let stored=m.state
        let other=m.other
        let root=URL(fileURLWithPath:".build").appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:root)}
        let safety=root.appendingPathComponent("safety.contourbackup")
        let corrupt=root.appendingPathComponent("bad.contourbackup")
        settings.set(42,forKey:"unrelated")
        do {
            m.beginAudition(entry)
            checkQA((try? TuningBackup.replace(m,with:nil,safety:safety))==nil)
            checkQA(!FileManager.default.fileExists(atPath:safety.path))
            m.endAudition()
            do {try TuningBackup.replace(m,with:nil,safety:root);checkQA(false)} catch {}
            checkQA(m.state==stored && m.saved.count==1)
            try TuningBackup.replace(m,with:nil,safety:safety)
            checkQA(m.saved.isEmpty && m.other==nil && m.favorites.isEmpty && m.profile == .hd && !m.limiterEnabled)
            let backup=try TuningBackup.read(safety)
            try Data((try Data(contentsOf:safety)).dropLast()).write(to:corrupt)
            checkQA((try? TuningBackup.read(corrupt))==nil)
            var orphan=backup.records
            orphan.removeValue(forKey:"otherSlot")
            let missing=TuningBackup(version:1,records:orphan,draft:stored.draft,inactiveDraft:stored.draft)
            checkQA((try? missing.validate())==nil)
            var bad=backup.records
            var broken=stored.profile
            broken.bands[0].kind=40
            bad["working"]=try JSONEncoder().encode(broken)
            let invalid=TuningBackup(version:1,records:bad,draft:stored.draft,inactiveDraft:nil)
            checkQA((try? invalid.validate())==nil)
            checkQA((try? TuningBackup.replace(m,with:backup,safety:safety)) == nil)
            checkQA(m.saved.isEmpty && (try? TuningBackup.read(safety).records) == backup.records)
            try TuningBackup.replace(m,with:backup,safety:root.appendingPathComponent("pre-restore"))
            let roundTrip = try TuningBackup.capture(m)
            checkQA(roundTrip.records == backup.records && roundTrip.inactiveDraft == backup.inactiveDraft)
            checkQA(m.profile==stored.profile && m.draft==stored.draft && m.other?.profile==other?.profile && m.saved.count==1)
            checkQA(m.workspace == .calibrate && m.headroom==2 && m.limiterEnabled && m.favorites.contains(entry.id))
            checkQA(m.currentAssignment?.profile == .flat && settings.integer(forKey:"unrelated")==42)
            let raw=settings.data(forKey:"saved")
            settings.set(Data("bad".utf8),forKey:"saved")
            checkQA((try? TuningBackup.replace(m,with:nil,safety:root.appendingPathComponent("refused")))==nil && settings.data(forKey:"saved")==Data("bad".utf8))
            settings.set(raw,forKey:"saved")
        } catch {print(error);checkQA(false)}
        m.toggleBypass()
        let unchanged=m.state
        m.workspace = .listen
        m.toggleBypass()
        snapshot("listen",930,410)
        m.toggleBypass()
        for mode in Workspace.allCases {
            m.workspace=mode
            checkQA(Workspace.initial==mode && m.state==unchanged && m.bypassed && !m.live)
            snapshot("everyday-"+mode.rawValue,930,m.compactListen ? 410:870)
            m.profile.name=String(repeating:"Long headphone model ",count:6)
            snapshot("minimum-"+mode.rawValue,845,m.compactListen ? 380:695)
            m.profile.name=unchanged.profile.name
        }
        m.expanded=true
        snapshot("expanded",845,695)
        let copied=m.state
        let inactive=m.other!.profile
        m.copyToOther()
        m.switchSlot()
        checkQA(m.profile==copied.profile)
        m.travel(redo:false)
        checkQA(m.profile==inactive)
        m.travel(redo:true)
        checkQA(m.profile==copied.profile)
        m.switchSlot()
        m.recallDevice("history-source")
        m.profile.toneSettings.bass=3
        m.recallDevice("different")
        m.profile.toneSettings.bass=4
        m.recallDevice("history-source")
        let divergent=m.state
        m.travel(redo:false)
        checkQA(m.state == divergent && m.history.past.isEmpty)
        for i in 0..<110 { m.profile.toneSettings.bass=Double(i%9) }
        checkQA(m.history.past.count == 100)
        let final=m.state
        for _ in 0..<100 {m.travel(redo:false)}
        checkQA(m.history.past.isEmpty && m.history.future.count == 100)
        for _ in 0..<100 {m.travel(redo:true)}
        checkQA(m.state==final)
        print("PASS: divergent output recall, history capacity, stale Keep, delayed edit cancellation and byte-exact restore.")
        print("PASS: first use, identity, history, audition, route interruption, favorites, views, reset failure, validated restore and unreadable records.")
        return
    }
    if CommandLine.arguments.contains("--inspect") {
        class KeyWindow:NSWindow {override var isKeyWindow:Bool {true}}
        let w=KeyWindow(contentRect:NSRect(x:0,y:0,width:400,height:100),styleMask:[.borderless],backing:.buffered,defer:false)
        let keys=InspectKeys.Listener()
        keys.model=m
        w.contentView=keys
        let preset=m.profile,selected=m.selected,level=m.preamp
        func key(_ type:NSEvent.EventType,_ flags:NSEvent.ModifierFlags=[],repeatKey:Bool=false)->NSEvent {
            NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,characters:"i",charactersIgnoringModifiers:"i",isARepeat:repeatKey,keyCode:34)!
        }
        checkQA(!keys.handle(key(.keyDown)))
        m.live=true
        m.previewFromMenu(2)
        checkQA(m.inspectingTone==2 && m.menuPreview != nil)
        NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:w)
        checkQA(m.inspecting==nil && m.menuPreview==nil)
        m.previewFromMenu(2)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:4.25))
        checkQA(m.inspecting==nil && m.menuPreview==nil)
        print("PASS: timed Inspect and early cancellation on focus loss.")
        checkQA(!keys.handle(key(.keyDown,.command)))
        let text=NSTextView()
        keys.addSubview(text)
        checkQA(w.makeFirstResponder(text))
        checkQA(!keys.handle(key(.keyDown)))
        w.makeFirstResponder(nil)
        text.removeFromSuperview()
        NSApp.sendEvent(key(.keyDown))
        checkQA(m.inspecting?.id==selected && m.inspecting != nil)
        checkQA(keys.handle(key(.keyDown,repeatKey:true)))
        NSApp.sendEvent(key(.keyUp,.shift))
        checkQA(m.inspecting==nil)
        for name in [NSWindow.didResignKeyNotification,NSWindow.willCloseNotification,NSApplication.willResignActiveNotification,NSMenu.didBeginTrackingNotification] {
            checkQA(keys.handle(key(.keyDown)))
            NotificationCenter.default.post(name:name,object:w)
            checkQA(m.inspecting==nil && !keys.handle(key(.keyDown,repeatKey:true)))
        }
        checkQA(m.beginInspect())
        m.toggleBypass()
        checkQA(m.inspecting==nil && !m.beginInspect())
        m.toggleBypass()
        m.solo(selected)
        checkQA(m.beginInspect())
        m.endInspect()
        checkQA(m.soloID==selected)
        m.solo(nil)
        checkQA(m.beginInspect())
        m.live=false
        checkQA(m.inspecting==nil && m.profile==preset && m.selected==selected && m.preamp==level)
        w.contentView=nil
        let editor=NSHostingView(rootView:Editor(m:m).frame(width:930,height:870))
        w.setContentSize(NSSize(width:930,height:870))
        w.contentView=editor
        m.parametricOpen=true
        m.live=true
        editor.layoutSubtreeIfNeeded()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        NSApp.sendEvent(key(.keyDown))
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        checkQA(m.inspecting?.id==selected && m.inspecting != nil)
        snapshot("inspect",930,870)
        NSApp.sendEvent(key(.keyUp))
        m.rate=44100
        let panel=PersonalPanel(m:m)
        var tone=Tone()
        tone.personal=tone.personalBands
        tone.usePersonal=true
        m.profile.toneSettings=tone
        m.editingPersonal=true
        func expectInspect(_ hz:Double,_ q:Double){
            let actual=inspectTestFilter()
            let omega=2*Double.pi*hz/m.rate
            let alpha=sin(omega)/(2*q)
            print("Inspect expected",hz,q,"got",m.inspecting?.hz ?? 0,m.inspecting?.q ?? 0)
            checkQA(m.inspecting?.hz==hz && m.inspecting?.q==q)
            checkQA(abs(actual.a1+2*cos(omega)/(1+alpha))<1e-10)
            checkQA(abs(actual.a2-(1-alpha)/(1+alpha))<1e-10)
        }
        for (i,band) in tone.personalBands.enumerated(){
            panel.hover(i,true)
            NSApp.sendEvent(key(.keyDown))
            expectInspect(band.hz,band.q)
            NSApp.sendEvent(key(.keyUp))
            panel.hover(i,false)
            checkQA(inspectTestFilter().b0==0)
        }
        checkQA(m.profile.toneSettings==tone && m.selected==selected)
        panel.binding(3,\.hz,1).wrappedValue=3481
        panel.binding(3,\.q,1000).wrappedValue=2.375
        NSApp.sendEvent(key(.keyDown))
        expectInspect(3481,2.375)
        for i in [4,0,3,2,1] {
            panel.hover(i,true)
            let band=m.profile.toneSettings.personalBands[i]
            expectInspect(band.hz,band.q)
            panel.hover(i,false)
        }
        NSApp.sendEvent(key(.keyUp))
        m.profile.toneSettings=Tone(midHz:830)
        for (i,hz,q) in [(0,120.0,0.707),(2,830.0,0.8),(4,4000.0,0.707)] {
            panel.hover(i,true)
            NSApp.sendEvent(key(.keyDown))
            expectInspect(hz,q)
            NSApp.sendEvent(key(.keyUp))
            panel.hover(i,false)
        }
        for b in [preset.bands[3],preset.bands[0]] {
            m.selected=b.id
            NSApp.sendEvent(key(.keyDown))
            expectInspect(b.hz,b.q)
            NSApp.sendEvent(key(.keyUp))
        }
        checkQA(m.inspecting==nil)
        m.live=false
        w.contentView=nil
        print("PASS: Inspect keyboard, typing, focus loss, Solo, bypass, Live EQ and preset preservation.")
        return
    }
    if CommandLine.arguments.contains("--graph") {
        m.switchFlat()
        let initial=m.profile
        // Exercise the real plot surface through insertion and removal of the
        // curve guide. Reduced Motion and offscreen hosts may skip all frames.
        do {
            let host = NSHostingView(rootView: Editor(m:m).frame(width:930,height:870))
            let window = NSWindow(contentRect: CGRect(x:0,y:0,width:930,height:870),
                                  styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView = host
            window.alphaValue = 0
            window.orderBack(nil)
            defer { window.orderOut(nil) }
            func surface(_ view: NSView) -> HoverSurface? {
                if let plot = view as? HoverSurface { return plot }
                for child in view.subviews {
                    if let plot = surface(child) { return plot }
                }
                return nil
            }
            func settledSize() -> CGSize {
                RunLoop.main.run(until: Date(timeIntervalSinceNow:0.55))
                host.layoutSubtreeIfNeeded()
                return surface(host)?.bounds.size ?? .zero
            }
            let original = settledSize()
            m.editToneCurves = true
            let editing = settledSize()
            checkQA(editing.height > 0 && editing.height < original.height && editing.width == original.width)
            m.editToneCurves = false
            checkQA(settledSize() == original && m.profile == initial)
            print("PASS: curve guide opens and restores plot geometry without changing tuning.")
        }
        let legend=NSHostingView(rootView:PlotTools(m:m).legend(.predicted))
        let legendWindow=NSWindow(contentRect:CGRect(origin:.zero,size:legend.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
        legendWindow.contentView=legend
        legendWindow.alphaValue=0
        legendWindow.orderBack(nil)
        legend.layoutSubtreeIfNeeded()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.1))
        func clickLegend(_ flags:NSEvent.ModifierFlags){
            for type:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
                let point=CGPoint(x:legend.bounds.midX,y:legend.bounds.midY)
                let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:legendWindow.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                NSApp.sendEvent(event)
            }
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        }
        clickLegend(.option)
        print("Option click",m.visibleCurves)
        checkQA(m.visibleCurves==[.predicted])
        clickLegend(.option)
        checkQA(m.visibleCurves==[.target,.predicted])
        clickLegend([])
        checkQA(m.visibleCurves==[.target])
        clickLegend([])
        legendWindow.orderOut(nil)
        checkQA(m.visibleCurves==[.target,.predicted])
        m.selectCurve(.combined,isolate:false)
        m.selectCurve(.measured,isolate:false)
        let all=m.visibleCurves
        checkQA(all.count==4)
        m.showFilters=true
        for curve in GraphCurve.allCases {
            m.selectCurve(curve,isolate:true)
            checkQA(m.visibleCurves==[curve] && !m.showFilters)
        }
        m.selectCurve(.combined,isolate:true)
        checkQA(m.visibleCurves==all && m.showFilters)
        m.zoom=12
        m.showLevels=false
        m.showSpectrum=true
        m.resetGraph()
        checkQA(m.zoom==0 && m.showLevels && !m.showSpectrum && !m.showFilters)
        checkQA(m.visibleCurves==[.target,.predicted] && initial==m.profile)
        let trim=m.preamp
        m.setAutomaticPreamp(false)
        checkQA(!m.profile.auto && m.preamp==trim)
        m.profile.trim = -3
        checkQA(m.playbackTrim == -3)
        m.setAutomaticPreamp(true)
        checkQA(m.preamp==trim)
        m.openAdvanced()
        m.fitDraft.limits.limit=2
        m.fitDraft.limits.cutLimit=4
        m.editingFit=false
        checkQA(m.draft==m.applied)
        m.openAdvanced()
        checkQA(m.fitDraft.limits==m.applied)
        m.fitDraft.limits.limit=3
        m.fitDraft.limits.cutLimit=5
        m.applyAdvanced()
        checkQA(m.applied.limit==3 && m.applied.cutLimit==5)
        m.showLevels=true
        m.limiterEnabled=true
        m.truePeak=true
        m.live=true
        m.showSpectrum=true
        m.editingPersonal=true
        var tone=Tone()
        tone.personal=tone.personalBands
        tone.usePersonal=true
        m.profile.toneSettings=tone
        snapshot("visual-meters-redesign",930,870)
        m.visibleCurves=all
        m.profile.bands[0].channel=1
        m.solo(m.profile.bands[0].id)
        m.emphasis = .predicted
        snapshot("visual-split",845,695)
        m.solo(nil)
        m.live=false
        print("PASS: legend, isolation, reset, preamp, advanced limit cancel/apply and split layout.")
        return
    }
    if CommandLine.arguments.contains("--inline") {
        m.switchFlat()
        m.showLevels=true
        m.parametricOpen=false
        m.editingPersonal=false
        snapshot("inline-simple",845,695)
        m.editingPersonal=true
        var t=Tone()
        t.personal=t.personalBands
        t.personal![0].gain=3.5
        t.personal![1].gain=2.7
        t.usePersonal=true
        m.profile.toneSettings=t
        m.hoveredTone=0
        let saved=m.profile
        checkQA(m.previewTone==t.personal![0])
        snapshot("inline-small",845,695)
        m.parametricOpen=true
        snapshot("inline-both",930,870)
        m.editingPersonal=false
        m.hoveredTone=nil
        snapshot("inline-compact",930,870)
        checkQA(!load("inlinePersonal",true) && load("parametricOpen",false))
        m.parametricOpen=false
        checkQA(!load("parametricOpen",true) && m.profile==saved && m.previewTone==nil)
        print("PASS: independent section preferences and non-destructive hover.")

        return
    }
    if CommandLine.arguments.contains("--listening") {
        let hybrid=CommandLine.arguments.contains("--hybrid")
        if hybrid {m.changeEditor(true)}
        func labShots(_ page:String){
            guard hybrid else {return}
            for dark in [false,true] {
                m.studioDark=dark
                for (w,h) in [(845,380),(930,870),(1440,960)] {
                    _=studioCapture(StudioLab(m:m),(dark ? "Graphite":"Porcelain")+"-"+page+"-"+String(w),dark:dark,width:CGFloat(w),height:CGFloat(h))
                }
            }
            m.studioDark=false
        }
        if hybrid {m.studioDark=false}
        for k in 0...10 {
            var score=BlindScore(test:Array(repeating:true,count:10))
            for i in 0..<10 {
                checkQA(score.result==nil)
                score.submit(b:i<k,trial:i)
                score.submit(b:true,trial:i)
            }
            let result=score.result!
            checkQA(result.correct==k && result.probability==Double([1024,1023,1013,968,848,638,386,176,56,11,1][k])/1024)
            if k>=8 {print("PASS: \(k)/10 p=\(result.probability)")}
        }
        for (rate,expected) in [(44100,[0,88,157]),(48000,[0,96,165]),(96000,[0,192,261])] {
            m.rate=Double(rate)
            for mode in 0...2 {
                m.limiterEnabled=mode>0
                m.truePeak=mode==2
                checkQA(m.pathFrames==expected[mode])
                print(rate,m.pathDelay)
            }
        }
        m.rate=44100
        m.limiterEnabled=false
        m.workspace = .listen
        m.choose(Profile(name:"Secret Cedar",bands:[],auto:false,trim:-2))
        m.switchSlot()
        m.choose(Profile(name:"Secret Pine",bands:[Band(hz:1000,gain:6)],auto:false,trim:-10))
        m.toggleBypass()
        m.adaptiveMatch=false
        m.matchAB=false
        m.simulatedStart={0}
        m.startLive()
        checkQA(m.live)
        if hybrid {
            checkQA(m.dryPath && m.stageStatus(.parametric)=="Skipped")
            m.toggleBypass()
            checkQA(!m.dryPath && m.stageStatus(.parametric)=="1 filter")
            m.toggleBypass()
        }
        let before=m.state, other=m.other!.profile, history=m.history.past.count
        let prefs=settings.persistentDomain(forName:qaDomain)! as NSDictionary
        let initial=comparisonTestGain()
        let a=m.frozen(other),b=m.frozen(m.profile)
        let target=min(a.level,b.level)
        checkQA(a.gain(to:target)<=a.trim && b.gain(to:target)<=b.trim)
        m.showListening=true
        snapshot("blind-setup",845,380);labShots("Setup")
        m.startBlind()
        let bits=[true,false,false,true,false,true,true,true,false,true]
        m.blind!.score=BlindScore(test:bits)
        func settle()->Double {
            let result=comparisonTestGain()
            m.pollBlind()
            checkQA(m.blind?.pending==nil)
            return result
        }
        let gainA=settle()
        m.listen(.b)
        let gainB=settle()
        checkQA(abs(gainA-a.gain(to:target))<0.001 && abs(gainB-b.gain(to:target)-6)<0.001)
        m.switchSlot();m.toggleBypass();m.travel(redo:false);m.copyToOther()
        checkQA(!m.beginInspect() && m.usingB && m.bypassed && !m.matchAB)
        for i in bits.indices {
            m.listen(.x)
            m.answerBlind(b:true,trial:i)
            checkQA(m.blind?.score.answered==i)
            checkQA(abs(settle()-(bits[i] ? gainB:gainA))<0.00001)
            if i==0 {snapshot("blind-x",845,380);labShots("Trial")}
            m.answerBlind(b:bits[i],trial:i)
            m.answerBlind(b:bits[i],trial:i)
            _=settle()
        }
        checkQA(m.blindResult?.correct==10 && m.blind==nil)
        checkQA(m.blindResult?.references?.a==other && m.blindResult?.references?.b==m.profile)
        snapshot("blind-result",845,380);labShots("Results")
        let completed=m.blindResult!
        m.showListening=false
        checkQA(abs(initial-comparisonTestGain())<0.0001)
        m.startBlind();_=settle();m.listen(.x);m.cancelBlind()
        checkQA(abs(initial-comparisonTestGain())<0.0001 && m.blind==nil)
        checkQA(m.state==before && m.other?.profile==other && m.history.past.count==history)
        checkQA(prefs.isEqual(to:settings.persistentDomain(forName:qaDomain)!))
        let size=NSSize(width:845,height:380)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let path=NSHostingView(rootView:SignalPath(m:m,meter:m.peakMeter).background(Color(white:0.068)).preferredColorScheme(.dark))
        window.contentView=path
        window.setContentSize(NSSize(width:610,height:570))
        path.layoutSubtreeIfNeeded()
        let bitmap=path.bitmapImageRepForCachingDisplay(in:path.bounds)!
        path.cacheDisplay(in:path.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-signal-path.png"))
        let host=NSHostingView(rootView:Editor(m:m).environment(\.accessibilityEnabled,true).frame(width:size.width,height:size.height))
        window.contentView=host
        window.setContentSize(size)
        func refreshHost(){
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        }
        refreshHost()
        m.showListening=true
        refreshHost()
        checkQA(m.showListening)
        m.startBlind()
        _=settle()
        m.listen(.x);_=settle()
        refreshHost()
        func labels(_ element:Any)->[String] {
            // SwiftUI exposes AX selectors without formal protocol conformance.
            guard let item=element as? NSObject else {return []}
            func attribute(_ key:String)->AnyObject? {
                let selector=NSSelectorFromString(key)
                guard item.responds(to:selector) else {return nil}
                return item.perform(selector)?.takeUnretainedValue()
            }
            let keys=["accessibilityLabel","accessibilityHelp","accessibilityTitle","accessibilityValue"]
            let children=attribute("accessibilityChildren") as? [Any] ?? []
            return keys.compactMap{attribute($0) as? String}+children.flatMap(labels)
        }
        let ax=labels(host)
        if hybrid {
            let current=m.blind!
            func publicTree(_ bit:Bool)->([String],Data){
                m.blind!.score=BlindScore(test:Array(repeating:bit,count:10))
                refreshHost()
                let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
                host.cacheDisplay(in:host.bounds,to:bitmap)
                return (labels(host),bitmap.representation(using:.png,properties:[:])!)
            }
            let left=publicTree(false),right=publicTree(true)
            checkQA(!left.0.isEmpty && left.0==right.0 && left.1==right.1)
            m.blind=current
            print("PASS: opposite hidden keys produce identical trial pixels and accessibility labels.")
        }
        print("Blind accessibility",ax)
        checkQA(!ax.contains{$0.contains("Secret") || $0.contains("dB") || $0.contains("Signal Path") || $0.contains("QA Output")})
        checkQA(["Listen to A","Listen to B","Listen to X","X is A","X is B","Cancel test"].allSatisfy(ax.contains))
        m.listen(.a)
        window.close()
        checkQA(m.blind==nil && m.live && abs(initial-comparisonTestGain())<0.0001)
        print("PASS: titled window close, accessible listening controls and hidden names.")
        m.startBlind();m.interruptBlind()
        checkQA(!m.live && m.blind==nil)
        m.startLive();m.startBlind()
        m.checkStream(0,health:-1,now:0)
        checkQA(!m.live && m.blind==nil && m.failure != nil)
        m.startLive();m.startBlind()
        m.changeOutput(id:1,sr:48000,name:"QA Output",uid:"qa-main")
        checkQA(!m.live && m.blind==nil)
        m.changeOutput(id:1,sr:44100,name:"QA Output",uid:"qa-main")
        m.startLive();m.startBlind()
        m.changeOutput(id:0,sr:0,name:"Disconnected",uid:"")
        checkQA(!m.live && m.blind==nil)
        m.choose(.flat)
        checkQA(completed.references?.a==other && completed.references?.b==before.profile)
        print("PASS: blind score, rendered X, attenuation, restoration, duplicate answers, sleep, fault, rate and disconnect.")
        return
    }
    if CommandLine.arguments.contains("--levels") {
        var strip=StereoMeterView.Strip()
        strip.update(ChannelLevel(peak:1,power:0.01,truePeak:1,maximum:1,overload:0),1,0)
        checkQA(strip.peak==0 && strip.hold==0 && abs(strip.rms+20)<0.001)
        strip.update(ChannelLevel(),2.9,1.9)
        checkQA(strip.hold==0 && strip.peak < -40)
        strip.update(ChannelLevel(),3.1,0.2)
        checkQA(strip.hold<0)
        checkQA(m.showLevels && !m.showMeasured && !m.showSum && !m.showFilters && m.showPrediction)
        m.showLevels=false
        checkQA(!load("showLevels",true))
        m.showLevels=true
        m.switchFlat()
        checkQA(m.showTarget && m.showPrediction && !m.showSum && !m.showMeasured && !m.showFilters)
        m.limiterEnabled=true
        m.truePeak=true
        m.live=true
        snapshot("visual-meters",930,870)
        m.meterPre=true
        m.showSpectrum=true
        snapshot("visual-meters-small",845,695)
        m.meterGR=false
        m.expanded=true
        snapshot("visual-meters-wide",1180,780)
        m.live=false
        checkQA(load("showLevels",false) && load("meterPre",false) && !load("meterGR",true))
        print("PASS: meter hold, decay, RMS, pre/post selection, saved preferences and layouts.")
        return
    }
    if CommandLine.arguments.contains("--match-ab") {
        func near(_ value:Double,_ expected:Double,line:Int = #line){
            checkQA(abs(value-expected)<1e-8,line:line)
        }
        m.rate=44100
        let a=Profile(name:"A",bands:[],auto:false,trim:-2)
        let b=Profile(name:"B",bands:[],auto:false,trim:-4.5)
        m.choose(a)
        checkQA(!m.matchAB && m.other==nil)
        m.matchAB=true
        near(m.comparisonDB,0)
        m.switchSlot()
        near(m.comparisonDB,0)
        m.choose(b)
        near(m.comparisonDB,0)
        m.switchSlot()
        near(m.comparisonDB,-2.5)
        near(m.playbackTrim,-4.5)
        near(m.preamp,-2)
        near(m.dryGain,-4.5)
        checkQA(m.profile==a && m.other?.profile==b)
        func rendered(_ expected:Double,line:Int = #line){
            let db=comparisonTestGain()
            print("Rendered slot",m.slotName,"bypass",m.bypassed,"match",m.matchAB,"gain",db)
            checkQA(abs(db-expected)<0.00001,line:line)
        }
        rendered(-4.5)
        m.toggleBypass()
        rendered(-4.5)
        m.switchSlot()
        rendered(-4.5)
        m.switchSlot()
        rendered(-4.5)
        m.matchAB=false
        rendered(-2)
        m.matchAB=true
        rendered(-4.5)
        snapshot("matched-ab",845,695)
        let restored=Model()
        checkQA(restored.matchAB && restored.profile==a && restored.other?.profile==b)
        near(restored.comparisonDB,-2.5)
        m.adaptiveMatch=true
        m.toggleBypass()
        m.switchSlot()
        checkQA(!m.bypassed && m.profile==b)
        near(m.playbackTrim,-4.5)
        m.switchSlot()
        near(m.comparisonDB,-2.5)
        m.matchAB=false
        near(m.playbackTrim,-2)
        near(m.dryGain,-2)
        m.matchAB=true
        m.copyToOther()
        near(m.comparisonDB,0)
        m.profile.trim=1
        near(m.comparisonDB,-3)
        near(m.excess,0)
        m.profile.trim=3
        m.copyToOther()
        m.profile.trim=5
        near(m.comparisonDB,-2)
        near(m.dryGain,0)
        near(m.excess,3)
        var shaped=Profile(name:"Shaped",bands:[
            Band(hz:140,gain:4,q:1,channel:1),
            Band(hz:3000,gain:-5,q:2,channel:2),
            Band(hz:1500,gain:24,q:1,enabled:false)])
        var tone=Tone(bass:2,mid:-1,treble:1.5)
        tone.personal=tone.personalBands
        tone.personal![1].gain=1.7
        tone.personal![3].gain=2.2
        tone.usePersonal=true
        shaped.toneSettings=tone
        m.choose(shaped)
        m.copyToOther()
        m.choose(Profile(name:"Unity",bands:[],auto:false))
        m.limiterEnabled=true
        m.truePeak=true
        m.headroom=1.5
        for rate in [32000.0,44100,48000,96000,192000] {
            m.rate=rate
            m.update()
            let level=m.comparisonDB
            checkQA(level < -1.5)
            m.switchSlot()
            near(m.referenceDB,level)
            near(m.comparisonDB,0)
            checkQA(m.profile==shaped)
            m.switchSlot()
            near(m.comparisonDB,level)
        }
        m.choose(Profile(name:"Audition",bands:[Band(hz:400,gain:-1)],auto:false))
        let offset=m.comparisonDB
        checkQA(offset<0)
        m.solo(m.profile.bands.first!.id)
        near(m.comparisonDB,0)
        m.solo(nil)
        near(m.comparisonDB,offset)
        m.savePreset("Unmatched export")
        checkQA(m.saved.last?.trim==0 && m.preamp==0)
        m.live=true
        snapshot("matched-ab-live",845,695)
        m.toggleBypass()
        snapshot("matched-ab-bypass",845,695)
        m.toggleBypass()
        near(m.comparisonDB,offset)
        m.live=false
        m.matchAB=false
        checkQA(!Model().matchAB)
        print("PASS: A/B level matching, swaps, solo, bypass, persistence, copy, edits, rate and protection changes.")
        return
    }
    checkQA(!m.live && m.profile == .hd && !m.dirty)
    m.rate=44100
    m.refreshFit()
    m.choose(.hd)
    checkQA(m.preamp == -6.4 && m.profile.bands.count==10)
    snapshot("default",930,870)
    let manual=m.recommendedTrim
    m.headroom=1.5
    checkQA(m.preamp == -6.4 && abs(m.recommendedTrim-manual+1.5)<0.001)
    m.headroom=0
    m.switchFlat()
    checkQA(m.showPrediction && !m.showFilters && m.draft.limit==6 && m.preamp >= -6)
    snapshot("flat",930,870)
    let autoTrim=m.preamp
    m.limiterEnabled=true
    checkQA(abs(m.preamp-autoTrim+0.5)<0.001)
    checkQA(!m.truePeak)
    m.truePeak=true
    checkQA(load("truePeak",false) && abs(m.preamp-autoTrim+0.8)<0.001)
    checkQA(abs(m.limiterDelay-157.0/44.1)<0.001)
    m.peakMeter.protection(0.5,0,0.8)
    checkQA(m.peakMeter.maxTruePeak.hasSuffix("dBTP"))
    m.peakMeter.reset()
    checkQA(m.peakMeter.maxTruePeak=="—")
    m.headroom=1
    checkQA(abs(m.preamp-autoTrim+1)<0.001)
    let protectionView=NSHostingView(rootView:OutputProtection(m:m,meter:m.peakMeter))
    let protectionWindow=NSWindow(contentRect:CGRect(origin:.zero,size:protectionView.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
    protectionWindow.contentView=protectionView
    protectionView.layoutSubtreeIfNeeded()
    let shot=protectionView.bitmapImageRepForCachingDisplay(in:protectionView.bounds)!
    protectionView.cacheDisplay(in:protectionView.bounds,to:shot)
    try! shot.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-protection.png"))
    m.truePeak=false
    m.ceilingDB = -2
    checkQA(abs(m.preamp-autoTrim+2)<0.001)
    checkQA(load("limiterEnabled",false) && load("extraHeadroom",Double.zero)==1)
    m.ceilingDB = -0.5
    m.limiterEnabled=false
    m.headroom=0
    checkQA(m.preamp==autoTrim)
    print("PASS: protection settings, manual preservation, margin and ceiling interaction.")
    let normal=m.profile
    m.profile.toneSettings.bass=4
    let unsoloed=m.profile
    let priorCurve=m.eqAt(64)
    let isolated=m.profile.bands[0]
    m.solo(isolated.id)
    checkQA(m.profile==unsoloed && m.shapes.count==1 && m.soloIndex==0)
    for f in [25.0,100,1200,6000] {
        let expected=response(isolated.filter(m.rate),f,m.rate)
        checkQA(abs(m.eqAt(f).0-expected)<1e-8)
    }
    m.zoom=6
    let scale=PlotScale(size:CGSize(width:900,height:300),axis:m.plotAxis,top:24000)
    checkQA(scale.db(18)==6 && scale.db(270) == -6 && scale.frequency(44)==10)
    checkQA(abs(scale.frequency(456)-sqrt(240000))<1e-8)
    m.showSpectrum=true;m.live=true
    snapshot("visual-compact",845,695)
    m.expanded=true
    snapshot("visual-expanded",1280,800)
    m.expanded=false
    m.solo(nil)
    checkQA(m.profile==unsoloed && abs(m.eqAt(64).0-priorCurve.0)<1e-8)
    m.solo(isolated.id)
    m.toggleBypass()
    checkQA(m.soloID==nil && m.bypassed)
    m.solo(isolated.id)
    checkQA(!m.bypassed)
    m.profile.bands[0].enabled=false
    checkQA(m.soloID==nil)
    m.live=false;m.zoom=0;m.showSpectrum=false
    m.choose(normal)
    print("PASS: solo, tone restoration, bypass, disabled filters, plot zoom and hover coordinates.")

    snapshot("ab-small",845,695)
    // B clones the active settings once, then keeps independent edits.
    let initial=m.profile, originalPrevious=m.previous
    checkQA(!m.usingB && !m.bypassed && m.other==nil)
    m.switchSlot()
    checkQA(m.usingB && m.profile==initial)
    m.profile.toneSettings.bass=4
    m.draft.strength=60
    m.previous = .flat
    let alternative=m.profile
    m.toggleBypass()
    checkQA(m.bypassed && m.dryGain<0 && m.profile==alternative)
    snapshot("bypass",845,695)
    m.live=true
    checkQA(!m.adaptiveMatch)
    m.peakMeter.showMatch(MatchReading(dryLUFS:0,wetLUFS:0,gainDB:m.dryGain,mode:4))
    checkQA(m.peakMeter.matchText.contains("IEC fixed"))
    snapshot("iec",845,695)
    m.adaptiveMatch=true
    checkQA(load("adaptiveMatch",false) && m.bypassed && m.profile==alternative)
    m.peakMeter.showMatch(MatchReading(dryLUFS:-18,wetLUFS:-24,gainDB:-6,mode:2))
    checkQA(m.peakMeter.matchText.contains("LUFS match"))
    snapshot("lufs",845,695)
    m.adaptiveMatch=false
    m.live=false
    m.switchSlot()
    checkQA(!m.bypassed && !m.usingB && m.profile==initial && !m.pending && m.previous==originalPrevious)
    m.switchSlot()
    checkQA(m.profile==alternative && m.pending && m.draft.strength==60 && m.previous == .flat)
    m.switchSlot()
    let reloadedSlots=Model()
    // Compare identical profiles at the fixture rate. A device at another
    // rate legitimately triggers a refit when the saved slot is selected.
    reloadedSlots.rate=m.rate
    checkQA(!reloadedSlots.bypassed && !reloadedSlots.usingB && reloadedSlots.other?.profile==alternative)
    reloadedSlots.switchSlot()
    checkQA(reloadedSlots.usingB && reloadedSlots.profile==alternative)
    reloadedSlots.switchSlot()
    m.copyToOther()
    checkQA(m.other?.profile==initial)
    m.update()
    checkQA(abs(referenceLevelDB([(0,0)],preamp:-6,weights:[1])+6)<1e-10)
    checkQA(abs(referenceLevelDB([(6,6)],preamp:-8,weights:[1])+2)<1e-10)
    checkQA(referenceLevelDB([(6,6)],preamp:1,weights:[1])==7)
    checkQA(abs(referenceLevelDB([(0,-100)],preamp:0,weights:[1])+3.01029995664)<1e-8)
    let weighted=referenceLevelDB([(10,10),(0,0)],preamp:-12,weights:[1,9])
    checkQA(abs(weighted-(-12+10*log10(1.9)))<1e-9)
    print("PASS: A/B, drafts, previous presets, persistence, bypass and stereo power matching.")
    let oldConfig=Data(#"{"strength":100,"target":"Flat","limit":6,"custom":[0,0,0,0,0]}"#.utf8)
    checkQA((try? JSONDecoder().decode(Correction.self,from:oldConfig))==Correction())
    let clean=m.profile
    m.openAdvanced()
    m.fitDraft.tuning=FitMode.natural.defaults
    m.editingFit=false
    checkQA(m.profile==clean && !m.pending)
    let advancedPanel=AdvancedFitEditor(edit:m.fitDraft,strength:100,rate:m.rate,cancel:{},apply:{})
    let host=NSHostingView(rootView:advancedPanel)
    let panelWindow=NSWindow(contentRect:CGRect(origin:.zero,size:host.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
    panelWindow.contentView=host
    host.layoutSubtreeIfNeeded()
    let preview=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
    host.cacheDisplay(in:host.bounds,to:preview)
    try! preview.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-advanced.png"))
    for mode in FitMode.allCases {
        let option=mode.defaults
        checkQA(option.preset==mode)
        m.openAdvanced()
        m.fitDraft.tuning=option
        m.applyAdvanced()
        checkQA(m.profile.correction?.options==option && !m.pending)
        if mode == .precise {checkQA(m.profile==clean)}
        if mode == .conservative {snapshot("conservative",845,695)}
        let data=try! JSONEncoder().encode(m.profile)
        checkQA((try? JSONDecoder().decode(Profile.self,from:data))==m.profile)
        let high=m.curves.indices.filter{m.frequencies[$0]>15000}.map{abs(m.curves[$0].0)}.max()!
        print("Advanced",mode.rawValue,m.profile.bands.count,"bands, max correction above 15 kHz",high)
        if mode != .precise {checkQA(high<0.5)}
        for rate in [32000.0,44100,96000] {
            let fit=Profile.fitted(rate,m.applied)
            checkQA(!fit.bands.isEmpty && fit.bands.allSatisfy{$0.hz>=option.low && $0.hz<=min(rate*0.499,option.high)})
            let filters=fit.bands.map{$0.filter(rate)}
            for i in 0...4096 {
                let db=filters.reduce(0.0){$0+response($1,rate*Double(i)/8192,rate)}
                checkQA(db.isFinite && db<=6.00001)
            }
        }
    }
    let restricted=FitOptions(low:200,high:4000,smoothing:.sixth,weights:[100,80,50,30,10,0])
    checkQA(restricted.amount(100)==0 && restricted.amount(600)==0.5 && restricted.amount(4100)==0)
    checkQA(abs(restricted.amount(sqrt(600*2500))-0.4)<1e-9)
    checkQA(restricted.measurement() != FitOptions().measurement())
    m.fitDraft.tuning=restricted
    m.applyAdvanced()
    checkQA(!m.profile.bands.isEmpty && m.profile.bands.allSatisfy{$0.hz>=200 && $0.hz<=4000})
    m.switchSlot()
    checkQA(m.profile==clean)
    m.switchSlot()
    checkQA(m.applied.advanced==restricted)
    m.fitDraft.tuning=FitOptions(weights:Array(repeating:0,count:6))
    m.applyAdvanced()
    checkQA(m.profile.bands.isEmpty)
    m.fitDraft.tuning=FitOptions()
    m.applyAdvanced()
    print("PASS: Advanced modes, range, smoothing, anchor strength, limits, old presets and A/B.")
    func verifyLimits(_ config:Correction,_ rate:Double) {
        let result=Profile.fitted(rate,config)
        let filters=result.bands.map{$0.filter(rate)}
        var low=0.0,high=0.0
        for i in 0...16384 {
            let hz=rate*Double(i)/32768
            let gain=filters.reduce(0.0){$0+response($1,hz,rate)}
            checkQA(gain.isFinite)
            low=min(low,gain)
            high=max(high,gain)
        }
        let cut=config.cutLimit!
        checkQA(low >= -cut-0.00001 && high<=config.limit+0.00001)
        if cut==0 && config.limit==0 {checkQA(filters.isEmpty)}
        else if config.target == .flat {
            if cut>0 {checkQA(low < -0.1)}
            if config.limit>0 {checkQA(high>0.1)}
        }
    }
    for rate in [32000.0,44100,48000,96000] {
        for (boost,cut) in [(0.0,0.0),(0,2),(4,0),(2.5,1.5),(6,10),(15,0.5)] {
            verifyLimits(Correction(limit:boost,cutLimit:cut),rate)
        }
        for mode in FitMode.allCases {
            verifyLimits(Correction(target:.harman,limit:3,advanced:mode.defaults,cutLimit:2),rate)
        }
        print("Independent boost and cut limits PASS",rate)
    }
    m.draft=Correction(target:.custom,limit:12.5,advanced:FitMode.conservative.defaults,cutLimit:10.5)
    checkQA(m.pending && m.profile==clean)
    snapshot("limit-small",845,695)
    let limits=CorrectionLimits(draft:.constant(m.draft),done:{}).background(panel)
    let limitsHost=NSHostingView(rootView:limits)
    let limitsWindow=NSWindow(contentRect:CGRect(origin:.zero,size:limitsHost.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
    limitsWindow.contentView=limitsHost
    limitsHost.layoutSubtreeIfNeeded()
    let limitsImage=limitsHost.bitmapImageRepForCachingDisplay(in:limitsHost.bounds)!
    limitsHost.cacheDisplay(in:limitsHost.bounds,to:limitsImage)
    try! limitsImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-limits.png"))
    m.applyCorrection()
    let limited=m.profile
    checkQA(limited.correction?.cutLimit==10.5 && !m.pending)
    let encodedLimits=try! JSONEncoder().encode(limited)
    checkQA((try? JSONDecoder().decode(Profile.self,from:encodedLimits))==limited)
    m.switchSlot()
    checkQA(m.draft.cutLimit==nil)
    m.switchSlot()
    checkQA(m.draft.cutLimit==10.5 && m.draft.limit==12.5 && m.profile==limited)
    for target in TargetCurve.allCases {
        for cap in [0.0,3,6,15] {
            m.draft=Correction(target:target,strength:cap==3 ? 55:100,limit:cap,custom:[3,1,0,3,-4])
            m.applyCorrection()
            let bank=m.profile.bands.map{$0.filter(m.rate)}
            var peak=0.0,err=0.0
            for i in 0...16384 {
                let hz=Double(i)*m.rate/32768
                peak=max(peak,bank.reduce(0.0){$0+response($1,hz,m.rate)})
            }
            for (i,sample) in HDMeasurement.samples.enumerated(){
                let expected=min(cap,(m.targetValues[i]-sample.1)*m.applied.strength/100)
                err+=pow(m.prediction[i].0-sample.1-expected,2)
            }
            print(target.rawValue,cap,"peak",peak,"fit error",sqrt(err/695))
            checkQA(peak<=cap+0.00001 && m.preamp >= -cap-0.1 && m.applied==m.draft)
            if target == .harman && cap==6 {snapshot("harman",930,870)}
            if target == .custom && cap==3 {snapshot("custom",845,695)}
        }
    }
    for sr in [32000.0,48000,96000] {
        for target in TargetCurve.allCases {
            let config=Correction(target:target,strength:85,limit:6,custom:[5,-1,1,2,-3])
            let bank=Profile.fitted(sr,config).bands.map{$0.filter(sr)}
            checkQA(!bank.isEmpty)
            for i in 0...16384 {
                let hz=Double(i)*sr/32768
                checkQA(bank.reduce(0.0){$0+response($1,hz,sr)} <= config.limit+0.00001)
            }
        }
        print("Boost ceiling PASS",sr)
    }
    m.profile.toneSettings=Tone(bass:2,mid:1,treble:2)
    m.draft.strength=0
    m.applyCorrection()
    checkQA(m.profile.bands.isEmpty && m.profile.processingBands.count==3 && m.profile.auto)
    m.profile.tone=nil
    checkQA(m.curves.allSatisfy{$0.0==0 && $0.1==0})
    m.draft=Correction(target:.warm,strength:65,limit:4)
    snapshot("pending",930,870)
    m.applyCorrection()
    let warm=m.profile
    m.savePreset("Warm test")
    m.choose(.hd)
    m.choose(m.saved[0])
    checkQA(m.draft==warm.correction && m.profile.bands==warm.bands)
    m.saved.removeAll()
    m.choose(.hd)
    m.switchFlat()
    m.draft = .legacy
    m.applyCorrection()
    checkQA(m.rms<0.2)
    let reference=m.prediction
    m.profile.toneSettings=Tone(bass:4,mid:-3,midHz:1200,treble:2)
    checkQA(m.prediction.first!.0-reference.first!.0>3.9 && m.preamp <= -14.6)
    m.profile.toneSettings.bypass=true
    checkQA(zip(m.prediction,reference).allSatisfy{$0.0.0==$0.1.0 && $0.0.1==$0.1.1})
    m.profile.toneSettings.bypass=false
    m.savePreset(" Flat ")
    checkQA(m.saved.isEmpty)
    m.savePreset(" QA ")
    checkQA(m.saved.count==1 && !m.dirty && m.profile.name=="QA")
    m.profile.toneSettings.mid=2
    m.savePreset("QA")
    checkQA(m.saved.count==1 && m.saved[0].toneSettings.mid==2)
    let restored=Model()
    checkQA(restored.profile.toneSettings==m.profile.toneSettings && restored.saved.count==1)
    m.rate=48000
    m.refreshFit()
    checkQA(m.profile.bands==m.fitted.bands && m.profile.toneSettings.mid==2 && !m.dirty)
    m.profile.bands[0].gain = -1
    m.rate=96000
    m.refreshFit()
    checkQA(m.profile.bands[0].gain == -1 && m.dirty)
    m.choose(m.saved[0])
    m.switchFlat()
    m.switchFlat()
    checkQA(m.profile==m.saved[0])
    m.saved.removeAll()
    checkQA(load("saved",[Profile]()).isEmpty)
    m.choose(.flat)
    m.profile.bands=[]
    checkQA(m.curves.allSatisfy{$0.0==0 && $0.1==0})
    m.add(1000,6)
    m.profile.bands[0].channel=1
    checkQA(m.preamp == -6 && m.curves.allSatisfy{$0.1==0})
    m.profile.bands[0].enabled=false
    checkQA(m.preamp==0 && m.curves.allSatisfy{$0.0==0})
    m.profile.bands[0].enabled=true
    m.profile.bands[0].kind=1
    checkQA(m.curves.map{$0.0}.min()! < -100)
    m.profile.bands[0].kind=0
    m.profile.auto=false
    m.profile.trim=0
    m.showPrediction=true
    checkQA(m.excess>5.99 && m.recommendedTrim == -6)
    snapshot("compact",845,695)
    m.profile.auto=true
    for i in 0..<35 {m.add(Double(100+i*300),0.5)}
    m.profile.toneSettings=Tone(bass:4,mid:3,treble:2)
    checkQA(m.profile.processingBands.count==35 && m.profile.bands.count==32)
    let start=Date()
    for i in 0..<50 {m.profile.toneSettings.mid=Double(i)/10}
    print("35-filter average update (ms)",Date().timeIntervalSince(start)*20)
    checkQA(m.curves.allSatisfy{max($0.0,$0.1)+m.preamp<0.0001})
    snapshot("full",1120,940)
    // Compare cached results with direct filter evaluation on both grids.
    func checkResponses(){
        let filters=m.profile.processingBands.filter{$0.enabled}.map{$0.filter(m.rate)}
        func verify(_ hz:Double,_ raw:Double,_ pair:(Double,Double)){
            var left=raw,right=raw
            for f in filters {
                let gain=response(f,hz,m.rate)
                if f.channel != 2 {left+=gain}
                if f.channel != 1 {right+=gain}
            }
            checkQA(abs(left-pair.0)<1e-9 && abs(right-pair.1)<1e-9)
        }
        for (hz,pair) in zip(m.frequencies,m.curves){verify(hz,0,pair)}
        for (sample,pair) in zip(HDMeasurement.samples,m.prediction){verify(sample.0,sample.1,pair)}
    }
    checkResponses()
    let simple=m.profile.toneSettings
    var five=simple
    five.personal=five.personalBands
    five.usePersonal=true
    five.personal![1].gain = -1.7
    five.personal![3].gain = 2.1
    m.profile.toneSettings=five
    checkQA(m.profile.processingBands.count==37 && m.curves.allSatisfy{max($0.0,$0.1)+m.preamp<0.0001})
    checkResponses()
    snapshot("personal",845,695)
    m.editingPersonal=true
    m.parametricOpen=false
    m.hoveredTone=1
    snapshot("personal-editor",845,695)
    m.hoveredTone=nil
    m.parametricOpen=true
    snapshot("both-panels",930,870)
    m.editingPersonal=false
    m.profile.toneSettings.bypass=true
    checkResponses()
    m.profile.toneSettings=simple
    m.profile.toneSettings.midHz=2480
    checkResponses()
    m.profile.bands[3].channel=2
    m.profile.bands[2].enabled=false
    m.profile.bands[1].hz=137
    checkResponses()
    m.profile.toneSettings.bypass=true
    checkResponses()
    m.rate=44100
    m.update()
    checkResponses()
    m.profile.toneSettings.bypass=false
    let prior=Profile.working
    m.toneEditing(true)
    for i in 1...37 {m.profile.toneSettings.treble=Double(i)/10}
    checkQA(Profile.working==prior)
    m.toneEditing(false)
    checkQA(Profile.working==m.profile && Profile.working.toneSettings.treble==3.7)
    m.toneEditing(true)
    m.profile.toneSettings.bass=1.2
    m.flushWorking()
    checkQA(Profile.working==m.profile)
    m.toneEditing(false)
    print("PASS: cached responses, slider release save and exit flush.")
    m.device="External Headphones (eqMac)"
    m.route=outputID()
    m.rate=max(32000,outputRate())
    m.toggle()
    checkQA(!m.live && m.message.contains("eqMac"))
    m.live=true
    m.monitor.begin(renderedBlocks(),at:ProcessInfo.processInfo.systemUptime-5)
    m.tick()
    checkQA(!m.live && m.failure?.fault == .stalled)
    m.showFilters=false;m.showPrediction=false;m.showTarget=false;m.showSum=false;m.showMeasured=true
    let measured=m.plotAxis
    checkQA(HDMeasurement.samples.allSatisfy{$0.1>measured.lower && $0.1<measured.upper})
    m.showMeasured=false
    let quiet=m.plotAxis
    checkQA(quiet.lower>measured.lower && quiet.upper<measured.upper)
    m.profile=Profile(name:"Axis",bands:[Band(hz:1000,gain:22),Band(hz:1000,gain:20)])
    m.showSum=true
    let boosted=m.plotAxis
    checkQA(boosted.upper>42 && boosted.lower > -10 && boosted.ticks.count<=9)
    checkQA(abs(boosted.gain(boosted.position(22))-22)<1e-9)
    m.dragAxis=boosted
    m.showSum=false;m.showFilters=true
    m.profile.bands[0].kind=1
    checkQA(m.plotAxis==boosted)
    m.dragAxis=nil
    let notch=m.plotAxis
    checkQA(notch.lower < m.shapes[0]!.min()! && notch.upper>20)
    print("PASS: visible curve bounds, asymmetric ticks, notch depth and drag scale.")
    do {
        for format in PresetFormat.allCases {
            let text=try PresetFile.encode(.hd,preamp:-6.4,rate:44100,format:format)
            let read=try PresetFile.parse(text,name:"Imported",rate:44100)
            if format == .graphic {
                checkQA(read.approximate && !read.profile.bands.isEmpty)
                let original=Profile.hd.bands.map{$0.filter(44100)}
                let fitted=read.profile.bands.map{$0.filter(44100)}
                var mse=0.0
                for (hz,_) in HDMeasurement.samples {
                    let a=original.reduce(-6.4){$0+response($1,hz,44100)}
                    let b=fitted.reduce(read.profile.trim){$0+response($1,hz,44100)}
                    mse+=pow(a-b,2)
                }
                print("GraphicEQ round-trip RMS",sqrt(mse/695))
                checkQA(sqrt(mse/695)<1)
            } else {checkQA(read.profile.bands==Profile.hd.bands && read.profile.trim == -6.4)}
        }
        let sample="# Comment\r\nPreamp: -4,5 dB\r\nChannel: L\r\nFilter: ON NO Fc 700 Hz Q 9\r\nChannel: R\r\nFilter 2: OFF PK Fc 500 Hz Gain 1 dB Q 2"
        let split=try PresetFile.parse(sample,name:"Split",rate:48000).profile
        checkQA(split.bands[0].channel==1 && split.bands[1].channel==2 && !split.bands[1].enabled && split.trim == -4.5)
        let encoded=try PresetFile.encode(split,preamp:-4.5,rate:48000,format:.apo)
        let reopened=try PresetFile.parse(encoded,name:"Split",rate:48000)
        checkQA(split==reopened.profile)
        checkQA((try? PresetFile.encode(split,preamp:-4.5,rate:48000,format:.autoEQ))==nil)
        var full=Profile(name:"Full",bands:(0..<32).map{Band(hz:100+Double($0)*100,gain:1,q:1)})
        full.toneSettings=Tone(bass:2,mid:1,midHz:850,treble:3)
        let all=try PresetFile.encode(full,preamp:-10,rate:44100,format:.apo)
        let reimport=try PresetFile.parse(all,name:"Full",rate:44100)
        checkQA(reimport.profile.processingBands==full.processingBands)
        var personal=full.toneSettings
        personal.personal=personal.personalBands
        personal.usePersonal=true
        checkQA(personal.filters==full.toneSettings.filters)
        personal.personal![1].gain = -2.3
        personal.personal![3].gain = 1.6
        personal.personal![3].q = 1.27
        personal.personal![4].hz = 9800
        full.toneSettings=personal
        let restoredPersonal=try JSONDecoder().decode(Profile.self,from:JSONEncoder().encode(full))
        checkQA(restoredPersonal==full && full.processingBands.count==37)
        let expanded=try PresetFile.encode(full,preamp:-10,rate:44100,format:.apo)
        let parsed=try PresetFile.parse(expanded,name:"Full",rate:44100)
        checkQA(parsed.profile.processingBands==full.processingBands)
        full.toneSettings.bypass=true
        checkQA(full.processingBands==full.bands)
        full.toneSettings.bypass=false
        full.toneSettings.usePersonal=false
        checkQA(full.processingBands==reimport.profile.processingBands)
        personal.personal!.removeLast()
        let malformed=try JSONEncoder().encode(personal)
        checkQA((try? JSONDecoder().decode(Tone.self,from:malformed))==nil)
        print("PASS: Personal EQ layout recall, bypass, persistence and 37-filter exchange.")
        for invalid in ["# Empty","Include: file.txt","Preamp: nan dB","Filter 1: ON PK Fc 0 Hz Gain 10 dB Q 1","GraphicEQ: 100 0; 80 2","Channel: L\nPreamp: 3 dB","Filter: ON LP Fc 200 Hz"] {
            checkQA((try? PresetFile.parse(invalid,name:"bad",rate:44100))==nil)
        }
        print("PASS: APO, AutoEq, GraphicEQ, channels, disabled filters, tone and malformed files.")
    } catch {print(error);checkQA(false)}
    m.deviceUID="test-A";m.assign(.hd)
    m.deviceUID="test-B";m.assign(.flat)
    let links=load("outputPresets",[String:OutputPreset]())
    checkQA(links.count==2 && links["test-B"]?.profile == .flat)
    checkQA(m.recallDevice("test-A") && m.profile == .hd)
    checkQA(m.recallDevice("test-B") && m.profile == .flat)
    m.assign(nil)
    checkQA(!m.recallDevice("test-B") && !m.recallDevice("") && m.profile == .flat)
    checkQA(m.importedName(Profile.hd.name) != Profile.hd.name)
    print("PASS: output assignments, persistence, removal and duplicate names.")
    checkQA(Headphones.entries.count==8850 && Headphones.brands.count==660)
    checkQA(Set(Headphones.entries.map{$0.model}).count==6033)
    var rawCount=0
    for entry in Headphones.entries {
        checkQA(entry.parts.count==3 && entry.params.count==40 && (-48...0).contains(entry.preamp))
        for band in entry.profile.bands {
            checkQA([0,2,3].contains(band.kind) && (10...24000).contains(band.hz) && (-24...24).contains(band.gain) && (0.1...30).contains(band.q))
        }
        let samples=Headphones.samples(entry.id)
        if entry.offset != nil {
            checkQA(samples.count==695 && samples.allSatisfy{$0.1.isFinite})
            rawCount+=1
        } else {checkQA(samples.isEmpty)}
    }
    checkQA(rawCount==6814)
    let search=LibrarySearch(selected:nil)
    search.query="wh1000xm5"
    checkQA(search.matches.count==3)
    guard let sony=Headphones.item(search.selection) else {checkQA(false);return}
    checkQA(sony.model=="Sony WH-1000XM5")
    let browser=LibraryBrowser(search:search,m:m)
    let browserHost=NSHostingView(rootView:browser)
    let browserWindow=NSWindow(contentRect:CGRect(origin:.zero,size:browserHost.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
    browserWindow.contentView=browserHost
    browserHost.layoutSubtreeIfNeeded()
    // Check selection after AppKit has completed its initial layout.
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
    checkQA(search.selection==sony.id)
    func catalogTables(_ view:NSView)->[NSTableView] {
        if let table=view as? NSTableView {return [table]}
        return view.subviews.flatMap(catalogTables)
    }
    let tables=catalogTables(browserHost)
    guard let models=tables.first(where:{$0.numberOfRows==3}),
          let brands=tables.first(where:{$0.numberOfRows==661}) else {checkQA(false);return}
    checkQA(!models.usesAutomaticRowHeights && !brands.usesAutomaticRowHeights)
    checkQA(models.selectedRow==0 && brands.selectedRow==0)
    let browserImage=browserHost.bitmapImageRepForCachingDisplay(in:browserHost.bounds)!
    browserHost.cacheDisplay(in:browserHost.bounds,to:browserImage)
    try! browserImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/qa-headphones.png"))
    models.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
    checkQA(search.selection==search.matches[1].id)
    m.rate=44100;m.choose(sony.profile)
    checkQA(!m.dirty && m.samples.count==695 && m.samples[0].1 != HDMeasurement.samples[0].1)
    checkQA(abs(m.prediction[0].0-m.samples[0].1-m.eqAt(20).0)<0.00001)
    m.switchFlat()
    checkQA(m.isFlat && m.profile.headphoneID==sony.id && !m.profile.bands.isEmpty)
    let fit=m.profile
    snapshot("sony",845,695)
    m.deviceUID="Sony test";m.assign(fit)
    m.copyToOther()
    search.query="apple airpods pro"
    guard let noRaw=search.matches.first(where:{$0.offset==nil}) else {checkQA(false);return}
    m.choose(noRaw.profile);m.switchFlat()
    checkQA(m.samples.isEmpty && m.prediction.isEmpty && m.profile==noRaw.profile)
    checkQA(m.showSum && !m.showPrediction && !m.showFilters && !m.showMeasured)
    snapshot("eqonly",845,695)
    m.switchSlot()
    checkQA(m.profile==fit && m.samples.count==695)
    m.switchFlat()
    checkQA(m.profile==sony.profile)
    search.measuredOnly=true
    checkQA(!search.matches.isEmpty && search.matches.allSatisfy{$0.offset != nil})
    guard let sonyIndex=Headphones.brands.firstIndex(of:"Sony") else {checkQA(false);return}
    brands.selectRowIndexes(IndexSet(integer:sonyIndex+1),byExtendingSelection:false)
    checkQA(search.matches.isEmpty && search.selection==nil)
    search.query=""
    checkQA(!search.matches.isEmpty && search.matches.allSatisfy{$0.brand=="Sony"})
    browserHost.layoutSubtreeIfNeeded()
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
    checkQA(search.selection==search.matches.first?.id)
    search.measuredOnly=false
    search.brand=""
    browserHost.layoutSubtreeIfNeeded()
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
    checkQA(search.matches.count==8850 && Headphones.item(search.selection) != nil)
    checkQA(models.numberOfRows==8850 && brands.selectedRow==0)
    models.scrollRowToVisible(8849)
    models.selectRowIndexes(IndexSet(integer:8849),byExtendingSelection:false)
    checkQA(search.selection==search.matches.last?.id)
    print("PASS: headphone browser selection after search, filter change and full catalog reset.")
    m.choose(.hd)
    checkQA(m.samples.map{$0.1}==HDMeasurement.samples.map{$0.1})
    checkQA(m.recallDevice("Sony test") && m.profile==fit)
    m.rate=48000
    checkQA(m.adapted(fit).headphoneID==sony.id && m.adapted(fit).fitRate==48000)
    print("PASS: 8850 AutoEq profiles, 660 brands, 6814 measurements, search, EQ-only, A/B, rate and device recall.")
    calibrationQA()
    advancedQA()
    print("PASS: isolated defaults, presets, rate changes, tone, prediction, channels, notches, headroom, band limit, stalled audio, eqMac guard and UI renders.")
}
#endif
