import AppKit
import SwiftUI

/// Crop the shared logarithmic plot and FFT at 20 Hz without changing the
/// frequency mapping or requesting a second spectrum tap.
private struct ToneScale {
    let rect: CGRect
    let top: Double
    let mapping: PlotScale
    let offset: Double

    init(_ size: CGSize, _ rate: Double, zoom:Int=9) {
        top = min(20000, floor(rate * 0.499))
        rect = CGRect(x: 52, y: 19, width: max(1, size.width - 87), height: max(1, size.height - 56))
        offset = rect.width * log(2) / log(top / 20)
        mapping = PlotScale(size: .init(width: rect.width + offset + 76, height: rect.height + 48),
                            axis: DBAxis(zoom: zoom), top: top)
    }
    func x(_ hz: Double) -> Double { rect.minX + rect.width * log(hz / 20) / log(top / 20) }
    func frequency(_ x: Double) -> Double {
        mapping.frequency(x - rect.minX + mapping.rect.minX + offset)
    }
    func y(_ db: Double) -> Double { rect.minY + rect.height * mapping.axis.position(db) }
    func gain(_ distance: Double) -> Double { distance * (mapping.axis.upper-mapping.axis.lower) / rect.height }
}

struct StudioGraph: View {
    @ObservedObject var m: Model
    let p: StudioPalette

    var body: some View {
        GeometryReader { proxy in
            let scale = ToneScale(proxy.size, m.rate)
            ZStack {
                p.plot
                if m.live && m.showSpectrum && !m.listening {
                    SpectrumView(rate: m.rate, top: scale.top)
                        .frame(width: scale.rect.width + scale.offset, height: scale.rect.height)
                        .frame(width: scale.rect.width, alignment: .trailing)
                        .clipped()
                        .saturation(0)
                        .colorMultiply(p.spectrum)
                        .position(x: scale.rect.midX, y: scale.rect.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                StudioGraphBridge(m: m, p: p)
            }
        }
    }
}

private struct StudioGraphBridge: NSViewRepresentable {
    @ObservedObject var m: Model
    let p: StudioPalette

    func makeNSView(context: Context) -> StudioGraphSurface {
        let view = StudioGraphSurface()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.slider)
        view.setAccessibilityMinValue(-9.0)
        view.setAccessibilityMaxValue(9.0)
        view.setAccessibilityHelp("Left and right select a band. Up and down adjust gain. Hold Shift for fine steps. Home resets gain.")
        return view
    }

    func updateNSView(_ view: StudioGraphSurface, context: Context) {
        view.configure(m, p, increasedContrast: context.environment.colorSchemeContrast == .increased)
    }
}

/// AppKit supplies precise modifier-aware drags, keyboard focus and local
/// hover redraws. Spectrum refresh never invalidates this response layer.
final class StudioGraphSurface: HoverSurface {
    private struct Drag {
        let index: Int
        let band: Band
        let start: CGPoint
        let scale: ToneScale
        let owner: EditKey
        let five: Bool
        let modifiers: NSEvent.ModifierFlags
    }
    private var drag: Drag?
    private var menuOwner: (slot: EditKey, five: Bool, index: Int)?
    private var palette: StudioPalette?
    private var strong = false
    private var revision = -1
    private var filters: [Filter] = []
    private var curve: NSBezierPath?
    private var curveSize = CGSize.zero
    private var showPrediction=false
    private var rate = 48000.0
    private static let editName = "Adjust tone response"

    private var indices: [Int] { model?.profile.toneSettings.usePersonal == true ? [0,1,2,3,4] : [0,2,4] }
    private var focus: Int {
        if let i = model?.selectedTone, indices.contains(i) { return i }
        return indices[0]
    }
    private var enabled: Bool {
        guard let m = model else { return false }
        return !m.listening && m.soloID == nil && m.audition == nil && !m.profile.toneSettings.bypass
    }
    private var geometry: ToneScale { ToneScale(bounds.size, rate,zoom:showPrediction ? 24:9) }
    private var ownsEdit: Bool {
        guard let m = model, let drag else { return false }
        return m.transaction?.name == Self.editName && drag.owner == m.key(m.usingB) &&
            drag.five == m.profile.toneSettings.usePersonal
    }

