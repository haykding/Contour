import SwiftUI
import AppKit

private func check(_ ok: Bool, _ line: Int = #line) {
    if !ok { fputs("Export QA failed at line \(line)\n",stderr); exit(1) }
}

private func rejects(_ block: () throws -> Void, _ line: Int = #line) {
    do { try block(); check(false,line) } catch {}
}

// Evaluate H(z) directly instead of the production response's symmetry reduction.
private func digital(_ bank: [Filter], _ hz: Double, _ rate: Double) -> Double {
    let w = 2*Double.pi*hz/rate
    func magnitude(_ a: Double,_ b: Double,_ c: Double) -> Double {
        hypot(a + b*cos(w) + c*cos(2*w), b*sin(w) + c*sin(2*w))
    }
    return bank.reduce(0) { sum, f in
        sum + 20*log10(magnitude(f.b0,f.b1,f.b2)/magnitude(1,f.a1,f.a2))
    }
}

private struct Maximum: CustomStringConvertible {
    var db = -1.0, at = 0.0
    mutating func record(_ value: Double, _ hz: Double) {
        check(value.isFinite)
        if abs(value) > db { db = abs(value); at = hz }
    }
    var description: String { String(format:"%.8g@%.2f",db,at) }
}

private func preview(_ bands: [Band], _ layout: HardwareLayout = .adjustable,
                     _ rate: Double = 48000, _ trim: Double = -6) throws -> HardwarePreview {
    try HardwarePreview(profile:Profile(name:"Synthetic",bands:bands),preamp:trim,layout:layout,rate:rate)
}

private func verifyRenders() throws {
    // Exact 6 dB center and unity through a boost/cut inverse pair.
    let tolerance = 0.000001
    for rate in HardwareLayout.rates {
        let pair = [6.0,-6].map { Band(hz:1000,gain:$0,q:1).filter(rate) }
        check(abs(impulseMagnitude(pair,1,1000,rate)-6) < tolerance/10)
        check(abs(digital([pair[0]],1000,rate)-6) < tolerance/10)
        for f in [20.0,1000,20000] {
            check(abs(impulseMagnitude(pair,2,f,rate)) < tolerance/10)
            check(abs(digital(pair,f,rate)) < tolerance/10)
        }
    }
    print("Reference passed. Pairwise tolerance",tolerance,"dB")
    print("rate center gain Q impulse/digital digital/graph impulse/graph analog-departure export-worst (absolute dB@Hz)")
    for rate in HardwareLayout.rates {
        for center in [10000.0,14000,18000] {
            for gain in [6.2,-6.2] {
                for q in [0.7,8.0] {
                    let input = Band(hz:center,gain:gain,q:q)
                    let test = try preview([input],.adjustable,rate)
                    let b = test.exported.bands[0]
                    let f = [b.filter(rate)]
                    var id = Maximum(), dg = Maximum(), ig = Maximum(), analog = Maximum()
                    let a = pow(10,b.gain/40)
                    for (i,s) in test.points.enumerated() {
                        let r = s.hz/b.hz
                        let shape = 20*log10(hypot(1-r*r,r*a/b.q)/hypot(1-r*r,r/(a*b.q)))
                        analog.record(shape-s.rounded,s.hz)
                        guard i % 128 == 0 || s.hz == b.hz || s.hz == 20000 else { continue }
                        let impulse = impulseMagnitude(f,1,s.hz,rate)
                        let coefficient = digital(f,s.hz,rate)
                        id.record(impulse-coefficient,s.hz)
                        dg.record(coefficient-s.rounded,s.hz)
                        ig.record(impulse-s.rounded,s.hz)
                    }
                    print(Int(rate),Int(center),gain,q,id,dg,ig,analog,abs(test.worst.error))
                    check(max(id.db,dg.db,ig.db) < tolerance)
                }
            }
        }
        let stacked = try preview([Band(hz:19000,gain:5,q:3),Band(hz:19000,gain:7,q:4)],.adjustable,rate)
        let bank = stacked.exported.bands.map { $0.filter(rate) }
        check(abs(stacked.headroom + 6) < tolerance)
        check(abs(impulseMagnitude(bank,2,19000,rate)-12) < tolerance)
    }
    print("PASS 36 high-frequency cases, none unsupported. Stacked 19 kHz boosts passed at all rates.")
}

