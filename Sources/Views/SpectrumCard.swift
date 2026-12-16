import SwiftUI
import UIKit

/// The light reaching you right now, from UVB to the infrared tail, shown
/// while a session runs. Tap a band, the vitamin D tag or the W/m² label to
/// read about it.
struct SpectrumCard: View {
    let elevation: Double?
    let cloudPercent: Double
    let uvIndex: Double
    /// The sun's highest point today and the clear-sky UV index there. The
    /// spectrum at that moment is drawn as an outline and fixes the scale,
    /// so the live curve shows how much of the day's potential is here now.
    var peakElevation: Double? = nil
    var peakUVIndex: Double = 0
    /// Session vitamin D rate in IU per hour; sets how many sparkles rise.
    var vitaminDRate: Double = 0
    /// When given, sparkles are handed off to fly to the session total
    /// instead of rising inside the card.
    var sparkStream: SparkStream? = nil

    @State private var selection: SpectrumSelection?
    @AppStorage("spectrumUVCloseUp") private var uvCloseUp = false
    @AppStorage("spectrumAxis") private var axis: SpectrumAxis = .stretched
    private var view: SpectrumView { uvCloseUp ? .ultraviolet : axis.view }
    @State private var motion = SpectrumMotion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Rounded so a session's once-a-second redraws don't recompute the
        // spectrum for a hundredth of a degree.
        let snap = SolarSpectrum.snapshot(elevation: elevation.map { ($0 * 10).rounded() / 10 },
                                          cloudPercent: cloudPercent.rounded(),
                                          uvIndex: (uvIndex * 10).rounded() / 10)
        let peak = SolarSpectrum.snapshot(elevation: peakElevation.map { ($0 * 10).rounded() / 10 },
                                          cloudPercent: 0,
                                          uvIndex: (peakUVIndex * 10).rounded() / 10)
        VStack(spacing: 6) {
            Text("LIGHT REACHING YOU")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white.opacity(0.6))
                .tracking(1.2)
            Text(headline(snap, peak, view))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.85))

            HStack(spacing: 8) {
                viewToggle
                axisChip
            }
            .padding(.top, 4)

            ZStack {
                chart(snap, peak, view)
                    .id(view)
                    .transition(.opacity)
            }
            .frame(height: 250)
            .anchorPreference(key: SparkAnchorsKey.self, value: .bounds) { SparkAnchors(source: $0) }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { drag in
                    let dx = drag.translation.width, dy = drag.translation.height
                    guard abs(dx) > 50, abs(dx) > abs(dy) * 1.5 else { return }
                    show(closeUp: dx < 0)
                }
            )
            .onTapGesture { location in
                let hit: SpectrumSelection? = motion.goldLabel?.insetBy(dx: -8, dy: -8).contains(location) == true
                    ? .average : SpectrumLayout(size: motion.lastSize, view: view).hit(location)
                guard let hit else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeInOut(duration: 0.2)) {
                    selection = selection == hit ? nil : hit
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Light reaching you")
            .accessibilityValue(accessibilitySummary(snap))
            .accessibilityActions {
                Button(uvCloseUp ? "Show the full spectrum" : "Show the UV close-up") {
                    show(closeUp: !uvCloseUp)
                }
                if !uvCloseUp {
                    Button("Use the \(axis.next.spoken) wavelength axis") { setAxis(axis.next) }
                }
                ForEach(view.bands) { band in
                    Button("About \(band.title)") { selection = .band(band) }
                }
                Button("About the vitamin D window") { selection = .vitaminD }
                Button("About today's peak") { selection = .peak }
                Button("About the gold line") { selection = .average }
            }

            infoPanel(snap, peak)
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.2))
        .cornerRadius(20)
    }

    private func chart(_ snap: SolarSpectrum.Snapshot, _ peak: SolarSpectrum.Snapshot, _ view: SpectrumView) -> some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                motion.advance(toward: snap, peak: peak, now: timeline.date, reduceMotion: reduceMotion)
                SpectrumRenderer(motion: motion, view: view, selection: selection, sunUp: snap.sunUp,
                                 time: timeline.date.timeIntervalSinceReferenceDate,
                                 reduceMotion: reduceMotion,
                                 sparksPerSecond: SparkStream.perSecond(iuPerHour: vitaminDRate),
                                 stream: sparkStream)
                    .draw(in: &context, size: size)
            }
        }
    }

    // MARK: View toggle

    private var viewToggle: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { closeUp in
                let on = uvCloseUp == closeUp
                let option: SpectrumView = closeUp ? .ultraviolet : .full
                Button { show(closeUp: closeUp) } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(on ? .white : .white.opacity(0.6))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(on ? 0.25 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.black.opacity(0.15)))
    }

    /// Cycles the full spectrum's wavelength axis: stretched, linear, log.
    /// The UV close-up is always even, so the chip rests there.
    private var axisChip: some View {
        Button { setAxis(axis.next) } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 9, weight: .bold))
                Text(axis.title)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(minWidth: 58)
            }
            .foregroundColor(.white.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
            .padding(2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(uvCloseUp)
        .opacity(uvCloseUp ? 0.35 : 1)
        .accessibilityLabel("Wavelength axis")
        .accessibilityValue(axis.spoken)
    }

    private func show(closeUp: Bool) {
        guard closeUp != uvCloseUp else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let next: SpectrumView = closeUp ? .ultraviolet : axis.view
        withAnimation(.easeInOut(duration: 0.3)) {
            uvCloseUp = closeUp
            if case .band(let band) = selection, !next.bands.contains(band) { selection = nil }
        }
    }

    private func setAxis(_ next: SpectrumAxis) {
        guard !uvCloseUp, next != axis else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeInOut(duration: 0.3)) { axis = next }
    }

    // MARK: Info panel

    @ViewBuilder
    private func infoPanel(_ snap: SolarSpectrum.Snapshot, _ peak: SolarSpectrum.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selection {
                Text(selection.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(selection.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                Text(selection.about(in: view))
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                Text(nowLine(selection, snap, peak))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.top, 2)
            } else {
                Text("Tap a band, a tag or W/m² to learn more")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.14))
        .cornerRadius(12)
    }

    private func headline(_ snap: SolarSpectrum.Snapshot, _ peak: SolarSpectrum.Snapshot, _ view: SpectrumView) -> String {
        if view == .ultraviolet {
            let uvbNow = snap.bandWatts[0], uvbPeak = max(peak.bandWatts[0], uvbNow)
            let peakText = peak.sunUp ? "\(Self.watts(uvbPeak)) at today's peak" : nil
            guard snap.sunUp else { return peakText.map { "The sun is down · UVB \($0)" } ?? "The sun is down" }
            return "UVB about \(Self.watts(uvbNow)) W/m² now" + (peakText.map { " · \($0)" } ?? "")
        }
        let peakText = peak.sunUp ? "\(Self.roundedWatts(max(peak.total, snap.total))) W/m² at today's peak" : nil
        guard snap.sunUp else { return peakText.map { "The sun is down · \($0)" } ?? "The sun is down" }
        guard let peakText else { return "About \(Self.roundedWatts(snap.total)) W/m² of sunlight" }
        return "About \(Self.roundedWatts(snap.total)) W/m² now · \(peakText)"
    }

    static func roundedWatts(_ w: Double) -> String { (Int((w / 10).rounded()) * 10).formatted() }

    private func nowLine(_ selection: SpectrumSelection, _ snap: SolarSpectrum.Snapshot,
                         _ peak: SolarSpectrum.Snapshot) -> String {
        guard snap.sunUp else { return "Right now: the sun is down." }
        switch selection {
        case .average:
            // Spread evenly, a curve's height is its total across the chart.
            func mean(_ c: [Double]) -> Double { c.isEmpty ? 0 : c.reduce(0, +) / Double(c.count) }
            let now = view != .ultraviolet ? snap.total : mean(snap.uvCurve)
            let best = max(view != .ultraviolet ? peak.total : mean(peak.uvCurve), now)
            let range = view != .ultraviolet ? "" : " across 290–340 nm"
            guard best > 0 else { return "Right now: about \(Self.watts(now)) W/m²\(range)." }
            return "Right now: about \(Self.watts(now)) W/m²\(range), \(Int((now / best * 100).rounded()))% of today's peak."
        case .peak:
            return "Right now: about \(Self.roundedWatts(snap.total)) W/m² in total."
        case .band(let band):
            let w = snap.bandWatts[band.rawValue]
            return "Right now: about \(Self.watts(w)) W/m², \(Self.percent(w / snap.total * 100)) of the sunlight reaching you."
        case .vitaminD:
            return "Right now: about \(Self.watts(snap.vitaminDWatts)) W/m²."
        case .axis:
            return "Right now: about \(Int((snap.total / 10).rounded()) * 10) W/m² in total."
        }
    }

    private func accessibilitySummary(_ snap: SolarSpectrum.Snapshot) -> String {
        guard snap.sunUp else { return "The sun is down" }
        return SolarSpectrum.Band.allCases.map {
            "\($0.title) \(Self.percent(snap.bandWatts[$0.rawValue] / snap.total * 100))"
        }.joined(separator: ", ")
    }

    static func watts(_ w: Double) -> String {
        if w < 1 { return String(format: "%.2f", w) }
        if w < 10 { return String(format: "%.1f", w) }
        return Int(w.rounded()).formatted()
    }

    static func percent(_ p: Double) -> String {
        if p < 1 { return String(format: "%.2f%%", p) }
        if p < 10 { return String(format: "%.1f%%", p) }
        return "\(Int(p.rounded()))%"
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

    func about(in view: SpectrumView) -> String {
        if self == .average, view == .ultraviolet {
            return "The average height of today's peak outline from 290 to 340 nm. Most of it is UVA; UVB is the part left of 315."
        }
        return about
    }

    var about: String {
        switch self {
        case .average:
            return "The average height of today's peak outline. That average is the day's peak sunlight in W/m²."
        case .peak:
            return "The outline is the light today could bring: the sun at its highest, with a clear sky and the forecast's clear-sky UV. The coloured curve is what's reaching you now, on the same scale, so you can see how much of the day's potential you're getting. Low sun and cloud pull it down, UVB most of all."
        case .band(let band): return band.about
        case .vitaminD:
            return "Where your skin turns 7-dehydrocholesterol into vitamin D, most strongly around 295–300 nm. It's a tiny sliver of the sun's energy, but it's the part SUNniDAY counts."
        case .axis:
            return "The gold dashed line is today's peak spread evenly. If the curve sat flat at that height it would deliver the same energy, so its number is the day's peak in W/m², about 1,000 for full midday sun. The curve itself runs higher in some colours and lower in others, which is why its top reads above the gold figure. Heights are squashed so faint UV still shows, so the grey lines aren't evenly spaced, and the scale stays fixed to today's peak all day."
        }
    }
}

