#if QA
import AppKit
import SwiftUI

@MainActor func studioQA(){
    func verify(_ success:Bool,_ line:Int = #line){
        if !success {fputs("Studio QA failed at line \(line)\n",stderr);settings.removePersistentDomain(forName:qaDomain);exit(1)}
    }
    let m=Model()
    m.showGuide=false
    m.device="Offline fixture";m.deviceUID="studio-qa";m.rate=48000
    var preset=Profile.hd
    var tone=Tone()
    tone.usePersonal=true
    var bands=tone.personalBands
    for (i,value) in [3.5,1.5,-1.0,-2.5,2.0].enumerated(){
        bands[i].gain=value;bands[i].hz=[36,125,700,3200,12000][i]
    }
    tone.personal=bands
    preset.toneSettings=tone
    preset.name="Evening"
    m.saved=[preset];m.choose(preset);m.copyToOther();m.selectedTone=1
    let folder=URL(fileURLWithPath:".build/Studio",isDirectory:true)
    try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let start=m.state
    func descendants<T:NSView>(_ v:NSView,_ type:T.Type)->[T] {
        if let a=v as? T {return [a]}
        return v.subviews.flatMap{descendants($0,type)}
    }
    func host(_ width:Int,_ height:Int,_ name:String,_ interactive:Bool=false){
        let size=CGSize(width:width,height:height)
        let w=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false
        w.appearance=NSAppearance(named:!m.studio || m.studioDark ? .darkAqua:.aqua)
        let v=NSHostingView(rootView:Editor(m:m).frame(width:size.width,height:size.height).ignoresSafeArea())
        w.contentView=v
        w.setFrameOrigin(NSPoint(x:-20000,y:-20000));w.orderBack(nil)
        defer {w.orderOut(nil);w.contentView=nil}
        func settle(){
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.09))
            v.layoutSubtreeIfNeeded();w.displayIfNeeded()
        }
        settle()
        let root=v
        verify(root.bounds.size == size)
        let bitmap=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
        root.cacheDisplay(in:root.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        print("Capture",name,root.bounds.size)
        verify(descendants(v,InspectKeys.Listener.self).count==1)
        guard m.studio else {return}
        let dials=descendants(v,StudioRotary.Control.self)
        verify(dials.count==(m.profile.toneSettings.usePersonal ? 5:3))
        let graphs=descendants(v,StudioGraphSurface.self)
        print("Geometry",graphs.first?.bounds.size ?? .zero,dials.first?.bounds.size ?? .zero)
        guard interactive else {return}
        guard let bass=dials.first(where:{$0.index==1}),let graph=graphs.first else {verify(false);return}
        verify(bass.accessibilityLabel()=="Bass gain in dB")
        let initialPoint=graph.handlePoint(1)
        let before=m.history.past.count
        func mouse(_ type:NSEvent.EventType,_ point:CGPoint,_ dy:CGFloat=0,_ mods:NSEvent.ModifierFlags=[],_ clicks:Int=1)->NSEvent{
            NSEvent.mouseEvent(with:type,location:CGPoint(x:point.x,y:point.y+dy),modifierFlags:mods,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:clicks,pressure:1)!
        }
        let center=bass.convert(CGPoint(x:bass.bounds.midX,y:bass.bounds.midY),to:nil)
        bass.mouseDown(with:mouse(.leftMouseDown,center))
        for j in 1...15 {bass.mouseDragged(with:mouse(.leftMouseDragged,center,CGFloat(j)))}
        bass.mouseUp(with:mouse(.leftMouseUp,center,15));settle()
        verify(m.toneBand(1)?.gain==2.5 && m.history.past.count==before+1)
        print("sync",initialPoint as Any,graph.handlePoint(1) as Any,m.selectedTone as Any,m.plotRevision,graph.window != nil)
        verify(initialPoint != graph.handlePoint(1) && m.selectedTone==1)
        let changed=m.state
        m.travel(redo:false);settle();verify(m.state==start && Profile.working==preset)
        m.travel(redo:true);verify(m.state==changed)
        m.switchSlot();verify(m.profile==preset)
        m.switchSlot();verify(m.state==changed)
        m.travel(redo:false);settle();verify(m.state==start)
        bass.mouseDown(with:mouse(.leftMouseDown,center))
        bass.mouseDragged(with:mouse(.leftMouseDragged,center,45))
        bass.cancelOperation(nil);verify(m.state==start)
        bass.mouseDown(with:mouse(.leftMouseDown,center,0,.shift))
        bass.mouseDragged(with:mouse(.leftMouseDragged,center,135,.shift))
        bass.mouseUp(with:mouse(.leftMouseUp,center,135))
        verify(abs((m.toneBand(1)?.gain ?? 0)-2.4)<0.001)
        m.travel(redo:false);settle()
        let pos=graph.convert(graph.handlePoint(1)!,to:nil)
        graph.mouseDown(with:mouse(.leftMouseDown,pos))
        graph.mouseDragged(with:mouse(.leftMouseDragged,pos,32,.option))
        graph.mouseUp(with:mouse(.leftMouseUp,pos,32));settle()
        verify(m.toneBand(1)!.gain>1.5 && m.toneBand(1)!.q==bands[1].q)
        print("rotary",bass.doubleValue,m.toneBand(1)!.gain,bass.window != nil)
        verify(abs(bass.doubleValue-m.toneBand(1)!.gain)<0.00001)
        m.travel(redo:false);settle()
        bass.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:center,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"\u{f700}",charactersIgnoringModifiers:"\u{f700}",isARepeat:false,keyCode:126)!)
        verify(m.toneBand(1)?.gain==1.6);m.travel(redo:false)
        verify(m.state==start && m.history.past.count==before)
        print("PASS: Bass drag, handle sync, Undo/Redo, slots, cancellation, Shift release, graph Option isolation, keyboard.")
    }
    m.workspace = .expert;m.editingPersonal=true
    host(930,870,"Classic")
    m.changeEditor(true)
    for dark in [false,true] {
        m.studioDark=dark
        let style=dark ? "Graphite":"Porcelain"
        for (w,h) in [(930,870),(845,695),(1440,960),(845,380),(845,540),(1200,600)] {
            m.selectedTone=1
            host(w,h,style+"-\(w)x\(h)",h==870 || h==695)
        }
    }
    m.studioLayout(false);host(930,410,"Simple");m.travel(redo:false)
    m.changeEditor(false)
    verify(!m.studio && m.state==start && m.saved==[preset])
    print("PASS: Studio appearances, fallback and working tuning.")
    if CommandLine.arguments.contains("--timing") {studioBench(m)}
}

