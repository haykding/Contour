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
    check(history.pixels.firstIndex(of:255).map{$0%60}==29)
    history.append(silent,top:20000,now:6)
    check(history.pixels.allSatisfy{$0==0})
    for i in 0..<1200 {history.append(burst,top:20000,now:Double(i)/10+7)}
    check(history.pixels.count==5760)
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
    d.activate(true)
    let trace=SpectrumView.Trace()
    trace.frame=NSRect(x:0,y:0,width:400,height:120)
    trace.active(true)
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
    // Exercise the window's own timer with disposable render data. This is
    // a run-loop cost sample, not a composited UI or playback benchmark.
    for mode in ["off","visible","hidden"] {
        d.activate(mode=="visible")
        let start=clock()
        for _ in 0..<12 {
            deviceTestRender(&samples,0,0)
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.1))
        }
        print("Host",mode,"CPU ms",1000*Double(clock()-start)/Double(CLOCKS_PER_SEC))
        check((d.history.tick != nil)==(mode=="visible"))
    }
    for dark in [false,true] {
        m.studioDark=dark
        w.setContentSize(dark ? NSSize(width:460,height:380):NSSize(width:560,height:430))
        settle()
        let origin=ProcessInfo.processInfo.systemUptime + (dark ? 7:0)
        for i in 0..<60 {
            var bins=[Float](repeating:-95,count:320)
            for j in 0..<9 {bins[80+i*3+j] = -Float(j*9)}
            let points=(0..<512).map{Float(sin(Double($0)*0.65)*0.7)}
            d.consume(AnalyzerReading(hz:1000,db:-6.02,correlation:0.8),points,bins,20000,Double(i)/10+origin)
        }
        check(d.history.pixels.filter{$0==255}.count==60)
        _=capture(dark ? "graphite":"porcelain")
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