// MARK: - Views

/// The two ways the chart can be drawn: the whole spectrum on a stretched
/// axis, or a linear close-up of UVB and the start of UVA.
/// How the full spectrum spreads its wavelengths across the chart.
enum SpectrumAxis: String, CaseIterable {
    case stretched, linear, log

    var view: SpectrumView {
        switch self {
        case .stretched: return .full
        case .linear: return .linear
        case .log: return .log
        }
    }

    var title: String {
        switch self {
        case .stretched: return "Stretched"
        case .linear: return "Linear"
        case .log: return "Log"
        }
    }

    var spoken: String { self == .log ? "logarithmic" : rawValue }

    var next: SpectrumAxis {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

enum SpectrumView: Hashable {
    case full, ultraviolet, linear, log

    var title: String { self == .ultraviolet ? "UV close-up" : "Full spectrum" }

    private static func even(_ l: Double, in r: ClosedRange<Double>) -> Double {
        (l - r.lowerBound) / (r.upperBound - r.lowerBound)
    }

    func position(of l: Double) -> Double {
        switch self {
        case .full:
            if let i = SolarSpectrum.edges.firstIndex(of: l) { return SolarSpectrum.positions[i] }
            return SolarSpectrum.Axis.position(of: l)
        case .ultraviolet: return Self.even(l, in: SolarSpectrum.ultravioletRange)
        case .linear: return Self.even(l, in: SolarSpectrum.fullRange)
        case .log:
            let r = SolarSpectrum.fullRange
            return Foundation.log(l / r.lowerBound) / Foundation.log(r.upperBound / r.lowerBound)
        }
    }

    func wavelength(at x: Double) -> Double {
        switch self {
        case .full: return SolarSpectrum.Axis.wavelength(at: x)
        case .ultraviolet, .linear:
            let r = self == .linear ? SolarSpectrum.fullRange : SolarSpectrum.ultravioletRange
            return r.lowerBound + x * (r.upperBound - r.lowerBound)
        case .log:
            let r = SolarSpectrum.fullRange
            return r.lowerBound * exp(x * Foundation.log(r.upperBound / r.lowerBound))
        }
    }

    var bands: [SolarSpectrum.Band] { self == .ultraviolet ? [.uvb, .uva] : SolarSpectrum.Band.allCases }

    /// Where a band sits across the chart, clipped to what this view shows.
    func span(_ band: SolarSpectrum.Band) -> ClosedRange<Double>? {
        switch self {
        case .full:
            return SolarSpectrum.positions[band.rawValue]...SolarSpectrum.positions[band.rawValue + 1]
        case .linear, .log:
            return position(of: band.lower)...position(of: band.upper)
        case .ultraviolet:
            let r = SolarSpectrum.ultravioletRange
            let lo = max(band.lower, r.lowerBound), hi = min(band.upper, r.upperBound)
            guard hi > lo else { return nil }
            return position(of: lo)...position(of: hi)
        }
    }

    /// Band edges inside the chart.
    var dividers: [Double] {
        switch self {
        case .full: return Array(SolarSpectrum.positions.dropFirst().dropLast())
        case .ultraviolet: return [position(of: 315)]
        case .linear, .log: return SolarSpectrum.edges.dropFirst().dropLast().map { position(of: $0) }
        }
    }

    /// Tick wavelengths, most important first so the rest give way.
    var ticks: [Double] {
        switch self {
        case .full: return [700, 1400, 400, 4000, 290, 315]
        case .ultraviolet: return [290, 300, 310, 320, 330, 340]
        case .linear: return [1000, 2000, 3000, 4000, 500, 1500, 2500, 3500, 290]
        case .log: return [1000, 400, 700, 2000, 4000, 300, 500, 3000, 1400]
        }
    }
}

// MARK: - Motion

/// Frame-to-frame state: the eased curve and the UVB sparkles. A plain class
/// so the Canvas can update it while drawing without invalidating the view.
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

        /// `k` nil snaps straight to the target.
        mutating func ease(curve target: [Double], outline peak: [Double], scale targetScale: Double, k: Double?) {
            guard let k, curve.count == target.count, outline.count == peak.count else {
                curve = target; outline = peak
                if targetScale > 0 { scale = targetScale }
                return
            }
            for i in curve.indices { curve[i] += (target[i] - curve[i]) * k }
            for i in outline.indices { outline[i] += (peak[i] - outline[i]) * k }
            if targetScale > 0 { scale += (targetScale - scale) * k }
        }
    }

