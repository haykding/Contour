import Foundation

/// Synthetic limits only. No device discovery or connection is involved.
enum HardwareLayout: String, CaseIterable {
    case fixed = "Five fixed bells"
    case adjustable = "Ten adjustable filters"

    static let centers: [Double] = [63, 250, 1000, 4000, 16000]
    static let rates: [Double] = [44100, 48000, 96000]

    var limits: String {
        switch self {
        case .fixed: "63, 250, 1000, 4000 and 16000 Hz · Q 1.4 · shelves approximated by bells"
        case .adjustable: "Bells and shelves · 20–20000 Hz in 1 Hz steps · Q 0.1–10 in 0.1 steps"
        }
    }

    func validate(_ profile: Profile) throws {
        let bands = profile.bands
        guard !profile.auto, (-48...12).contains(profile.trim), profile.trim == Self.roundGain(profile.trim),
              profile.toneSettings == Tone(), !profile.headphoneMix.enabled,
              bands.allSatisfy({ b in
                  b.enabled && b.channel == 0 && [0,2,3].contains(b.kind) &&
                  (20...20000).contains(b.hz) && b.hz == b.hz.rounded() &&
                  (-12...12).contains(b.gain) && b.gain == Self.roundGain(b.gain) &&
                  (0.1...10).contains(b.q) && b.q == (b.q * 10).rounded()/10
              }) else { throw PresetError("The file exceeds the stereo EQ limits.") }
        switch self {
        case .fixed:
            guard bands.map(\.hz) == Self.centers, bands.allSatisfy({ $0.kind == 0 && $0.q == 1.4 })
            else { throw PresetError("Expected all five fixed bells in order.") }
        case .adjustable:
            guard bands.count <= 10 else { throw PresetError("Only ten filters are available.") }
        }
    }

    static func roundGain(_ value: Double) -> Double { (value * 2).rounded()/2 }

    func quantize(_ b: Band) -> Band {
        Band(hz: min(20000,max(20,b.hz.rounded())), gain: min(12,max(-12,Self.roundGain(b.gain))),
             q: min(10,max(0.1,(b.q*10).rounded()/10)), kind: b.kind)
    }

    // Fit the entire bank, including filters beyond the slot count. Always
    // retain the rounded direct mapping as a candidate when it fits.
    func fit(_ source: [Band], rate: Double) throws -> [Band] {
        let grid = HardwarePreview.grid(768)
        let requested = source.map { $0.filter(rate) }
        let target = grid.map { stereoResponse(requested,$0,rate).0 }
        var bands: [Band]
        switch self {
        case .fixed:
            bands = Self.centers.map { Band(hz:$0,q:1.4) }
            if source.allSatisfy({ $0.kind == 0 && $0.q == 1.4 && Self.centers.contains($0.hz) }),
               Set(source.map(\.hz)).count == source.count {
                for b in source {
                    if let i = Self.centers.firstIndex(of:b.hz) { bands[i] = quantize(b) }
                }
            }
        case .adjustable:
            bands = source.prefix(10).map(quantize)
            if source.count > 10 {
                var out = Array(repeating: EQBand(), count:10)
                let n = fitSmart(grid,target.map { -$0 },Int32(grid.count),rate,&out,10,20,20000)
                guard (1...10).contains(n) else { throw PresetError("The stereo fit could not be computed.") }
                let fitted = out.prefix(Int(n)).map { quantize(Band(hz:$0.hz,gain:$0.gain,q:$0.q,kind:Int($0.kind))) }
                func loss(_ bank: [Band]) -> Double {
                    let filters = bank.map { $0.filter(rate) }
                    return grid.indices.reduce(0) { sum, i in
                        let d = stereoResponse(filters,grid[i],rate).0 - target[i]
                        return sum + d*d
                    }
                }
                if loss(fitted) < loss(bands) { bands = fitted }
            }
        }

        // Discrete coordinate descent. Cache the other sections' response.
        var residual = target.map { -$0 }
        func apply(_ b: Band, _ sign: Double) {
            let f = b.filter(rate)
            for i in grid.indices { residual[i] += sign * response(f,grid[i],rate) }
        }
        for b in bands { apply(b,1) }
        if residual.allSatisfy({ abs($0) < 1e-10 }) { return bands }
        for step in [8.0,4,2,1,0.5,0.5] {
            try Task.checkCancellation()
            for index in bands.indices {
                let original = bands[index]
                apply(original,-1)
                var best = original
                var cost = Double.infinity
                func consider(_ trial: Band) {
                    let b = quantize(trial)
                    let f = b.filter(rate)
                    var sum = 0.0
                    for i in grid.indices {
                        let d = residual[i] + response(f,grid[i],rate)
                        sum += d*d
                    }
                    if sum < cost { cost = sum; best = b }
                }
                consider(original)
                for direction in [-1.0,1] {
                    var b = original
                    b.gain += direction*step
                    consider(b)
                    if self == .adjustable {
                        b = original
                        b.q += direction*step*0.2
                        consider(b)
                        b = original
                        b.hz *= exp(direction*step*0.03/max(1,b.q))
                        consider(b)
                    }
                }
                bands[index] = best
                apply(best,1)
            }
        }
        return bands
    }
}

