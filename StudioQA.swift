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
        w.appearance=NSAppearance(named:m.studioDark ? .darkAqua:.aqua)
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
        let dials=descendants(v,StudioRotary.Control.self)
        verify(dials.count==(m.profile.toneSettings.usePersonal ? 5:3))
        let tiles=descendants(v,MixRotary.Control.self)
        verify(tiles.count==6)
        for tile in tiles {
            verify(tile.isEnabled == (!tile.axis.cross || m.profile.headphoneMix.enabled))
            verify(tile.accessibilityLabel()==tile.axis.rawValue && tile.bounds.width>=42)
        }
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
        for tile in tiles {
            let a=tile.axis
            let at=tile.convert(CGPoint(x:tile.bounds.midX,y:tile.bounds.midY),to:nil)
            let up=NSEvent.keyEvent(with:.keyDown,location:at,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:126)!
            if a.cross {
                tile.keyDown(with:up);verify(m.state==start)
                m.edit("Enable crossfeed"){m.profile.headphoneMix.enabled=true}
                settle()
            }
            let previous=m.state
            let count=m.history.past.count
            tile.keyDown(with:up)
            verify(abs(a.value(m.profile)-a.spec.home-a.spec.step)<0.00001)
            tile.mouseDown(with:mouse(.leftMouseDown,at,0,[],2))
            verify(m.state==previous)
            m.travel(redo:false);m.travel(redo:false)
            tile.mouseDown(with:mouse(.leftMouseDown,at))
            tile.mouseDragged(with:mouse(.leftMouseDragged,at,30))
            verify(a.value(m.profile)>a.spec.home)
            tile.cancelOperation(nil)
            verify(m.state==previous && m.transaction==nil)
            tile.mouseDown(with:mouse(.leftMouseDown,at))
            tile.mouseDragged(with:mouse(.leftMouseDragged,at,20))
            tile.mouseUp(with:mouse(.leftMouseUp,at,60,.shift))
            verify(m.history.past.count==count+1 && a.value(m.profile)>a.spec.home)
            let changed=m.state
            m.travel(redo:false);verify(m.state==previous)
            m.travel(redo:true);verify(m.state==changed)
            m.travel(redo:false)
            if a.cross {m.travel(redo:false)}
            settle()
            verify(m.state==start)
        }
        print("PASS: six mix rotaries, disabled crossfeed, arrows, reset, cancellation, fine drag, undo and redo.")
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
    for dark in [false,true] {
        m.studioDark=dark
        let style=dark ? "Graphite":"Porcelain"
        m.edit("Enable crossfeed"){m.profile.headphoneMix.enabled=true}
        host(1280,960,style+"-Crossfeed")
        m.travel(redo:false)
        for (w,h) in [(930,870),(845,695),(1280,960),(1440,960),(845,380),(845,540),(1200,600)] {
            m.selectedTone=1
            host(w,h,style+"-\(w)x\(h)",h==870 || h==695)
        }
    }
    m.studioLayout(false);host(930,410,"Simple");m.travel(redo:false)
    verify(m.state==start && m.saved==[preset])
    print("PASS Studio appearances and working tuning")
    if CommandLine.arguments.contains("--timing") {studioBench(m)}
}

