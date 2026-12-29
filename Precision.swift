import SwiftUI

// Commit typed text once, and keep ordinary wheel events in the scroll view.
struct PrecisionField: NSViewRepresentable {
    let box: NumberBox
    final class Field: NSTextField, NSTextFieldDelegate {
        var config: NumberBox!
        var original: String?
        var pending: Double?
        var timer: Timer?
        var initial: Double = 0
        var contextKey: EditKey?
        func display(_ value: Double) { stringValue = EQNumberFormat().format(value) }
        func controlTextDidBeginEditing(_ obj: Notification) {
            if pending != nil { cancelWheel() }
            initial = config.value
            original = EQNumberFormat().format(initial)
            contextKey = config.owner.map { $0.key($0.usingB) }
        }
        func controlTextDidEndEditing(_ obj: Notification) {
            defer { original = nil; display(config.value) }
            guard isEnabled, initial == config.value, let original, original != stringValue, contextKey == config.owner.map({ $0.key($0.usingB) }),
                  let number = try? EQNumberFormat().parse(stringValue) else { return }
            config.commit(number)
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                original = nil
                abortEditing()
                display(config.value)
                return true
            }
            if selector == #selector(NSResponder.moveUp(_:)) || selector == #selector(NSResponder.moveDown(_:)) {
                let direction = selector == #selector(NSResponder.moveUp(_:)) ? 1.0 : -1.0
                let step = config.increment(fine: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
                textView.string = EQNumberFormat().format(config.clamped(((try? EQNumberFormat().parse(textView.string)) ?? config.value) + direction * step))
                return true
            }
            return false
        }
        // After the first click the field editor receives the second click.
        // Observe only our own window for the duration of a double click.
        override func mouseDown(with event: NSEvent) {
            guard isEnabled else { return }
            if event.clickCount == 2 { resetValue(); return }
            if let monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] next in
                guard let self, self.isEnabled, next.clickCount == 2, next.window === self.window,
                      self.currentEditor() != nil,
                      self.bounds.contains(self.convert(next.locationInWindow, from: nil)) else { return next }
                self.resetValue()
                return nil
            }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval) {
                    NSEvent.removeMonitor(monitor)
                }
            }
            super.mouseDown(with: event)
        }
        @objc func resetValue() {
            cancelWheel()
            original = nil
            abortEditing()
            config.commit(config.reset)
            display(config.value)
        }
        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            let item = menu.addItem(withTitle: config.resetTitle, action: #selector(resetValue), keyEquivalent: "")
            item.target = self
            return menu
        }
        func cancelWheel() {
            timer?.invalidate()
            if config.owner?.scrollingField === self { config.owner?.scrollingField = nil }
            pending = nil
            display(config.value)
        }
        func finishWheel() {
            guard let pending else { return }
            defer { cancelWheel() }
            guard isEnabled, initial == config.value, contextKey == config.owner.map({ $0.key($0.usingB) }) else { return }
            config.commit(pending)
        }
        override func scrollWheel(with event: NSEvent) {
            if pending != nil && (event.phase.contains(.cancelled) || !isEnabled) { cancelWheel(); return }
            if pending != nil && event.phase.contains(.ended) { finishWheel(); return }
            guard isEnabled, currentEditor() == nil, event.modifierFlags.contains(.option) else {
                super.scrollWheel(with: event)
                return
            }
            guard event.momentumPhase.isEmpty else { return }
            if event.phase.contains(.cancelled) { cancelWheel(); return }
            if pending == nil {
                if let other = config.owner?.scrollingField, other !== self { other.finishWheel() }
                config.owner?.scrollingField = self
                initial = config.value
                contextKey = config.owner.map { $0.key($0.usingB) }
            }
            // AppKit maps Shift-wheel to the horizontal axis.
            let delta = event.modifierFlags.contains(.shift) && event.scrollingDeltaY == 0 ? event.scrollingDeltaX : event.scrollingDeltaY
            if delta != 0 {
                let step = config.increment(fine: event.modifierFlags.contains(.shift))
                pending = config.clamped((pending ?? initial) + (delta > 0 ? step : -step))
                display(pending!)
            }
            timer?.invalidate()
            if pending == nil { cancelWheel() }
            else if event.phase.contains(.ended) { finishWheel() }
            else {
                // The pointer can leave the field before a trackpad sends .ended.
                timer = Timer.scheduledTimer(withTimeInterval: event.phase.isEmpty ? 0.28 : 0.75, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finishWheel() } }
            }
        }
    }
    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        field.delegate = field
        field.setAccessibilityRole(.textField)
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: Field, context: Context) {
        field.config = box
        field.isEnabled = context.environment.isEnabled
        field.setAccessibilityLabel(box.label)
        field.setAccessibilityHelp(box.helpText)
        if field.pending != nil && (!field.isEnabled || field.initial != box.value || field.contextKey != box.owner.map({ $0.key($0.usingB) })) {
            field.cancelWheel()
        }
        if field.currentEditor() == nil && field.pending == nil { field.display(box.value) }
    }
    static func dismantleNSView(_ field: Field, coordinator: ()) { field.cancelWheel() }
}

struct NumberBox: View {
    @Environment(\.colorScheme) private var appearance
    @Binding var value: Double
    let limits: ClosedRange<Double>
    let step: Double
    var magnitude = false
    var label = "Gain in dB"
    var defaultValue: Double = 0
    var owner: Model?
    var reset: Double { clamped(defaultValue) }
    var resetTitle: String { "Reset to " + EQNumberFormat().format(reset) }
    func clamped(_ number: Double) -> Double { min(limits.upperBound, max(limits.lowerBound, number)) }
    func increment(fine: Bool) -> Double { fine ? step / 10 : step }
    func commit(_ number: Double) {
        let next = clamped(magnitude ? abs(number) : number)
        if next != value { value = next }
    }
    var helpText: String {
        let detail = label.contains("Q factor") ? " Higher Q narrows a bell filter." : ""
        return label + "." + detail + " Double-click to reset to " + EQNumberFormat().format(reset) +
            ". Option-scroll or use arrows. Add Shift for fine steps."
    }
    var body: some View {
        HStack(spacing: 4) {
            PrecisionField(box: self).frame(height: 17).padding(5)
                .background(StudioPalette(dark:appearance == .dark).key, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(StudioPalette(dark:appearance == .dark).line).allowsHitTesting(false))
            Stepper(label, value: $value, in: limits, step: step).labelsHidden().controlSize(.small)
                .accessibilityValue(EQNumberFormat().format(value))
        }
        .contextMenu { Button(resetTitle) { commit(reset) } }
        .accessibilityAction(named: Text(resetTitle)) { commit(reset) }
        .help(helpText)
    }
}
