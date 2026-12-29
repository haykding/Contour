import SwiftUI

/// Inspect a bank without loading it into either slot. This excludes preamp,
/// the crossfeed matrix, dynamics and all live telemetry.
struct StudioProfilePlot: View {
    let profile: Profile
    let rate: Double
    let p: StudioPalette

    var body: some View {
        Plot(profile:profile,rate:rate,p:p).equatable()
            .background(p.plot,in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(p.line))
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Filter response for " + profile.name + " including tone, before preamp")
    }

    private struct Plot: View, Equatable {
        let profile: Profile
        let rate: Double
        let p: StudioPalette
        nonisolated static func ==(lhs:Self,rhs:Self)->Bool {
            lhs.rate==rhs.rate && lhs.profile==rhs.profile &&
            lhs.p.dark==rhs.p.dark && lhs.p.contrast==rhs.p.contrast
        }

        var body: some View {
            let top=min(20000,rate*0.499)
            let bank=profile.processingBands(at:rate).filter(\.enabled)
            let filters=bank.map{$0.filter(rate)}
            let stereo=filters.contains{$0.channel != 0}
            let span=log(top/20)
            let grid=(0...380).map{Double($0)/380}
            let centers=bank.map{log(max(20,min($0.hz,top))/20)/span}
            let points=(grid+centers).sorted().map{x -> (Double,Double,Double) in
                let (l,r)=stereoResponse(filters,20*exp(x*span),rate)
                return (x,l,r)
            }
            let peak=points.reduce(0.0){max($0,abs($1.1),abs($1.2))}
            let limit=min(36,max(12,ceil(peak/6)*6))
            return Canvas { ctx,size in
                // Listening Lab thumbnails share the response and scale, without full-size axes.
                let thumbnail=size.width<160 || size.height<70
                let box=thumbnail ? CGRect(origin:.zero,size:size).insetBy(dx:5,dy:4)
                                  : CGRect(x:31,y:13,width:size.width-49,height:size.height-36)
                guard box.width>20 && box.height>10 else {return}
                func label(_ s:String,_ x:Double,_ y:Double) {
                    ctx.draw(Text(s).font(.system(size:10,design:.monospaced)).foregroundColor(p.soft),at:CGPoint(x:x,y:y))
                }
                func line(_ a:CGPoint,_ b:CGPoint,_ bold:Bool=false) {
                    var path=Path()
                    path.move(to:a);path.addLine(to:b)
                    ctx.stroke(path,with:.color(bold ? p.soft:p.grid),lineWidth:bold ? 1:0.65)
                }
                let ticks=box.height>96 ? [-2,-1,0,1,2]:[-2,0,2]
                for step in ticks where !thumbnail || step==0 {
                    let y=box.midY-box.height*Double(step)/4
                    let dB=Int(limit*Double(step)/2)
                    if !thumbnail {label(dB>0 ? "+\(dB)":"\(dB)",15,y)}
                    line(.init(x:box.minX,y:y),.init(x:box.maxX,y:y),step==0)
                }
                let labels=box.width>425 ? [20,50,100,200,500,1000,2000,5000,10000,20000]:[20,100,500,2000,10000]
                for decade in [10,100,1000,10000] where !thumbnail {
                    for n in 1...9 {
                        let f=decade*n
                        guard f>=20,Double(f)<=top else {continue}
                        let x=box.minX+box.width*log(Double(f)/20)/span
                        line(.init(x:x,y:box.minY),.init(x:x,y:box.maxY))
                        if labels.contains(f) {label(f<1000 ? "\(f)":"\(f/1000)k",x,box.maxY+12)}
                    }
                }
                var graph=ctx
                graph.clip(to:Path(box))
                func curve(_ right:Bool) {
                    var trace=Path()
                    for (x,l,r) in points {
                        let pt=CGPoint(x:box.minX+box.width*x,y:box.midY-box.height*(right ? r:l)/(2*limit))
                        if trace.isEmpty {trace.move(to:pt)} else {trace.addLine(to:pt)}
                    }
                    graph.stroke(trace,with:.color(right ? p.signal:p.accent),
                                 style:StrokeStyle(lineWidth:2,dash:right ? [5,3]:[]))
                }
                curve(false)
                if stereo {
                    curve(true)
                    if !thumbnail {label("L solid · R dashed",box.maxX-56,box.minY-6)}
                }
            }
        }
    }
}
