import SwiftUI

enum ListenChoice:String, CaseIterable { case a="A", b="B", x="X" }

struct BlindScore {
    static let count = 10
    private let hidden:[Bool]
    private(set) var answered=0
    private var outcomes=[Bool]()
    init() { hidden=(0..<Self.count).map { _ in Bool.random() } }
    #if QA
    init(test:[Bool]) { precondition(test.count==Self.count); hidden=test }
    #endif
    func isB(_ choice:ListenChoice)->Bool {
        choice == .x ? hidden[answered] : choice == .b
    }
    mutating func submit(b:Bool, trial:Int) {
        guard trial==answered, answered<Self.count else {return}
        outcomes.append(b==hidden[answered])
        answered+=1
    }
    var result:BlindResult? {
        guard answered==Self.count else {return nil}
        let correct=outcomes.filter{$0}.count
        var term=1, sum=0
        for k in 0...Self.count {
            if k>=correct {sum+=term}
            term=term*(Self.count-k)/(k+1)
        }
        return BlindResult(correct:correct, probability:Double(sum)/Double(1<<Self.count),outcomes:outcomes)
    }
}

enum PreferenceVote {case first, second, tie}
enum PreferenceOutcome:String {case a="A", b="B", tie="–"}

struct PreferenceRun {
    // Bank zero is the first anonymous monitor on trial one. Never swap
    // a running bank or derive a public monitor label from this permutation.
    private var firstIsB=(0..<BlindScore.count).map { _ in Bool.random() }
    #if QA
    mutating func invertForSnapshot(){firstIsB=firstIsB.map{!$0}}
    #endif
    private(set) var outcomes=[PreferenceOutcome]()
    var heardFirst=false, heardSecond=false
    var swapped:Bool {firstIsB[0]}
    func isB(_ monitor:ListenChoice)->Bool {
        firstIsB[outcomes.count] != (monitor == .b)
    }
    func bank(_ monitor:ListenChoice)->Int32 {isB(monitor) != swapped ? 1:0}
    mutating func submit(_ vote:PreferenceVote) {
        let outcome:PreferenceOutcome
        switch vote {
        case .first: outcome=isB(.a) ? .b:.a
        case .second: outcome=isB(.b) ? .b:.a
        case .tie: outcome = .tie
        }
        outcomes.append(outcome)
        heardFirst=false
        heardSecond=false
    }
}

struct BlindResult {
    let correct:Int
    let probability:Double
    var references:(a:Profile,b:Profile)?
    var outcomes=[Bool]()
    var protection=false
    var votes:[PreferenceOutcome]?
}

struct FrozenTuning {
    let filters:[Filter]
    let mix:CrossfeedDSP
    let trim,level:Double
    func gain(to target:Double)->Double { trim+min(0,target-level) }
}

struct BlindSession {
    let references:(a:Profile,b:Profile)
    let route:AudioRoute
    let usingB,bypassed,matchAB,adaptive:Bool
    var score=BlindScore()
    var choice=ListenChoice.a
    var heardX=false
    var pending:UInt32?
    var preference:PreferenceRun?
    var paused=false
    var number:Int {preference?.outcomes.count ?? score.answered}
    var ready:Bool {
        if let preference {return preference.heardFirst && preference.heardSecond}
        return heardX
    }
}

