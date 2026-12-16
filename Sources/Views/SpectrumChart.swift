import SwiftUI
import UIKit

// Shared pieces of the "light reaching you" chart, used by the card on the
// main screen and the landscape full-screen view.

// MARK: - Axis

/// How wavelengths are spread across the chart, and over what range.
struct ChartAxis: Hashable {
    /// The user's choice of x scale for the spectrum.
    enum Scale: String, CaseIterable, Identifiable {
        case stretched, linear, log
        var id: String { rawValue }
        var title: String {
            switch self {
            case .stretched: return "Stretched"
            case .linear: return "Linear"
            case .log: return "Log"
            }
        }
    }

    enum Kind: Hashable { case scaled(Scale), closeUp }

    let kind: Kind
    let range: ClosedRange<Double>

    /// The card covers what reaches the ground, up to the end of the near
    /// infrared; full screen adds UVC (which never arrives) and the far
    /// infrared tail.
    static let cardRange: ClosedRange<Double> = 290...1400
    static let wideRange: ClosedRange<Double> = 100...5000
    static func card(_ scale: Scale) -> ChartAxis { ChartAxis(kind: .scaled(scale), range: cardRange) }
    static func wide(_ scale: Scale) -> ChartAxis { ChartAxis(kind: .scaled(scale), range: wideRange) }
    /// All of UVB and the start of UVA, on an even axis.
    static let closeUp = ChartAxis(kind: .closeUp, range: 290...340)

    var isCloseUp: Bool { kind == .closeUp }
    var isWide: Bool { range.upperBound > 1400 }
    private var lo: Double { range.lowerBound }
    private var hi: Double { range.upperBound }
    private var stretchMap: SolarSpectrum.StretchMap { SolarSpectrum.StretchMap.matching(range) }

    func position(of l: Double) -> Double {
        switch kind {
        case .scaled(.stretched): return stretchMap.position(of: l)
        case .scaled(.log): return Foundation.log(l / lo) / Foundation.log(hi / lo)
        default: return (l - lo) / (hi - lo)
        }
    }

    func wavelength(at x: Double) -> Double {
        switch kind {
        case .scaled(.stretched): return stretchMap.wavelength(at: x)
        case .scaled(.log): return lo * exp(x * Foundation.log(hi / lo))
        default: return lo + x * (hi - lo)
        }
    }

    /// nm per unit of chart width at `x`.
    func stretch(at x: Double) -> Double {
        switch kind {
        case .scaled(.stretched): return stretchMap.stretch(at: x)
        case .scaled(.log): return wavelength(at: x) * Foundation.log(hi / lo)
        default: return hi - lo
        }
    }

    var bands: [SolarSpectrum.Band] {
        SolarSpectrum.Band.allCases.filter { $0.lower < hi && $0.upper > lo }
    }

    /// Where a band sits across the chart, clipped to this axis's range.
    func span(_ band: SolarSpectrum.Band) -> ClosedRange<Double>? {
        let a = max(band.lower, lo), b = min(band.upper, hi)
        guard b > a else { return nil }
        return position(of: a)...position(of: b)
    }

    /// Band edges inside the range, in nm.
    var dividers: [Double] { SolarSpectrum.edges.filter { $0 > lo && $0 < hi } }

    var rangeText: String { "\(Int(lo))–\(Int(hi).formatted()) nm" }

    /// Tick wavelengths within the visible part of the chart, most useful
    /// first so the rest give way when they'd crowd. Band edges lead, then
    /// rounder numbers; zooming in brings finer steps into play.
    func ticks(in window: ClosedRange<Double>) -> [Double] {
        let a = wavelength(at: window.lowerBound), b = wavelength(at: window.upperBound)
        let step = Self.niceStep((b - a) / 6)
        // Zoomed in, the fixed candidates would sit between the even steps
        // (375 beside 380), so only band edges and step multiples stay.
        func onStep(_ l: Double) -> Bool { abs(l / step - (l / step).rounded()) < 1e-6 }
        var set = Set(Self.candidates.filter {
            $0 >= a - 0.01 && $0 <= b + 0.01 && (step >= 50 || Self.priority($0) <= 1 || onStep($0))
        })
        var t = (a / step).rounded(.up) * step
        while t <= b + 0.01 {
            set.insert((t * 10).rounded() / 10)
            t += step
        }
        return set.sorted { (Self.priority($0), $0) < (Self.priority($1), $1) }
    }

    private static let candidates: [Double] = [100, 150, 200, 250, 280, 290, 300, 310, 315, 320, 330, 340, 350, 375, 400, 450, 500, 550,
                                               600, 650, 700, 800, 900, 1000, 1100, 1200, 1400, 1600, 1800,
                                               2000, 2500, 3000, 3500, 4000, 4500, 5000]