    func configure(_ m: Model, _ p: StudioPalette, increasedContrast: Bool) {
        let show=m.personalPrediction && !m.prediction.isEmpty
        if show != showPrediction {curve=nil;showPrediction=show}
        if model !== m || revision != m.plotRevision || rate != m.rate {
            revision = m.plotRevision
            rate = m.rate
            var tone = m.profile.toneSettings
            tone.bypass = false // retain the stored response while bypassed
            filters = tone.filters(at: rate).map { $0.filter(rate) }
            curve = nil
        }
        model = m
        palette = p
        strong = increasedContrast
        if !ownsEdit { drag = nil }
        setAccessibilityElement(!m.listening)
        setAccessibilityEnabled(enabled)
        if m.listening {
            setAccessibilityLabel(nil)
            setAccessibilityValue(nil)
            setAccessibilityValueDescription(nil)
            needsDisplay = true
            return
        }
        setAccessibilityLabel(m.toneName(focus) + " gain on tone response graph")
        setAccessibilityValue(m.toneBand(focus)?.gain ?? 0)
        setAccessibilityValueDescription(m.toneBand(focus).map { Self.db($0.gain) } ?? "Inactive")
        needsDisplay = true
    }

    private func level(_ hz: Double) -> Double {
        filters.reduce(0.0) { $0 + response($1, hz, rate) }
    }
    func handlePoint(_ index: Int) -> CGPoint? {
        guard let band = model?.toneBand(index) else { return nil }
        let g = geometry
        let hz = min(g.top, band.hz)
        return CGPoint(x: g.x(hz), y: g.y(min(g.mapping.axis.upper,max(g.mapping.axis.lower,level(hz)))))
    }
    private func hit(_ location: CGPoint) -> Int? {
        var result: Int?
        var distance = 20.0
        for i in indices {
            guard let point = handlePoint(i) else { continue }
            let d = hypot(point.x - location.x, point.y - location.y)
            if d < distance || (i == focus && d == distance) { result = i; distance = d }
        }
        return result
    }

