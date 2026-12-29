import SwiftUI
import AppKit
private typealias RotaryState<Value> = SwiftUI.State<Value>


/// A stable address for an edit. An outstanding mouse or field callback must
/// never write through to another route, A/B side or Personal EQ layout.
@MainActor struct DialTarget: Hashable {
    let slot: EditKey
    let five: Bool
    let index: Int

    init(_ m: Model, _ index: Int) {
        slot = m.key(m.usingB)
        five = m.profile.toneSettings.usePersonal
        self.index = index
    }

    func available(_ m: Model) -> Bool {
        !m.listening && m.audition == nil && m.soloID == nil &&
        m.key(m.usingB) == slot && m.profile.toneSettings.usePersonal == five
    }

    func band(_ m: Model) -> Band {
        let tone = m.profile.toneSettings
        if five { return tone.personalBands[index] }
        switch index {
        case 0: return Band(hz: 120, gain: tone.bass, q: 0.707, kind: 2)
        case 2: return Band(hz: tone.midHz, gain: tone.mid, q: 0.8)
        default: return Band(hz: 4000, gain: tone.treble, q: 0.707, kind: 3)
        }
    }

    func set(_ value: Double, on m: Model, key: WritableKeyPath<Band, Double> = \.gain) {
        guard available(m), value.isFinite else { return }
        var b = band(m)
        let next: Double
        switch key {
        case \Band.gain: next = min(9, max(-9, (value * 100).rounded() / 100))
        case \Band.hz: next = five ? min(20000, max(20, (value * 10).rounded() / 10)) : min(4000, max(200, value.rounded()))
        default: next = min(10, max(0.1, (value * 1000).rounded() / 1000))
        }
        guard b[keyPath:key] != next else { return }
        b[keyPath:key] = next
        if m.selectedTone != index { m.selectedTone = index }
        m.replaceTone(index, b)
    }
}

struct StudioDials: View {
    @ObservedObject var m: Model
    let p: StudioPalette

    var body: some View {
        let five = m.profile.toneSettings.usePersonal
        let indices = five ? [0, 1, 2, 3, 4] : [0, 2, 4]
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(indices, id: \.self) { index in
                    let target = DialTarget(m,index)
                    StudioDialChannel(m: m, p: p, target: target, height: geometry.size.height, narrow:geometry.size.width/CGFloat(indices.count)<120)
                        .id(target)
                        .disabled(!target.available(m))
                        .overlay(alignment: .leading) {
                            if index != 0 { p.line.frame(width: 1) }
                        }
                }
            }
        }
        .background(p.panel)
        .overlay(alignment: .top) { p.line.frame(height: 1) }
    }
}

private struct StudioDialChannel: View {
    @ObservedObject var m: Model
    let p: StudioPalette
    let target: DialTarget
    let height: CGFloat
    let narrow:Bool
    @RotaryState private var details = false
    @RotaryState private var hovering = false

    private var i: Int { target.index }
    private var name: String { m.toneName(i) }
    private var selected: Bool { (m.inspectingTone ?? m.hoveredTone ?? m.selectedTone ?? 0) == i }
    private var muted: Bool { m.profile.toneSettings.muted(i) }

    private func editBand() {
        m.selectedTone = i
        details = true
    }

    private func toggleMute() {
        guard target.available(m) else { return }
        m.selectedTone = i
        m.edit(muted ? "Enable " + name : "Mute " + name) { m.profile.toneSettings.toggleMute(i) }
    }