    private static func niceStep(_ raw: Double) -> Double {
        guard raw > 0 else { return 1 }
        let p = pow(10, floor(log10(raw))), f = raw / p
        return max(1, (f < 1.5 ? 1 : f < 3.5 ? 2 : f < 7.5 ? 5 : 10) * p)
    }

    private static func priority(_ l: Double) -> Int {
        func multiple(_ m: Double) -> Bool { abs(l / m - (l / m).rounded()) < 1e-6 }
        if [280, 315, 400, 700, 1400].contains(l) { return 0 }
        if l == 100 || l == 290 || multiple(1000) { return 1 }
        if multiple(500) { return 2 }
        if multiple(100) { return 3 }
        if multiple(50) { return 4 }
        if multiple(10) { return 5 }
        return 6
    }
}

// MARK: - Selection

enum SpectrumSelection: Equatable {
    case band(SolarSpectrum.Band)
    case vitaminD
    case axis
    case peak
    case average

    var title: String {
        switch self {
        case .average: return "Today's peak average"
        case .peak: return "Today's peak"
        case .band(let band): return band.title
        case .vitaminD: return "The vitamin D window"
        case .axis: return "Watts per square metre"
        }
    }

    var subtitle: String {
        switch self {
        case .average: return "The gold line"
        case .peak: return "The sun at its highest, on a clear day"
        case .band(let band): return band.rangeText
        case .vitaminD: return "About 295–315 nm"
        case .axis: return "How much sunlight energy arrives"
        }
    }

    func about(in axis: ChartAxis) -> String {
        switch self {
        case .average:
            if axis.isCloseUp {
                return "The average height of today's peak outline from 290 to 340 nm. Most of it is UVA; UVB is the part left of 315."
            }
            if !axis.isWide {
                return "The average height of today's peak outline from 290 to 1,400 nm, which is the peak sunlight in that range in W/m². Full screen adds the far infrared."
            }
            return "The average height of today's peak outline. That average is the day's peak sunlight in W/m²."
        case .peak:
            return "The outline is the light today could bring: the sun at its highest, with a clear sky and the forecast's clear-sky UV. The coloured curve is what's reaching you now, on the same scale, so you can see how much of the day's potential you're getting. Low sun and cloud pull it down, UVB most of all."
        case .band(let band): return band.about
        case .vitaminD:
            return "Where your skin turns 7-dehydrocholesterol into vitamin D, most strongly around 295–300 nm. It's a tiny sliver of the sun's energy, but it's the part SUNniDAY counts."
        case .axis:
            return "Energy per slice of the chart, with the gold line at today's peak averaged across it. Heights are squashed so faint UV still shows, so the grey lines aren't evenly spaced, and the scale stays fixed to today's peak all day."
        }
    }
}

// MARK: - Text

enum SpectrumText {
    static func mean(_ c: [Double]) -> Double { c.isEmpty ? 0 : c.reduce(0, +) / Double(c.count) }

    static func headline(axis: ChartAxis, snap: SolarSpectrum.Snapshot, peakSnap: SolarSpectrum.Snapshot,
                         liveMean: Double, peakMean: Double) -> String {
        if axis.isCloseUp {
            let uvb = SolarSpectrum.Band.uvb.rawValue
            let uvbNow = snap.bandWatts[uvb], uvbPeak = max(peakSnap.bandWatts[uvb], uvbNow)
            let peakText = peakSnap.sunUp ? "\(watts(uvbPeak)) at today's peak" : nil
            guard snap.sunUp else { return peakText.map { "The sun is down · UVB \($0)" } ?? "The sun is down" }
            return "UVB about \(watts(uvbNow)) W/m² now" + (peakText.map { " · \($0)" } ?? "")
        }
        let peakText = peakMean > 0 ? "\(roundedWatts(max(peakMean, liveMean))) W/m² at today's peak" : nil
        guard snap.sunUp else { return peakText.map { "The sun is down · \($0)" } ?? "The sun is down" }
        guard let peakText else { return "About \(roundedWatts(liveMean)) W/m² of sunlight" }
        return "About \(roundedWatts(liveMean)) W/m² now · \(peakText)"
    }

    static func nowLine(_ selection: SpectrumSelection, axis: ChartAxis, snap: SolarSpectrum.Snapshot,
                        liveMean: Double, peakMean: Double) -> String {
        guard snap.sunUp else { return "Right now: the sun is down." }
        let range = axis.isWide ? "" : " across \(axis.rangeText)"
        switch selection {
        case .average:
            let best = max(peakMean, liveMean)
            guard best > 0 else { return "Right now: about \(watts(liveMean)) W/m²\(range)." }
            return "Right now: about \(watts(liveMean)) W/m²\(range), \(Int((liveMean / best * 100).rounded()))% of today's peak."
        case .peak, .axis:
            return "Right now: about \(watts(liveMean)) W/m²\(range)."
        case .band(let band):
            let w = snap.bandWatts[band.rawValue]
            return "Right now: about \(watts(w)) W/m², \(percent(w / snap.total * 100)) of the sunlight reaching you."
        case .vitaminD:
            return "Right now: about \(watts(snap.vitaminDWatts)) W/m²."
        }
    }

