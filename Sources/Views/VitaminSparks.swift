import SwiftUI

/// Sparkles born in the spectrum card's UVB band that fly up the screen and
/// land on the session total. They're emitted in step with the vitamin D
/// rate, so a faster rate sends more of them.
///
/// The card drops launch points into the stream; an overlay spanning the
/// whole scroll content flies them, so they cross every card on the way.
final class SparkStream {
    struct Flight {
        var start: CGPoint, control: CGPoint, end: CGPoint
        var age: Double, duration: Double, size: CGFloat, phase: Double
    }
    struct Burst { var age: Double }

    /// Canvas-local points from the spectrum card, waiting to be flown.
    var pending: [CGPoint] = []
    var flights: [Flight] = []
    var bursts: [Burst] = []
    var lastDate: Date?

    /// Sparkles per second for a vitamin D rate in IU per hour. Square root
    /// so a slow trickle still shows while a high noon rate doesn't flood.
    static func perSecond(iuPerHour: Double) -> Double {
        guard iuPerHour > 0 else { return 0 }
        return min(7, 0.22 * (iuPerHour / 60).squareRoot())
    }
}

/// Where the spectrum card draws (sparkles start here) and where the
/// session number sits (they land here), gathered from anywhere below.
struct SparkAnchors {
    var source: Anchor<CGRect>?
    var target: Anchor<CGRect>?
}

struct SparkAnchorsKey: PreferenceKey {
    static var defaultValue = SparkAnchors()
    static func reduce(value: inout SparkAnchors, nextValue: () -> SparkAnchors) {
        let next = nextValue()
        value.source = next.source ?? value.source
        value.target = next.target ?? value.target
    }
}

struct SparkFlightOverlay: View {
    let stream: SparkStream
    let source: CGRect?
    let target: CGRect?

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, _ in
                draw(in: &context, now: timeline.date)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, now: Date) {
        let dt = stream.lastDate.map { min(0.1, max(0, now.timeIntervalSince($0))) } ?? 0
        stream.lastDate = now
        guard let source, let target else {
            stream.pending.removeAll(); stream.flights.removeAll(); stream.bursts.removeAll()
            return
        }
        let end = CGPoint(x: target.midX, y: target.midY)

        for p in stream.pending {
            let start = CGPoint(x: source.minX + p.x, y: source.minY + p.y)
            let distance = max(1, start.y - end.y)
            // Bow out sideways so the paths fan rather than stack in a line.
            let bow = CGFloat.random(in: -0.35...0.35) * min(distance, 600)
            let control = CGPoint(x: (start.x + end.x) / 2 + bow, y: start.y - distance * 0.55)
            stream.flights.append(.init(start: start, control: control, end: end, age: 0,
                                        duration: Double(min(2.6, max(1.2, distance / 420))) * .random(in: 0.9...1.15),
                                        size: .random(in: 1.7...2.9), phase: .random(in: 0..<(2 * .pi))))
        }
        stream.pending.removeAll()

        var landed = 0
        stream.flights = stream.flights.compactMap { f in
            var f = f
            f.age += dt
            if f.age >= f.duration { landed += 1; return nil }
            return f
        }
        stream.bursts.append(contentsOf: Array(repeating: .init(age: 0), count: landed))
        stream.bursts = stream.bursts.compactMap { b in
            var b = b; b.age += dt
            return b.age < 0.45 ? b : nil
        }

        let time = now.timeIntervalSinceReferenceDate
        let glow = Color(red: 1, green: 0.92, blue: 1)
        for f in stream.flights {
            // Ease in: a slow lift out of the UVB, then quicker towards the total.
            let u = f.age / f.duration
            let t = CGFloat(u * u * (3 - 2 * u) * 0.35 + u * 0.65)
            let p = point(f, t)
            let trail = point(f, max(0, t - 0.04))
            let fade = min(1, u * 6) * (1 - 0.3 * u)
            let r = f.size * CGFloat(0.75 + 0.4 * sin(time * 9 + f.phase))

            var tail = Path(); tail.move(to: trail); tail.addLine(to: p)
            context.stroke(tail, with: .color(glow.opacity(0.35 * fade)), lineWidth: r * 0.9)
            var star = Path()
            star.move(to: CGPoint(x: p.x - r * 2, y: p.y)); star.addLine(to: CGPoint(x: p.x + r * 2, y: p.y))
            star.move(to: CGPoint(x: p.x, y: p.y - r * 2)); star.addLine(to: CGPoint(x: p.x, y: p.y + r * 2))
            context.stroke(star, with: .color(glow.opacity(fade)), lineWidth: 1.1)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.6, y: p.y - r * 0.6, width: r * 1.2, height: r * 1.2)),
                         with: .color(.white.opacity(fade)))
        }

        // Each arrival flashes a soft glow behind the number.
        for b in stream.bursts {
            let k = b.age / 0.45
            let radius = CGFloat(10 + 26 * k)
            let rect = CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .radialGradient(Gradient(colors: [glow.opacity(0.32 * (1 - k)), .clear]),
                                               center: end, startRadius: 0, endRadius: radius))
        }
    }

    private func point(_ f: SparkStream.Flight, _ t: CGFloat) -> CGPoint {
        let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
        return CGPoint(x: a * f.start.x + b * f.control.x + c * f.end.x,
                       y: a * f.start.y + b * f.control.y + c * f.end.y)
    }
}
