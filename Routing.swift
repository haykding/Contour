// Synthetic control-plane contract v1. No system discovery, rendering or persistence.
struct Routing {
    struct Process: Hashable {
        let pid: Int
        let launch: Int
    }
    struct Source {
        let id: Process
        // A helper refers directly to its verified application instance.
        let owner: Process?
        let streams: [Int]
    }
    struct Stream: Hashable {
        let source: Process
        let index: Int
    }
    enum Path { case processed, excluded }
    enum Format { case stereo, bluetoothVoice, unsupported }
    enum Input: Equatable { case idle, recording(String), call(String) }
    struct Snapshot {
        var revision: Int
        var output: String?
        var sources: [Source]
        var exclusions: Set<Process> = []
        var input: Input = .idle
        var format: Format = .stereo
        var awake = true
        var permitted = true
        var exclusive = true
        var engineFailed = false
    }
    enum Pause {
        case asleep, permission, busy, wrongOutput, failure, bluetoothVoice, format, invalidOwnership
    }
    enum State: Equatable {
        case stopped, paused(Pause), resumeAvailable, active, terminated
    }
    enum Action { case observe, start, resume, stop, quit }

    let intendedOutput: String
    let gainDB: Double
    private(set) var revision = 0
    private(set) var state = State.stopped
    private(set) var paths: [Stream: Path] = [:]
    var ownedOutput: String? { state == .active ? intendedOutput : nil }

    init(intendedOutput: String, gainDB: Double) {
        self.intendedOutput = intendedOutput
        self.gainDB = gainDB
    }

    // One complete process list per revision. Never carry exclusions across
    // launches. Missing or ambiguous ownership invalidates the entire plan.
    private func plan(_ s: Snapshot) -> [Stream: Path]? {
        var pids = Set<Int>()
        var roots = Set<Process>()
        for source in s.sources {
            guard source.id.pid > 0, source.id.launch > 0,
                  pids.insert(source.id.pid).inserted else { return nil }
            if source.owner == nil { roots.insert(source.id) }
        }
        var next: [Stream: Path] = [:]
        for source in s.sources {
            let root = source.owner ?? source.id
            guard roots.contains(root) else { return nil }
            let path: Path = s.exclusions.contains(root) ? .excluded : .processed
            for index in source.streams {
                let key = Stream(source: source.id, index: index)
                guard index >= 0, next.updateValue(path, forKey: key) == nil else { return nil }
            }
        }
        return next
    }

    private func obstruction(_ s: Snapshot) -> Pause? {
        if !s.awake { return .asleep }
        if !s.permitted { return .permission }
        if !s.exclusive { return .busy }
        if intendedOutput.isEmpty || s.output != intendedOutput { return .wrongOutput }
        if s.engineFailed { return .failure }
        // Input activity alone cannot establish a format change or a call.
        switch s.format {
        case .bluetoothVoice: return .bluetoothVoice
        case .unsupported: return .format
        case .stereo: return nil
        }
    }

    // Stop and quit always win, including when delivered with stale data.
    // A resume requires a prior offer and a fresh, still-valid snapshot.
    mutating func apply(_ s: Snapshot, _ action: Action = .observe) {
        guard state != .terminated else { return }
        if action == .quit || action == .stop {
            revision = max(revision, s.revision)
            state = action == .quit ? .terminated : .stopped
            paths = [:]
            return
        }
        guard s.revision > revision else { return }
        revision = s.revision
        if state == .stopped && action != .start { return }
        paths = [:]
        if let reason = obstruction(s) {
            state = .paused(reason)
            return
        }
        guard let next = plan(s) else {
            state = .paused(.invalidOwnership)
            return
        }
        if state == .active || (state == .stopped && action == .start)
            || (state == .resumeAvailable && action == .resume) {
            paths = next
            state = .active
        } else {
            state = .resumeAvailable
        }
    }
}