@MainActor private func checkExport() throws {
    let exact = zip(HardwareLayout.centers,[3.0,-2,5,1.5,-1]).map { Band(hz:$0,gain:$1,q:1.4) }
    let five = try preview(exact,.fixed)
    check(five.rms < 1e-9 && abs(five.worst.error) < 1e-9)
    let filters = five.exported.bands.map { $0.filter(48000) }
    for f in HardwareLayout.centers {
        check(abs(impulseMagnitude(filters,5,f,48000)-digital(filters,f,48000)) < 1e-6)
    }
    print("Fixed five exact RMS",five.rms)
    let narrow = Band(hz:2450,gain:9,q:18)
    let mismatch = try preview([narrow],.fixed)
    let fitted = mismatch.exported.bands.map { $0.filter(48000) }
    let original = [narrow.filter(48000)]
    var dense = Maximum()
    for i in 0...100000 {
        let hz = 20*exp(log(1000)*Double(i)/100000)
        dense.record(digital(fitted,hz,48000)-digital(original,hz,48000),hz)
    }
    print("Fixed mismatch",mismatch.worst.error,mismatch.worst.hz,"dense",dense,"RMS",mismatch.rms)
    check(mismatch.points.contains { $0.hz == 2450 })
    check(abs(mismatch.worst.hz-dense.at) < 2 && abs(mismatch.worst.error+dense.db) < 0.002)

    let many = (0..<12).map { i in Band(hz:Double(100+i*500),gain:i < 10 ? 0.5:8,q:2) }
    let optimized = try preview(many)
    let truncated = many.prefix(10).map { $0.filter(48000) }
    let all = many.map { $0.filter(48000) }
    let residual = HardwarePreview.grid(4096).map { digital(truncated,$0,48000)-digital(all,$0,48000) }
    let baseline = sqrt(residual.reduce(0) { $0+$1*$1 } / Double(residual.count))
    let grid = HardwarePreview.grid(768)
    let target = grid.map { -digital(all,$0,48000) }
    var raw = Array(repeating:EQBand(),count:12)
    let count = fitSmart(grid,target,Int32(grid.count),48000,&raw,12,20,20000)
    check(count > 0)
    let unrestricted = raw.prefix(Int(count)).map { design($0.kind,$0.hz,$0.gain,$0.q,48000,0) }
    let errors = HardwarePreview.grid(4096).map { digital(unrestricted,$0,48000)-digital(all,$0,48000) }
    let unrounded = sqrt(errors.reduce(0) { $0+$1*$1 } / Double(errors.count))
    print("12 filters RMS exact 0, unrestricted fit",unrounded,"truncated",baseline,"optimized",optimized.rms)
    check(optimized.rms < baseline && optimized.exported.bands.count <= 10)

    var tone = Profile(name:"Stereo",bands:[Band(hz:90,gain:3,q:0.7,kind:2),
                                            Band(hz:100,gain:1,channel:1,enabled:false)])
    tone.toneSettings = Tone(mid:2)
    tone.headphoneMix = HeadphoneMix(enabled:true)
    let folded = try HardwarePreview(profile:tone,preamp:-6,layout:.adjustable,rate:48000)
    check(folded.exported.bands.count == 2 && folded.rms < 1e-9 && !folded.exported.headphoneMix.enabled)
    check(!folded.text.contains(tone.name))
    for sign in [-1.0,1] {
        let rounded = try preview([Band(hz:2450.5,gain:sign*2.25,q:1.25)],.adjustable,48000,sign*1.25)
        check(rounded.exported.trim == sign*1.5 && rounded.preampDelta == sign*0.25)
        check(HardwareLayout.roundGain(sign*2.25) == sign*2.5)
        try HardwareLayout.adjustable.validate(rounded.exported)
    }
    for b in [Band(hz:10),Band(hz:.nan),Band(hz:1000,gain:.infinity),Band(hz:200,q:0),
              Band(hz:80,kind:1),Band(hz:300,channel:1),Band(hz:400,channel:2)] {
        rejects { _ = try preview([b]) }
    }
    rejects { _ = try preview(exact,.fixed,32000) }
    rejects { _ = try preview(exact,.fixed,48000,13) }
    var invalid = five.exported
    invalid.bands.removeLast()
    rejects { try HardwareLayout.fixed.validate(invalid) }
    invalid.bands = many
    rejects { try HardwareLayout.adjustable.validate(invalid) }
    invalid.bands = [Band(hz:120,gain:0.25,q:1)]
    rejects { try HardwareLayout.adjustable.validate(invalid) }

    let folder = URL(fileURLWithPath:".build/export111",isDirectory:true)
    let slots = [Profile(name:"A",bands:exact),Profile(name:"B",bands:many)]
    let before = slots
    let copy = try HardwarePreview(profile:slots[0],preamp:-6,layout:.fixed,rate:48000)
    try copy.save(to:nil)
    rejects { try copy.save(to:folder.appendingPathComponent(UUID().uuidString+"/fail.txt")) }
    let url = folder.appendingPathComponent("roundtrip.txt")
    try copy.save(to:url)
    let file = try String(contentsOf:url,encoding:.utf8)
    check(file == copy.text && slots == before)
    let parsed = try PresetFile.parse(file,name:"Round trip",rate:48000)
    check(parsed.profile.bands == exact)
    print("PASS invalid inputs, rounding, cancel, failed write and saved copy")
    for dark in [false,true] {
        let palette = StudioPalette(dark:dark)
        let source = HardwareSource(profile:Profile(name:String(repeating:"Synthetic long name ",count:8),
                                                   bands:[narrow]),preamp:-6,slot:"A")
        let host = NSHostingView(rootView:StudioHardwareExport(source:source,p:palette))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:560),
                              styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named:dark ? .darkAqua:.aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x:-20000,y:-20000))
        window.orderBack(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.65))
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:bitmap)
        let png = bitmap.representation(using:.png,properties:[:])!
        try png.write(to:folder.appendingPathComponent(dark ? "sheet-dark.png":"sheet-light.png"))
        print("Sheet capture",dark ? "Graphite":"Porcelain",host.bounds.size)
    }
}

@MainActor func runQA() {
    do {
        try verifyRenders()
        try checkExport()
        print("PASS hardware export offline QA")
    } catch { fputs("Export QA error \(error)\n",stderr); exit(1) }
}