    var full = Track()
    var ultraviolet = Track()
    var linear = Track()
    var log = Track()
    func track(_ view: SpectrumView) -> Track {
        switch view {
        case .full: return full
        case .ultraviolet: return ultraviolet
        case .linear: return linear
        case .log: return log
        }
    }
    var uvbShare: Double = 0
    var sparkles: [Sparkle] = []
    var lastSize: CGSize = .zero
    /// Where the gold value was last drawn, so it can be tapped.
    var goldLabel: CGRect?
    var frameSeconds: Double = 0
    private var lastDate: Date?

    func advance(toward snap: SolarSpectrum.Snapshot, peak: SolarSpectrum.Snapshot, now: Date, reduceMotion: Bool) {
        let dt = lastDate.map { min(0.1, max(0, now.timeIntervalSince($0))) } ?? 0
        lastDate = now
        frameSeconds = dt
        let share = snap.total > 0 ? snap.bandWatts[0] / snap.total * 100 : 0
        // Both charts are fixed to today's peak when it's known; the live
        // curve can only top it on a day the forecast UV beats its own
        // clear-sky figure. About 7% a frame at 60 fps, whatever the frame rate.
        let k: Double? = reduceMotion || dt == 0 ? nil : 1 - exp(-dt * 4.2)
        full.ease(curve: snap.curve, outline: peak.curve, scale: max(peak.peak, snap.peak), k: k)
        ultraviolet.ease(curve: snap.uvCurve, outline: peak.uvCurve, scale: max(peak.uvPeak, snap.uvPeak), k: k)
        linear.ease(curve: snap.linearCurve, outline: peak.linearCurve, scale: max(peak.linearPeak, snap.linearPeak), k: k)
        log.ease(curve: snap.logCurve, outline: peak.logCurve, scale: max(peak.logPeak, snap.logPeak), k: k)
        uvbShare = k.map { uvbShare + (share - uvbShare) * $0 } ?? share
    }
}

