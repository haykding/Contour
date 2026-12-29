import SwiftUI

struct AudioClient: Equatable, Sendable {
    let object: UInt32
    let process, owner: Routing.Process
    let name: String

    var descriptor: RouteProcess {
        RouteProcess(object:object,pid:Int32(process.pid),owner:Int32(owner.pid),
                     launch:Int64(process.launch),ownerLaunch:Int64(owner.launch))
    }

    static func discover() -> [Self]? {
        var rows = [Self]()
        let ok = routeProcesses { row, name in
            guard let name else {return}
            rows.append(Self(object:row.object,
                             process:.init(pid:Int(row.pid),launch:Int(row.launch)),
                             owner:.init(pid:Int(row.owner),launch:Int(row.ownerLaunch)),
                             name:String(cString:name)))
        }
        return ok == 1 ? rows.sorted{$0.object < $1.object} : nil
    }

    // A parent may own only helper streams and have no HAL object itself.
    static func plan(_ rows:[Self]?, selected:Set<Routing.Process>, output:String) -> [Self]? {
        if selected.isEmpty {return []}
        guard let rows, selected.isSubset(of:Set(rows.map(\.owner))),
              !rows.contains(where:{$0.object==0}),
              Set(rows.map(\.object)).count==rows.count else {return nil}
        var sources = rows.map { Routing.Source(id:$0.process,owner:$0.owner == $0.process ? nil:$0.owner,
                                                streams:[Int($0.object)]) }
        for owner in Set(rows.map(\.owner)).subtracting(rows.map(\.process)) {
            sources.append(.init(id:owner,owner:nil,streams:[]))
        }
        var model=Routing(intendedOutput:output,gainDB:0)
        model.apply(.init(revision:1,output:output,sources:sources,exclusions:selected),.start)
        guard model.state == .active else {return nil}
        return rows.filter {model.paths[.init(source:$0.process,index:Int($0.object))] == .excluded}
    }
}

// Display metadata only. The tap still validates the complete process snapshot.
@MainActor struct AudioApp {
    let identifier:String
    let name:String
    let icon:NSImage

    private static let familiar:Set<String> = [
        "com.spotify.client","com.apple.music","com.apple.podcasts","com.apple.tv",
        "com.apple.quicktimeplayerx","org.videolan.vlc","com.colliderli.iina",
        "com.tidal.desktop","com.amazon.music","com.roon.roon","com.deezer.deezer-desktop",
        "com.apple.safari","com.apple.safaritechnologypreview","com.google.chrome",
        "com.google.chrome.beta","com.google.chrome.canary","org.chromium.chromium",
        "org.mozilla.firefox","org.mozilla.firefoxdeveloperedition","com.microsoft.edgemac",
        "com.brave.browser","company.thebrowser.browser","com.operasoftware.opera",
        "com.vivaldi.vivaldi","com.duckduckgo.macos.browser","app.zen-browser.zen",
        "com.apple.facetime","com.microsoft.teams","com.microsoft.teams2","us.zoom.xos",
        "com.hnc.discord","com.tinyspeck.slackmacgap","net.whatsapp.whatsapp",
        "ru.keepcoder.telegram","org.telegram.desktop","org.whispersystems.signal-desktop",
        "com.cisco.webexteams","com.apple.messages","com.apple.ichat"
    ]

    static func accepts(_ identifier:String,category:String?,regular:Bool)->Bool {
        guard regular,!identifier.isEmpty else {return false}
        return familiar.contains(identifier.lowercased()) ||
            category=="public.app-category.music" || category=="public.app-category.video"
    }

    static func lookup(_ owner:Routing.Process)->Self? {
        #if QA
        return nil
        #else
        guard let app=NSRunningApplication(processIdentifier:pid_t(owner.pid)),
              !app.isTerminated,let url=app.bundleURL,let id=app.bundleIdentifier,
              let name=app.localizedName,!name.isEmpty,name != id,
              accepts(id,category:Bundle(url:url)?.object(forInfoDictionaryKey:"LSApplicationCategoryType") as? String,
                      regular:app.activationPolicy == .regular) else {return nil}
        return Self(identifier:id,name:name,icon:app.icon ?? NSWorkspace.shared.icon(forFile:url.path))
        #endif
    }
}

@MainActor final class AppRouting: ObservableObject {
    private(set) var apps=[String:AudioApp]()
    private var metadata=[Routing.Process:AudioApp]()
    private let defaults:UserDefaults
    private static let preference="routing.skippedApps.v1"

