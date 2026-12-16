import SwiftUI

struct AxisCapture: Codable {
    let signal: Signal
    let minimum, maximum: Int
    func position(_ bytes: [UInt8]) -> Double {
        guard let v = signal.value(bytes) else { return 0 }
        let center = signal.neutral
        let scale = v >= center ? maximum-center : center-minimum
        return max(-1,min(1, Double(v-center)/Double(max(1,scale)))) * (signal.pressed < center ? -1 : 1)
    }
}

struct StickCapture: Codable {
    let x,y: AxisCapture
    let trace: [CGPoint]
    func point(_ live:[String:[UInt8]]) -> CGPoint {
        guard let b = live[x.signal.source] else { return .zero }
        return CGPoint(x:x.position(b),y:y.position(b))
    }
}

func stickCapture(_ windows:[Samples], raw:Samples) -> StickCapture? {
    guard windows.count == 7 else { return nil }
    let circle = raw.mapValues { $0.filter { (11000..<19000).contains($0.ms) } }
    func axis(_ index:Int) -> [AxisCapture] {
        let other = index == 1 ? 3 : 1
        var candidates: [AxisCapture] = []
        for s in learn([windows[0],windows[index],windows[other],windows[index],windows[6]],analog:true)
            where s.format != "bits" {
            let values = circle[s.source]?.compactMap { s.value($0.bytes) } ?? []
            guard let low = values.min(), let high = values.max(),
                  Set(values).count >= 8, low < s.neutral, high > s.neutral else { continue }
            let half = abs(s.pressed - s.neutral)
            guard min(high-s.neutral,s.neutral-low) > half/2,
                  max(high-s.neutral,s.neutral-low) < half*2 else { continue }
            candidates.append(AxisCapture(signal:s,minimum:low,maximum:high))
        }
        return candidates.sorted { $0.signal.width < $1.signal.width }
    }
    let xs = axis(1), ys = axis(3)
    var best: StickCapture?
    var error = Double.infinity
    for x in xs.prefix(24) {
        for y in ys.prefix(24) where x.signal.source == y.signal.source {
            guard x.signal.offset+x.signal.width <= y.signal.offset ||
                  y.signal.offset+y.signal.width <= x.signal.offset else { continue }
            let frames = circle[x.signal.source] ?? []
            let path = frames.map { CGPoint(x:x.position($0.bytes),y:y.position($0.bytes)) }
            let points = path.filter { hypot($0.x,$0.y) > 0.6 }
            let sectors = Set(points.map { Int(floor(atan2($0.y,$0.x)*4 / .pi)) })
            guard sectors.count >= 7, points.count >= 12 else { continue }
            let score = points.reduce(0.0) { $0 + abs(hypot($1.x,$1.y)-1) } / Double(points.count)
            if score < error {
                error = score
                best = StickCapture(x:x,y:y,trace:path)
            }
        }
    }
    return best
}

struct StickPlot: View {
    let label:String
    let capture:StickCapture?
    let live:[String:[UInt8]]
    var body: some View {
        HStack {
            Canvas { context,size in
                let center = CGPoint(x:size.width/2,y:size.height/2)
                let radius = min(center.x,center.y)-5
                func plot(_ p:CGPoint) -> CGPoint {
                    CGPoint(x:center.x+p.x*radius,y:center.y-p.y*radius)
                }
                context.stroke(Path(ellipseIn:CGRect(x:5,y:5,width:radius*2,height:radius*2)),with:.color(.gray),lineWidth:1)
                var axes = Path()
                axes.move(to:plot(CGPoint(x:-1,y:0))); axes.addLine(to:plot(CGPoint(x:1,y:0)))
                axes.move(to:plot(CGPoint(x:0,y:-1))); axes.addLine(to:plot(CGPoint(x:0,y:1)))
                context.stroke(axes,with:.color(.gray.opacity(0.55)))
                if let capture {
                    var line = Path()
                    line.addLines(capture.trace.map(plot))
                    context.stroke(line,with:.color(.cyan.opacity(0.6)),lineWidth:1.4)
                    let p = plot(capture.point(live))
                    context.fill(Path(ellipseIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8)),with:.color(.mint))
                }
            }.frame(width:92,height:92)
            VStack(alignment:.leading) {
                Text(label)
                if let capture {
                    let p = capture.point(live)
                    Text(String(format:"X %+.2f\nY %+.2f",p.x,p.y)).monospacedDigit()
                } else { Text("待登记").foregroundStyle(.secondary) }
            }
        }
    }
}