    static func accessibilitySummary(axis: ChartAxis, snap: SolarSpectrum.Snapshot) -> String {
        guard snap.sunUp else { return "The sun is down" }
        return axis.bands.map {
            "\($0.title) \(percent(snap.bandWatts[$0.rawValue] / snap.total * 100))"
        }.joined(separator: ", ")
    }

    static func roundedWatts(_ w: Double) -> String { (Int((w / 10).rounded()) * 10).formatted() }

    static func watts(_ w: Double) -> String {
        if w >= 100 { return roundedWatts(w) }
        if w < 1 { return String(format: "%.2f", w) }
        if w < 10 { return String(format: "%.1f", w) }
        return Int(w.rounded()).formatted()
    }

    static func percent(_ p: Double) -> String {
        if p < 1 { return String(format: "%.2f%%", p) }
        if p < 10 { return String(format: "%.1f%%", p) }
        return "\(Int(p.rounded()))%"
    }

    static func axisValue(_ v: Double) -> String {
        if v >= 100 { return roundedWatts(v) }
        if v >= 10 { return Int(v.rounded()).formatted() }
        if v >= 1 { return String(format: "%g", (v * 10).rounded() / 10) }
        return String(format: "%g", (v * 100).rounded() / 100)
    }
}

// MARK: - Curves

/// Remembers the last few curves, so redraws during a pinch or a session's
/// once-a-second refresh don't recompute thousands of wavelengths.
final class CurveCache {
    private struct Key: Hashable {
        let axis: ChartAxis
        let samples: Int
        let sky: SolarSpectrum.Sky?
    }
    private var store: [Key: [Double]] = [:]

    func curve(_ axis: ChartAxis, samples: Int, sky: SolarSpectrum.Sky?) -> [Double] {
        let key = Key(axis: axis, samples: samples, sky: sky)
        if let hit = store[key] { return hit }
        if store.count > 16 { store.removeAll() }
        let curve = SolarSpectrum.curve(samples: samples, sky: sky,
                                        wavelength: axis.wavelength(at:), stretch: axis.stretch(at:))
        store[key] = curve
        return curve
    }
}

// MARK: - Motion

/// Frame-to-frame state: eased curves, sparkles and where things were last
/// drawn. A plain class so a Canvas can update it while drawing without
/// invalidating the view.
final class SpectrumMotion {
    struct Sparkle {
        var x: CGFloat, y: CGFloat, speed: CGFloat, size: CGFloat
        var age: Double, life: Double
    }

    /// One chart's eased curve, today's peak outline and fixed scale.
    struct Track {
        var curve: [Double] = []
        var outline: [Double] = []
        var scale: Double = 1
        var frameSeconds: Double = 0
        private var lastDate: Date?

        mutating func advance(curve target: [Double], outline peak: [Double], now: Date, reduceMotion: Bool) {
            if let lastDate, lastDate == now { frameSeconds = 0; return }
            let dt = lastDate.map { min(0.1, max(0, now.timeIntervalSince($0))) } ?? 0
            lastDate = now
            frameSeconds = dt
            // Fixed to today's peak; the live curve only tops it on a day the
            // forecast UV beats its own clear-sky figure.
            let targetScale = max(peak.max() ?? 0, target.max() ?? 0)
            guard !reduceMotion, dt > 0, curve.count == target.count, outline.count == peak.count else {
                curve = target; outline = peak
                if targetScale > 0 { scale = targetScale }
                return
            }
            // About 7% a frame at 60 fps, whatever the actual frame rate.
            let k = 1 - exp(-dt * 4.2)
            for i in curve.indices { curve[i] += (target[i] - curve[i]) * k }
            for i in outline.indices { outline[i] += (peak[i] - outline[i]) * k }
            if targetScale > 0 { scale += (targetScale - scale) * k }
        }
    }

    struct Key: Hashable {
        let axis: ChartAxis
        let samples: Int
    }

    private var tracks: [Key: Track] = [:]
    var sparkles: [Sparkle] = []
    var lastSize: CGSize = .zero
    /// Where the gold value was last drawn, so it can be tapped.
    var goldLabel: CGRect?

