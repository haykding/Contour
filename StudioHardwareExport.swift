import SwiftUI
import UniformTypeIdentifiers
private typealias ExportState<T> = SwiftUI.State<T>

struct HardwareSource: Identifiable {
    let id = UUID()
    let profile: Profile
    let preamp: Double
    let slot: String
}

struct StudioHardwareExport: View {
    let source: HardwareSource
    let p: StudioPalette
    @Environment(\.dismiss) private var dismiss
    @ExportState private var layout = HardwareLayout.fixed
    @ExportState private var rate = 48000.0
    @ExportState private var result: Result<HardwarePreview,Error>?
    @ExportState private var loadedKey: String?
    @ExportState private var writeError: String?
    private var key: String { layout.rawValue + String(rate) }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Export hardware EQ").font(.title2.bold())
            Text("Slot \(source.slot) · \(source.profile.name)").lineLimit(1).truncationMode(.middle)
            HStack(spacing:16) {
                Picker("Generic stereo EQ",selection:$layout) {
                    ForEach(HardwareLayout.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Design rate",selection:$rate) {
                    ForEach(HardwareLayout.rates,id:\.self) { Text("\(Int($0).formatted()) Hz").tag($0) }
                }.frame(width:210)
            }
            Text(layout.limits + "\nGain ±12 dB · Preamp −48 to +12 dB · Both in 0.5 dB steps")
                .foregroundStyle(p.soft).fixedSize(horizontal:false,vertical:true)
            Group {
                if loadedKey == key, let result {
                    switch result {
                    case .success(let preview): HardwareComparison(preview:preview,p:p)
                    case .failure(let error): Text(error.localizedDescription).foregroundStyle(p.accent)
                    }
                } else { ProgressView("Fitting stereo filters…") }
            }.frame(maxWidth:.infinity,minHeight:245)
            Text("Active EQ + tone · Excludes disabled bands, crossfeed, level matching and limiter")
                .foregroundStyle(source.profile.headphoneMix.enabled ? p.accent:p.soft)
                .fixedSize(horizontal:false,vertical:true)
            if let writeError { Text(writeError).foregroundStyle(p.accent).lineLimit(3) }
            HStack {
                Text("Text copy · Slots unchanged").font(.callout)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(StudioKey(p:p))
                Button("Save copy…") {
                    if loadedKey == key, case .success(let preview) = result { save(preview) }
                }.keyboardShortcut(.defaultAction).buttonStyle(StudioKey(p:p,active:true))
                    .disabled(loadedKey != key || (try? result?.get()) == nil)
            }
        }.padding(20).frame(width:690).foregroundStyle(p.ink).background(p.panel)
            .environment(\.colorScheme,p.dark ? .dark:.light)
            .task(id:key) {
                writeError = nil
                let snapshot = source
                let chosen = layout
                let hz = rate
                let job = Task.detached(priority:.userInitiated) {
                    try HardwarePreview(profile:snapshot.profile,preamp:snapshot.preamp,layout:chosen,rate:hz)
                }
                let value = await withTaskCancellationHandler {
                    await job.result
                } onCancel: { job.cancel() }
                guard !Task.isCancelled else { return }
                result = value
                loadedKey = key
            }
    }

    private func save(_ preview: HardwarePreview) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Generic EQ \(Int(rate)) Hz.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try preview.save(to:url)
            dismiss()
        } catch { writeError = error.localizedDescription }
    }
}

struct HardwareComparison: View {
    let preview: HardwarePreview
    let p: StudioPalette

    private func db(_ value: Double) -> String {
        studioText("%+.3f dB",abs(value) < 0.0005 ? 0 : value).replacingOccurrences(of:"-",with:"−")
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:16) {
                Text("Requested · dashed").foregroundStyle(p.signal)
                Text("Rounded · solid").foregroundStyle(p.accent)
                Text("Rounded − requested · dotted")
                Spacer()
                Text("\(preview.sourceCount) → \(preview.exported.bands.count) filters")
            }.font(.callout.weight(.medium))
            graph.frame(height:154).background(p.plot,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line))
                .accessibilityLabel("Stereo EQ before preamp, 20 Hz to 20 kHz. Export error shown below.")
            Text("Worst \(db(preview.worst.error)) at \(studioText("%.1f",preview.worst.hz)) Hz   ·   RMS \(studioText("%.3f",preview.rms)) dB")
            Text("Export only · RMS over 4,097 log points · 20 Hz–20 kHz · Target fit excluded")
                .font(.callout).foregroundStyle(p.soft)
            HStack {
                Text("Preamp \(db(preview.exported.trim))  (Δ \(db(preview.preampDelta)))")
                Spacer()
                Text("Estimated headroom \(db(preview.headroom))")
                    .help("Rounded EQ with preamp, from DC to half the design rate.")
                    .accessibilityHint("Includes rounded preamp and peaks outside the plotted range.")
                    .foregroundStyle(preview.headroom < -0.0005 ? p.accent:p.ink)
            }
            if preview.headroom < -0.0005 {
                Text("Clipping is possible. Reduce the preamp before using this EQ.")
                    .font(.callout.weight(.medium)).foregroundStyle(p.accent)
            }
        }.monospacedDigit()
    }

    // Presets plot margins and mapping, with the editor's adaptive dB axis.
    private var graph: some View {
        let values = preview.points
        let axis = DBAxis(low:values.reduce(0) { min($0,$1.requested,$1.rounded,$1.error) },
                          high:values.reduce(0) { max($0,$1.requested,$1.rounded,$1.error) })
        return Canvas { context,size in
            let box = CGRect(x:34,y:13,width:size.width-54,height:size.height-36)
            func x(_ hz: Double) -> Double { box.minX + box.width*log(hz/20)/log(1000) }
            func y(_ db: Double) -> Double { box.minY + box.height*axis.position(db) }
            func label(_ text: String, _ a: Double, _ b: Double) {
                context.draw(Text(text).font(.system(size:10,design:.monospaced)).foregroundColor(p.soft),
                             at:CGPoint(x:a,y:b))
            }
            for hz in [20,50,100,200,500,1000,2000,5000,10000,20000] {
                let a = x(Double(hz))
                var line = Path()
                line.move(to:.init(x:a,y:box.minY))
                line.addLine(to:.init(x:a,y:box.maxY))
                context.stroke(line,with:.color(p.grid),lineWidth:0.65)
                label(hz < 1000 ? "\(hz)":"\(hz/1000)k",a,box.maxY+12)
            }
            for tick in axis.ticks {
                let db = tick*axis.step
                let b = y(Double(db))
                var line = Path()
                line.move(to:.init(x:box.minX,y:b))
                line.addLine(to:.init(x:box.maxX,y:b))
                context.stroke(line,with:.color(db == 0 ? p.soft:p.grid),lineWidth:db == 0 ? 1:0.65)
                label(String(db),16,b)
            }
            func trace(_ key: KeyPath<HardwarePreview.Point,Double>, _ color: Color, _ dash: [CGFloat]) {
                var path = Path()
                for point in values {
                    let xy = CGPoint(x:x(point.hz),y:y(point[keyPath:key]))
                    if path.isEmpty { path.move(to:xy) } else { path.addLine(to:xy) }
                }
                context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:1.8,dash:dash))
            }
            trace(\.rounded,p.accent,[])
            trace(\.requested,p.signal,[6,4])
            trace(\.error,p.ink,[1.5,3])
        }
    }
}