@MainActor private func studioBench(_ m:Model){
    for pass in 1...3 {
        for hybrid in (pass==2 ? [true,false]:[false,true]){
            autoreleasepool {
                m.changeEditor(hybrid)
                let view=NSHostingView(rootView:Editor(m:m).frame(width:930,height:870))
                let w=NSWindow(contentRect:NSRect(x:0,y:0,width:930,height:870),styleMask:.borderless,backing:.buffered,defer:false)
                w.contentView=view
                defer {w.orderOut(nil);w.contentView=nil}
                view.layoutSubtreeIfNeeded()
                var costs=[Double]()
                let rev=m.plotRevision,base=m.baseRevision
                m.beginEdit("Bass")
                for i in 0..<44 {
                    autoreleasepool {
                        let t=ProcessInfo.processInfo.systemUptime
                        var b=m.toneBand(1)!
                        b.gain=Double(i)/10-2
                        m.replaceTone(1,b)
                        view.layoutSubtreeIfNeeded();w.displayIfNeeded()
                        if i>=4 {costs.append((ProcessInfo.processInfo.systemUptime-t)*1000)}
                    }
                }
                costs.sort()
                print("TIMING",hybrid ? "Hybrid":"Classic",pass,"ms median",costs[20],"p95",costs[37],"plot",m.plotRevision-rev,"base",m.baseRevision-base)
                m.cancelEdit()
            }
        }
    }
}
#endif