    func advance(_ key: Key, curve: [Double], outline: [Double], now: Date, reduceMotion: Bool) -> Track {
        var track = tracks[key] ?? Track()
        track.advance(curve: curve, outline: outline, now: now, reduceMotion: reduceMotion)
        tracks[key] = track
        return track
    }
}

// MARK: - Layout

/// Where everything sits, shared by drawing and tap handling. `window` is
/// the visible slice of the axis (0...1), which full screen zooms.
struct ChartLayout {
    let size: CGSize
    let axis: ChartAxis
    var window: ClosedRange<Double> = 0...1
    var left: CGFloat = 36
    var right: CGFloat = 16
    var top: CGFloat = 30
    var bottomSpace: CGFloat = 46

    static let labelFont = UIFont.systemFont(ofSize: 11)
    static let pillFont = UIFont.systemFont(ofSize: 11, weight: .semibold)

    var plotWidth: CGFloat { max(1, size.width - left - right) }
    var base: CGFloat { size.height - bottomSpace }
    var plotRight: CGFloat { size.width - right }
    var plotRect: CGRect { CGRect(x: left, y: top - 6, width: plotWidth, height: base - top + 6) }
    var windowWidth: Double { max(1e-6, window.upperBound - window.lowerBound) }

    func x(_ position: Double) -> CGFloat {
        left + CGFloat((position - window.lowerBound) / windowWidth) * plotWidth
    }

    func isVisible(_ position: Double) -> Bool {
        position >= window.lowerBound - 1e-9 && position <= window.upperBound + 1e-9
    }

    static func width(_ s: String, _ font: UIFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    func visibleSpan(_ band: SolarSpectrum.Band) -> ClosedRange<Double>? {
        guard let s = axis.span(band) else { return nil }
        let a = max(s.lowerBound, window.lowerBound), b = min(s.upperBound, window.upperBound)
        return b > a ? a...b : nil
    }

    func bandRect(_ band: SolarSpectrum.Band) -> CGRect? {
        guard let s = visibleSpan(band) else { return nil }
        let x0 = x(s.lowerBound), x1 = x(s.upperBound)
        return CGRect(x: x0, y: top, width: x1 - x0, height: base - top)
    }

    var peakLegend: CGRect {
        let w = 18 + 5 + Self.width("today's peak", Self.labelFont)
        return CGRect(x: plotRight - w, y: top - 26, width: w, height: 17)
    }

    /// Hidden when 295 nm is out of view or the tag would run into the legend.
    var vitaminDTag: CGRect? {
        let p = axis.position(of: 295)
        guard isVisible(p) else { return nil }
        let w = Self.width("vitamin D", Self.labelFont) + 12
        let rect = CGRect(x: x(p) + 1, y: top - 26, width: w, height: 17)
        return rect.maxX > peakLegend.minX - 6 ? nil : rect
    }

    var axisLabel: CGRect {
        let w = Self.width("W/m²", Self.labelFont)
        return CGRect(x: left - 5 - w, y: top - 23, width: w, height: 14)
    }

    /// Band names, each centred under the visible part of its band. Names
    /// are never dropped: if two would touch, they nudge apart just enough.
    var nameFrames: [(band: SolarSpectrum.Band, frame: CGRect)] {
        let pad: CGFloat = 3
        let shown = axis.bands.compactMap { band in visibleSpan(band).map { (band, $0) } }
        guard !shown.isEmpty else { return [] }
        var items: [(x0: CGFloat, w: CGFloat)] = shown.map { band, span in
            let pill = band == .uvb
            let w = Self.width(band.label, pill ? Self.pillFont : Self.labelFont) + (pill ? 10 : 0)
            let centre = x((span.lowerBound + span.upperBound) / 2)
            return (centre - w / 2, w)
        }
        for _ in 0..<30 {
            var moved = false
            for i in 0..<(items.count - 1) {
                let overlap = items[i].x0 + items[i].w + pad - items[i + 1].x0
                if overlap > 0 { items[i].x0 -= overlap / 2; items[i + 1].x0 += overlap / 2; moved = true }
            }
            // Clear of the "nm" unit, which sits left of the axis on this row.
            if items[0].x0 < left - 10 { items[0].x0 = left - 10; moved = true }
            let last = items.count - 1
            if items[last].x0 + items[last].w > size.width - 2 { items[last].x0 = size.width - 2 - items[last].w; moved = true }
            if !moved { break }
        }
        return zip(shown, items).map { ($0.0, CGRect(x: $1.x0, y: base + 22, width: $1.w, height: 18)) }
    }

    /// Wavelength labels centred under their ticks; the least useful give way.
    var tickLabels: [(text: String, x: CGFloat, frame: CGRect)] {
        var used: [ClosedRange<CGFloat>] = []
        var out: [(String, CGFloat, CGRect)] = []
        for l in axis.ticks(in: window) {
            let p = axis.position(of: l)
            guard isVisible(p) else { continue }
            let text = Int(l.rounded()).formatted()
            let w = Self.width(text, Self.labelFont)
            let tx = x(p), x0 = tx - w / 2
            let span = (x0 - 9)...(x0 + w + 9)
            if used.contains(where: { $0.overlaps(span) }) { continue }
            used.append(x0...(x0 + w))
            out.append((text, tx, CGRect(x: x0, y: base + 7, width: w, height: 13)))
        }
        return out
    }

    func hit(_ p: CGPoint) -> SpectrumSelection? {
        let slop: CGFloat = 6
        if let tag = vitaminDTag, tag.insetBy(dx: -slop, dy: -slop).contains(p) { return .vitaminD }
        if axisLabel.insetBy(dx: -slop, dy: -slop).contains(p) { return .axis }
        if peakLegend.insetBy(dx: -slop, dy: -slop).contains(p) { return .peak }
        for item in nameFrames where item.frame.insetBy(dx: -slop, dy: -slop).contains(p) {
            return .band(item.band)
        }
        for band in axis.bands where bandRect(band)?.contains(p) == true { return .band(band) }
        return nil
    }
}

// MARK: - Drawing

struct SpectrumRenderer {
    let motion: SpectrumMotion
    let track: SpectrumMotion.Track
    let layout: ChartLayout
    let selection: SpectrumSelection?
    let sunUp: Bool
    let time: Double
    let reduceMotion: Bool
    var sparksPerSecond: Double = 0
    var stream: SparkStream? = nil

