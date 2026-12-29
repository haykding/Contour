import SwiftUI

struct AudioRoute:Equatable {
    let id:UInt32
    let uid:String
    let rate:Double
    var supported:Bool {id != 0 && !uid.isEmpty && rate.isFinite && rate >= 32000}
    static var current:Self { Self(id:outputID(),uid:String(cString:outputUID()),rate:outputRate()) }
}

enum AudioFault:Equatable {
    case stalled, invalid, startup(Int32)
    var explanation:String {
        switch self {
        case .stalled:return "Audio callbacks stopped for more than three seconds."
        case .invalid:return "The output supplied invalid stereo buffers."
        case .startup(-61001):return "Another copy of Contour is using Live EQ. Pause playback, switch Live EQ off in that copy, then retry here."
        case .startup(-61002):return "Contour could not check whether Live EQ is in use. Try again before resuming playback."
        case .startup(-4):return "The audio tap requires stereo Float32 at the output rate."
        case .startup(-5):return "The monitor and output sample rates differ."
        case .startup(let code):return "Audio startup failed (\(code)). Check system audio recording access and the stereo output."
        }
    }
    var callbacks:String {
        switch self {
        case .stalled:return "Stalled"
        case .invalid:return "Invalid buffers"
        case .startup:return "Not started"
        }
    }
}

// Only the current failure can authorize one user-initiated retry.
// Keep the counter and timing off the SwiftUI publication path.
struct AudioMonitor {
    private(set) var block:UInt32=0
    private(set) var progress:TimeInterval=0
    private(set) var advanced=false
    mutating func begin(_ count:UInt32,at now:TimeInterval){
        block=count;progress=now;advanced=false
    }
    mutating func poll(_ count:UInt32,health:Int32,at now:TimeInterval)->AudioFault? {
        if health<0 {return .invalid}
        if count != block {block=count;progress=now;advanced=true}
        return now-progress>3 ? .stalled:nil
    }
}

struct AudioFailure:Identifiable {
    let id=UUID()
    let route:AudioRoute
    let fault:AudioFault
    let output:String
    var summary:String {"Live EQ stopped on "+output+". "+fault.explanation+" Playback may be louder without EQ."}
}

extension Model {
    var intendedRoute:AudioRoute {AudioRoute(id:route,uid:deviceUID,rate:rate)}
    func stopLive(){
        cancelBlind(stopping:true)
        endAudition()
        failure=nil
        routing.reset()
        stopEQ()
        live=false
    }
    func restartAudio(_ id:UUID){
        guard !live, let failed=failure, failed.id==id else {return}
        failure=nil
        guard failed.route.supported, failed.route == intendedRoute, failed.route == readRoute() else {
            message="Output changed. Check your output before starting Live EQ."
            return
        }
        startLive()
    }
    func startLive(){
        guard !live else {return}
        routing.updateFormat(route)
        guard !routing.voice else {
            stoppedReason="Bluetooth voice mode. Live EQ needs stereo."
            return
        }
        stoppedManually=false;stoppedReason=nil
        failure=nil
        if device.lowercased().contains("eqmac"){message="Quit eqMac and select your headphones in Sound settings before starting live EQ.";return}
        let target=intendedRoute
        guard target.supported, target==readRoute() else {message="Choose a stereo output at 32 kHz or higher.";return}
        guard let exclusions=routing.prepare(target.uid) else {
            stoppedReason="App unavailable. Check Devices → EQ by app."
            return
        }
        routing.interruptedUID=nil
        #if QA
        guard let simulatedStart else {routing.reset();message="Live audio is disabled in the QA build.";return}
        let err=simulatedStart()
        #else
        let err=startEQ(limiterEnabled ? 1:0,ceilingDB,truePeak ? 1:0,target.id,target.uid,target.rate,exclusions,Int32(exclusions.count))
        #endif
        if err != 0 {routing.reset()}
        if err == -61003 {
            stoppedReason="App changed during startup. Check Devices → EQ by app."
        } else if err==0 {
            monitor.begin(renderedBlocks(),at:ProcessInfo.processInfo.systemUptime)
            live=true
        } else if err == -61001 || err == -61002 {
            message = AudioFault.startup(err).explanation
        } else if target==readRoute() {
            failure=AudioFailure(route:target,fault:.startup(err),output:device)
        } else {message="Output changed. Check your output before starting Live EQ."}
    }
    func checkStream(_ count:UInt32,health:Int32,now:TimeInterval){
        guard live,let fault=monitor.poll(count,health:health,at:now) else {return}
        let failed=AudioFailure(route:intendedRoute,fault:fault,output:device)
        stopLive()
        failure=failed
    }
    var diagnosticText:String {
        let info=Bundle.main.infoDictionary
        let version=info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build=info?["CFBundleVersion"] as? String ?? "unknown"
        let fault=failure?.fault
        let callbacks=fault?.callbacks ?? (live ? (monitor.advanced ? "Advancing":"Waiting"):"Stopped intentionally")
        let format:String
        if case .startup=fault {format="Unconfirmed"}
        else if live || fault != nil {format="Stereo Float32"}
        else {format="Inactive"}
        let hz=failure?.route.rate ?? readRoute().rate
        let frequency=hz.isFinite && hz>0 ? String(format:"%.0f Hz",hz):"Unknown"
        return """
        Version \(version) (build \(build))
        Output rate · \(frequency)
        Stream · \(format)
        Callbacks · \(callbacks)
        Failure · \(fault?.explanation ?? "None")
        """
    }
    @MainActor func previewDiagnostics(){
        let text=diagnosticText
        let panel=NSAlert()
        panel.messageText="Audio Diagnostics"
        panel.informativeText=text
        panel.addButton(withTitle:"Close")
        panel.addButton(withTitle:"Copy Diagnostics")
        if panel.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text,forType:.string)
        }
    }
}

struct RecoveryActions:View {
    @ObservedObject var m:Model
    var body:some View {
        if let failure=m.failure {
            Text(failure.summary)
            Button("Restart Audio"){m.restartAudio(failure.id)}
            Button("Keep Audio Off"){if m.failure?.id==failure.id {m.stopLive()}}
        }
        Button("Audio Diagnostics…"){m.previewDiagnostics()}
    }
}
