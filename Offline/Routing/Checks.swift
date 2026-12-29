@main enum Checks {
    static func main() {
        typealias R = Routing
        let music = R.Process(pid: 1, launch: 1)
        let call = R.Process(pid: 2, launch: 1)
        let helper = R.Process(pid: 3, launch: 1)
        let other = R.Process(pid: 4, launch: 1)
        let sources: [R.Source] = [
            .init(id: music, owner: nil, streams: [0, 1]),
            .init(id: call, owner: nil, streams: [0]),
            .init(id: helper, owner: call, streams: [0]),
            .init(id: other, owner: nil, streams: [0])
        ]
        var s = R.Snapshot(revision: 0, output: "headset", sources: sources)
        var r = R(intendedOutput: "headset", gainDB: -7)
        let keys = sources.flatMap { source in
            source.streams.map { R.Stream(source: source.id, index: $0) }
        }
        var expected = Dictionary(uniqueKeysWithValues: keys.map { ($0, R.Path.processed) })
        var count = 0
        func step(_ state: R.State, _ action: R.Action = .observe, line: UInt = #line) {
            s.revision += 1
            let input = s.input
            r.apply(s, action)
            precondition(r.state == state, "state at \(line)")
            precondition(r.ownedOutput == (state == .active ? "headset" : nil))
            precondition(s.input == input && r.gainDB == -7)
            precondition(r.paths == (state == .active ? expected : [:]), "paths at \(line)")
            count += 1
        }
        func recover() {
            step(.resumeAvailable)
            step(.resumeAvailable)
            step(.active, .resume)
        }
        step(.stopped)
        step(.active, .start)
        s.exclusions = [call]
        expected[keys[2]] = .excluded
        expected[keys[3]] = .excluded
        step(.active)
        // Tag each stereo pair independently. Partition without summing or DSP.
        let tags = keys.enumerated().map { ($0.offset + 1, -($0.offset + 11)) }
        func frames(_ path: R.Path) -> [[Int]] {
            zip(keys, tags).compactMap { key, pair in
                r.paths[key] == path ? [pair.0, pair.1] : nil
            }
        }
        precondition(frames(.processed) == [[1,-11],[2,-12],[5,-15]])
        precondition(frames(.excluded) == [[3,-13],[4,-14]])
        for _ in 0..<100 {
            s.input = .recording("external")
            step(.active)
            s.input = .call("external")
            step(.active)
            s.input = .call("headset")
            s.format = .bluetoothVoice
            step(.paused(.bluetoothVoice))
            s.input = .idle
            s.format = .stereo
            recover()
        }
        s.sources.remove(at: 2)
        expected.removeValue(forKey: keys[3])
        step(.active)
        let replacement = R.Process(pid: 3, launch: 2)
        s.sources.append(.init(id: replacement, owner: other, streams: [0]))
        expected[.init(source: replacement, index: 0)] = .processed
        step(.active)
        let relaunched = R.Process(pid: 2, launch: 2)
        s.sources[1] = .init(id: relaunched, owner: nil, streams: [0])
        expected.removeValue(forKey: keys[2])
        expected[.init(source: relaunched, index: 0)] = .processed
        step(.active)
        let valid = s.sources
        for invalid in [sources[2], sources[1], R.Source(id: helper, owner: other, streams: [1,1])] {
            s.sources = valid + [invalid]
            step(.paused(.invalidOwnership))
            s.sources = valid
            recover()
        }
        for flag in [\R.Snapshot.awake, \.permitted, \.exclusive] {
            s[keyPath: flag] = false
            step(.paused(!s.awake ? .asleep : !s.permitted ? .permission : .busy))
            s[keyPath: flag] = true
            recover()
        }
        let old = s
        s.output = nil
        step(.paused(.wrongOutput))
        r.apply(old, .resume)
        precondition(r.state == .paused(.wrongOutput) && r.paths.isEmpty)
        s.output = "speakers"
        step(.paused(.wrongOutput), .resume)
        s.output = "headset"
        step(.resumeAvailable)
        s.permitted = false
        step(.paused(.permission), .resume)
        s.permitted = true
        recover()
        s.format = .unsupported
        step(.paused(.format))
        s.format = .bluetoothVoice
        s.engineFailed = true
        step(.paused(.failure))
        s.engineFailed = false
        step(.paused(.bluetoothVoice))
        r.apply(old, .stop)
        s.format = .stereo
        step(.stopped)
        step(.stopped, .resume)
        step(.active, .start)
        // Silence carries no recovery signal. Empty sources remove all leases.
        s.sources = []
        expected = [:]
        step(.active)
        s.sources = sources
        s.exclusions = []
        expected = Dictionary(uniqueKeysWithValues: keys.map { ($0, R.Path.processed) })
        step(.active)
        step(.terminated, .quit)
        step(.terminated, .start)
        print("PASS routing v1 · \(count) checked transitions · 100 cycles · 5 tagged stereo streams")
    }
}