    // Do not persist HAL object IDs, PIDs or launch stamps. A new launch must
    // resolve its own process graph, even before Devices has ever been shown.
    var identifierForOwner:(Routing.Process)->String? = { owner in
        #if QA
        return nil
        #else
        guard let app=NSRunningApplication(processIdentifier:pid_t(owner.pid)),
              !app.isTerminated,app.activationPolicy == .regular else {return nil}
        return app.bundleIdentifier
        #endif
    }
    var lookupApp:(Routing.Process)->AudioApp? = AudioApp.lookup
    @Published private(set) var clients:[AudioClient]?
    @Published private(set) var selected:[String:String]
    @Published private(set) var input="Unavailable"
    @Published private(set) var voice=false
    @Published var interruptedUID:String?
    private(set) var applied=[AudioClient]()
    private var generation=0
    private var scanning=false
    private var lastScan = -Double.infinity
    var readClients:@Sendable () -> [AudioClient]? = {AudioClient.discover()}
    var readVoice:(UInt32)->Bool? = {
        let mode=routeVoiceMode($0)
        return mode<0 ? nil : mode==1
    }

    init(defaults:UserDefaults?=nil) {
        let store=defaults ?? settings
        self.defaults=store
        selected=(store.dictionary(forKey:Self.preference) as? [String:String] ?? [:])
            .filter{!$0.key.isEmpty && !$0.value.isEmpty}
    }

    func choose(_ id:String,name:String,exclude:Bool) {
        guard applied.isEmpty,!id.isEmpty,!name.isEmpty else {return}
        selected[id] = exclude ? name : nil
        defaults.set(selected,forKey:Self.preference)
        generation += 1
    }

    private func resolve(_ rows:[AudioClient]?,output:String)->[AudioClient]? {
        if selected.isEmpty {return []}
        guard let rows else {return nil}
        let owners=Set(rows.map(\.owner)).filter { owner in
            guard let id=identifierForOwner(owner) else {return false}
            return selected[id] != nil
        }
        return AudioClient.plan(rows,selected:owners,output:output)
    }

    func updateFormat(_ id:UInt32) {
        guard let value=readVoice(id) else {return}
        if voice != value {voice=value}
    }

    func updateDevices() async {
        var name="Unavailable"
        routeInput { if let value=$0 {name=String(cString:value)} }
        if name != input {input=name}
        let read=readClients
        let rows=await Task.detached(priority:.utility){read()}.value
        guard !Task.isCancelled,clients != rows else {return}
        // Resolve each application once per launch, never from a SwiftUI body.
        let owners=Set((rows ?? []).map(\.owner))
        metadata=metadata.filter{owners.contains($0.key)}
        apps.removeAll(keepingCapacity:true)
        for owner in owners {
            if metadata[owner]==nil {metadata[owner]=lookupApp(owner)}
            if let app=metadata[owner] {apps[app.identifier]=app}
        }
        clients=rows
    }

    func prepare(_ uid:String)->[RouteProcess]? {
        let rows=selected.isEmpty ? [] : readClients()
        guard let plan=resolve(rows,output:uid) else {return nil}
        generation += 1
        applied=plan
        return plan.map(\.descriptor)
    }

    func reset(){
        generation += 1
        applied=[]
        interruptedUID=nil
    }

    // A stopped or replaced session cannot be interrupted by a late scan.
    func monitor(_ model:Model, now:Double) {
        guard !selected.isEmpty,!scanning,now-lastScan>=1 else {return}
        lastScan=now
        scanning=true
        let session=generation,read=readClients
        Task { [weak model] in
            let rows=await Task.detached(priority:.utility){read()}.value
            scanning=false
            guard session==generation,let model,model.live else {return}
            validate(rows,model:model)
        }
    }

    func validate(_ rows:[AudioClient]?,model:Model) {
        guard model.live,!selected.isEmpty else {return}
        if resolve(rows,output:model.deviceUID) != applied {
            model.stopLive()
            model.stoppedReason="App audio changed. Restart Live EQ to apply your saved choices."
        }
    }
}

extension Model {
    func cancelRoutingResume() {
        guard !live,routing.interruptedUID != nil else {return}
        routing.reset()
        stoppedManually=true
        stoppedReason=nil
    }

    func resumeRouting() {
        guard !live,!stoppedManually,let uid=routing.interruptedUID,uid==deviceUID,
              intendedRoute.supported,intendedRoute==readRoute(),routing.readVoice(route)==false else {return}
        startLive()
    }
}
