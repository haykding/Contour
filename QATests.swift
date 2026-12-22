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
    print("HD 660S2 fixture reference",fit.profile.bands.count,"bands RMS",stats.before,stats.after)
    let editorModel=Model()
    editorModel.rate=44100;editorModel.choose(.hd)
    for page in CalPage.allCases {
        var copy=config
        if page == .design {copy.target = .custom;copy.custom=[4,2,0,3,-5]}
        let preview=CalibrationPreview(config:copy,sources:hd,id:nil,rate:44100,tone:Tone())
        editorModel.choose(preview.profile)
        let view=NSHostingView(rootView:CalibrationEditor(model:editorModel,start:page,initial:preview))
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
    print("PASS: calibration metadata, consensus, adaptive smoothing, dip protection, statistics, smart budget and target design.")
}

@MainActor func runQA() {
    defer { settings.removePersistentDomain(forName:qaDomain) }
    let format=EQNumberFormat()
    for value in ["-2.5","−2,5"," -2,50 "] {
        checkQA((try? format.parse(value)) == -2.5)
    }
    for invalid in ["NaN","inf","-","3,4.5","2dB","1e6",""] {
        checkQA((try? format.parse(invalid)) == nil)
    }
    let m = Model()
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
        for (index,slider) in sliders.enumerated() {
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
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:height),styleMask:[.borderless],backing:.buffered,defer:false)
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
    m.started=Date().addingTimeInterval(-5)
    m.tick()
    checkQA(!m.live && m.message.contains("stereo stream"))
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
    let browser=LibraryBrowser(search:search,close:{},apply:{_ in})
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
    print("PASS: isolated defaults, presets, rate changes, tone, prediction, channels, notches, headroom, band limit, stalled audio, eqMac guard and UI renders.")
}
#endif