    private func value(_ key: WritableKeyPath<Band,Double>) -> Binding<Double> {
        Binding(get: { target.band(m)[keyPath:key] }, set: { target.set($0, on: m, key: key) })
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(name).font(.headline)
                Spacer()
                Button(muted ? "Enable" : "Mute", action: toggleMute).buttonStyle(.plain).foregroundStyle(p.accent)
            }
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Gain · dB")
                    NumberBox(value: value(\.gain), limits: -9...9, step: 0.1, label: name+" gain in dB", owner: m)
                }
                GridRow {
                    Text("Frequency · Hz")
                    NumberBox(value: value(\.hz), limits: target.five ? 20...20000 : 200...4000,
                              step: 1, label: name+" frequency in Hz",
                              defaultValue: target.five ? Tone().personalBands[i].hz : 1000, owner: m)
                        .disabled(!target.five && i != 2)
                }
                GridRow {
                    Text("Q")
                    NumberBox(value: value(\.q), limits: 0.1...10, step: 0.01, label: name+" Q factor",
                              defaultValue: Tone().personalBands[i].q, owner: m).disabled(!target.five)
                }
            }
            HStack {
                Text(["Low shelf", "Bell", "Bell", "Bell", "High shelf"][i]).foregroundStyle(p.soft)
                Spacer()
                Button("Done") { details = false }.keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(p.ink).padding(16).frame(width: 274).background(p.panel)
    }

    private func step(_ direction: Double, gain: Double) -> some View {
        Button {
            let amount: Double = NSEvent.modifierFlags.contains(.shift) ? 0.01 : 0.1
            target.set(target.band(m).gain + direction * amount, on: m)
        } label: {
            Image(systemName: direction > 0 ? "plus" : "minus")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 20)
                .background(p.panel, in: Circle())
                .overlay(Circle().strokeBorder(p.soft.opacity(0.4)))
                .frame(width: narrow ? 21:25, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(gain * direction >= 9)
        .accessibilityLabel((direction > 0 ? "Raise " : "Lower ") + name + " gain")
        .help("Adjust by 0.1 dB. Hold Shift for 0.01 dB.")
    }

    var body: some View {
        let band = target.band(m)
        let compact = height < 148
        let freq = band.hz >= 1000 ? studioText("%.3g kHz", band.hz / 1000) : studioText("%.3g Hz", band.hz)
        let number = target.five ? i + 1 : i / 2 + 1
        let gain = band.gain == 0 ? studioText("%.1f",0.0) : studioText( abs(band.gain * 10 - (band.gain * 10).rounded()) < 0.001 ? "%+.1f" : "%+.2f", band.gain).replacingOccurrences(of: "-", with: "−")
        return VStack(spacing: 0) {
            Button(action: editBand) {
                VStack(spacing: 2) {
                    HStack(spacing: 5) {
                        Text(studioText("%02d", number)).font(.system(size: 11, design: .monospaced)).foregroundStyle(selected ? p.accent : p.soft)
                        Text(name).font(.system(size: compact ? 12 : 14, weight: .semibold)).strikethrough(muted)
                        if muted { Image(systemName: "speaker.slash.fill").font(.caption) }
                        if compact && !narrow { Text(freq).font(.system(size: 10, design: .monospaced)).foregroundStyle(p.soft) }
                    }
                    if !compact || narrow { Text(freq).font(.system(size: 12, design: .monospaced)).foregroundStyle(p.soft) }
                }.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Edit "+name+", "+freq)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .popover(isPresented: $details) { editor.studioPopup(p) }
            .help("Edit gain, frequency and Q, or mute this band.")
            StudioRotary(m: m, p: p, index: i, gain: band.gain, selected: selected)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(muted || m.profile.toneSettings.bypass ? 0.55 : 1)
                .help("Drag up or down, use arrows or Option-scroll. Shift for precision. Double-click to reset gain.")
            HStack(spacing: 2) {
                step(-1, gain: band.gain)
                Button(action: editBand) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(gain).font(.system(size: narrow ? 15 : height > 184 ? 21 : 17, weight: .semibold)).monospacedDigit()
                        Text("dB").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(selected ? p.accent : p.ink)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(minWidth: 43, minHeight: 25)
                }
                .buttonStyle(.plain).accessibilityLabel("Type "+name+" gain").accessibilityValue(gain+" dB")
                step(1, gain: band.gain)
            }
        }
        .foregroundStyle(p.ink)
        .padding(.top, compact ? 5 : height > 190 ? 13 : 6)
        .padding(.bottom, compact ? 2 : height > 190 ? 12 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(selected ? p.selected : hovering ? p.inset : p.panel)
        .overlay(alignment: .top) { if selected { p.hot.frame(height: 3) } }
        .onHover { inside in
            hovering = inside
            if inside {
                m.hoveredTone = i
                if m.inspecting != nil { m.previewInspect(i) }
            } else if m.hoveredTone == i { m.hoveredTone = nil }
        }
        .contextMenu {
            Button("Edit "+name+"…", action: editBand)
            Button(muted ? "Enable band" : "Mute band", action: toggleMute)
            Button("Reset gain") { target.set(0, on: m) }
            Button("Inspect frequency (4 seconds)") { m.previewFromMenu(i) }
                .disabled(!m.live || m.bypassed || m.profile.toneSettings.bypass)
        }
    }
}

/// NSSlider retains standard slider accessibility actions and keyboard focus.
/// The static face is sampled once, never during a gesture or audio update.
struct StudioRotary: NSViewRepresentable {
    let m: Model
    let p: StudioPalette
    let index: Int
    let gain: Double
    let selected: Bool

    func makeNSView(context: Context) -> Control {
        let view = Control()
        view.minValue = -9
        view.maxValue = 9
        view.target = view
        view.action = #selector(Control.changed)
        view.focusRingType = .exterior
        return view
    }

    func updateNSView(_ view: Control, context: Context) {
        view.model = m
        view.address = DialTarget(m,index)
        view.isEnabled = context.environment.isEnabled
        view.setAccessibilityLabel(m.toneName(index) + " gain in dB")
        let status = m.profile.toneSettings.muted(index) ? "Muted. " : ""
        view.setAccessibilityValueDescription(status + EQNumberFormat().format(gain) + " dB")
        if view.doubleValue != gain { view.doubleValue = gain }
        if view.palette?.dark != p.dark || view.palette?.contrast != p.contrast || view.selected != selected {
            view.palette = p
            view.selected = selected
            view.needsDisplay = true
        }
    }

    static func dismantleNSView(_ view: Control, coordinator: ()) {
        view.end(cancel: true)
        view.model = nil
    }

    final class Control: NSSlider {
        weak var model: Model?
        fileprivate var address: DialTarget?
        fileprivate var palette: StudioPalette?
        fileprivate var selected = false
        var index: Int { address?.index ?? -1 }
        private var trackingAddress: DialTarget?
        private var origin: CGFloat = 0
        private var fineDrag = false
        private var initial = 0.0
        private var wheelTimer: Timer?
        private var editing: Bool {
            guard let model, let trackingAddress else { return false }
            return trackingAddress == address && trackingAddress.available(model) &&
                   model.transaction?.name == editName && model.transaction?.continuous == true
        }
        private var editName: String { (model?.toneName(index) ?? "Tone") + " gain" }

        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override var acceptsFirstResponder: Bool { isEnabled }
        override var isFlipped: Bool { true }
        override var focusRingMaskBounds: NSRect {
            let r = min(bounds.width, bounds.height) * 0.39
            return NSRect(x: bounds.midX-r, y: bounds.midY-r, width: 2*r, height: 2*r)
        }
        override func drawFocusRingMask() { NSBezierPath(ovalIn: focusRingMaskBounds).fill() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            if let newWindow {
                NotificationCenter.default.addObserver(self, selector: #selector(lostWindow), name: NSWindow.didResignKeyNotification, object: newWindow)
            } else { end(cancel: true) }
            super.viewWillMove(toWindow: newWindow)
        }

        @objc private func lostWindow() {
            end(cancel: true)
            model?.endInspect()
        }
        override func resignFirstResponder() -> Bool {
            end(cancel: false)
            return super.resignFirstResponder()
        }
        override func cancelOperation(_ sender: Any?) { end(cancel: true) }

        @objc func changed() { setGain(doubleValue) }
        private func setGain(_ gain: Double) {
            guard let model, let address, isEnabled, address.available(model), model.transaction == nil || editing else { return }
            address.set(gain, on: model)
            doubleValue = address.band(model).gain
            needsDisplay = true
        }

        private func begin() {
            guard let model, let address, address.available(model), isEnabled else { return }
            window?.makeFirstResponder(self)
            if model.selectedTone != index { model.selectedTone = index }
            guard model.transaction == nil else { return }
            model.beginEdit(editName)
            trackingAddress = address
            initial = address.band(model).gain
        }

        fileprivate func end(cancel: Bool) {
            wheelTimer?.invalidate()
            wheelTimer = nil
            defer { trackingAddress = nil }
            guard editing, let model else { return }
            if cancel { model.cancelEdit() } else { model.finishEdit() }
            if let address { doubleValue = address.band(model).gain }
            needsDisplay = true
        }

        override func mouseDown(with event: NSEvent) {
            end(cancel: false)
            begin()
            guard editing else { return }
            if event.clickCount == 2 {
                setGain(0)
                end(cancel: false)
                return
            }
            origin = event.locationInWindow.y
            fineDrag = event.modifierFlags.contains(.shift)
        }

        override func mouseDragged(with event: NSEvent) {
            guard editing else { return }
            let delta = Double(event.locationInWindow.y - origin)
            guard delta != 0 || doubleValue != initial else { return }
            let scale = fineDrag ? 100.0 : 10.0
            let gain = initial + (delta * 10 / 15).rounded() / scale
            setGain(gain)
        }

        override func mouseUp(with event: NSEvent) {
            mouseDragged(with: event)
            end(cancel: false)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { end(cancel: true); return }
            guard [123,124,125,126].contains(event.keyCode) else { super.keyDown(with: event); return }
            end(cancel: false)
            let step = event.modifierFlags.contains(.shift) ? 0.01 : 0.1
            setGain(doubleValue + ([124,126].contains(event.keyCode) ? step : -step))
        }

        override func scrollWheel(with event: NSEvent) {
            if event.phase.contains(.cancelled) { end(cancel: true); return }
            if event.phase.contains(.ended) { end(cancel: false); return }
            guard event.modifierFlags.contains(.option) else { super.scrollWheel(with: event); return }
            guard event.momentumPhase.isEmpty else { return }
            let fine = event.modifierFlags.contains(.shift)
            let delta = fine && event.scrollingDeltaY == 0 ? event.scrollingDeltaX : event.scrollingDeltaY
            guard delta != 0 else { return }
            if wheelTimer == nil { begin() }
            guard editing else { return }
            setGain(doubleValue + (delta > 0 ? 1 : -1) * (fine ? 0.01 : 0.1))
            wheelTimer?.invalidate()
            wheelTimer = Timer.scheduledTimer(withTimeInterval: event.phase.isEmpty ? 0.28 : 0.75, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.end(cancel: false) }
            }
        }

        // The face, graduated scale, bevels and shadow do not depend on gain.
        // A fixed four-entry cache covers both appearances and contrast modes.
        private static var plates: [Int: CGImage] = [:]
        static func plate(_ p: StudioPalette) -> CGImage {
            let key = (p.dark ? 1 : 0) + (p.contrast ? 2 : 0)
            if let image = plates[key] { return image }
            let c = CGContext(data:nil, width:420, height:396, bitsPerComponent:8, bytesPerRow:420*4,
                              space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.scaleBy(x:3, y:3)
            c.translateBy(x:70,y:69)
            c.setLineCap(.round)
            let sweep = CGFloat.pi * 0.76
            let zero = -CGFloat.pi / 2
            c.setStrokeColor(NSColor(p.line).cgColor)
            c.setLineWidth(3)
            c.addArc(center: .zero, radius: 52, startAngle: zero-sweep, endAngle: zero+sweep, clockwise: false)
            c.strokePath()
            for tick in -27...27 {
                let a = zero + CGFloat(tick) / 27 * sweep
                let major = tick % 3 == 0
                let outer: CGFloat = tick == 0 ? 65 : major ? 63 : 59
                c.setStrokeColor(NSColor(tick == 0 ? p.ink : p.soft).withAlphaComponent(major ? 1 : 0.6).cgColor)
                c.setLineWidth(major ? 1.5 : 1)
                c.move(to: CGPoint(x: 56*cos(a), y: 56*sin(a)))
                c.addLine(to: CGPoint(x: outer*cos(a), y: outer*sin(a)))
                c.strokePath()
            }
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: 3), blur: 5, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            c.interpolationQuality = .high
            c.scaleBy(x: 1, y: -1)
            c.draw(face, in: CGRect(x: -47, y: -47, width: 94, height: 94))
            c.restoreGState()
            let plate = c.makeImage()!
            plates[key] = plate
            return plate
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let p = palette, let c = NSGraphicsContext.current?.cgContext else { return }
            Self.render(c, bounds:bounds, palette:p, position:doubleValue/maxValue, selected:selected, labels:true)
        }

        static func render(_ c:CGContext,bounds:CGRect,palette p:StudioPalette,position:Double,selected:Bool,labels:Bool) {
            let scale = min(bounds.width / 140, bounds.height / 132)
            guard scale > 0 else { return }
            c.saveGState()
            defer { c.restoreGState() }
            c.translateBy(x: bounds.midX, y: bounds.midY + scale * 3)
            c.scaleBy(x: scale, y: scale)
            let sweep = CGFloat.pi * 0.76
            let zero = -CGFloat.pi / 2
            let angle = CGFloat(position) * sweep
            c.setLineCap(.round)
            c.interpolationQuality = .high
            c.draw(Self.plate(p), in: CGRect(x: -70,y: -69,width: 140,height: 132))
            if angle != 0 {
                c.setStrokeColor(NSColor(p.hot).cgColor)
                c.setLineWidth(3.4)
                c.addArc(center: .zero, radius: 52, startAngle: zero, endAngle: zero+angle, clockwise: angle < 0)
                c.strokePath()
            }
            if labels && scale >= 0.68 {
                let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(p.soft), .font: NSFont.monospacedDigitSystemFont(ofSize: max(10,10/scale), weight: .medium)]
                for (x,label) in [(-47.0,"−9"),(47.0,"+9")] {
                    let text = NSAttributedString(string:label,attributes:attrs)
                    text.draw(at: CGPoint(x:x-text.size().width/2,y:45))
                }
            }
            c.rotate(by: angle)
            for (width, color) in [(5.8, NSColor.black), (3.1, selected ? NSColor(p.hot) : NSColor.white)] {
                c.setLineWidth(width)
                c.setStrokeColor(color.cgColor)
                c.move(to: CGPoint(x:0, y:-21))
                c.addLine(to: CGPoint(x:0, y:-34))
                c.strokePath()
            }
        }

        // Concentric lathe grooves and 100 knurls. Light stays fixed while the
        // pointer rotates, as on the approved machined graphite reference.
        private static let face: CGImage = {
            let size = 360
            let c = CGContext(data:nil, width:size, height:size, bitsPerComponent:8, bytesPerRow:size*4,
                              space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<size {
                for x in 0..<size {
                    let dx = (Double(x) + 0.5) / 180 - 1
                    let dy = (Double(y) + 0.5) / 180 - 1
                    let r = hypot(dx,dy)
                    if r > 1 { continue }
                    let a = atan2(dx,-dy)
                    let light: Double
                    if r > 0.96 { light = 60 + 46*dy }
                    else if r > 0.88 {
                        light = (89 + 52*cos(a) + 20*cos(4*a)) * (0.65 + 0.35*cos(100*a))
                    } else if r > 0.855 {
                        light = 158 + 63*sin(4*a) + 18*cos(3*a)
                    } else if r > 0.834 { light = 17 }
                    else {
                        let brush = 4 * cos(r * 181) + 1.8*sin(r * 345)
                        light = 50 + 14*cos(4*a-1) + 10*cos(a) - 7*dy + brush - 17*pow(r/0.834,16)
                    }
                    let at = (y*size+x)*4
                    let l = max(0,min(248,Int(light)))
                    bytes[at] = UInt8(l)
                    bytes[at+1] = UInt8(l+3)
                    bytes[at+2] = UInt8(l+5)
                    bytes[at+3] = 255
                }
            }
            return c.makeImage()!
        }()
    }
}

// Studio.html mixDefs. Values are expressed in the existing profile's units.
enum MixAxis:String,CaseIterable {
    case tilt="Tilt",pivot="Pivot",contrast="Contrast",feed="Feed",cutoff="Cutoff",delay="Delay"
    var spec:(range:ClosedRange<Double>,step:Double,home:Double,format:String) {
        switch self {
        case .tilt: (-1.5...1.5,0.1,0,"%.1f dB/oct")
        case .pivot: (200...4000,50,1000,"%.0f Hz")
        case .contrast: (-6...6,0.1,0,"%.1f dB")
        case .feed: (1...30,1,15,"%.0f%%")
        case .cutoff: (300...1500,50,700,"%.0f Hz")
        case .delay: (0...0.5,0.01,0.25,"%.2f ms")
        }
    }
    var cross:Bool { self == .feed || self == .cutoff || self == .delay }
    func value(_ profile:Profile)->Double {
        switch self {
        case .tilt: profile.toneSettings.shape.tilt
        case .pivot: profile.toneSettings.shape.pivot
        case .contrast: profile.toneSettings.shape.contrast
        case .feed: profile.headphoneMix.percent
        case .cutoff: profile.headphoneMix.cutoff
        case .delay: profile.headphoneMix.delay
        }
    }
    @MainActor func set(_ input:Double,on m:Model) {
        guard input.isFinite, !cross || m.profile.headphoneMix.enabled else{return}
        let rounded=((input/spec.step).rounded()*spec.step*100).rounded()/100
        let v=min(spec.range.upperBound,max(spec.range.lowerBound,rounded))
        guard v != value(m.profile) else{return}
        var tone=m.profile.toneSettings
        switch self {
        case .tilt: tone.shape.tilt=v
        case .pivot: tone.shape.pivot=v
        case .contrast: tone.shape.contrast=v
        case .feed: m.profile.headphoneMix.percent=v
        case .cutoff: m.profile.headphoneMix.cutoff=v
        case .delay: m.profile.headphoneMix.delay=v
        }
        if !cross {tone.bypass=false;m.profile.toneSettings=tone;m.showSum=true}
    }
}

struct StudioMixPanel:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    @RotaryState private var help=false
    var body:some View {
        GeometryReader { geo in
            let small=geo.size.width<310
            let short=geo.size.height<405
            let gap:CGFloat=short ? 8:18
            let diameter=min(small ? 80.0:96.0,max(46,(geo.size.height-192-4*gap)/2))
            VStack(spacing:gap) {
                HStack(spacing:5) {
                    Text("Personal tone").font(.system(size:small ? 16:19,weight:.bold)).tracking(-0.5)
                    Button {help.toggle()} label:{Image(systemName:"info.circle")}
                        .buttonStyle(.plain).foregroundStyle(p.soft).accessibilityLabel("Personal tone help")
                        .popover(isPresented:$help){
                            VStack(alignment:.leading,spacing:10){
                                Text("Tilt changes warmth and brightness around Pivot. Contrast adjusts bass and treble together.")
                                Text("Crossfeed blends low frequencies between ears. It stays out of graphs and exports.")
                                Text("Drag vertically or use arrow keys. Shift slows a drag. Double-click to reset. Escape cancels a drag.")
                            }.frame(width:270).lineLimit(nil).fixedSize(horizontal:false,vertical:true).padding().background(p.panel).foregroundStyle(p.ink)
                        }
                    Spacer(minLength:0)
                    Button("Reset tone"){m.edit("Reset tone"){m.profile.toneSettings.shape=ToneShape()}}
                }
                row([.tilt,.pivot,.contrast],diameter,small)
                p.line.frame(height:1)
                HStack {
                    Toggle("Crossfeed",isOn:Binding(get:{m.profile.headphoneMix.enabled},set:{v in
                        m.edit("Crossfeed"){m.profile.headphoneMix.enabled=v}
                    })).toggleStyle(StudioSwitch(p:p))
                    Spacer()
                    Button("Reset"){m.edit("Reset crossfeed"){m.profile.headphoneMix=HeadphoneMix()}}
                        .accessibilityLabel("Reset crossfeed")
                }
                row([.feed,.cutoff,.delay],diameter,small)
                    .disabled(!m.profile.headphoneMix.enabled).opacity(m.profile.headphoneMix.enabled ? 1:0.65)
            }
            .buttonStyle(StudioKey(p:p,small:true))
            .padding(.horizontal,small ? 12:18).padding(.top,short ? 9:18)
            .disabled(m.soloID != nil || m.listening || m.audition != nil)
        }
    }
    private func row(_ axes:[MixAxis],_ size:CGFloat,_ small:Bool)->some View {
        HStack(spacing:5) {
            ForEach(axes,id:\.self){axis in
                MixTile(m:m,p:p,axis:axis,size:size,small:small).id(m.key(m.usingB))
            }
        }.padding(.horizontal,-5)
    }
}