// MARK: - Layout

/// Where everything sits, shared by drawing and tap handling.
struct SpectrumLayout {
    let size: CGSize
    let view: SpectrumView
    let left: CGFloat = 36
    let right: CGFloat = 16
    let top: CGFloat = 30
    let bottomSpace: CGFloat = 46

    static let labelFont = UIFont.systemFont(ofSize: 11)
    static let pillFont = UIFont.systemFont(ofSize: 11, weight: .semibold)

    var plotWidth: CGFloat { max(1, size.width - left - right) }
    var base: CGFloat { size.height - bottomSpace }
    var plotRight: CGFloat { size.width - right }

    func x(_ position: Double) -> CGFloat { left + CGFloat(position) * plotWidth }

    static func width(_ s: String, _ font: UIFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    func bandRect(_ band: SolarSpectrum.Band) -> CGRect? {
        guard let span = view.span(band) else { return nil }
        let x0 = x(span.lowerBound), x1 = x(span.upperBound)
        return CGRect(x: x0, y: top, width: x1 - x0, height: base - top)
    }

    var vitaminDTag: CGRect {
        let w = Self.width("vitamin D", Self.labelFont) + 12
        return CGRect(x: x(view.position(of: 295)) + 1, y: top - 26, width: w, height: 17)
    }

    var peakLegend: CGRect {
        let w = 18 + 5 + Self.width("today's peak", Self.labelFont)
        return CGRect(x: plotRight - w, y: top - 26, width: w, height: 17)
    }

    var axisLabel: CGRect {
        let w = Self.width("W/m²", Self.labelFont)
        return CGRect(x: left - 5 - w, y: top - 23, width: w, height: 14)
    }

    /// Band names, each centred under its band. Names are never dropped: if
    /// two would touch, they nudge apart just enough.
    var nameFrames: [(band: SolarSpectrum.Band, frame: CGRect)] {
        let pad: CGFloat = 3
        let bands = view.bands
        var items: [(x0: CGFloat, w: CGFloat)] = bands.map { band in
            let pill = band == .uvb
            let w = Self.width(band.label, pill ? Self.pillFont : Self.labelFont) + (pill ? 10 : 0)
            let span = view.span(band) ?? 0...0
            let centre = x((span.lowerBound + span.upperBound) / 2)
            return (centre - w / 2, w)
        }
        for _ in 0..<30 {
            var moved = false
            for i in 0..<(items.count - 1) {
                let overlap = items[i].x0 + items[i].w + pad - items[i + 1].x0
                if overlap > 0 { items[i].x0 -= overlap / 2; items[i + 1].x0 += overlap / 2; moved = true }
            }
            if items[0].x0 < 2 { items[0].x0 = 2; moved = true }
            let last = items.count - 1
            if items[last].x0 + items[last].w > size.width - 2 { items[last].x0 = size.width - 2 - items[last].w; moved = true }
            if !moved { break }
        }
        return zip(bands, items).map { ($0, CGRect(x: $1.x0, y: base + 22, width: $1.w, height: 18)) }
    }

    /// Wavelength marks centred under their ticks. When space is tight the
    /// least useful give way first (`view.ticks` is in priority order).
    var tickLabels: [(text: String, frame: CGRect)] {
        var used: [ClosedRange<CGFloat>] = []
        var out: [(String, CGRect)] = []
        for l in view.ticks {
            let text = Int(l).formatted()
            let w = Self.width(text, Self.labelFont)
            let x0 = x(view.position(of: l)) - w / 2
            let span = (x0 - 4)...(x0 + w + 4)
            if used.contains(where: { $0.overlaps(span) }) { continue }
            used.append(x0...(x0 + w))
            out.append((text, CGRect(x: x0, y: base + 7, width: w, height: 13)))
        }
        return out
    }

    func hit(_ p: CGPoint) -> SpectrumSelection? {
        let slop: CGFloat = 6
        if vitaminDTag.insetBy(dx: -slop, dy: -slop).contains(p) { return .vitaminD }
        if axisLabel.insetBy(dx: -slop, dy: -slop).contains(p) { return .axis }
        if peakLegend.insetBy(dx: -slop, dy: -slop).contains(p) { return .peak }
        for item in nameFrames where item.frame.insetBy(dx: -slop, dy: -slop).contains(p) {
            return .band(item.band)
        }
        for band in view.bands where bandRect(band)?.contains(p) == true { return .band(band) }
        return nil
    }
}

// MARK: - Drawing

private struct SpectrumRenderer {
    let motion: SpectrumMotion
    let view: SpectrumView
    let selection: SpectrumSelection?
    let sunUp: Bool
    let time: Double
    let reduceMotion: Bool
    let sparksPerSecond: Double
    let stream: SparkStream?