    override var acceptsFirstResponder: Bool { enabled }
    override func becomeFirstResponder() -> Bool {
        if enabled, model?.selectedTone == nil { model?.selectedTone = focus }
        needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool {
        if ownsEdit { model?.cancelEdit() }
        drag = nil
        needsDisplay = true
        return true
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let m = model, let point = cursorPoint, enabled else { return }
        let next = hit(point)
        if m.hoveredTone != next {
            m.hoveredTone = next
            if let next, m.inspecting != nil { m.previewInspect(next) }
        }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if model?.hoveredTone != nil { model?.hoveredTone = nil }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard enabled, let m = model, let i = hit(convert(event.locationInWindow, from:nil)) else { return nil }
        m.selectedTone = i
        menuOwner = (m.key(m.usingB), m.profile.toneSettings.usePersonal, i)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let titles = ["Inspect frequency (4 seconds)", "Reset gain", "Reset band",
                      m.profile.toneSettings.muted(i) ? "Enable band" : "Mute band"]
        for (tag, title) in titles.enumerated() {
            if tag == 1 || tag == 3 { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle:title, action:#selector(bandAction(_:)), keyEquivalent:"")
            item.target = self
            item.tag = tag
            item.isEnabled = tag != 0 || (m.live && !m.bypassed)
            if !item.isEnabled { item.toolTip = "Turn on Live EQ and exit matched bypass to inspect." }
        }
        return menu
    }
    @objc private func bandAction(_ item: NSMenuItem) {
        guard let owner = menuOwner, enabled, let m = model, owner.slot == m.key(m.usingB),
              m.selectedTone == owner.index, owner.five == m.profile.toneSettings.usePersonal,
              var band = m.toneBand(owner.index) else { return }
        let i = owner.index
        switch item.tag {
        case 0: m.previewFromMenu(i)
        case 1: _ = change(nil)
        case 2:
            m.edit("Reset band") {
                if owner.five { band = Tone().personalBands[i] }
                else { band.gain = 0; if i == 2 { band.hz = 1000 } }
                m.replaceTone(i, band)
                if m.profile.toneSettings.muted(i) { m.profile.toneSettings.toggleMute(i) }
            }
        case 3: m.edit(item.title) { m.profile.toneSettings.toggleMute(i) }
        default: break
        }
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard enabled, let m = model, let i = hit(point), let band = m.toneBand(i) else { return }
        window?.makeFirstResponder(self)
        m.endInspect()
        m.selectedTone = i
        if event.clickCount == 2 { _ = change(nil); return }
        guard m.transaction == nil else { return }
        m.beginEdit(Self.editName)
        drag = Drag(index: i, band: band, start: point, scale: geometry, owner: m.key(m.usingB),
                    five: m.profile.toneSettings.usePersonal, modifiers: event.modifierFlags)
    }
    override func mouseDragged(with event: NSEvent) {
        guard enabled, ownsEdit, let drag, let m = model else { return }
        let dy = drag.start.y - convert(event.locationInWindow, from: nil).y
        var band = drag.band
        if drag.five && drag.modifiers.contains(.option) {
            band.q = max(0.1, min(10, (band.q * pow(2, dy/48) * 1000).rounded()/1000))
        } else {
            let step = drag.modifiers.contains(.shift) ? 0.1 : 0.5
            let delta = (drag.scale.gain(dy) / step).rounded() * step
            band.gain = min(9, max(-9, band.gain + delta))
            let dx = convert(event.locationInWindow, from: nil).x - drag.start.x
            if !drag.modifiers.contains(.shift), drag.five || drag.index == 2,
               abs(dx) >= 2, drag.scale.rect.width > 0 {
                let hz = drag.band.hz * pow(drag.scale.top / 20, dx / drag.scale.rect.width)
                band.hz = drag.five ? min(20000, max(20, (hz * 10).rounded() / 10))
                                    : min(4000, max(200, hz.rounded()))
            }
        }
        m.replaceTone(drag.index, band)
    }
    override func mouseUp(with event: NSEvent) {
        if ownsEdit { model?.finishEdit() }
        drag = nil
        mouseMoved(with: event)
    }
    override func cancelOperation(_ sender: Any?) {
        if ownsEdit { model?.cancelEdit() }
        drag = nil
    }

    private func change(_ delta: Double?) -> Bool {
        guard enabled, let m = model, m.transaction == nil, var b = m.toneBand(focus) else { return false }
        let index = focus
        if m.selectedTone != index { m.selectedTone = index }
        b.gain = delta.map { max(-9, min(9, ((b.gain + $0) * 100).rounded()/100)) } ?? 0
        m.edit(Self.editName) { m.replaceTone(index, b) }
        return true
    }
    override func accessibilityPerformIncrement() -> Bool { change(0.1) }
    override func accessibilityPerformDecrement() -> Bool { change(-0.1) }
    override func keyDown(with event: NSEvent) {
        guard let m = model, enabled,
              event.modifierFlags.intersection([.command,.control,.option]).isEmpty else {
            return super.keyDown(with: event)
        }
        let step = event.modifierFlags.contains(.shift) ? 0.1 : 0.5
        switch event.keyCode {
        case 126: _ = change(step)
        case 125: _ = change(-step)
        case 115: _ = change(nil)
        case 53: cancelOperation(nil)
        case 123,124:
            let i = indices.firstIndex(of: focus) ?? 0
            m.selectedTone = indices[(i + indices.count + (event.keyCode == 123 ? -1 : 1)) % indices.count]
        default: super.keyDown(with: event)
        }
    }

    private static func db(_ value: Double) -> String {
        let decimals = abs(value * 10 - (value * 10).rounded()) > 0.0001 ? 2 : 1
        return studioText("%+.*f dB", decimals, value).replacingOccurrences(of: "-", with: "−")
    }
    private static func frequency(_ value: Double) -> String {
        if value >= 1000 && value.truncatingRemainder(dividingBy: 100) == 0 {
            return studioText("%g kHz", value / 1000)
        }
        return studioText("%.5g Hz", value)
    }
    private func trace(_ g: ToneScale) -> NSBezierPath {
        if let curve, curveSize == bounds.size { return curve }
        let line = NSBezierPath()
        let count = max(512, Int(g.rect.width))
        for i in 0...count {
            let x = g.rect.minX + g.rect.width * Double(i) / Double(count)
            let point = CGPoint(x: x, y: g.y(level(g.frequency(x))))
            if i == 0 { line.move(to: point) } else { line.line(to: point) }
        }
        curve = line
        curveSize = bounds.size
        return line
    }
    private func label(_ text: String, _ center: CGPoint, _ color: NSColor,
                       size: CGFloat = 12, weight: NSFont.Weight = .regular) {
        let attributes: [NSAttributedString.Key:Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
            .foregroundColor: color
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                  withAttributes: attributes)
    }
    private func rule(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ color: NSColor, _ width: Double = 1) {
        color.setStroke()
        let path = NSBezierPath()
        path.lineWidth = width
        path.move(to: .init(x:x, y:y))
        path.line(to: .init(x:x2, y:y2))
        path.stroke()
    }
    private func bubble(_ text: String, at point: CGPoint, foreground: NSColor, background: NSColor, marker: NSColor) {
        let w = min(bounds.width, max(140, Double(text.count) * 7.5 + 20))
        let cx = min(bounds.width - w/2 - 5, max(w/2 + 5, point.x))
        let above = point.y > 71
        let cy = point.y + (above ? -46 : 46)
        let rect = CGRect(x: cx-w/2, y: cy-16, width: w, height: 32)
        rule(point.x, point.y + (above ? -19 : 19), point.x, cy, marker, 1.5)
        background.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        label(text, .init(x: cx, y: cy), foreground, size: 13, weight: .semibold)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let m = model, let p = palette, !m.listening else { return }
        let g = geometry, r = g.rect
        let ink = NSColor(p.ink), soft = strong ? ink : NSColor(p.soft)
        let grid = strong ? ink.withAlphaComponent(0.48) : NSColor(p.grid)
        let orange = NSColor(p.accent), panel = NSColor(p.panel)
        let inactive = !m.live || m.bypassed || !enabled
        let ticks = [20,50,100,200,500,1000,2000,5000,10000,20000]
        for decade in [10,100,1000,10000] {
            for digit in 1...9 {
                let hz = decade * digit
                guard hz >= 20 && Double(hz) <= g.top else { continue }
                let x = g.x(Double(hz))
                let major = ticks.contains(hz)
                rule(x,r.minY,x,r.maxY,major ? grid : grid.withAlphaComponent(0.5))
                if major {
                    label(hz >= 1000 ? "\(hz/1000)k" : "\(hz)", .init(x: x, y: r.maxY+20), soft)
                }
            }
        }
        if g.top < 20000 {
            rule(r.maxX,r.minY,r.maxX,r.maxY,grid)
            label(studioText("%.1fk", g.top/1000), .init(x:r.maxX, y:r.maxY+20), soft)
        }
        for j in g.mapping.axis.ticks {
            let db = j * g.mapping.axis.step
            let y = g.y(Double(db))
            rule(r.minX,y,r.maxX,y,db == 0 ? soft : grid, db == 0 ? 1.35 : 1)
            let s = db > 0 ? "+\(db)" : db < 0 ? "−\(-db)" : "0"
            label(s, .init(x:r.minX - 22,y:y), soft)
        }
        if m.showSpectrum && m.live {
            for (i, s) in ["0","−30","−60","−90"].enumerated() {
                label(s, .init(x:r.maxX + 17, y:r.minY + r.height * CGFloat(i) / 3),soft,size:10)
            }
            label("dBFS", .init(x:r.maxX + 16, y:r.minY-13), soft, size: 10)
        }
        let path = trace(g)
        NSGraphicsContext.saveGraphicsState()
        r.clip()
        var outside=false
        if showPrediction {
            for ear in 0..<(m.splitOutput ? 2:1) {
                let predicted=NSBezierPath()
                for (i,pair) in m.prediction.enumerated() where m.samples.indices.contains(i) && m.measuredRange.contains(m.samples[i].0) {
                    let point=CGPoint(x:g.x(m.samples[i].0),y:g.y(ear==0 ? pair.0:pair.1))
                    if point.y<r.minY || point.y>r.maxY {outside=true}
                    if predicted.isEmpty {predicted.move(to:point)} else {predicted.line(to:point)}
                }
                predicted.lineWidth=2
                if ear==1 {predicted.setLineDash([4,3],count:2,phase:0)}
                NSColor(p.measuredBlue).setStroke()
                predicted.stroke()
            }
        }
        let fill = NSBezierPath()
        fill.append(path)
        fill.line(to: .init(x:r.maxX,y:r.midY))
        fill.line(to: .init(x:r.minX,y:r.midY))
        fill.close()
        orange.withAlphaComponent(0.095).setFill()
        fill.fill()
        path.lineWidth = 3
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.setLineDash(inactive ? [7,7] : [], count:inactive ? 2 : 0, phase:0)
        orange.setStroke()
        path.stroke()
        if inactive { rule(r.minX,r.midY,r.maxX,r.midY,ink,1.6) }
        NSGraphicsContext.restoreGraphicsState()
        if outside || path.bounds.minY < r.minY - 0.1 || path.bounds.maxY > r.maxY + 0.1 {
            label(showPrediction ? "Outside ±24 dB":"Outside ±9 dB", .init(x:r.midX, y:9), soft, size:11, weight:.medium)
        }
        if !enabled {
            label(m.soloID != nil ? "Solo filter" : m.audition != nil ? "Audition" : "Tone bypassed",
                  .init(x:r.midX, y:r.midY - 19), ink, size:13, weight:.semibold)
            return
        }
        let active = m.inspectingTone ?? (ownsEdit ? drag?.index : nil) ?? m.hoveredTone ?? m.selectedTone
        let cursor = cursorPoint.flatMap { r.contains($0) && hit($0) == nil && !ownsEdit ? $0 : nil }
        if let cursor {
            let cross = soft.withAlphaComponent(0.5)
            rule(cursor.x, r.minY, cursor.x, r.maxY, cross)
            rule(r.minX, cursor.y, r.maxX, cursor.y, cross)
        }
        for i in indices.filter({$0 != active}) + [active].compactMap({$0}) {
            guard let point = handlePoint(i), let band = m.toneBand(i),
                  let index = indices.firstIndex(of: i) else { continue }
            let selected = i == active
            let muted = m.profile.toneSettings.muted(i)
            let marker = muted ? soft : orange
            let radius = selected ? 12.0 : 10.0
            func disc(_ radius: Double) -> NSBezierPath {
                NSBezierPath(ovalIn:CGRect(x:point.x-radius,y:point.y-radius,width:2*radius,height:2*radius))
            }
            if selected {
                let ring = disc(18)
                marker.withAlphaComponent(0.15).setFill()
                ring.fill()
                marker.setStroke()
                ring.lineWidth = window?.firstResponder === self ? 2.5 : 1
                ring.stroke()
                if cursor == nil {
                    let value = ownsEdit && drag?.five == true && drag?.modifiers.contains(.option) == true
                        ? studioText("Q %.3g",band.q) : Self.db(band.gain)
                    let text = Self.frequency(band.hz) + "  ·  " + (muted ? "Muted" : value)
                    bubble(text, at:point, foreground:panel, background:ink, marker:marker)
                }
            }
            let circle = disc(radius)
            (selected ? marker : panel).setFill()
            circle.fill()
            marker.setStroke()
            circle.lineWidth = 2.3
            circle.stroke()
            label(String(index+1), point, selected ? NSColor(p.plot) : ink, weight:.bold)
            if muted { rule(point.x-8,point.y+8,point.x+8,point.y-8,selected ? panel : marker,2) }
        }
        if let cursor {
            let hz = g.frequency(cursor.x)
            bubble(Self.frequency(hz) + "  ·  " + Self.db(level(hz)), at:cursor,
                   foreground:panel, background:ink, marker:soft)
        }
    }
}