    static let uvbColor = Color(red: 240 / 255, green: 100 / 255, blue: 1)
    static let gold = Color(red: 1, green: 0.83, blue: 0.32)
    private static let selectedText = Color(red: 155 / 255, green: 47 / 255, blue: 181 / 255)

    private func gradient(opacity: Double) -> Gradient {
        Gradient(stops: (0...80).map { i in
            let x = Double(i) / 80
            return .init(color: Self.color(layout.axis.wavelength(at: x)).opacity(opacity), location: x)
        })
    }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        motion.lastSize = size
        let axis = layout.axis
        let base = layout.base, top = layout.top, height = base - top
        let scale = max(track.scale, 1e-6)
        let white = Color.white
        func y(_ v: Double) -> CGFloat { base - height * CGFloat((max(0, v) / scale).squareRoot()) }
        // The gradient spans the whole axis, even when only part is in view.
        let spanStart = CGPoint(x: layout.x(0), y: 0), spanEnd = CGPoint(x: layout.x(1), y: 0)

        var plot = context
        plot.clip(to: Path(layout.plotRect))

        // Selected band
        if case .band(let band) = selection, let r = layout.bandRect(band) {
            plot.fill(Path(CGRect(x: r.minX, y: top - 4, width: r.width, height: base - top + 4)),
                      with: .color(.white.opacity(0.1)))
        }

        // Today's peak spread evenly: the height at which a flat curve would
        // deliver the same total, so its value is the peak in W/m².
        let peakAverage = SpectrumText.mean(track.outline)
        let goldY: CGFloat? = peakAverage > 0 ? y(peakAverage) : nil

