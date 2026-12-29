#if QA
import SwiftUI
import AppKit

// Link instead of QATests.swift in the dedicated, disposable analyzer host.
@MainActor func runQA() {
    defer {settings.removePersistentDomain(forName:qaDomain)}
    func check(_ ok:Bool,_ line:Int = #line) {
        if !ok {print("FAIL analyzer",line);settings.removePersistentDomain(forName:qaDomain);exit(1)}
    }
    var history=AnalyzerHistory()
    let burst:[Float]=[-90,0,-90],silent:[Float]=[-100,-100,-100]
    history.append(burst,top:20000,now:0)
    history.append(silent,top:20000,now:3)
    check(history.row(180)?.max()==0 && history.row(1)==nil)
    history.append(silent,top:20000,now:6)
    check(history.row(180)?.max() == -100 && history.rows.compactMap{$0}.count==2)
    for i in 0..<1200 {history.append(burst,top:20000,now:Double(i)/60+7)}
    check(history.rows.count==360 && history.rows.allSatisfy{$0?.count==320})
    check(history.row(359) != nil && history.row(360)==nil)
    let m=Model()
    m.live=true
    m.choose(.hd)
    let w=NSWindow(contentRect:NSRect(x:-20000,y:-20000,width:560,height:430),
                   styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    w.isReleasedWhenClosed=false
    let host=NSHostingView(rootView:AnalyzerWindow(m:m).environment(\.accessibilityEnabled,true))
    w.contentView=host
    w.orderBack(nil)
    defer {w.orderOut(nil);w.contentView=nil}
    func settle(){
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.08))
        host.layoutSubtreeIfNeeded()
        w.displayIfNeeded()
    }
    func labels(_ element:Any)->[String] {
        guard let item=element as? NSObject else {return []}
        func attribute(_ key:String)->AnyObject? {
            let s=NSSelectorFromString(key)
            return item.responds(to:s) ? item.perform(s)?.takeUnretainedValue():nil
        }
        let children=attribute("accessibilityChildren") as? [Any] ?? []
        return ["accessibilityLabel","accessibilityHelp","accessibilityTitle","accessibilityValue"].compactMap{attribute($0) as? String}+children.flatMap(labels)
    }
    // SwiftUI exposes AppKit accessibility selectors on its button elements.
    func press(_ title:String,in element:Any)->Bool {
        guard let item=element as? NSObject else {return false}
        func value(_ name:String)->AnyObject? {
            let selector=NSSelectorFromString(name)
            guard item.responds(to:selector) else {return nil}
            return item.perform(selector)?.takeUnretainedValue()
        }
        if value("accessibilityLabel") as? String == title || value("accessibilityTitle") as? String == title {
            return (item as AnyObject).accessibilityPerformPress?() == true
        }
        let children=value("accessibilityChildren") as? [Any] ?? []
        return children.contains{press(title,in:$0)}
    }
    func display(_ v:NSView)->AnalyzerDisplay? {
        if let d=v as? AnalyzerDisplay {return d}
        return v.subviews.lazy.compactMap(display).first
    }
    func capture(_ name:String)->Data {
        let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:bitmap)
        let data=bitmap.representation(using:.png,properties:[:])!
        try! data.write(to:URL(fileURLWithPath:".build/116/"+name+".png"))
        print(name,host.bounds.size,labels(host))
        return data
    }
    settle()
    check(w.level == .floating)
    guard let d=display(host) else {check(false);return}
    let initial=d.reduced
    check(press("Real-time",in:host))
    settle()
    check(d.reduced != initial)
    if d.reduced {
        check(press("Real-time",in:host))
        settle()
    }
    check(!d.reduced && GraphRefresh.shared.realtime==true)
    d.activate(true)
    let trace=SpectrumView.Trace()
    trace.frame=NSRect(x:0,y:0,width:400,height:120)
    trace.active(true)
    trace.bins=Array(repeating:-10,count:320)
    trace.drawBins(10)
    trace.bins=Array(repeating:-100,count:320)
    trace.drawBins(10.25)
    check(abs(trace.levels[40]+19)<0.001)
    var samples=[Float](repeating:0,count:8820)
    for _ in 0..<3 {deviceTestRender(&samples,0,0)}
    SpectrumReader.shared.refresh(from:trace)
    check(trace.bins.max()! > -90 && d.history.tick != nil)
    // Simulate occlusion, then editor teardown with the analyzer still open.
    d.isHidden=true
    settle()
    check(!d.active && d.history.tick==nil)
    deviceTestRender(&samples,0,0)
    SpectrumReader.shared.refresh(from:trace)
    check(trace.bins.max()! > -90 && d.history.tick==nil)
    d.isHidden=false
    d.activate(true)
    trace.active(false)
    check(d.active)
    deviceTestRender(&samples,0,0)
    SpectrumReader.shared.refresh(from:nil)
    check(d.history.tick != nil)
    d.activate(false)
    check(d.history.tick==nil)
    // Closing a titled host must release the last reader even when retained.
    let other=NSWindow(contentRect:NSRect(x:-20000,y:-20000,width:500,height:260),
                       styleMask:[.titled,.closable],backing:.buffered,defer:false)
    other.isReleasedWhenClosed=false
    let retained=AnalyzerDisplay()
    other.contentView=retained
    other.orderBack(nil)
    retained.activate(true)
    other.close()
    check(!retained.active)
    other.contentView=nil
    // An offscreen QA window has no guaranteed display pulses. Inject
    // 60 display events per second and require data in every visible frame.
    // Exercise both motion policies independently of host preferences.
    d.reduced=false
    for mode in ["off","visible","hidden"] {
        d.activate(mode=="visible")
        let start=clock()
        print("Scheduled",mode,d.active,d.reduced,SpectrumReader.shared.displayScheduled)
        check(SpectrumReader.shared.displayScheduled == (mode=="visible"))
        var received=0
        let origin=ProcessInfo.processInfo.systemUptime
        for i in 0..<72 {
            deviceTestRender(&samples,0,0)
            let before=d.history.tick
            SpectrumReader.shared.refresh(from:nil,now:origin+Double(i)/60)
            if d.history.tick != before {received+=1}
        }
        print("Injected 72 pulses",mode,received)
        check(received == (mode=="visible" ? 72:0)) // deviceTestRender includes three warm-up blocks
        if mode=="visible" {
            d.reduced=true
            check(!SpectrumReader.shared.displayScheduled && !d.due(origin+1.25) && d.due(origin+2.25))
            d.reduced=false
            check(SpectrumReader.shared.displayScheduled)
        }
        print("Host",mode,"CPU ms",1000*Double(clock()-start)/Double(CLOCKS_PER_SEC))
        check((d.history.tick != nil)==(mode=="visible"))
    }
    let start=ProcessInfo.processInfo.systemUptime
    check(d.mode == .split)
    for i in 0..<360 {
        let time=Double(i)/60
        var bins=[Float]()
        for j in 0..<320 {
            let f=Double(j)/319
            let bass=25*exp(-pow((f-0.29)/0.12,2))
            let beat=22*exp(-time.truncatingRemainder(dividingBy:0.6)*12)
            let tone=32*exp(-pow((f-0.6)/0.009,2))
            let sweep=18*exp(-pow((f-0.45-0.05*sin(time*3))/0.01,2))
            let noise=6*sin(f*530+time)+4*cos(f*267-time*4)+5*sin(f*1143+time*6)
            bins.append(Float(min(-4,-74+bass+beat+tone+sweep+noise)))
        }
        var points=[Float]()
        for n in 0..<8192 {
            let z=Double(n)
            let mid=0.23*sin(0.53*z)+0.20*sin(1.17*z)+0.18*sin(0.089*z)
            let side=0.12*sin(1.71*z)+0.08*cos(0.18*z)
            points.append(Float(mid-side))
            points.append(Float(mid+side))
        }
        d.consume(AnalyzerReading(hz:1000,db:-6.02,correlation:0.8),points,bins,20000,time+start)
    }
    check(d.history.rows.compactMap{$0}.count==360)
    for dark in [false,true] {
        m.studioDark=dark
        w.setContentSize(NSSize(width:1030,height:690))
        settle()
        check(display(host) === d)
        for mode in AnalyzerMode.allCases {
            check(press(mode.rawValue,in:host))
            settle()
            check(display(host) === d && d.mode==mode)
            d.inspect(179,216)
            let previous=d.accessibilityLabel()
            func key(_ code:UInt16){
                let e=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
                d.keyDown(with:e)
            }
            key(124)
            check(d.accessibilityLabel() != previous)
            key(123)
            check(d.accessibilityLabel()==previous && d.history.rows.compactMap{$0}.count==360)
            check(d.accessibilityLabel()?.contains("−3.6") == true || d.accessibilityLabel()?.contains("-3.6") == true)
            _=capture((dark ? "graphite-":"porcelain-")+mode.rawValue)
        }
        w.setContentSize(NSSize(width:720,height:540))
        settle()
        _=capture(dark ? "graphite-min":"porcelain-min")
    }
    m.rate=48000
    settle()
    check(display(host) !== d && display(host)?.history.tick==nil)
    m.deviceUID=""
    settle()
    check(display(host)==nil && labels(host).contains("Disconnected"))
    m.deviceUID="qa-main";m.rate=44100;m.live=false
    settle()
    check(labels(host).contains("Stopped"))
    m.live=true
    for _ in 0..<8 {m.choose(.flat);m.choose(.hd)}
    settle()
    check(labels(host).contains{$0.contains("Unassigned")})
    let compact=NSHostingView(rootView:AnalyzerWindow(m:m,compact:true).environment(\.accessibilityEnabled,true))
    w.contentView=compact
    w.setContentSize(NSSize(width:380,height:260))
    func compactCheck(_ expected:String,_ name:String){
        settle()
        compact.layoutSubtreeIfNeeded()
        let ax=labels(compact)
        print(name,ax)
        check(ax.contains{$0.contains(expected)})
        let bitmap=compact.bitmapImageRepForCachingDisplay(in:compact.bounds)!
        compact.cacheDisplay(in:compact.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/116/"+name+".png"))
    }
    compactCheck("Filter response","compact")
    m.toggleBypass()
    compactCheck("Matched bypass","bypass")
    check(!labels(compact).contains{$0.contains("Filter response")})
    // 1.12 respects saved bypass, and Original applies dry only during a hold.
    m.studioDark=false
    m.beginAudition(Headphones.entries[0])
    compactCheck("Matched bypass","dry-preview")
    check(m.dryPath && !labels(compact).contains{$0.contains("Filter response")})
    m.endAudition()
    m.toggleBypass()
    m.beginAudition(Headphones.entries[0])
    compactCheck("Preview","preview")
    guard let hold=m.beginOriginal() else {check(false);return}
    compactCheck("Matched bypass","original")
    check(m.dryPath && !labels(compact).contains{$0.contains("Filter response")})
    m.endOriginal(hold)
    compactCheck("Filter response","release")
    check(!m.dryPath && labels(compact).contains{$0.contains("Filter response")})
    m.endAudition()
    m.toggleBypass()
    compactCheck("Matched bypass","restored")
    m.toggleBypass()
    var unknown=Profile.flat
    unknown.name=String(repeating:"Long manual profile ",count:6)
    m.choose(unknown)
    compactCheck("No headphone selected","manual")
    check(!labels(compact).contains{$0.contains("660S2")})
    m.live=false
    compactCheck("Stopped","stopped")
    check(!labels(compact).contains{$0.contains("Filter response")})
    m.live=true
    w.contentView=host
    w.setContentSize(NSSize(width:560,height:430))
    m.blind=BlindSession(references:(.hd,.flat),route:m.intendedRoute,usingB:false,bypassed:false,matchAB:false,adaptive:false)
    func trial(_ bit:Bool)->([String],Data) {
        m.blind!.score=BlindScore(test:Array(repeating:bit,count:10))
        settle()
        return (labels(host),capture(bit ? "trialB":"trialA"))
    }
    let a=trial(false),b=trial(true)
    check(display(host)==nil && a.0.contains("Listening Lab") && a.0==b.0 && a.1==b.1)
    print("PASS analyzer window, single reader, history, route and blind privacy")
}
#endif