@MainActor private func studioBench(_ m:Model){
    for pass in 1...3 {
        for dark in [false,true] {
            autoreleasepool {
                m.studioDark=dark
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
                print("TIMING",dark ? "Graphite":"Porcelain",pass,"ms median",costs[20],"p95",costs[37],"plot",m.plotRevision-rev,"base",m.baseRevision-base)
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
    studioGeneratorQA()
    let tolerance=StudioTolerance()
    check([199.9,200,2000,2000.1].map(tolerance.halfWidth)==[2,1,1,3])
    do {
        // Requested range, missing file samples and truncated predictions all constrain the denominator.
        let scores=tolerance.coverage(hz:[20,100,200,500,2000,4000,18000],range:80...20000,
                                      measured:[0,3,2,0,-1,4,0],predicted:[0,2,0,0,-2,3],
                                      target:[0,0,0,0,0,0,0],file:[0,3,2,nil,-1,4,0])
        check(scores.before==1 && scores.after==3 && scores.total==4)
        let empty=tolerance.coverage(hz:[100],range:20...20000,measured:[0],predicted:[0],target:[0],file:[nil])
        check(empty.total==0)
        let normal=tolerance.coverage(hz:[2000,2001],range:20...20000,
                                      measured:[4,0],predicted:[2,1],target:[3,3],file:nil)
        check(normal.before==2 && normal.after==2 && normal.total==2)
    }
    m.device="Offline fixture"; m.deviceUID="test16"; m.rate=48000
    do {
        let test=Model()
        let cut=Band(hz:3200,gain:-2)
        test.profile.bands=[cut,Band(hz:3200,gain:3.5,channel:1),Band(hz:3200,gain:1,channel:2),Band(hz:3200,gain:10,enabled:false)]
        let v=test.parametricReadout(cut)
        check(abs((v.single ?? 0)+2)<0.001 && abs(v.left-1.5)<0.001 && abs(v.right+1)<0.001)
        test.solo(cut.id)
        let solo=test.parametricReadout(cut)
        check(abs(solo.left+2)<0.001 && abs(solo.right+2)<0.001)
        check(test.parametricReadout(test.profile.bands[1]).single==nil)
        test.solo(nil)
        check(test.parametricReadout(test.profile.bands[3]).single==nil)
    }
    var original=Profile.hd
    original.toneSettings=Tone(bass:2,mid:-1)
    m.saved=[original]; m.choose(original); m.copyToOther()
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
        if name.hasPrefix("Listen-") {
            guard let plot=descendants(v,ParametricSurface.self).first(where:{!$0.dial}) else {check(false);return}
            let probe=m.studioProbe
            let pos=plot.convert(plot.point(m.profile.bands[2]),to:nil)
            func event(_ kind:NSEvent.EventType)->NSEvent {
                NSEvent.mouseEvent(with:kind,location:pos,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:0)!
            }
            check(!probe.expanded)
            probe.arm()
            let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!
            check(probe.consumeStop(escape) && !probe.following)
            probe.arm()
            probe.hz=440
            plot.mouseMoved(with:event(.mouseMoved))
            // The fixture has a fictional device. Hardware must stay closed.
            check(abs(probe.hz-3200)<1 && !probe.running && !probe.issue.isEmpty)
            probe.arm()
            plot.mouseDown(with:event(.leftMouseDown))
            plot.mouseUp(with:event(.leftMouseUp))
            settle()
            check(!probe.expanded && probe.pinned && abs(probe.hz-3200)<1)
        }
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
        guard let dial=descendants(v,ParametricSurface.self).first(where:{$0.dial && $0.parameter == .gain}) else {check(false);return}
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
            for (w,h) in [(930,870),(845,695),(1280,960),(1440,960)] {
                capture(name+"-\(w)x\(h)",w,h,drag:page == .parametric && w==930)
            }
            check(m.state==start)
        }
    }
    m.showStudio(.parametric)
    let rows=m.profile.bands
    m.studioSelection.pick(rows[0].id,in:rows,modifiers:[])
    m.studioSelection.pick(rows[3].id,in:rows,modifiers:.shift)
    check(m.studioSelection.ids.count==4)
    m.studioSelection.pick(rows[2].id,in:rows,modifiers:.command)
    let chosen=m.studioSelection.ids
    check(chosen.count==3 && !chosen.contains(rows[2].id))
    m.studioSelection.locked=[rows[0].id]
    for action:StudioBatch in [.channel(1),.scale(0.5),.enabled(false)] {
        let count=m.history.past.count
        m.batch(action,ids:chosen,owner:owner)
        check(m.history.past.count==count+1 && m.profile.bands[0]==rows[0] && m.profile.bands[2]==rows[2])
        m.travel(redo:false);check(m.state==start)
    }
    m.refreshSelection()
    m.studioSelection.allLocked=true
    m.batch(.scale(0),ids:chosen,owner:owner)
    check(m.state==start)
    m.studioSelection.allLocked=false
    m.studioSelection.enabledOnly=true
    m.batch(.enabled(false),ids:chosen,owner:owner)
    let disabled=m.state
    m.batch(.enabled(true),ids:chosen,owner:owner)
    check(m.state==disabled && disabled != start)
    m.travel(redo:false)
    m.studioSelection.enabledOnly=false
    check(m.state==start && m.beginStudioHold(original:true)==nil)
    do {
        let test=Model()
        test.showStudio(.parametric)
        test.rate=outputRate()
        test.referencePreset=original
        test.referenceOffset = -3
        test.live=true // CONTOUR_QA stub, no device start
        let prior=test.state
        let saved=test.saved
        let ref=test.beginStudioHold(original:false)!
        check(test.referenceTrim.isFinite && test.audition != nil)
        test.endStudioHold(ref)
        let firstGain=test.referenceTrim
        test.referencePreset=Profile.studioReferenceExample
        check(test.referenceOffset==0 && test.state==prior && test.saved==saved)
        let second=test.beginStudioHold(original:false)!
        test.endStudioHold(ref)
        check(test.studioHold==second && test.audition?.candidate==test.referencePreset)
        test.endStudioHold(second)
        test.referencePreset=original
        let reset=test.beginStudioHold(original:false)!
        check(abs(test.referenceTrim-firstGain-3)<0.00001)
        test.endStudioHold(reset)
        check(test.state==prior && test.saved==saved)
        let dry=test.beginStudioHold(original:true)!
        test.endStudioHold(ref)
        check(test.studioHold==dry)
        test.live=false
        check(test.audition==nil && test.studioHold==nil && test.state==prior && test.saved==saved)
    }
    m.studioLayers.compare=true
    m.studioSelection.compact=true
    m.studioProbe.expanded=true
    for dark in [false,true] {
        m.studioDark=dark
        m.referencePreset=Profile.studioReferenceExample
        capture(dark ? "Reference-dark":"Reference-light",1280,960)
        m.referencePreset=nil
        check(m.studioReference==m.other?.profile && m.state==start)
        capture(dark ? "Group-medium-dark":"Group-medium-light",930,870)
        capture(dark ? "Group-dark":"Group-light",845,695)
        capture(dark ? "Generator-dark":"Generator-light",1440,1100)
    }
    let offlineProbe=ProbeSettings(rate:44100,db:-54,start:440,end:880,width:1.0/3,speed:2,wave:0,mode:2,ear:0,loop:0)
    precondition(probeBegin(outputID(),outputUID(),offlineProbe,nil,0,-1) == -62003 && probePosition() < 0)
    m.studioProbe.expanded=false
    m.studioSelection=StudioSelection(owner:owner)
    m.studioLayers.compare=false
    check(m.state==start)
    print("PASS: tolerance boundaries, group selection, locked rows, scale, channel, enable and one-step undo.")
    check(!m.addGraphBell(hz:3200,channel:1,owner:m.key(!m.usingB)))
    check(!m.addGraphBell(hz:.nan,channel:0,owner:owner))
    let cursor=m.studioProbe
    cursor.expanded=true
    cursor.bind(owner)
    for shape in HeardShape.allCases {
        for f in [100.0,1000,6400] {
            cursor.ear=2
            cursor.arm()
            if f==1000 {cursor.choose(shape,m)}
            cursor.pin(f,m)
            if f != 1000 {
                check(cursor.pinned && !cursor.running && m.state==start)
                cursor.follow(321,m)
                check(cursor.hz==f)
                cursor.choose(shape,m)
            }
            let broad=shape == .broadPeak || shape == .broadDip
            let gain:Double=shape == .peak || shape == .broadPeak ? -2:1
            let q:Double=broad ? 1 : f<500 ? 2 : f<3000 ? 4 : 6
            check(!cursor.following && m.profile.bands.last==Band(hz:f,gain:gain,q:q,channel:2))
            m.travel(redo:false)
            check(m.state==start)
        }
    }
    cursor.arm();cursor.pin(700,m);cursor.stop();cursor.choose(.peak,m)
    check(!cursor.following && !cursor.pinned && m.state==start)
    cursor.ear=0;cursor.expanded=false
    print("PASS: graph listen pin, preselection, four corrections, Q ranges, ear, cancel and undo.")
    for channel in [1,0,2] {
        check(m.addGraphBell(hz:3200,channel:channel,owner:owner))
        check(m.profile.bands.last==Band(hz:3200,gain:0,q:2,channel:channel))
        check(m.selected==m.profile.bands.last?.id)
        m.travel(redo:false)
        check(m.state==start)
    }
    m.showStudio(.flat)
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
    check(!m.studioLayers.target && !m.studioLayers.predicted)
    m.studioLayers.goal = .warm
    check(apply(owner,m.rate,config))
    check(m.studioLayers.goal==nil)
    check(m.studioLayers.target && m.studioLayers.predicted)
    m.showStudio(.parametric)
    check(m.profile.toneSettings==original.toneSettings && m.profile.bands==preview.profile.bands)
    check(m.profile.bands==Profile.fitted(m.rate,config).bands)
    let fitted=m.state
    m.studioLayers.filters=true
    m.studioLayers.measured=true
    for dark in [false,true] {
        m.studioDark=dark
        capture(dark ? "Layers-dark":"Layers-light",930,870)
    }
    check(m.state==fitted)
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
    check(!m.addGraphBell(hz:500,channel:0,owner:m.key(m.usingB)))
    capture("Full",845,695,drag:true)
    let pasted=Profile(name:Profile.hd.name,bands:[Band(hz:800,gain:3)])
    m.choose(pasted);m.showStudio(.flat)
    capture("Unlinked",845,695)
    check(m.profile==pasted)
    if let eqOnly=Headphones.entries.first(where:{$0.offset==nil}) {
        m.choose(eqOnly.profile);m.showStudio(.flat)
        check(m.samples.isEmpty);capture("NoMeasurement",845,695)
    }
    // Reproduce Studio.html using real native HD 660S2 data.
    var demo=Profile.studioReferenceExample
    demo.auto=false; demo.trim = -1
    m.choose(demo);m.showStudio(.parametric)
    m.selected=m.profile.bands[2].id
    m.studioLayers=StudioLayers()
    m.studioLayers.target=true;m.studioLayers.predicted=true;m.studioLayers.combined=false
    m.studioProbe.expanded=false;m.studioProbe.start=2000;m.studioProbe.end=5000;m.studioProbe.hz=3200
    let preserved=m.state
    for dark in [false,true] {
        m.studioDark=dark
        let suffix=dark ? "dark":"light"
        capture("Studio-"+suffix,1280,1479)
        capture("Compact-"+suffix,845,695)
        capture("Listen-"+suffix,1280,1479)
        capture("Listen-compact-"+suffix,845,695)
        m.studioProbe.stop()
        check(m.state==preserved && m.selected==demo.bands[2].id)
    }
    check(m.peqSample(3200) != nil)
    m.studioLayers.goal = .warm
    check(m.state==preserved && m.peqSample(3200) != nil)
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
        if width==845 && (m.studioPage == .devices || m.studioPage == .presets) {
            func browse(_ view:NSView)->StudioBrowseDial.Dial? {
                if let dial=view as? StudioBrowseDial.Dial {return dial}
                for child in view.subviews {if let dial=browse(child){return dial}}
                return nil
            }
            if m.studioPage == .devices {
                check(browse(v)==nil)
                print("PASS direct output selection without dial",name)
                return
            }
            guard let dial=browse(v) else {check(false);return}
            check(dial.accessibilityLabel()=="Browse presets")
            let visible=dial.bounds.intersection(dial.visibleRect)
            check(dial.isEnabled && dial.ids.count>=3)
            check(visible.width>=42 && visible.height>=42)
            check(w.makeFirstResponder(dial))
            let initial=m.state,stored=settings.data(forKey:DeviceStore.snapshots),saved=m.saved
            let last=dial.ids.count-1
            func key(_ code:UInt16,_ index:Int,_ line:Int = #line) {
                dial.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                    windowNumber:w.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!)
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.04))
                v.layoutSubtreeIfNeeded()
                check(dial.integerValue==index && dial.window===w,line)
                if m.studioPage == .presets {check(dial.accessibilityValueDescription()==dial.ids[index],line)}
            }
            key(115,0);key(123,0);key(124,1);key(125,0)
            key(119,last);key(126,last);key(123,last-1)
            func mouse(_ type:NSEvent.EventType,_ dy:CGFloat)->NSEvent {
                NSEvent.mouseEvent(with:type,location:CGPoint(x:20,y:20+dy),modifierFlags:[],timestamp:0,
                    windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            dial.mouseDown(with:mouse(.leftMouseDown,0))
            dial.mouseDragged(with:mouse(.leftMouseDragged,12))
            check(dial.integerValue==last)
            key(53,last-1)
            check(dial.drag==nil && m.state==initial && m.saved==saved)
            check(settings.data(forKey:DeviceStore.snapshots)==stored)
            if m.studioPage == .presets {
                key(115,0)
                let id=dial.ids[0]
                dial.mouseDown(with:mouse(.leftMouseDown,0))
                check(dial.drag != nil)
                m.saved=Array(saved.reversed())
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.06))
                v.layoutSubtreeIfNeeded()
                check(dial.drag==nil && dial.ids.first != id && dial.ids[dial.integerValue]==id)
                dial.mouseDragged(with:mouse(.leftMouseDragged,24))
                check(dial.ids[dial.integerValue]==id)
                dial.mouseUp(with:mouse(.leftMouseUp,24))
                m.saved=saved
                check(m.state==initial && m.saved==saved)
            }
            print("PASS compact browsing",name)
        }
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
    check(m.studioPage == .headphones && m.audition != nil)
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
            for (w,h) in [(930,870),(845,695),(1280,960),(1440,960)] {
                autoreleasepool { capture(name+"-\(w)x\(h)",w,h) }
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
    m.openLibrary();check(m.studioPage == .headphones)
    print("PASS: Stage 4 catalog, audition rollback, calibration, preset identity, assigned copies, disconnected and duplicate outputs, recall, gain notes, Studio navigation.")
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
    m.showGuide=false
    for page in StudioPage.allCases {m.showStudio(page)}
    require(m.profile==start && !m.live)
    m.showStudio(.personal)
    m.profile.toneSettings.bass=3.5
    m.flushWorking()
    let next=Model()
    require(next.profile==m.profile && next.usingB)
    save("ui.hybrid",false)
    for mode in Workspace.allCases {
        save("workspace",mode)
        let migrated=Model()
        require(migrated.studioPage==mode.destination && migrated.profile==next.profile && !migrated.live)
        require(migrated.saved==[start] && migrated.assignments["legacy-id"]?.profile==start)
        require(Workspace.initial==mode)
    }
    save("ui.hybrid",true)
    require(Model().studioPage == .personal)
    for key in ["saved","outputPresets","otherSlot","meterPre","usingB"] {
        require(settings.data(forKey:key)==legacy[key])
    }
    require(settings.data(forKey:"future-feature")==opaque)
    print("PASS: clean start, v1.5.0 fixture, Hybrid browse, edit, model reload, workspace migration, original saved, assignment, inactive slot and unknown bytes.")
    for dark in [false,true] {
        m.studioDark=dark
        let theme=dark ? "Graphite":"Porcelain"
        let p=StudioPalette(dark:dark)
        _=studioCapture(PreampEditor(m:m,studio:p),theme+"-Gain",dark:dark)
        _=studioCapture(OutputProtection(m:m,meter:m.peakMeter,studio:p),theme+"-Protection",dark:dark)
        _=studioCapture(AdvancedControls(m:m,session:m.toneSession,studio:p),theme+"-ToneMix",dark:dark)
        _=studioCapture(CorrectionLimits(studio:p,draft:.constant(m.applied)){},theme+"-Limits",dark:dark)
        _=studioCapture(GettingStarted(m:m).studioSheet(m),theme+"-Guide",dark:dark)
        _=studioCapture(ShortcutGuide(dark:dark),theme+"-Keys",dark:dark)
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

#if QA
extension Model {
    // Requires the hybrid listening fixture at 44.1 kHz in QATests.
    func checkPreferenceQA() {
        let originalGain=comparisonTestGain()
        let previousDark=studioDark
        let before=state
        startBlind(preference:true)
        precondition(blind?.preference != nil)
        func settle()->Double {
            let gain=comparisonTestGain()
            pollBlind()
            precondition(blind?.pending==nil)
            return gain
        }
        var expected=[PreferenceOutcome]()
        for trial in 0..<BlindScore.count {
            let first=settle()
            let hidden=blind!.preference!
            precondition(!blind!.ready && blind!.number==trial)
            answerPreference(.tie,trial:trial)
            listen(.x)
            precondition(blind!.pending==nil && blind!.number==trial)
            listen(.b)
            answerPreference(.second,trial:trial)
            let second=settle()
            precondition(blind!.ready && abs(first-second)>0.01)
            let a=frozen(blind!.references.a),b=frozen(blind!.references.b)
            let gainA=a.gain(to:min(a.level,b.level))
            precondition(abs((hidden.isB(.a) ? second:first)-gainA)<0.001)
            if trial==0 {
                pauseBlind()
                listen(.a)
                answerPreference(.first,trial:trial)
                precondition(blind!.paused && blind!.choice == .b && blind!.pending==nil && blind!.number==0)
                for dark in [true,false] {
                    studioDark=dark
                    _=studioCapture(StudioLab(m:self),dark ? "Preference-paused-dark":"Preference-paused-light",dark:dark,width:845,height:380)
                }
                resumeBlind()
                for dark in [true,false] {
                    studioDark=dark
                    let name=dark ? "Preference-dark":"Preference-light"
                    let firstImage=studioCapture(StudioLab(m:self),name,dark:dark,width:845,height:380)
                    blind!.preference!.invertForSnapshot()
                    let otherImage=studioCapture(StudioLab(m:self),name+"-inverted",dark:dark,width:845,height:380)
                    blind!.preference!.invertForSnapshot()
                    precondition(firstImage==otherImage,"Hidden preference key changed visible trial")
                }
                studioDark=previousDark
            }
            let vote:PreferenceVote = trial%3==0 ? .tie : trial%3==1 ? .first:.second
            expected.append(vote == .tie ? .tie : hidden.isB(vote == .first ? .a:.b) ? .b:.a)
            answerPreference(vote,trial:trial)
            answerPreference(vote,trial:trial)
        }
        precondition(blind==nil && blindResult?.votes==expected && state==before)
        precondition(abs(comparisonTestGain()-originalGain)<0.0001)
        for dark in [false,true] {
            studioDark=dark
            _=studioCapture(StudioLab(m:self),dark ? "Preference-results-dark":"Preference-results-light",dark:dark,width:930,height:870)
        }
        studioDark=previousDark
        blindResult=nil
        showListening=false
        startBlind(preference:true)
        _=settle()
        pauseBlind()
        cancelBlind()
        precondition(blind==nil && blindResult==nil && state==before)
        precondition(abs(comparisonTestGain()-originalGain)<0.0001)
        print("PASS: preference monitor permutations, both-listen gate, pause, ties, reveal, cancellation and restoration.")
    }
}
#endif