        // Scale lines, dropping any that would crowd the gold line's label
        if sunUp || goldY != nil {
            for v in [Self.nice(scale * 0.85), Self.nice(scale * 0.2)] {
                let ly = y(v)
                if let goldY, abs(ly - goldY) < 16 { continue }
                var line = Path(); line.move(to: CGPoint(x: layout.left, y: ly)); line.addLine(to: CGPoint(x: layout.plotRight, y: ly))
                context.stroke(line, with: .color(white.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                context.draw(Text(SpectrumText.axisValue(v)).font(.system(size: 11)).foregroundColor(white.opacity(0.78)),
                             at: CGPoint(x: layout.left - 5, y: ly), anchor: .trailing)
            }
        }
        let axisOn = selection == .axis
        context.draw(Text("W/m²").font(.system(size: 11)).foregroundColor(axisOn ? white : white.opacity(0.78)),
                     at: CGPoint(x: layout.axisLabel.maxX, y: layout.axisLabel.midY), anchor: .trailing)
        if axisOn {
            context.fill(Path(CGRect(x: layout.axisLabel.minX, y: layout.axisLabel.maxY + 1, width: layout.axisLabel.width, height: 1)),
                         with: .color(white))
        }

        // The curve, only the part in view, thinned to what the screen can show
        let curve = track.curve
        let n = curve.count
        guard n > 1 else { return }
        let outline = track.outline.count == n ? track.outline : []
        let w = layout.window
        let i0 = max(0, Int((w.lowerBound * Double(n)).rounded(.down)) - 1)
        let i1 = min(n - 1, Int((w.upperBound * Double(n)).rounded(.up)))
        guard i1 > i0 else { return }
        let step = max(1, (i1 - i0) / 700)
        var indices = Array(stride(from: i0, through: i1, by: step))
        if indices.last != i1 { indices.append(i1) }

        func pos(_ i: Int) -> Double { (Double(i) + 0.5) / Double(n) }
        func px(_ i: Int) -> CGFloat { layout.x(pos(i)) }
        func oy(_ i: Int) -> CGFloat { y(max(outline[i], curve[i])) }
        func py(_ i: Int) -> CGFloat {
            let v = curve[i]
            guard !reduceMotion else { return y(v) }
            let p = pos(i)
            let ripple = sin(time * 1.3 + p * 16.8) + 0.6 * sin(time * 0.55 + p * 40.8)
            let rippled = y(v) - height * 0.035 * CGFloat((max(0, v) / scale).squareRoot() * ripple)
            // The shimmer stays under the day's outline.
            return outline.isEmpty ? rippled : max(rippled, oy(i))
        }

        var area = Path(); area.move(to: CGPoint(x: px(indices[0]), y: base))
        var edge = Path()
        for (k, i) in indices.enumerated() {
            let p = CGPoint(x: px(i), y: py(i))
            area.addLine(to: p)
            if k == 0 { edge.move(to: p) } else { edge.addLine(to: p) }
        }
        area.addLine(to: CGPoint(x: px(indices[indices.count - 1]), y: base)); area.closeSubpath()
        plot.fill(area, with: .linearGradient(gradient(opacity: 0.75), startPoint: spanStart, endPoint: spanEnd))
        plot.stroke(edge, with: .color(white.opacity(0.35)), lineWidth: 1)

        // Today's peak as an outline, coloured along the spectrum.
        if !outline.isEmpty, outline.contains(where: { $0 > 0 }) {
            var peakLine = Path()
            for (k, i) in indices.enumerated() {
                let p = CGPoint(x: px(i), y: oy(i))
                if k == 0 { peakLine.move(to: p) } else { peakLine.addLine(to: p) }
            }
            let line = gradient(opacity: 1)
            plot.stroke(peakLine, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            plot.stroke(peakLine, with: .linearGradient(line, startPoint: spanStart, endPoint: spanEnd),
                        style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))

            let legend = layout.peakLegend
            let legendOn = selection == .peak
            var sample = Path()
            sample.move(to: CGPoint(x: legend.minX, y: legend.midY)); sample.addLine(to: CGPoint(x: legend.minX + 18, y: legend.midY))
            context.stroke(sample, with: .linearGradient(line, startPoint: CGPoint(x: legend.minX, y: 0),
                                                         endPoint: CGPoint(x: legend.minX + 18, y: 0)),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            context.draw(Text("today's peak").font(.system(size: 11)).foregroundColor(legendOn ? white : white.opacity(0.78)),
                         at: CGPoint(x: legend.maxX, y: legend.midY), anchor: .trailing)
            if legendOn {
                let lw = ChartLayout.width("today's peak", ChartLayout.labelFont)
                context.fill(Path(CGRect(x: legend.maxX - lw, y: legend.maxY, width: lw, height: 1)), with: .color(white))
            }
        }

        // The gold average line goes over the light so it reads everywhere.
        motion.goldLabel = nil
        if let goldY {
            let goldOn = selection == .average
            let goldText = SpectrumText.axisValue(peakAverage)
            let goldWidth = ChartLayout.width(goldText, UIFont.systemFont(ofSize: 11, weight: .semibold))
            let label = CGRect(x: layout.left - 5 - goldWidth, y: goldY - 7, width: goldWidth, height: 14)
            motion.goldLabel = label
            if goldOn {
                context.fill(Path(CGRect(x: label.minX, y: label.maxY + 1, width: label.width, height: 1)), with: .color(Self.gold))
            }
            var gold = Path(); gold.move(to: CGPoint(x: layout.left, y: goldY)); gold.addLine(to: CGPoint(x: layout.plotRight, y: goldY))
            context.stroke(gold, with: .color(.black.opacity(0.12)), style: StrokeStyle(lineWidth: 2.4, dash: [5, 4]))
            context.stroke(gold, with: .color(Self.gold), style: StrokeStyle(lineWidth: goldOn ? 1.8 : 1.2, dash: [5, 4]))
            context.draw(Text(goldText).font(.system(size: 11, weight: .semibold)).foregroundColor(Self.gold),
                         at: CGPoint(x: layout.left - 5, y: goldY), anchor: .trailing)
        }

        // UVB, the special one
        let uvbStart = max(i0, Int((axis.position(of: max(290, axis.range.lowerBound)) * Double(n)).rounded(.down)))
        let uvbEnd = min(n - 1, Int((axis.position(of: 315) * Double(n)).rounded()))
        if uvbEnd >= uvbStart {
            let last = min(uvbEnd, i1)
            var uvbIndices = Array(stride(from: uvbStart, through: last, by: step))
            if uvbIndices.last != last { uvbIndices.append(last) }
            var uvb = Path(); uvb.move(to: CGPoint(x: px(uvbIndices[0]), y: base))
            var uvbEdge = Path()
            for (k, i) in uvbIndices.enumerated() {
                let p = CGPoint(x: px(i), y: py(i))
                uvb.addLine(to: p)
                if k == 0 { uvbEdge.move(to: p) } else { uvbEdge.addLine(to: p) }
            }
            uvb.addLine(to: CGPoint(x: px(last), y: base)); uvb.closeSubpath()
            let pulse = reduceMotion ? 0.85 : 0.78 + 0.18 * sin(time * 2.2)
            plot.fill(uvb, with: .color(Self.uvbColor.opacity(pulse)))
            plot.stroke(uvbEdge, with: .color(white), lineWidth: 1.6)
        }

        // Band dividers and axes
        for l in axis.dividers {
            let p = axis.position(of: l)
            guard layout.isVisible(p) else { continue }
            let x = layout.x(p)
            var d = Path(); d.move(to: CGPoint(x: x, y: top)); d.addLine(to: CGPoint(x: x, y: base))
            context.stroke(d, with: .color(white.opacity(0.2)), lineWidth: 1)
        }
        var axes = Path()
        axes.move(to: CGPoint(x: layout.left, y: top - 4))
        axes.addLine(to: CGPoint(x: layout.left, y: base))
        axes.addLine(to: CGPoint(x: layout.plotRight, y: base))
        context.stroke(axes, with: .color(white.opacity(0.5)), lineWidth: 1)

        // Sparkles rise from where vitamin D is made, 297–313 nm, as fast as
        // it's being made. With a stream they fly off to the session total;
        // otherwise they rise here.
        if !reduceMotion {
            let dt = track.frameSeconds
            let spawnLo = min(n - 1, Int(axis.position(of: 297) * Double(n)))
            let spawnHi = min(n - 1, max(spawnLo, Int(axis.position(of: 313) * Double(n))))
            if sunUp, sparksPerSecond > 0, Double.random(in: 0..<1) < sparksPerSecond * dt {
                let i = Int.random(in: spawnLo...spawnHi)
                if curve[i] / scale > 0.0005, layout.isVisible(pos(i)) {
                    let p = CGPoint(x: px(i), y: py(i) - 2)
                    if let stream {
                        stream.pending.append(p)
                    } else {
                        motion.sparkles.append(.init(x: p.x, y: p.y, speed: .random(in: 0.35...0.75),
                                                     size: .random(in: 1.2...2.6), age: 0, life: .random(in: 1.4...2.4)))
                    }
                }
            }
            motion.sparkles = motion.sparkles.compactMap { s in
                var s = s
                s.age += dt; s.y -= s.speed * CGFloat(dt * 60)
                return s.age < s.life ? s : nil
            }
            for s in motion.sparkles {
                let a = sin(.pi * s.age / s.life)
                let r = s.size * CGFloat(0.7 + 0.5 * sin(time * 9 + Double(s.x)))
                var star = Path()
                star.move(to: CGPoint(x: s.x - r * 2, y: s.y)); star.addLine(to: CGPoint(x: s.x + r * 2, y: s.y))
                star.move(to: CGPoint(x: s.x, y: s.y - r * 2)); star.addLine(to: CGPoint(x: s.x, y: s.y + r * 2))
                context.stroke(star, with: .color(Color(red: 1, green: 0.92, blue: 1).opacity(a)), lineWidth: 1.1)
                context.fill(Path(ellipseIn: CGRect(x: s.x - r * 0.6, y: s.y - r * 0.6, width: r * 1.2, height: r * 1.2)),
                             with: .color(white.opacity(a)))
            }
        }

        // Vitamin D tag
        if let tag = layout.vitaminDTag {
            let tagOn = selection == .vitaminD
            context.fill(Path(roundedRect: tag, cornerRadius: 8.5),
                         with: .color(tagOn ? white.opacity(0.95) : Self.uvbColor.opacity(0.9)))
            context.draw(Text("vitamin D").font(.system(size: 11)).foregroundColor(tagOn ? Self.selectedText : white),
                         at: CGPoint(x: tag.midX, y: tag.midY), anchor: .center)
        }

        // Wavelength ticks and labels
        for label in layout.tickLabels {
            var t = Path(); t.move(to: CGPoint(x: label.x, y: base)); t.addLine(to: CGPoint(x: label.x, y: base + 4))
            context.stroke(t, with: .color(white.opacity(0.5)), lineWidth: 1)
            context.draw(Text(label.text).font(.system(size: 11)).foregroundColor(white.opacity(0.85)),
                         at: CGPoint(x: label.frame.midX, y: label.frame.midY), anchor: .center)
        }
        context.draw(Text("nm").font(.system(size: 11)).foregroundColor(white.opacity(0.65)),
                     at: CGPoint(x: layout.left - 12, y: base + 32), anchor: .trailing)

        // Band names
        for (band, frame) in layout.nameFrames {
            let on = selection == .band(band)
            if band == .uvb {
                context.fill(Path(roundedRect: CGRect(x: frame.minX, y: frame.minY + 1, width: frame.width, height: 17), cornerRadius: 8.5),
                             with: .color(on ? white.opacity(0.95) : Self.uvbColor.opacity(0.95)))
                context.draw(Text(band.label).font(.system(size: 11, weight: .semibold)).foregroundColor(on ? Self.selectedText : white),
                             at: CGPoint(x: frame.midX, y: frame.midY + 1), anchor: .center)
            } else {
                context.draw(Text(band.label).font(.system(size: 11)).foregroundColor(on ? white : white.opacity(0.8)),
                             at: CGPoint(x: frame.midX, y: frame.midY + 1), anchor: .center)
                if on {
                    context.fill(Path(CGRect(x: frame.minX, y: frame.maxY + 1, width: frame.width, height: 1)), with: .color(white))
                }
            }
        }
    }

    private static func nice(_ v: Double) -> Double {
        guard v > 0 else { return 1 }
        let p = pow(10, floor(log10(v))), f = v / p
        return (f >= 5 ? 5 : f >= 2.5 ? 2.5 : f >= 2 ? 2 : 1) * p
    }

    /// A display colour for a wavelength: magenta-violet UV, the rainbow,
    /// then deepening reds into the infrared.
    static func color(_ l: Double) -> Color {
        func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ f: Double) -> Color {
            let f = min(1, max(0, f))
            return Color(red: (a.0 + (b.0 - a.0) * f) / 255, green: (a.1 + (b.1 - a.1) * f) / 255,
                         blue: (a.2 + (b.2 - a.2) * f) / 255)
        }
        if l < 315 { return Color(red: 236 / 255, green: 110 / 255, blue: 1) }
        if l < 400 { return mix((214, 120, 255), (186, 46, 255), (l - 315) / 85) }
        if l <= 700 {
            var r = 0.0, g = 0.0, b = 0.0
            switch l {
            case ..<440: r = (440 - l) / 60; b = 1
            case ..<490: g = (l - 440) / 50; b = 1
            case ..<510: g = 1; b = (510 - l) / 20
            case ..<580: r = (l - 510) / 70; g = 1
            case ..<645: r = 1; g = (645 - l) / 65
            default: r = 1
            }
            return Color(red: 0.18 + 0.82 * r, green: 0.18 + 0.82 * g, blue: 0.18 + 0.82 * b)
        }
        if l < 1400 { return mix((255, 46, 46), (220, 70, 70), (l - 700) / 700) }
        return mix((220, 70, 70), (130, 45, 68), (l - 1400) / 2600)
    }
}

// MARK: - Controls and info

/// The info panel under (or beside) the chart: what's selected and what it
/// is right now, or a hint when nothing is.
struct SpectrumInfoPanel: View {
    let selection: SpectrumSelection?
    let axis: ChartAxis
    let snap: SolarSpectrum.Snapshot
    let liveMean: Double
    let peakMean: Double
    var hint = "Tap a band, tag or number to learn more"
    var background = Color.white.opacity(0.14)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selection {
                Text(selection.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(selection.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                Text(selection.about(in: axis))
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                Text(SpectrumText.nowLine(selection, axis: axis, snap: snap, liveMean: liveMean, peakMean: peakMean))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            } else {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(background)
        .cornerRadius(12)
    }
}

/// Picks the spectrum's x scale: stretched, linear or log.
struct AxisScaleMenu: View {
    @Binding var scale: ChartAxis.Scale
    var disabled = false

    var body: some View {
        Menu {
            Picker("Wavelength axis", selection: Binding(
                get: { scale },
                set: { next in
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.easeInOut(duration: 0.3)) { scale = next }
                })) {
                ForEach(ChartAxis.Scale.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "ruler")
                    .font(.system(size: 10, weight: .semibold))
                Text(scale.title)
                    .font(.system(size: 11, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundColor(.white.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
            .contentShape(Capsule())
        }
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel("Wavelength axis")
        .accessibilityValue(scale.title)
    }
}
