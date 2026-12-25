import SwiftUI

struct ToneShape: Codable, Equatable {
    var tilt = 0.0
    var pivot = 1000.0
    var contrast = 0.0
    var valid: Bool {
        (-1.5...1.5).contains(tilt) && (200...4000).contains(pivot) && (-6...6).contains(contrast)
    }

    func bands(at rate: Double) -> [Band] {
        guard valid else { return [] }
        var bands = [Band]()
        func shelf(_ kind: Int, _ hz: Double, _ gain: Double) {
            bands.append(Band(hz: hz, gain: gain, q: 0.70710678, kind: kind))
        }
        if tilt != 0 {
            // One step per octave. Split around the middle to limit internal gain.
            for i in 0..<10 {
                let hz = 20 * exp2(Double(i) + 0.5)
                shelf(i < 6 ? 2 : 3, hz, i < 6 ? -tilt : tilt)
            }
            // Equal low and high shelves at the same frequency multiply to a
            // constant. Anchor the actual digital cascade without changing trim.
            let offset = bands.reduce(0.0) { $0 - response($1.filter(rate), pivot, rate) }
            shelf(2, pivot, offset)
            shelf(3, pivot, offset)
        }
        if contrast != 0 {
            shelf(2, 250, contrast)
            shelf(3, 4000, contrast)
        }
        return bands
    }
}

struct HeadphoneMix: Codable, Equatable {
    var enabled = false
    var percent = 15.0
    var cutoff = 700.0
    var delay = 0.25

    func dsp(at rate: Double) -> CrossfeedDSP {
        makeCrossfeed(enabled ? percent / 100 : 0, cutoff, delay, rate)
    }
}

extension HeadphoneMix {
    var valid: Bool {
        (1...30).contains(percent) && (300...1500).contains(cutoff) && (0...0.5).contains(delay)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        percent = try c.decode(Double.self, forKey: .percent)
        cutoff = try c.decode(Double.self, forKey: .cutoff)
        delay = try c.decode(Double.self, forKey: .delay)
        guard valid else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid crossfeed")) }
    }
}

extension Tone {
    var shape: ToneShape {
        get { contourShape ?? ToneShape() }
        set { contourShape = newValue == ToneShape() ? nil : newValue }
    }
    func filters(at rate: Double) -> [Band] {
        bypass ? [] : layoutFilters + shape.bands(at: rate)
    }
}

extension Profile {
    var headphoneMix: HeadphoneMix {
        get { crossfeed ?? HeadphoneMix() }
        set { crossfeed = newValue == HeadphoneMix() ? nil : newValue }
    }
    func processingBands(at rate: Double) -> [Band] {
        bands + toneSettings.filters(at: rate)
    }
}

struct AdvancedControls: View {
    @ObservedObject var m: Model

    let session: UUID
    var studio:StudioPalette? = nil

    // A delayed SwiftUI callback must not write into a new slot or route.
    func guarded<T>(_ value: Binding<T>) -> Binding<T> {
        Binding(get: { value.wrappedValue }, set: {
            guard m.showingToneShape, session == m.toneSession else { return }
            value.wrappedValue = $0
        })
    }

    private func adjustment(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                            _ step: Double, _ format: String) -> some View {
        let display = String(format: format, value.wrappedValue)
        func editing(_ active:Bool) {
            guard m.showingToneShape,session==m.toneSession else {return}
            if active {m.beginEdit(name+" adjustment")}
            else if m.transaction?.name==name+" adjustment" {m.finishEdit()}
        }
        return HStack(spacing: 8) {
            Text(name).frame(width: 70, alignment: .leading)
            Group {
                if let studio {
                    Slider(value: guarded(Binding(get:{value.wrappedValue},set:{
                        value.wrappedValue=min(range.upperBound,max(range.lowerBound,($0/step).rounded()*step))
                    })), in:range,onEditingChanged:editing)
                        .modifier(StudioTrack(p:studio,amount:(value.wrappedValue-range.lowerBound)/(range.upperBound-range.lowerBound)))
                        .accessibilityAdjustableAction { direction in
                            let delta=direction == .increment ? step : -step
                            guarded(value).wrappedValue=min(range.upperBound,max(range.lowerBound,value.wrappedValue+delta))
                        }
                } else {
                    Slider(value:guarded(value),in:range,step:step,onEditingChanged:editing)
                }
            }.accessibilityLabel(name).accessibilityValue(display)
            Text(display).monospacedDigit().frame(width: 100, alignment: .trailing)
        }
    }

    private func tone(_ key: WritableKeyPath<ToneShape, Double>) -> Binding<Double> {
        Binding(get: { m.profile.toneSettings.shape[keyPath: key] }, set: { value in
            var next = m.profile.toneSettings
            next.shape[keyPath: key] = (value * 10).rounded() / 10
            next.bypass = false
            m.profile.toneSettings = next
            m.showSum = true
        })
    }

    @ViewBuilder var body:some View {
        if let studio {content.studioPopup(studio)} else {content.tint(mint)}
    }
    private var content:some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Personal tone").font(.headline)
                if m.profile.toneSettings.bypass { Text("Bypassed").foregroundStyle(studio?.soft ?? .secondary) }
                Spacer()
                Button("Reset tone shape") { m.profile.toneSettings.shape = ToneShape() }
            }
            if m.compactListen {
                Button("Show response graph") { m.showingToneShape=false; m.listenGraph=true }
            }
            Text("Tilt left for warmth or right for brightness.").font(.callout)
            adjustment("Tilt", tone(\.tilt), -1.5...1.5, 0.1, "%+.1f dB/oct")
            adjustment("Pivot", tone(\.pivot), 200...4000, 50, "%.0f Hz")
            adjustment("Contrast", tone(\.contrast), -6...6, 0.1, "%+.1f dB")
            Text("Contrast adjusts bass and treble together.")
                .fixedSize(horizontal:false,vertical:true).font(.callout).foregroundStyle(studio?.soft ?? .secondary)
            Divider().padding(.vertical, 4)
            HStack {
                Toggle("Headphone crossfeed", isOn: guarded($m.profile.headphoneMix.enabled)).font(.headline)
                Spacer()
                Button("Reset crossfeed") { m.profile.headphoneMix = HeadphoneMix() }
            }
            Group {
                adjustment("Feed", $m.profile.headphoneMix.percent, 1...30, 1, "%.0f%%")
                adjustment("Cutoff", $m.profile.headphoneMix.cutoff, 300...1500, 50, "%.0f Hz")
                adjustment("Delay", $m.profile.headphoneMix.delay, 0...0.5, 0.01, "%.2f ms")
            }.disabled(!m.profile.headphoneMix.enabled)
            Text("Crossfeed blends low frequencies between ears. It stays out of EQ graphs and exports.")
                .fixedSize(horizontal:false,vertical:true).font(.callout).foregroundStyle(studio?.soft ?? .secondary)
        }
        .frame(width: 380).fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .disabled(m.soloID != nil)
        .onDisappear {
            guard session == m.toneSession else { return }
            m.toneSession = UUID()
            if m.transaction?.name.hasSuffix(" adjustment") == true { m.finishEdit() }
        }
    }
}
