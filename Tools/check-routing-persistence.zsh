#!/bin/zsh
set -eu
cd "${0:A:h}/.."
[[ -f .build/qa.o && -d .build/QA.app/Contents/Resources ]] || {
    echo "Build the offline QA harness with qa.sh first." >&2
    exit 1
}
root=$(mktemp -d "$PWD/.build/routing-check.XXXXXX")
export HOME="$root/home" CFFIXED_USER_HOME="$root/home" TMPDIR="$root/tmp/"
mkdir -p "$HOME" "$TMPDIR"
export ROUTING_CAPTURE_DIR="$root"
echo "Routing evidence in $root"
mkdir -p "$root"
app="$root/Panel.app/Contents"
mkdir -p "$app"/{Resources,MacOS}
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string local.contour.studio113.panel "$app/Info.plist"
cp .build/QA.app/Contents/Resources/* "$app/Resources/"
cp StudioDevices.swift "$root/StudioDevices.swift"
cat >> "$root/StudioDevices.swift" <<'SWIFT'
@MainActor func runQA(){
    defer { settings.removePersistentDomain(forName:qaDomain) }
    let domain=ProcessInfo.processInfo.environment["FIXTURE_DOMAIN"]!
    let store=UserDefaults(suiteName:domain)!
    let fixture=AppRouting(defaults:store)
    if CommandLine.arguments.contains("--save") {
        precondition(fixture.selected.isEmpty)
        fixture.choose("test.player",name:"Player",exclude:true)
        print("PASS saved from process 1")
        return
    }
    if CommandLine.arguments.contains("--restore") {
        precondition(fixture.selected==["test.player":"Player"])
        let next=Routing.Process(pid:655,launch:20)
        fixture.identifierForOwner={_ in "test.player"}
        fixture.readClients={ [AudioClient(object:67,process:next,owner:next,name:"New name")] }
        precondition(fixture.prepare("headphones")?.first?.object==67)
        fixture.reset()
        fixture.choose("test.player",name:"Player",exclude:false)
        print("PASS restored new instance and cleared in process 2")
        return
    }
    precondition(fixture.selected.isEmpty)
    store.removePersistentDomain(forName:domain)
    print("PASS cleared in process 3")
    let m=Model()
    let r=m.routing
    m.device="DX3 Pro+"
    let paths=["/Applications/Spotify.app","/Applications/Safari.app","/Applications/Google Chrome.app","/Applications/Microsoft Teams.app","/System/Applications/Music.app","/System/Applications/FaceTime.app"]
    let rows=(0..<9).map{ index in
        let process=Routing.Process(pid:100+index,launch:1)
        let owner=index==8 ? Routing.Process(pid:100,launch:1):process
        return AudioClient(object:UInt32(12+index),process:process,owner:owner,name:"Synthetic")
    }
    r.readClients={rows}
    r.lookupApp={ owner in
        let i=owner.pid-100
        guard i<paths.count else {return nil}
        let path=paths[i]
        guard let id=Bundle(path:path)?.bundleIdentifier,AudioApp.accepts(id,category:nil,regular:true) else {return nil}
        return AudioApp(identifier:id,name:URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent,icon:NSWorkspace.shared.icon(forFile:path))
    }
    r.choose("com.apple.FaceTime",name:"FaceTime",exclude:true)
    r.choose("org.mozilla.firefox",name:"Firefox",exclude:true)
    for dark in [false,true] {
        for width in [810,970,1080] {
            let p=StudioPalette(dark:dark)
            r.readVoice={_ in width==810}
            r.updateFormat(1)
            r.interruptedUID=width==810 ? m.deviceUID:nil
            let panel=StudioDevices(m:m,p:p,showApps:true)
                .frame(width:CGFloat(width),height:width==810 ? 435:640).padding(12)
                .foregroundStyle(p.ink).background(p.window)
                .buttonStyle(StudioKey(p:p,small:true))
                .environment(\.accessibilityEnabled,true)
            let host=NSHostingView(rootView:panel.environment(\.colorScheme,dark ? .dark:.light))
            let w=NSWindow(contentRect:CGRect(x:0,y:0,width:width,height:530),styleMask:.borderless,backing:.buffered,defer:false)
            w.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            w.contentView=host
            w.setFrameOrigin(NSPoint(x:-20000,y:-20000))
            w.orderBack(nil)
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.35))
            precondition(r.apps.count==6 && r.clients?.count==9 && r.selected.count==2 && !m.live)
            w.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:bitmap)
            let name=(dark ? "Graphite" : "Porcelain")+"-\(width)"
            try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:ProcessInfo.processInfo.environment["ROUTING_CAPTURE_DIR"]!+"/"+name+".png"))
            print("PASS",name,host.bounds.size)
            w.orderOut(nil)
        }
    }
}
SWIFT
sources=($(sed -n 's/^swiftc .*Audio.h \(.*\) -F .*/\1/p' build.sh))
sdk="$PWD/.build/Sparkle-2.11.0"
swiftc -target "$(uname -m)"-apple-macosx14.4 -Onone -whole-module-optimization -num-threads 2 -D QA -Xcc -DCONTOUR_QA -parse-as-library -import-objc-header Audio.h ${sources:#StudioDevices.swift} "$root/StudioDevices.swift" -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker "$sdk" .build/qa.o -framework Accelerate -framework CoreAudio -lc++ -o "$app/MacOS/Contour"
export FIXTURE_DOMAIN="local.contour.persistence.$(uuidgen)"
"$app/MacOS/Contour" --qa --save
"$app/MacOS/Contour" --qa --restore
"$app/MacOS/Contour" --qa