    private static let uvbColor = Color(red: 240 / 255, green: 100 / 255, blue: 1)
    private static let gold = Color(red: 1, green: 0.83, blue: 0.32)
    private static let selectedText = Color(red: 155 / 255, green: 47 / 255, blue: 181 / 255)

    private static func gradient(_ view: SpectrumView, opacity: Double) -> Gradient {
        Gradient(stops: (0...80).map { i in
            let x = Double(i) / 80
            return .init(color: color(view.wavelength(at: x)).opacity(opacity), location: x)
        })
    }
    private static let fullLine = gradient(.full, opacity: 1)
    private static let fullFill = gradient(.full, opacity: 0.75)
    private static let uvLine = gradient(.ultraviolet, opacity: 1)
    private static let uvFill = gradient(.ultraviolet, opacity: 0.75)
    private static let linearLine = gradient(.linear, opacity: 1)
    private static let linearFill = gradient(.linear, opacity: 0.75)
    private static let logLine = gradient(.log, opacity: 1)
    private static let logFill = gradient(.log, opacity: 0.75)
    private var line: Gradient {
        switch view { case .full: Self.fullLine; case .ultraviolet: Self.uvLine; case .linear: Self.linearLine; case .log: Self.logLine }
    }
    private var fill: Gradient {
        switch view { case .full: Self.fullFill; case .ultraviolet: Self.uvFill; case .linear: Self.linearFill; case .log: Self.logFill }
    }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        motion.lastSize = size
        let layout = SpectrumLayout(size: size, view: view)
        let base = layout.base, top = layout.top, height = base - top
        let track = motion.track(view)
        let scale = max(track.scale, 1e-6)
        func y(_ v: Double) -> CGFloat { base - height * CGFloat((max(0, v) / scale).squareRoot()) }

