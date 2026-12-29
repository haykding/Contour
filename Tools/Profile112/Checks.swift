import SwiftUI

@MainActor func runQA() {
    defer {settings.removePersistentDomain(forName:qaDomain)}
    if CommandLine.arguments.contains("--stage4") {stageFourQA();return}
    func check(_ condition:Bool,_ line:Int = #line) {
        if !condition {
            fputs("Profile QA failed at line \(line)\n",stderr)
            settings.removePersistentDomain(forName:qaDomain)
            exit(1)
        }
    }
    let search=LibrarySearch(selected:nil)
    check(search.matches.count==8850)
    search.query="sony wh1000xm5"
    let sony=search.matches
    check(sony.count==3)
    let trims=["oratory1990":-6.2,"Rtings":-4.2,"Super Review":-6.6]
    for entry in sony {
        let text=entry.publishedSummary!
        let parsed=try! PresetFile.parse(text,name:"QA",rate:44100).profile
        check(parsed.bands.count==10 && parsed.trim==trims[entry.source])
        check(parsed.trim==entry.preamp && parsed.bands==entry.profile.bands)
        check(text.contains(entry.source) && text.contains("Measurement channels · Unknown"))
        check(!text.contains("qa-main") && !text.contains("Private listener"))
        print(entry.source,parsed.trim,parsed.bands.count)
    }
    let plain=Headphones.entries.first{$0.offset==nil}!
    check(!plain.studioCanFit && Headphones.samples(plain.id).isEmpty)
    check(HeadphoneEntry.catalogRevision.count==40)
    check(StudioMeasurements.sources(for:plain).isEmpty)
    for item in sony {
        let curves=StudioMeasurements.sources(for:item)
        check(curves.first?.id==item.id && Set(curves.map(\.id))==Set(sony.map(\.id)))
        for curve in curves {
            check(curve.aligned.count==CalibrationGrid.hz.count)
            check(abs(CalibrationGrid.mean(curve.aligned))<1e-9)
        }
    }
    let sources=SourceCurve.load(sony[0].id)
    check(sources.contains{$0.info.rig != sources[0].info.rig && sources[0].exclusion($0) != nil})
    let variant=HeadphoneEntry(id:sony[0].id+" Mk II",brand:"Sony",preamp:0,params:[],offset:nil)
    check(sources[0].exclusion(SourceCurve(entry:variant,info:sources[0].info,raw:[],reference:[]))=="Different variant")
    print("PASS catalog, Sony 30 tuples, unknown channels, absent measurement, incompatible sources and variants")

    let m=Model()
    m.choose(.flat)
    m.copyToOther()
    m.profile.name="Private listener"
    m.openLibrary()
    let state=m.state, history=m.history.past.map(\.id), other=m.other?.profile
    let entry=sony[0]
    m.beginAudition(entry)
    check(!m.live && m.beginOriginal()==nil)
    m.endAudition()
    m.live=true // QA route fixture only. No engine start.
    let slotWet=comparisonTestGain()
    m.studioPage = .parametric
    for original in [false,true] {
        let reference=m.beginStudioHold(original:original)!
        check(m.beginOriginal()==nil)
        m.toggleBypass()
        check(m.studioHold==reference && m.dryPath==original && !m.bypassed)
        m.endStudioHold(reference)
        check(m.studioHold==nil && !m.dryPath && m.audition==nil)
        let temporary=m.beginOriginal()!
        check(m.beginStudioHold(original:original)==nil)
        m.endOriginal(temporary)
        check(!m.dryPath && abs(comparisonTestGain()-slotWet)<0.001)
    }
    m.studioPage = .headphones
    print("PASS reference and Original holds are exclusive in both directions")
    let slotHold=m.beginOriginal()!
    check(m.bypassed && m.dryPath && m.stageStatus(.parametric)=="Skipped")
    check(abs(comparisonTestGain()-m.dryGain)<0.001)
    m.endOriginal(slotHold)
    check(!m.bypassed && abs(comparisonTestGain()-slotWet)<0.001)
    m.beginAudition(entry)
    let wet=comparisonTestGain()
    let expected=min(0,m.frozen(entry.profile).level)
    m.toggleBypass()
    check(m.bypassed && m.audition?.candidate==entry.profile && m.dryPath)
    check(m.stageStatus(.preamp)=="Skipped" && m.pathSummary=="Audition · matched dry")
    check(abs(comparisonTestGain()-expected)<0.001)
    m.toggleBypass()
    check(!m.bypassed && m.audition?.candidate==entry.profile && abs(comparisonTestGain()-wet)<0.001)
    let first=m.beginOriginal()!
    check(m.beginOriginal()==nil && !m.beginInspect() && !m.previewInspect(nil))
    check(m.dryPath && m.stageStatus(.personal)=="Skipped")
    let dry=comparisonTestGain()
    check(abs(dry-expected)<0.001)
    m.startBlind()
    check(m.blind==nil)
    m.endOriginal(first)
    check(!m.dryPath && m.pathSummary=="Audition")
    check(abs(comparisonTestGain()-wet)<0.001)
    check(m.audition?.candidate==entry.profile && m.bypassHold==nil)
    print("PASS 44.1 kHz 1 kHz wet, dry, IEC target dB",wet,dry,expected)
    m.endAudition()
    check(m.state==state && history==m.history.past.map(\.id) && other==m.other?.profile)
    m.beginAudition(sony[1])
    let second=m.beginOriginal()!
    m.endOriginal(first)
    check(m.bypassHold==second)
    m.live=false
    m.endOriginal(second)
    check(m.audition==nil && !m.live && m.state==state)
    m.live=true
    m.toggleBypass()
    m.beginAudition(entry)
    check(m.bypassed && m.beginOriginal()==nil && abs(comparisonTestGain()-expected)<0.001)
    check(m.keepStudioAudition() && m.bypassed && m.other?.profile==other)
    m.toggleBypass()
    m.savePreset("Private listener copy")
    let saved=Model().saved.first{$0.name=="Private listener copy"}!
    check(saved.headphoneID==entry.id && saved.bands==entry.profile.bands && saved.trim==entry.preamp)
    check(Headphones.item(saved.headphoneID)?.publishedSummary==entry.publishedSummary)
    m.beginAudition(sony[1])
    let stale=m.beginOriginal()!
    m.profile.trim = -9
    m.endOriginal(stale)
    check(m.audition==nil && m.profile.trim == -9)
    m.solo(m.profile.bands[0].id)
    m.beginAudition(entry)
    check(m.audition==nil && m.beginOriginal()==nil)
    m.solo(nil)
    m.startBlind()
    check(m.blind != nil)
    m.beginAudition(entry)
    check(m.audition==nil && m.beginOriginal()==nil)
    m.cancelBlind()
    m.beginAudition(entry)
    let routeToken=m.beginOriginal()!
    m.route=77
    m.endOriginal(routeToken)
    check(m.audition==nil && m.profile.trim == -9)
    m.route=1
    print("PASS history, slots, stale token, Keep, bypass, reload, manual edit, stop, solo, ABX and output mismatch")
    for dark in [false,true] {
        m.studioDark=dark
        let p=StudioPalette(dark:dark)
        let name=dark ? "Graphite":"Porcelain"
        _=studioCapture(PublishedHeadphoneDetails(entry:entry,p:p),name+"-details",dark:dark)
        _=studioCapture(StudioMeasurements(entry:entry,p:p),name+"-measurements",dark:dark)
        _=studioCapture(PublishedHeadphoneDetails(entry:entry,p:p),name+"-details",dark:dark)
        for (w,h) in [(845,695),(930,870)] {
            m.beginAudition(entry)
            let token=m.beginOriginal()!
            _=studioCapture(Editor(m:m),name+"-hold-\(w)",dark:dark,width:CGFloat(w),height:CGFloat(h))
            m.endOriginal(token)
            m.endAudition()
        }
    }
    m.beginAudition(sony[1])
    let active=m.beginOriginal()!
    check(m.keepStudioAudition())
    m.endOriginal(active)
    check(m.audition==nil && m.profile==sony[1].profile && !m.bypassed)
    m.beginAudition(entry)
    let cancelled=m.beginOriginal()!
    m.endAudition()
    m.endOriginal(cancelled)
    check(m.profile==sony[1].profile && m.audition==nil && m.live)
    print("PASS Keep and Cancel while holding")

    // Send events only to this offscreen QA window. No global input or device access.
    m.beginAudition(entry)
    let host=NSHostingView(rootView:MatchedBypassButton(m:m,p:StudioPalette(dark:false))
        .buttonStyle(StudioKey(p:StudioPalette(dark:false),small:true))
        .environment(\.accessibilityEnabled,true).frame(width:200,height:48))
    let window=NSWindow(contentRect:NSRect(x:-20000,y:-20000,width:200,height:48),
                        styleMask:[.titled],backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false
    window.contentView=host
    window.orderBack(nil)
    window.makeKey()
    func settle(_ seconds:Double=0.12) {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))
        host.layoutSubtreeIfNeeded()
    }
    var time=ProcessInfo.processInfo.systemUptime
    func mouse(_ type:NSEvent.EventType,_ x:Double,_ elapsed:Double=0.08) {
        time+=elapsed
        let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:24),modifierFlags:[],
            timestamp:time,windowNumber:window.windowNumber,
            context:nil,eventNumber:1,clickCount:1,pressure:1)!
        window.sendEvent(event)
        settle()
    }
    settle()
    func key(_ type:NSEvent.EventType,_ repeated:Bool=false) {
        let event=NSEvent.keyEvent(with:type,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:"o",charactersIgnoringModifiers:"o",isARepeat:repeated,keyCode:31)!
        window.sendEvent(event)
        settle()
    }
    key(.keyDown)
    let keyToken=m.bypassHold
    check(keyToken != nil)
    key(.keyDown,true)
    check(m.bypassHold==keyToken)
    key(.keyUp)
    check(m.bypassHold==nil)
    let before=m.state, historyIDs=m.history.past.map(\.id)
    let candidateIDs=m.audition!.candidate.bands.map(\.id)
    let candidateWet=comparisonTestGain()
    mouse(.leftMouseDown,60)
    check(m.bypassHold != nil && m.bypassed)
    mouse(.leftMouseUp,60,0.4)
    check(m.bypassHold==nil && !m.bypassed)
    check(abs(comparisonTestGain()-candidateWet)<0.001)
    mouse(.leftMouseDown,60)
    mouse(.leftMouseUp,60)
    check(m.bypassed && m.bypassHold==nil && abs(comparisonTestGain()-expected)<0.001)
    mouse(.leftMouseDown,60)
    mouse(.leftMouseUp,60,0.5)
    check(m.bypassed && m.bypassHold==nil)
    mouse(.leftMouseDown,60)
    mouse(.leftMouseUp,60)
    check(!m.bypassed && abs(comparisonTestGain()-candidateWet)<0.001)
    mouse(.leftMouseDown,60)
    check(m.bypassHold != nil)
    NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:window)
    settle()
    check(m.bypassHold==nil)
    mouse(.leftMouseUp,60)
    check(!m.bypassed)
    mouse(.leftMouseDown,60)
    mouse(.leftMouseDragged,-60)
    check(m.bypassHold==nil)
    mouse(.leftMouseUp,-60)
    check(!m.bypassed && m.audition?.candidate.bands.map(\.id)==candidateIDs)
    check(m.state==before && m.history.past.map(\.id)==historyIDs && m.other?.profile==other)
    m.endAudition()
    mouse(.leftMouseDown,60)
    check(m.bypassed)
    mouse(.leftMouseUp,60,0.5)
    check(!m.bypassed && m.profile==before.profile)
    window.orderOut(nil)
    window.contentView=nil
    print("PASS native toggle, hold, already dry, O repeat, drag out, focus loss, identical preview, slot and history")
    m.live=false
}