#if QA
@MainActor func stageThreeQA() {
    func check(_ value:Bool, _ line:Int = #line) {
        if !value {
            fputs("Stage 3 failed at line \(line)\n",stderr)
            settings.removePersistentDomain(forName:qaDomain)
            exit(1)
        }
    }
    let m=Model()
    m.showGuide=false
    m.device="Offline fixture"; m.deviceUID="test16"; m.rate=48000
    var original=Profile.hd
    original.toneSettings=Tone(bass:2,mid:-1)
    m.saved=[original]; m.choose(original); m.copyToOther()
    m.changeEditor(true)
    let start=m.state
    let owner=m.key(m.usingB)
    let config=Correction(target:.harman,cutLimit:10,calibration:Calibration())
    let sources=SourceCurve.load(original.headphoneID)
    let preview=CalibrationPreview(config:config,sources:sources,id:original.headphoneID,rate:m.rate,tone:original.toneSettings)
    let folder=URL(fileURLWithPath:".build/S3",isDirectory:true)
    try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    func descendants<T:NSView>(_ v:NSView,_ type:T.Type)->[T] {
        if let match=v as? T {return [match]}
        return v.subviews.flatMap { descendants($0,type) }
    }
    func capture(_ name:String,_ width:Int,_ height:Int,titled:Bool=false,drag:Bool=false) {
        let size=CGSize(width:width,height:height)
        let w=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:titled ? [.titled,.resizable,.closable,.miniaturizable]:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false
        w.appearance=NSAppearance(named:m.studioDark ? .darkAqua:.aqua)
        let v=NSHostingView(rootView:Editor(m:m).frame(width:size.width,height:size.height))
        w.contentView=v
        w.setFrameOrigin(NSPoint(x:-20000,y:-20000));w.orderBack(nil)
        defer {w.orderOut(nil);w.contentView=nil}
        func settle(_ seconds:Double=0.11) {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))
            v.layoutSubtreeIfNeeded();w.displayIfNeeded()
        }
        settle(m.studioPage == .flat ? 0.9:0.15)
        check(v.bounds.size == size)
        check(descendants(v,InspectKeys.Listener.self).count==1)
        let root=titled ? (v.superview ?? v):v
        let bitmap=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
        root.cacheDisplay(in:root.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        print("Stage 3 capture",name,root.bounds.size)
        guard drag else {return}
        guard let graph=descendants(v,ParametricSurface.self).first(where:{!$0.dial}) else {check(false);return}
        let before=m.state
        let band=m.profile.bands[name=="Full" ? 31:2]
        var center=graph.convert(graph.point(band),to:nil)
        func mouse(_ type:NSEvent.EventType,_ dx:Double,_ dy:Double,_ flags:NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:CGPoint(x:center.x+dx,y:center.y+dy),modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        if name=="Full" {
            graph.mouseDown(with:mouse(.leftMouseDown,0,0,[]))
            graph.mouseUp(with:mouse(.leftMouseUp,0,0,[]))
            check(m.selected != band.id && m.state==before)
            graph.mouseDown(with:mouse(.leftMouseDown,0,0,[]))
            graph.mouseDragged(with:mouse(.leftMouseDragged,25,15,[]))
            graph.cancelOperation(nil)
            check(m.transaction==nil && m.state==before)
            return
        }
        for modifier:NSEvent.ModifierFlags in [.shift,.option,[]] {
            graph.mouseDown(with:mouse(.leftMouseDown,0,0,modifier))
            let startAxis=graph.axis
            graph.mouseDragged(with:mouse(.leftMouseDragged,26,12,modifier))
            graph.displayIfNeeded()
            check(graph.axis==startAxis)
            graph.mouseUp(with:mouse(.leftMouseUp,26,12,modifier))
            settle()
            check(m.selected==band.id)
            let changed=m.profile.bands[2]
            if modifier == .option {check(changed.q != band.q && changed.hz==band.hz)}
            else {check(changed.gain != band.gain && (changed.hz == band.hz)==(modifier == .shift))}
            m.travel(redo:false);settle();check(m.state==before)
        }
        guard let dial=descendants(v,ParametricSurface.self).first(where:{$0.dial}) else {check(false);return}
        center=dial.convert(CGPoint(x:dial.bounds.midX,y:dial.bounds.midY),to:nil)
        dial.mouseDown(with:mouse(.leftMouseDown,0,0,[]))
        dial.mouseDragged(with:mouse(.leftMouseDragged,0,15,[]))
        dial.mouseUp(with:mouse(.leftMouseUp,0,15,[]))
        check(abs(m.profile.bands[2].gain-band.gain-1)<1e-8)
        m.travel(redo:false);check(m.state==before)
    }
    for dark in [false,true] {
        m.studioDark=dark
        for page in [StudioPage.parametric,.flat] {
            m.showStudio(page)
            let name=(dark ? "Graphite":"Porcelain")+(page == .flat ? "-Flat":"-Parametric")
            for (w,h) in [(930,870),(845,695),(1440,960)] {
                capture(name+"-\(w)x\(h)",w,h,drag:page == .parametric && w==930)
            }
            check(m.state==start)
        }
    }
    capture("Titled",930,870,titled:true)
    m.savePreset("Pending preview")
    check(m.preventSave && m.saved==[original] && m.state==start)
    m.showStudio(.personal)
    check(!m.preventSave && m.state==start)
    m.showStudio(.flat)
    func apply(_ key:EditKey,_ sr:Double,_ c:Correction)->Bool {
        m.applyStudioFit(preview,config:c,original:original,rate:sr,owner:key)
    }
    check(!apply(m.key(!m.usingB),m.rate,config))
    check(!apply(owner,44100,config))
    var stale=config; stale.strength=15
    check(!apply(owner,m.rate,stale))
    check(m.state==start)
    check(apply(owner,m.rate,config))
    m.showStudio(.parametric)
    check(m.profile.toneSettings==original.toneSettings && m.profile.bands==preview.profile.bands)
    check(m.profile.bands==Profile.fitted(m.rate,config).bands)
    // Independently evaluate the rendered impulse using the native coefficients.
    var impulse=[Double](repeating:0,count:32768);impulse[0]=1
    for band in m.profile.bands {
        let f=band.filter(m.rate)
        var a=0.0,b=0.0
        for i in impulse.indices {
            let x=impulse[i],y=x*f.b0+a
            a=x*f.b1-y*f.a1+b;b=x*f.b2-y*f.a2;impulse[i]=y
        }
    }
    var error=0.0
    for i in stride(from:0,to:preview.predicted.count,by:12) {
        let omega=2*Double.pi*CalibrationGrid.hz[i]/m.rate
        var re=0.0,im=0.0
        for j in impulse.indices {
            re+=impulse[j]*cos(omega*Double(j));im-=impulse[j]*sin(omega*Double(j))
        }
        error=max(error,abs(20*log10(hypot(re,im))+sources[0].raw[i]-preview.predicted[i]))
    }
    print("Impulse max dB error",error)
    check(error<0.0001)
    m.travel(redo:false);check(m.state==start && m.saved==[original])
    m.switchSlot();check(m.profile==original);m.switchSlot()
    m.solo(m.profile.bands.first!.id);m.showStudio(.flat);check(m.studioPage == .parametric)
    m.solo(nil)
    var full=original
    while full.bands.count<32 {full.bands.append(Band(hz:1000))}
    m.choose(full);m.add();check(m.profile.bands.count==32)
    m.selected=m.profile.bands.last?.id
    capture("Full",845,695,drag:true)
    let pasted=Profile(name:Profile.hd.name,bands:[Band(hz:800,gain:3)])
    m.choose(pasted);m.showStudio(.flat)
    capture("Unlinked",845,695)
    check(m.profile==pasted)
    if let eqOnly=Headphones.entries.first(where:{$0.offset==nil}) {
        m.choose(eqOnly.profile);m.showStudio(.flat)
        check(m.samples.isEmpty);capture("NoMeasurement",845,695)
    }
    print("PASS: Stage 3 slots, preview, stale results, apply, impulse, undo, solo, graph gestures and capacity.")
}
#endif