extension Model {
    var blindBlock:String? {
        if studioPreview {return "Apply or leave Auto Flat before comparing."}
        if !live {return "Start Live EQ on your chosen output first."}
        if other==nil {return "Switch A/B once to create the second slot."}
        if soloID != nil || audition != nil || inspecting != nil || transaction != nil || editingFit || calibrating || showingToneShape {
            return "Finish editing, solo or preview first."
        }
        return nil
    }
    func startBlind(preference:Bool=false){
        guard blind==nil, blindBlock==nil, let other, intendedRoute.supported,
              intendedRoute==readRoute(), health()>=0 else {return}
        let active=frozen(profile), inactive=frozen(other.profile)
        let (a,b)=usingB ? (inactive,active):(active,inactive)
        let target=min(a.level,b.level)
        var session=BlindSession(references:usingB ? (other.profile,profile):(profile,other.profile),route:intendedRoute,usingB:usingB,bypassed:bypassed,matchAB:matchAB,adaptive:adaptiveMatch)
        if preference {
            session.preference=PreferenceRun()
        }
        let (one,two)=session.preference?.swapped==true ? (b,a):(a,b)
        session.pending=beginBlind(one.filters,Int32(one.filters.count),one.gain(to:target),one.mix,
                                  two.filters,Int32(two.filters.count),two.gain(to:target),two.mix)
        blindResult=nil
        blind=session
        showListening=false
    }
    func validBlind()->Bool {
        guard let run=blind else {return false}
        guard live,run.usingB==usingB,run.bypassed==bypassed,run.matchAB==matchAB,run.adaptive==adaptiveMatch,
              run.route==intendedRoute,run.route==readRoute(),health()>=0 else {
            interruptBlind()
            return false
        }
        return true
    }
    // Pause the trial, not the user's player. Leaving the current anonymous
    // path in place avoids disclosing the user's original slot on pause.
    func pauseBlind(){
        guard validBlind() else {return}
        blind?.paused=true
    }
    func resumeBlind(){
        guard validBlind() else {return}
        blind?.paused=false
    }
    func listen(_ choice:ListenChoice){
        guard validBlind(),var run=blind,!run.paused,run.pending==nil else {return}
        if run.preference != nil && choice == .x {return}
        run.choice=choice
        run.pending=selectBlind(run.preference?.bank(choice) ?? (run.score.isB(choice) ? 1:0))
        blind=run
    }
    func pollBlind(){
        guard var run=blind, let pending=run.pending, settledBlind()==pending else {return}
        run.pending=nil
        switch run.choice {
        case .a: run.preference?.heardFirst=true
        case .b: run.preference?.heardSecond=true
        case .x: run.heardX=true
        }
        blind=run
    }
    func answerPreference(_ vote:PreferenceVote,trial:Int){
        guard validBlind(),var run=blind,!run.paused,run.pending==nil,run.ready,
              trial==run.number, var preference=run.preference else {return}
        preference.submit(vote)
        if preference.outcomes.count==BlindScore.count {
            let protected=blindProtection() != 0
            cancelBlind()
            blindResult=BlindResult(correct:0,probability:1,references:run.references,
                                    protection:protected,votes:preference.outcomes)
            showListening=true
        } else {
            run.preference=preference
            run.choice = .a
            run.pending=selectBlind(preference.bank(.a))
            blind=run
        }
    }
    func answerBlind(b:Bool,trial:Int){
        guard validBlind(),var run=blind,!run.paused,run.preference==nil,run.pending==nil,
              run.heardX,trial==run.score.answered else {return}
        run.score.submit(b:b,trial:trial)
        if var result=run.score.result {
            result.references=run.references
            result.protection=blindProtection() != 0
            cancelBlind()
            blindResult=result
            showListening=true
        } else {
            run.heardX=false
            run.choice = .a
            run.pending=selectBlind(0)
            blind=run
        }
    }
    func cancelBlind(stopping:Bool=false){
        guard let run=blind else {return}
        endBlind()
        blind=nil
        if !stopping && live && run.route != readRoute() {stopLive()}
    }
    func interruptBlind(){
        guard blind != nil else {return}
        stopLive()
        stoppedReason="Blind test interrupted. Check the output before restarting Live EQ."
    }
}

struct ListeningPanel:View {
    @ObservedObject var m:Model
    var body:some View {
        StudioLab(m:m).background(ListeningWindow(model:m))
    }
}

extension Model {
    var pathFrames:Int {
        Int(protectionFrames(rate,limiterEnabled ? 1:0,truePeak ? 1:0))
    }
    var pathDelay:String {
        String(format:"%d frames · %.3f ms",pathFrames,1000*Double(pathFrames)/rate)
    }
}

private struct ListeningWindow:NSViewRepresentable {
    let model:Model
    final class Observer:NSView {
        weak var model:Model?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self,selector:#selector(closeEditor),
                    name:NSWindow.willCloseNotification,object:window)
            }
        }
        @objc private func closeEditor(){
            model?.cancelBlind()
            model?.showListening=false
        }
    }
    func makeNSView(context:Context)->Observer {Observer()}
    func updateNSView(_ view:Observer,context:Context){view.model=model}
}