        // Selected band
        if case .band(let band) = selection, let r = layout.bandRect(band) {
            context.fill(Path(CGRect(x: r.minX, y: top - 4, width: r.width, height: base - top + 4)),
                         with: .color(.white.opacity(0.1)))
        }

        // Today's peak spread evenly: the height at which a flat curve would
        // deliver the same total, so its value is the day's peak in W/m².
        let peakAverage = track.outline.isEmpty ? 0 : track.outline.reduce(0, +) / Double(track.outline.count)
        let goldY: CGFloat? = peakAverage > 0 ? y(peakAverage) : nil

        // Scale lines, dropping any that would crowd the gold line's label
        let white = Color.white
        if sunUp || goldY != nil {
            for v in [Self.nice(scale * 0.85), Self.nice(scale * 0.2)] {
                let ly = y(v)
                if let goldY, abs(ly - goldY) < 16 { continue }
                var line = Path(); line.move(to: CGPoint(x: layout.left, y: ly)); line.addLine(to: CGPoint(x: layout.plotRight, y: ly))
                context.stroke(line, with: .color(white.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                context.draw(Text(Self.axisValue(v)).font(.system(size: 11)).foregroundColor(white.opacity(0.78)),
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

        // The curve
        let curve = track.curve
        let n = curve.count
        guard n > 1 else { return }
        let outline = track.outline.count == n ? track.outline : []
        func px(_ i: Int) -> CGFloat { layout.left + (CGFloat(i) + 0.5) / CGFloat(n) * layout.plotWidth }
        // Today's peak, never below the live curve.
        func oy(_ i: Int) -> CGFloat { y(max(outline[i], curve[i])) }
        func py(_ i: Int) -> CGFloat {
            let v = curve[i]
            guard !reduceMotion else { return y(v) }
            let ripple = sin(time * 1.3 + Double(i) * 0.07) + 0.6 * sin(time * 0.55 + Double(i) * 0.17)
            let rippled = y(v) - height * 0.035 * CGFloat((max(0, v) / scale).squareRoot() * ripple)
            // The shimmer stays under the day's outline.
            return outline.isEmpty ? rippled : max(rippled, oy(i))
        }
        var area = Path(); area.move(to: CGPoint(x: layout.left, y: base))
        var edge = Path()
        for i in 0..<n {
            let p = CGPoint(x: px(i), y: py(i))
            area.addLine(to: p)
            if i == 0 { edge.move(to: p) } else { edge.addLine(to: p) }
        }
        area.addLine(to: CGPoint(x: layout.plotRight, y: base)); area.closeSubpath()
        context.fill(area, with: .linearGradient(fill, startPoint: CGPoint(x: layout.left, y: 0),
                                                 endPoint: CGPoint(x: layout.plotRight, y: 0)))
        context.stroke(edge, with: .color(white.opacity(0.35)), lineWidth: 1)

        // Today's peak as an outline, coloured along the spectrum.
        if !outline.isEmpty, outline.contains(where: { $0 > 0 }) {
            var peakLine = Path()
            for i in 0..<n {
                let p = CGPoint(x: px(i), y: oy(i))
                if i == 0 { peakLine.move(to: p) } else { peakLine.addLine(to: p) }
            }
            let shading = GraphicsContext.Shading.linearGradient(line, startPoint: CGPoint(x: layout.left, y: 0),
                                                                 endPoint: CGPoint(x: layout.plotRight, y: 0))
            let round = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
            context.stroke(peakLine, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            context.stroke(peakLine, with: shading, style: round)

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
                let w = SpectrumLayout.width("today's peak", SpectrumLayout.labelFont)
                context.fill(Path(CGRect(x: legend.maxX - w, y: legend.maxY, width: w, height: 1)), with: .color(white))
            }
        }

        // The gold average line goes over the light so it reads everywhere.
        motion.goldLabel = nil
        if let goldY {
            let goldOn = selection == .average
            let goldText = Self.axisValue(peakAverage)
            let goldWidth = SpectrumLayout.width(goldText, UIFont.systemFont(ofSize: 11, weight: .semibold))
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
        let uvbEnd = Int((view.position(of: 315) * Double(n)).rounded())
        var uvb = Path(); uvb.move(to: CGPoint(x: layout.left, y: base))
        var uvbEdge = Path()
        for i in 0...min(uvbEnd, n - 1) {
            let p = CGPoint(x: px(i), y: py(i))
            uvb.addLine(to: p)
            if i == 0 { uvbEdge.move(to: p) } else { uvbEdge.addLine(to: p) }
        }
        uvb.addLine(to: CGPoint(x: px(min(uvbEnd, n - 1)), y: base)); uvb.closeSubpath()
        let pulse = reduceMotion ? 0.85 : 0.78 + 0.18 * sin(time * 2.2)
        context.fill(uvb, with: .color(Self.uvbColor.opacity(pulse)))
        context.stroke(uvbEdge, with: .color(white), lineWidth: 1.6)

        // Band dividers and axes
        for position in view.dividers {
            let x = layout.x(position)
            var d = Path(); d.move(to: CGPoint(x: x, y: top)); d.addLine(to: CGPoint(x: x, y: base))
            context.stroke(d, with: .color(white.opacity(0.2)), lineWidth: 1)
        }
        var axes = Path()
        axes.move(to: CGPoint(x: layout.left, y: top - 4))
        axes.addLine(to: CGPoint(x: layout.left, y: base))
        axes.addLine(to: CGPoint(x: layout.plotRight, y: base))
        context.stroke(axes, with: .color(white.opacity(0.5)), lineWidth: 1)

        // Sparkles rise from the UVB as fast as vitamin D is being made. With
        // a stream they fly off to the session total; otherwise they rise here.
        if !reduceMotion {
            let dt = motion.frameSeconds
            // Born where vitamin D is made, 297–313 nm, however wide the
            // UVB is drawn: a thin sliver on the even axis, half the close-up.
            let spawnLo = min(n - 1, Int(view.position(of: 297) * Double(n)))
            let spawnHi = min(n - 1, max(spawnLo, Int(view.position(of: 313) * Double(n))))
            if sunUp, Double.random(in: 0..<1) < sparksPerSecond * dt {
                let i = Int.random(in: spawnLo...spawnHi)
                if curve[i] / scale > 0.0005 {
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
        let tag = layout.vitaminDTag
        let tagOn = selection == .vitaminD
        context.fill(Path(roundedRect: tag, cornerRadius: 8.5),
                     with: .color(tagOn ? white.opacity(0.95) : Self.uvbColor.opacity(0.9)))
        context.draw(Text("vitamin D").font(.system(size: 11)).foregroundColor(tagOn ? Self.selectedText : white),
                     at: CGPoint(x: tag.midX, y: tag.midY), anchor: .center)

        // Wavelength ticks and labels
        for l in view.ticks {
            let x = layout.x(view.position(of: l))
            var t = Path(); t.move(to: CGPoint(x: x, y: base)); t.addLine(to: CGPoint(x: x, y: base + 4))
            context.stroke(t, with: .color(white.opacity(0.5)), lineWidth: 1)
        }
        for label in layout.tickLabels {
            context.draw(Text(label.text).font(.system(size: 11)).foregroundColor(white.opacity(0.85)),
                         at: CGPoint(x: label.frame.midX, y: label.frame.midY), anchor: .center)
        }
        context.draw(Text("nm").font(.system(size: 11)).foregroundColor(white.opacity(0.65)),
                     at: CGPoint(x: layout.left - 12, y: base + 13), anchor: .trailing)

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

    private static func axisValue(_ v: Double) -> String {
        if v >= 100 { return (Int((v / 10).rounded()) * 10).formatted() }
        if v >= 10 { return Int(v.rounded()).formatted() }
        if v >= 1 { return String(format: "%g", (v * 10).rounded() / 10) }
        return String(format: "%g", (v * 100).rounded() / 100)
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