#if QA
@MainActor func stageFourQA() {
    func check(_ ok:Bool,_ line:Int = #line) {
        if !ok {
            fputs("Stage 4 failed at line \(line)\n",stderr)
            settings.removePersistentDomain(forName:qaDomain)
            exit(1)
        }
    }
    let m=Model()
    m.showGuide=false
    m.changeEditor(true)
    let uid=m.deviceUID
    let rate=m.rate
    check(!m.live && uid=="qa-main")
    let dir=URL(fileURLWithPath:".build/S4",isDirectory:true)
    try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    func capture(_ name:String,_ width:Int,_ height:Int,titled:Bool=false) {
        let size=CGSize(width:width,height:height)
        let w=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:titled ? [.titled,.resizable,.closable,.miniaturizable]:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false
        w.appearance=NSAppearance(named:m.studioDark ? .darkAqua:.aqua)
        let v=NSHostingView(rootView:Editor(m:m).environment(\.accessibilityEnabled,true).frame(width:size.width,height:size.height))
        w.contentView=v
        w.setFrameOrigin(NSPoint(x:-20000,y:-20000));w.orderBack(nil)
        defer {w.orderOut(nil);w.contentView=nil}
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.22))
        v.layoutSubtreeIfNeeded();w.displayIfNeeded()
        check(v.bounds.size==size)
        if m.studioPage == .headphones {
            func catalog(_ view:NSView)->NSTableView? {
                if let table=view as? NSTableView {return table}
                for child in view.subviews {if let table=catalog(child){return table}}
                return nil
            }
            let table=catalog(v)!
            let index=Headphones.entries.firstIndex{$0.id==(m.profile.headphoneID ?? CalibrationCatalog.starter)}!
            check(table.selectedRow==index && NSLocationInRange(index,table.rows(in:table.visibleRect)))
            print("Selection",index,table.selectedRow,table.rows(in:table.visibleRect))
        }
        let root=titled ? (v.superview ?? v):v
        let bitmap=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
        root.cacheDisplay(in:root.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
        print("Capture",name,root.bounds.size)
    }

    let hd=Headphones.item(CalibrationCatalog.starter)!
    let search=LibrarySearch(selected:hd.id)
    check(search.matches.count==Headphones.entries.count)
    print("Catalog",search.matches.count)
    search.brand=hd.brand;search.query="HD 660S2";search.measuredOnly=true
    check(search.matches.contains(where:{$0.id==hd.id}) && hd.studioCanFit)
    search.query="no-result-xyz98213"
    check(search.matches.isEmpty && search.selection==nil)
    m.pin(hd.id)
    check(m.favorites.contains(hd.id))
    m.choose(.flat);m.copyToOther();m.profile.toneSettings.mid=1.25
    m.openLibrary()
    let before=m.state,history=m.history.past.map(\.id),other=m.other?.profile
    let dirty=m.dirty
    check(m.assign(.flat,to:"offline",name:"Monitor DAC"))
    let assignments=settings.data(forKey:DeviceStore.snapshots)
    m.beginAudition(hd)
    check(m.studioPage == .headphones && m.library==nil && m.audition != nil)
    m.showStudio(.presets)
    check(m.audition==nil && m.state==before && m.dirty==dirty && m.history.past.map(\.id)==history)
    check(m.other?.profile==other && settings.data(forKey:DeviceStore.snapshots)==assignments)
    m.openLibrary();m.beginAudition(hd)
    check(m.keepStudioAudition() && m.profile==hd.profile && m.history.past.count==history.count+1)
    m.showStudio(.flat)
    let config=Correction(target:.harman,cutLimit:10,calibration:Calibration())
    let fit=CalibrationPreview(config:config,sources:SourceCurve.load(hd.id),id:hd.id,rate:rate,tone:m.profile.toneSettings)
    check(m.applyStudioFit(fit,config:config,original:hd.profile,rate:rate,owner:m.key(m.usingB)))
    m.showStudio(.presets)
    m.savePreset("Evening")
    let snapshot=m.profile
    check(snapshot.name=="Evening" && m.saved.contains(snapshot))
    check(m.editStudioPreset(snapshot,.duplicate("Neutral")))
    check(!m.editStudioPreset(snapshot,.duplicate("neutral")))
    check(m.editStudioPreset(m.saved.last!, .rename("Reference")))
    check(m.assign(snapshot,to:uid,name:m.device))
    check(m.assign(snapshot,to:"offline",name:"Monitor DAC"))
    check(m.remember("spare",name:"Monitor DAC"))
    check(m.remember(uid,name:m.device,manual:ManualDAC(volume:-18,gain:.low)))
    check(m.outputs(connected:ManagedOutput.connected()).filter{$0.name=="Monitor DAC"}.count==2)
    for dark in [false,true] {
        m.studioDark=dark
        for page in [StudioPage.headphones,.presets,.devices] {
            m.showStudio(page)
            check(!m.canEditStudioBand)
            let name=(dark ? "Graphite":"Porcelain")+"-"+page.rawValue
            for (w,h) in [(930,870),(845,695),(1440,960)] {
                capture(name+"-\(w)x\(h)",w,h)
            }
            check(m.profile==snapshot && m.other?.profile==other && m.deviceUID==uid && !m.live)
        }
    }
    capture("Titled",930,870,titled:true)
    m.showStudio(.presets)
    m.profile.toneSettings.bass=3
    let working=m.profile
    check(m.editStudioPreset(snapshot,.replace))
    check(!m.editStudioPreset(snapshot,.delete))
    check(m.saved.contains(working) && m.assignments["offline"]?.profile==snapshot)
    check(m.editStudioPreset(working,.delete))
    check(!m.saved.contains(working) && m.profile==working && m.currentAssignment?.profile==snapshot)
    m.changeOutput(id:72,sr:rate,name:"Monitor DAC",uid:"spare")
    check(m.profile==working && m.currentAssignment==nil && !m.live)
    m.changeOutput(id:73,sr:rate,name:"Monitor DAC",uid:"offline")
    check(m.profile==snapshot && m.other?.profile==other && !m.live)
    check(m.remember("offline",name:m.device,manual:ManualDAC(volume:0,gain:.db(0))))
    check(m.deviceNotes["offline"]?.manual.gain == .db(0) && m.deviceNotes["spare"]?.manual.gain==nil)
    check(!m.assign(.flat,to:"",name:"Unknown"))
    m.changeEditor(false);m.openLibrary();check(m.library != nil)
    print("PASS: Stage 4 catalog, audition rollback, calibration, preset identity, assigned copies, disconnected and duplicate outputs, recall, gain notes, Classic.")
}
#endif

