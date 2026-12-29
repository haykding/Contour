import SwiftUI
private typealias LabState<T> = SwiftUI.State<T>

/// Shows a single isolated task. The trial surface receives only public state.
struct StudioLab:View {
    @ObservedObject var m:Model
    @Environment(\.colorSchemeContrast) private var contrast
    private var p:StudioPalette {StudioPalette(dark:m.studioDark,contrast:contrast == .increased)}
    @LabState private var startupIssue=false
    @LabState private var identify=true
    @LabState private var ending=false
    private var preference:Bool {
        if let session=m.blind {return session.preference != nil}
        if let result=m.blindResult {return result.votes != nil}
        return !identify
    }

    var body:some View {
        GeometryReader { geo in
            let compact=geo.size.height<580
            VStack(spacing:0){
                HStack(spacing:14){
                    ContourMark(ink:p.ink,point:p.hot).frame(width:26,height:26)
                    Text("Contour").font(.title3.bold())
                    p.line.frame(width:1,height:21)
                    Text("Listening Lab").font(.headline)
                    Spacer()
                    if m.blind == nil {
                        Button("Close",systemImage:"xmark",action:close).keyboardShortcut(.cancelAction)
                    } else if let session=m.blind {
                        Button("Cancel test"){m.pauseBlind();ending=true}
                        if !session.paused {
                            Button("Pause",systemImage:"pause",action:m.pauseBlind).keyboardShortcut(.cancelAction)
                        }
                    }
                }.padding(.horizontal,22).frame(height:compact ? 40:58).background(p.panel)
                p.line.frame(height:1)
                if let session=m.blind {
                    Trial(p:p,compact:compact,number:session.number,
                          monitor:session.choice,busy:session.pending != nil,heard:session.ready,
                          preference:session.preference != nil,paused:session.paused,
                          listen:m.listen,resume:m.resumeBlind,answer:{ vote,number in
                              if session.preference != nil {m.answerPreference(vote,trial:number)}
                              else {m.answerBlind(b:vote == .second,trial:number)}
                          })
                        .id(session.number)
                        .frame(maxWidth:1040)
                        .padding(.horizontal,22)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        Group {
                            if let result=m.blindResult {results(result,compact)}
                            else {setup(compact)}
                        }
                        .frame(maxWidth:1040)
                        .padding(.horizontal,geo.size.width>1120 ? 40:22)
                        .padding(.vertical,compact ? 9:20)
                        .frame(maxWidth:.infinity,minHeight:max(0,geo.size.height-97))
                    }.id(m.blindResult != nil)
                    if compact {
                        p.line.frame(height:1)
                        Group {
                            if m.blindResult != nil {resultActions}
                            else {
                                HStack {
                                    Button("Edit A/B",action:close)
                                    Spacer()
                                    if let reason=m.blindBlock {Text(reason).font(.callout).foregroundStyle(p.soft)}
                                    startButton.frame(width:170)
                                }
                            }
                        }.padding(.horizontal,22).frame(height:55).background(p.panel)
                    }
                }
                if !compact {
                    p.line.frame(height:1)
                    HStack {
                        Spacer()
                        Text(preference ? "BLIND PREFERENCE":"BLIND ABX")
                    }.font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(p.soft)
                        .padding(.horizontal,22).frame(height:37)
                }
            }
        }
        .confirmationDialog("Discard this test?",isPresented:$ending,titleVisibility:.visible) {
            Button("Discard test",role:.destructive){m.cancelBlind()}
            Button("Keep listening",role:.cancel){m.resumeBlind()}
        } message:{ Text("All answers will be lost.") }
        .buttonStyle(StudioKey(p:p)).background(p.window)
        .foregroundStyle(p.ink).tint(p.accent)
        .transaction{$0.animation=nil;$0.disablesAnimations=true}
    }
    private func close(){
        m.showListening=false
        m.blindResult=nil
    }

    private func reference(_ name:String,_ profile:Profile?)->some View {
        HStack(spacing:12){
            Text(name).font(.title2.bold()).frame(width:42,height:42)
                .foregroundStyle(p.reverse).background(p.ink,in:RoundedRectangle(cornerRadius:7))
            VStack(alignment:.leading,spacing:4){
                Text(profile?.name ?? "Empty slot").font(.headline).lineLimit(2).truncationMode(.middle)
                if let profile {
                    let count=profile.bands.filter(\.enabled).count
                    Text(count==1 ? "1 enabled parametric filter":"\(count) enabled parametric filters").font(.callout).foregroundStyle(p.soft)
                }
            }
            Spacer(minLength:0)
            if let profile {
                StudioProfilePlot(profile:profile,rate:m.rate,p:p)
                    .frame(width:90,height:38).accessibilityHidden(true)
            }
        }.padding(14).background(p.inset,in:RoundedRectangle(cornerRadius:9))
    }
    private var references:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Reference tunings").font(.title2.bold())
            reference("A",m.blindResult?.references?.a ?? (m.usingB ? m.other?.profile:m.profile))
            reference("B",m.blindResult?.references?.b ?? (m.usingB ? m.profile:m.other?.profile))
        }
    }
    private func instruction(_ index:String,_ title:String,_ explanation:String)->some View {
        HStack(spacing:12){
            Text(index).font(.system(.body,design:.monospaced).bold()).foregroundStyle(p.accent)
            Text(title).font(.headline)
            Spacer()
            LabInfo(p:p,title:title,detail:explanation)
        }.fixedSize(horizontal:false,vertical:true)
    }
    private func setup(_ compact:Bool)->some View {
        VStack(alignment:.leading,spacing:18){
            HStack {
                Text("Blind listening").font(.largeTitle.bold())
                Spacer()
                StudioChoice(p:p,name:"Test type",labels:["ABX · Identify","A/B · Preference"],first:$identify)
                    .frame(width:290)
            }
            HStack(alignment:.top,spacing:16){
                VStack(alignment:.leading,spacing:16){
                    references
                    LabeledContent("Output",value:m.device+studioText(" · %.1f kHz",m.rate/1000)).lineLimit(2).truncationMode(.middle)
                    HStack {
                        LabeledContent("Matching",value:"IEC · attenuation only")
                        LabInfo(p:p,title:"Reference matching",detail:"The louder tuning is reduced to the quieter one. This test matches both references independently of Match A/B.")
                    }
                    LabeledContent("Length",value:"10 trials")
                    Text("Tunings locked · Bypass suspended during trials").font(.callout).foregroundStyle(p.soft)
                    if !compact {Button("Edit A/B",action:close)}
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).studioPanel(p)
                VStack(alignment:.leading,spacing:16){
                    Text("How it works").font(.title2.bold())
                    if identify {
                        instruction("01","Compare A and B","Switch between references as often as you like.")
                        instruction("02","Identify X","Each trial independently assigns X to A or B.")
                        instruction("03","Submit one answer","Your score appears after ten trials.")
                    } else {
                        instruction("01","Listen to 1 and 2","The two tunings are randomly reassigned each trial.")
                        instruction("02","Choose a favorite","Choose No preference if neither sounds better.")
                        instruction("03","Submit one answer","Votes by tuning appear after ten trials.")
                    }
                    if let reason=m.blindBlock {
                        Text(reason).foregroundStyle(p.accent)
                    } else if startupIssue {
                        Text("Check the audio output and Live EQ before trying again.").foregroundStyle(p.accent)
                    } else {
                        Text(m.limiterEnabled ? "Protection stays enabled and can affect the comparison.":"The limiter is off. Final clipping can affect the comparison.").foregroundStyle(p.soft)
                    }
                    if !compact {startButton}
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).studioPanel(p)
            }.fixedSize(horizontal:false,vertical:true)
        }
    }
    private func results(_ result:BlindResult,_ compact:Bool)->some View {
        VStack(alignment:.leading,spacing:18){
            Text(result.votes == nil ? "ABX results":"Preference reveal").font(.largeTitle.bold())
            if result.protection {
                Label("Limiting or clipping may have affected the result.",systemImage:"exclamationmark.triangle.fill").foregroundStyle(p.accent)
            }
            HStack(alignment:.top,spacing:16){
                VStack(alignment:.leading,spacing:15){
                    if let votes=result.votes {
                        HStack {
                            Text("Votes by tuning").font(.headline)
                            Spacer()
                            LabInfo(p:p,title:"Votes by tuning",detail:"Numbers were randomized each trial. Votes follow the tuning behind each number.")
                        }
                        LabeledContent("A",value:String(votes.filter{$0 == .a}.count))
                        LabeledContent("B",value:String(votes.filter{$0 == .b}.count))
                        LabeledContent("No preference",value:String(votes.filter{$0 == .tie}.count))
                        HStack(spacing:4) {
                            ForEach(votes.indices,id:\.self){ i in
                                VStack {
                                    Text("\(i+1)").font(.caption.monospacedDigit())
                                    Text(votes[i].rawValue).bold().frame(maxWidth:.infinity,minHeight:30)
                                        .background(p.inset,in:RoundedRectangle(cornerRadius:5))
                                }.accessibilityElement(children:.ignore)
                                 .accessibilityLabel("Trial \(i+1), "+(votes[i] == .tie ? "No preference":votes[i].rawValue))
                            }
                        }
                    } else {
                        identification(result)
                    }
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).studioPanel(p)
                references.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).studioPanel(p)
            }.fixedSize(horizontal:false,vertical:true)
            if !compact {resultActions}
        }
    }
    @ViewBuilder private func identification(_ result:BlindResult)->some View {
        Text("Correct identifications").font(.headline)
        Text("\(result.correct) / \(BlindScore.count)").font(.system(size:48,weight:.bold)).monospacedDigit()
        HStack {
            LabeledContent("One-sided p",value:studioText("%.10g",result.probability)).monospacedDigit()
            LabInfo(p:p,title:"Score details",detail:"Independent guesses have a "+studioText("%.2f%%",100*result.probability)+" chance of this score or higher. ABX tests discrimination only.")
        }
        HStack(spacing:4) {
            ForEach(result.outcomes.indices,id:\.self){ i in
                let ok=result.outcomes[i]
                VStack {
                    Text("\(i+1)").font(.caption.monospacedDigit())
                    Image(systemName:ok ? "checkmark":"xmark").foregroundStyle(ok ? p.accent:p.soft)
                        .frame(maxWidth:.infinity,minHeight:30).background(ok ? p.selected:p.inset,in:RoundedRectangle(cornerRadius:5))
                }.accessibilityElement(children:.ignore).accessibilityLabel("Trial \(i+1), "+(ok ? "correct":"incorrect"))
            }
        }
    }
    private var startButton:some View {
                    Button {
                        m.startBlind(preference:!identify)
                        startupIssue=m.blind==nil
                    } label:{Text("Start 10 trials →").frame(maxWidth:.infinity)}
                        .buttonStyle(LabAction(p:p)).disabled(m.blindBlock != nil)
    }
    private var resultActions:some View {
            HStack {
                Button("New comparison"){m.blindResult=nil;startupIssue=false}
                Spacer()
                Button("Return to editor →",action:close).buttonStyle(LabAction(p:p)).keyboardShortcut(.defaultAction)
            }
    }
}