struct HardwarePreview {
    struct Point {
        let hz, requested, rounded: Double
        var error: Double { rounded - requested }
    }
    let text: String
    let exported: Profile
    let points: [Point]
    let worst: Point
    let rms, headroom, preampDelta: Double
    let sourceCount: Int

    static func grid(_ intervals: Int) -> [Double] {
        (0...intervals).map { 20 * pow(1000,Double($0)/Double(intervals)) }
    }

    init(profile: Profile, preamp: Double, layout: HardwareLayout, rate: Double) throws {
        guard HardwareLayout.rates.contains(rate), (-48...12).contains(preamp)
        else { throw PresetError("Unsupported design rate or preamp outside −48 to +12 dB.") }
        let source = profile.processingBands(at:rate).filter(\.enabled)
        guard source.allSatisfy({ $0.channel == 0 }) else {
            throw PresetError("Split-channel EQ requires separate left and right filters. Choose a stereo tuning.")
        }
        guard source.allSatisfy({ [0,2,3].contains($0.kind) }) else {
            throw PresetError("These examples cannot reproduce notches. Choose bells or shelves.")
        }
        guard source.allSatisfy({ (20...20000).contains($0.hz) && (-24...24).contains($0.gain) && (0.1...30).contains($0.q) })
        else { throw PresetError("Check input filters for 20–20000 Hz, ±24 dB and Q 0.1–30.") }
        sourceCount = source.count
        let fitted = try layout.fit(source,rate:rate)
        let candidate = Profile(name:layout.rawValue,bands:fitted,auto:false,trim:HardwareLayout.roundGain(preamp))
        try layout.validate(candidate)
        let header = "# Generic stereo EQ · \(layout.rawValue) · \(Int(rate)) Hz\n"
        let file = header + (try PresetFile.encode(candidate,preamp:candidate.trim,rate:rate,format:.autoEQ))
        let decoded = try PresetFile.parse(file,name:candidate.name,rate:rate).profile
        try layout.validate(decoded)
        guard decoded == candidate else { throw PresetError("The exported filters changed during reimport.") }
        text = file
        exported = decoded
        preampDelta = decoded.trim - preamp

        let requested = source.map { $0.filter(rate) }
        let realized = decoded.bands.map { $0.filter(rate) }
        func sample(_ hz: Double) -> Point {
            Point(hz:hz, requested:stereoResponse(requested,hz,rate).0,
                  rounded:stereoResponse(realized,hz,rate).0)
        }
        // Extra centers contribute to extrema and drawing, never to RMS weights.
        let grid = Self.grid(4096)
        let regular = grid.map(sample)
        rms = sqrt(regular.reduce(0) { $0 + $1.error*$1.error } / Double(grid.count))
        let centers = Set((source + decoded.bands).map(\.hz))
        let samples = (regular + centers.subtracting(grid).map(sample)).sorted { $0.hz < $1.hz }

        // Narrow, warped treble peaks can fall between log bins. Refine only
        // local maxima and retain the sampled bound if the search finds less.
        func maximum(_ values: [Point], score: (Point) -> Double) -> Point {
            var best = values.max { score($0) < score($1) }!
            for i in 1..<(values.count - 1) {
                let middle = score(values[i])
                let left = score(values[i-1]), right = score(values[i+1])
                guard middle >= left, middle >= right, middle - min(left,right) > 1e-9 else { continue }
                var lo = values[i-1].hz, hi = values[i+1].hz
                for _ in 0..<24 {
                    let third = (hi - lo)/3
                    let a = sample(lo + third), b = sample(hi - third)
                    if score(a) > score(best) { best = a }
                    if score(b) > score(best) { best = b }
                    if score(a) < score(b) { lo = a.hz } else { hi = b.hz }
                }
            }
            return best
        }
        let deviation = maximum(samples) { abs($0.error) }
        worst = deviation
        points = samples.contains { $0.hz == deviation.hz } ? samples :
            (samples + [deviation]).sorted { $0.hz < $1.hz }

        // Resonant shelves can peak outside the plotted export interval.
        let low = (0..<128).map { sample(20 * Double($0)/128) }
        let high = (1...1024).map { sample(20000 + (rate/2 - 20000) * Double($0)/1024) }
        let peak = maximum(low + samples + high) { $0.rounded }.rounded
        headroom = -(peak + decoded.trim)
    }

    func save(to url: URL?) throws {
        guard let url else { return }
        try text.write(to:url,atomically:true,encoding:.utf8)
    }
}