#if QA
@MainActor func adoptionQA() {
    func require(_ ok:Bool,_ line:Int = #line){
        if !ok {fputs("Adoption failed line \(line)\n",stderr);settings.removePersistentDomain(forName:qaDomain);exit(1)}
    }
    let clean=Model()
    require(!clean.live && clean.saved.isEmpty && clean.assignments.isEmpty)
    let fixture=URL(fileURLWithPath:"Tools/Fixtures/Legacy150.plist")
    let legacy=try! PropertyListDecoder().decode([String:Data].self,from:Data(contentsOf:fixture))
    settings.setPersistentDomain(legacy,forName:qaDomain)
    let opaque=Data("future-unknown".utf8)
    settings.set(opaque,forKey:"future-feature")
    let m=Model()
    let start=m.profile
    require(start.name=="Legacy monitor" && start.toneSettings.bass==2.5 && m.usingB && m.meterPre)
    require(m.saved==[start] && m.other?.profile == .flat && m.assignments["legacy-id"]?.profile==start)
    m.changeEditor(true)
    m.showGuide=false
    for page in StudioPage.allCases {m.showStudio(page)}
    require(m.profile==start && !m.live)
    m.showStudio(.personal)
    m.profile.toneSettings.bass=3.5
    m.flushWorking()
    let next=Model()
    require(next.studio && next.profile==m.profile && next.usingB)
    next.changeEditor(false)
    let classic=Model()
    require(!classic.studio && classic.profile==next.profile && !classic.live)
    require(classic.saved==[start] && classic.assignments["legacy-id"]?.profile==start)
    for key in ["saved","outputPresets","otherSlot","meterPre","usingB"] {
        require(settings.data(forKey:key)==legacy[key])
    }
    require(settings.data(forKey:"future-feature")==opaque)
    print("PASS: clean start, v1.5.0 fixture, Hybrid browse, edit, model reload, Classic persistence, original saved, assignment, inactive slot and unknown bytes.")
    for dark in [false,true] {
        m.studioDark=dark
        let theme=dark ? "Graphite":"Porcelain"
        let p=StudioPalette(dark:dark)
        _=studioCapture(PreampEditor(m:m,studio:p),theme+"-Gain",dark:dark)
        _=studioCapture(OutputProtection(m:m,meter:m.peakMeter,studio:p),theme+"-Protection",dark:dark)
        _=studioCapture(AdvancedControls(m:m,session:m.toneSession,studio:p),theme+"-ToneMix",dark:dark)
        _=studioCapture(CorrectionLimits(studio:p,draft:.constant(m.applied)){},theme+"-Limits",dark:dark)
        _=studioCapture(GettingStarted(m:m).studioSheet(m),theme+"-Guide",dark:dark)
        _=studioCapture(ShortcutGuide(studio:true,dark:dark),theme+"-Keys",dark:dark)
        for stage in [StudioStage.input,.preamp,.parametric,.personal,.crossfeed,.inspect,.limiter,.output,.device] {
            m.inspectorStage=stage
            _=studioCapture(StudioInspector(m:m),theme+"-"+String(describing:stage),dark:dark)
        }
    }
    require(!m.live && m.profile==next.profile)
    print("PASS: stopped inspector and secondary views, both appearances.")
}

@MainActor func studioCapture<V:View>(_ view:V,_ name:String,dark:Bool,width:CGFloat?=nil,height:CGFloat?=nil)->Data {
    let host=NSHostingView(rootView:view.environment(\.accessibilityEnabled,true).preferredColorScheme(dark ? .dark:.light).frame(width:width,height:height))
    let w=NSWindow(contentRect:CGRect(origin:.zero,size:host.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
    w.isReleasedWhenClosed=false
    w.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
    w.contentView=host
    w.setFrameOrigin(NSPoint(x:-20000,y:-20000))
    w.orderBack(nil)
    defer {w.orderOut(nil);w.contentView=nil}
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.11))
    host.layoutSubtreeIfNeeded();w.displayIfNeeded()
    let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
    host.cacheDisplay(in:host.bounds,to:bitmap)
    let data=bitmap.representation(using:.png,properties:[:])!
    let dir=URL(fileURLWithPath:".build/S7",isDirectory:true)
    try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    try! data.write(to:dir.appendingPathComponent(name+".png"))
    print("Capture",name,host.bounds.size)
    return data
}
#endif