private struct LabInfo:View {
    let p:StudioPalette
    let title,detail:String
    @LabState private var visible=false
    var body:some View {
        Button {visible.toggle()} label:{Image(systemName:"info.circle").frame(width:23,height:23)}
            .buttonStyle(.plain).foregroundStyle(p.soft).accessibilityLabel(title+" help")
            .help(detail).accessibilityHint(detail)
            .popover(isPresented:$visible){
                VStack(alignment:.leading,spacing:8){
                    Text(title).bold()
                    Text(detail).fixedSize(horizontal:false,vertical:true)
                    Button("Done"){visible=false}.buttonStyle(StudioKey(p:p,small:true)).keyboardShortcut(.cancelAction)
                }.frame(width:260,alignment:.leading).padding().foregroundStyle(p.ink).background(p.panel)
            }
    }
}

private struct LabAction:ButtonStyle {
    let p:StudioPalette
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.headline).padding(.horizontal,18).frame(height:39)
            .foregroundStyle(enabled ? Color.black:p.soft)
            .background(enabled ? p.hot:p.inset,in:RoundedRectangle(cornerRadius:7))
            .opacity(configuration.isPressed ? 0.8:1)
    }
}

private struct Trial:View {
    let p:StudioPalette
    let compact:Bool
    let number:Int
    let monitor:ListenChoice
    let busy,heard:Bool
    let preference,paused:Bool
    let listen:(ListenChoice)->Void
    let resume:()->Void
    let answer:(PreferenceVote,Int)->Void
    @LabState private var guess:PreferenceVote?
    private var monitors:[ListenChoice] {preference ? [.a,.b]:ListenChoice.allCases}
    private func keyName(_ key:ListenChoice)->String {preference ? (key == .a ? "1":"2"):key.rawValue}
    private var enabled:Bool {heard && !busy}
    private var progress:String {studioText("%02d / %02d",number+1,BlindScore.count)}
    var body:some View {
        if paused {
            VStack(spacing:14) {
                Text("Trial paused").font(.title.bold())
                Text("Trial \(number+1) of \(BlindScore.count) · Monitor \(keyName(monitor)) still playing")
                if guess != nil {Text("Choice saved").foregroundStyle(p.soft)}
                Button("Resume trial",action:resume).buttonStyle(LabAction(p:p)).keyboardShortcut(.defaultAction)
            }.padding(24).studioPanel(p)
        } else {
            activeTrial
        }
    }
    private var activeTrial:some View {
        VStack(alignment:.leading,spacing:compact ? 8:18) {
            Text(preference ? "Which version do you prefer?":"Which reference matches X?").font(compact ? .title2.bold():.largeTitle.bold())
            VStack(spacing:compact ? 8:16) {
                HStack(spacing:12){
                    Text("MONITOR").foregroundStyle(.white)
                    Text(keyName(monitor)).foregroundStyle(Color.orange)
                    HStack(spacing:5){
                        ForEach(0..<BlindScore.count,id:\.self){ step in
                            Rectangle().fill(step<=number ? p.hot:Color(white:0.3)).frame(height:6)
                        }
                    }
                    Text(progress).foregroundStyle(.white)
                }.font(.system(.callout,design:.monospaced).bold()).padding(.horizontal,14)
                    .frame(height:compact ? 27:44).background(Color(white:0.075),in:RoundedRectangle(cornerRadius:7))
                    .accessibilityElement(children:.ignore).accessibilityLabel("Trial \(number+1) of \(BlindScore.count), monitor "+keyName(monitor))
                HStack(spacing:14){
                    ForEach(monitors,id:\.self){ key in
                        Button {listen(key)} label:{
                            VStack(spacing:compact ? 2:9){
                                Capsule().fill(Color.black.opacity(key==monitor ? 0.85:0.32)).frame(width:24,height:4)
                                Text(keyName(key)).font(.system(size:compact ? 36:60,weight:.bold))
                                Text(preference ? "VERSION":key == .x ? "UNKNOWN":"REFERENCE").font(.system(size:11,weight:.bold,design:.monospaced)).tracking(1.4)
                            }.frame(maxWidth:.infinity).frame(height:compact ? 80:150)
                        }
                        .buttonStyle(MonitorKey(active:key==monitor))
                        .accessibilityLabel("Listen to "+keyName(key))
                        .accessibilityAddTraits(key==monitor ? .isSelected:[])
                        .keyboardShortcut(KeyEquivalent(Character(keyName(key).lowercased())),modifiers:[])
                    }
                }.disabled(busy)
            }.padding(compact ? 10:22)
                .background(Color(white:0.19),in:RoundedRectangle(cornerRadius:14))
            VStack(alignment:.leading,spacing:compact ? 4:12) {
                HStack {
                    Text("Your answer").font(.headline)
                    if busy {Text("Switching…")}
                    else if !heard {Text(preference ? "Listen to both versions first":"Listen to X first")}
                    else if guess != nil {Text("Return to submit")}
                }.foregroundStyle(p.ink)
                HStack(spacing:9){
                    if preference {
                        choice(.first,"Prefer 1").keyboardShortcut("f",modifiers:[])
                        choice(.second,"Prefer 2").keyboardShortcut("s",modifiers:[])
                        choice(.tie,"No preference").keyboardShortcut("n",modifiers:[])
                    } else {
                        choice(.first,"X is A").keyboardShortcut("1",modifiers:[])
                        choice(.second,"X is B").keyboardShortcut("2",modifiers:[])
                    }
                    Spacer()
                    Button(number+1==BlindScore.count ? "Submit & finish →":"Submit & next →"){
                        guard enabled,let guess else {return}
                        answer(guess,number)
                    }.buttonStyle(LabAction(p:p)).disabled(!enabled || guess==nil)
                        .keyboardShortcut(.defaultAction)
                }
            }.padding(compact ? 10:20).studioPanel(p)
            Text(preference ? "1  2   Listen   ·   F  S  N   First, second, neither   ·   Return   Submit   ·   Esc   Pause":"A  B  X   Listen   ·   1  2   Choose   ·   Return   Submit   ·   Esc   Pause")
                .font(.callout.monospaced()).foregroundStyle(p.soft)
        }
    }
    private func choice(_ vote:PreferenceVote,_ title:String)->some View {
        Button {guess=vote} label:{
            HStack {
                Image(systemName:guess==vote ? "checkmark.circle.fill":"circle")
                Text(title)
            }.frame(minWidth:85,minHeight:28)
        }.buttonStyle(StudioKey(p:p,active:guess==vote))
            .accessibilityLabel(title)
            .accessibilityAddTraits(guess==vote ? .isSelected:[])
            .disabled(!enabled)
    }
}

private struct MonitorKey:ButtonStyle {
    let active:Bool
    func makeBody(configuration:Configuration)->some View {
        let face=active ? [Color(red:1,green:0.65,blue:0.39),Color(red:1,green:0.47,blue:0.17)]:[Color(white:0.988),Color(white:0.86)]
        return configuration.label.foregroundStyle(Color(white:0.095))
            .background(LinearGradient(colors:face,startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:10))
            .overlay(alignment:.topTrailing){
                if active {Image(systemName:"waveform").padding(12).foregroundStyle(.black).accessibilityHidden(true)}
            }
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.black.opacity(0.6),lineWidth:2))
            .background(RoundedRectangle(cornerRadius:10).fill(Color.black.opacity(0.7)).offset(y:configuration.isPressed ? 1:4))
            .offset(y:configuration.isPressed ? 3:0)
    }
}