private struct MixTile:View {
    @ObservedObject var m:Model
    let p:StudioPalette
    let axis:MixAxis
    let size:CGFloat
    let small:Bool
    @RotaryState private var hover=false
    @RotaryState private var focused=false
    var body:some View {
        let v=axis.value(m.profile)
        VStack(spacing:2) {
            Text(axis.rawValue).accessibilityHidden(true)
            MixRotary(m:m,p:p,axis:axis,value:v,focused:$focused)
                .frame(maxWidth:size,maxHeight:size).frame(height:size)
                .help("Drag up or down · Arrow keys · Double-click to reset")
            Text(studioText(axis.spec.format,v)).monospacedDigit()
                .foregroundStyle(hover || focused ? p.accent:p.ink).accessibilityHidden(true)
        }.font(.system(size:small ? 11:13,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.85)
            .frame(maxWidth:.infinity).onHover{hover=$0}
    }
}

struct MixRotary:NSViewRepresentable {
    let m:Model
    let p:StudioPalette
    let axis:MixAxis
    let value:Double
    @Binding var focused:Bool
    func makeNSView(context:Context)->Control {
        let v=Control()
        v.axis=axis
        v.minValue=axis.spec.range.lowerBound
        v.maxValue=axis.spec.range.upperBound
        v.target=v
        v.action = #selector(Control.changed)
        v.focusRingType = .exterior
        v.setAccessibilityLabel(axis.rawValue)
        return v
    }
    func updateNSView(_ v:Control,context:Context) {
        v.model=m;v.palette=p;v.owner=m.key(m.usingB)
        v.focus=$focused
        v.isEnabled=context.environment.isEnabled
        v.doubleValue=value
        v.setAccessibilityValueDescription(studioText(axis.spec.format,value))
        v.needsDisplay=true
    }
    static func dismantleNSView(_ v:Control,coordinator:()) {
        v.focus=nil;v.end(true);v.model=nil
    }
    final class Control:NSSlider {
        weak var model:Model?
        var palette:StudioPalette?
        var axis=MixAxis.tilt
        var owner:EditKey?
        var focus:Binding<Bool>?
        private var drag:(y:CGFloat,start:Double)?
        private var name:String {axis.rawValue+" adjustment"}
        private var valid:Bool {
            guard let m=model else{return false}
            return isEnabled && !m.listening && m.audition==nil && m.soloID==nil &&
                m.key(m.usingB)==owner && (!axis.cross || m.profile.headphoneMix.enabled)
        }
        override var isFlipped:Bool {true}
        override var acceptsFirstResponder:Bool {isEnabled}
        override var intrinsicContentSize:NSSize {NSSize(width:NSView.noIntrinsicMetric,height:NSView.noIntrinsicMetric)}
        override func draw(_ dirtyRect:NSRect) {
            guard let p=palette,let c=NSGraphicsContext.current?.cgContext else{return}
            StudioRotary.Control.render(c,bounds:bounds,palette:p,position:2*(doubleValue-minValue)/(maxValue-minValue)-1,selected:isEnabled,labels:false)
        }
        override func resetCursorRects(){if isEnabled {addCursorRect(bounds,cursor:.resizeUpDown)}}
        override func becomeFirstResponder()->Bool {
            let ok=super.becomeFirstResponder()
            if ok {focus?.wrappedValue=true}
            return ok
        }
        override func resignFirstResponder()->Bool {
            end(true);focus?.wrappedValue=false
            return super.resignFirstResponder()
        }
        override func viewWillMove(toWindow newWindow:NSWindow?) {
            NotificationCenter.default.removeObserver(self,name:NSWindow.didResignKeyNotification,object:window)
            if let newWindow {
                NotificationCenter.default.addObserver(self,selector:#selector(interrupted),name:NSWindow.didResignKeyNotification,object:newWindow)
            } else {end(true)}
            super.viewWillMove(toWindow:newWindow)
        }
        @objc private func interrupted(){end(true)}
        override func cancelOperation(_ sender:Any?){end(true)}
        private func apply(_ value:Double) {
            guard let m=model,valid else{return}
            if drag != nil {
                guard m.transaction?.name==name else{return}
                axis.set(value,on:m)
            } else if m.transaction==nil {
                m.edit(name){axis.set(value,on:m)}
            }
            doubleValue=axis.value(m.profile)
            needsDisplay=true
        }
        @objc func changed(){apply(doubleValue)}
        func end(_ cancel:Bool) {
            guard drag != nil else{return}
            drag=nil
            guard let m=model,m.transaction?.name==name,m.key(m.usingB)==owner else{return}
            if cancel || !valid {m.cancelEdit()} else {m.finishEdit()}
            doubleValue=axis.value(m.profile)
            needsDisplay=true
        }
        override func mouseDown(with event:NSEvent) {
            guard valid,let m=model,m.transaction==nil else{return}
            window?.makeFirstResponder(self)
            if event.clickCount>1 {apply(axis.spec.home);return}
            m.beginEdit(name)
            drag=(event.locationInWindow.y,axis.value(m.profile))
        }
        override func mouseDragged(with event:NSEvent) {
            guard let drag else{return}
            let scale:Double=event.modifierFlags.contains(.shift) ? 600:150
            apply(drag.start+(event.locationInWindow.y-drag.y)*(maxValue-minValue)/scale)
        }
        override func mouseUp(with event:NSEvent){mouseDragged(with:event);end(false)}
        override func keyDown(with event:NSEvent) {
            if event.keyCode==53 {end(true);return}
            guard valid,drag==nil,let m=model else{return}
            let v=axis.value(m.profile)
            switch event.keyCode {
            case 123,125:apply(v-axis.spec.step)
            case 124,126:apply(v+axis.spec.step)
            case 115:apply(axis.spec.home)
            case 119:apply(maxValue)
            default:super.keyDown(with:event)
            }
        }
    }
}
