import Foundation

/// A rough guide to the sunlight reaching you, wavelength by wavelength.
///
/// Not a measurement. A textbook solar spectrum (a 5778 K black body) is
/// filtered along the sun's path through ozone, air (Rayleigh scattering),
/// haze and water vapour, with a simple sky-light term and a cloud factor.
/// The path lengthens as the sun lowers, which is what strips the UVB at
/// dawn and deepens the water-vapour notches in the infrared.
///
/// The UVB end is then scaled so its sunburn-weighted strength matches the
/// forecast UV index the rest of the app uses, so the chart can never
/// disagree with the vitamin D figures.
enum SolarSpectrum {

    enum Band: Int, CaseIterable, Identifiable {
        case uvb, uva, visible, nearIR, farIR

        var id: Int { rawValue }
        var lower: Double { SolarSpectrum.edges[rawValue] }
        var upper: Double { SolarSpectrum.edges[rawValue + 1] }

        var label: String {
            switch self {
            case .uvb: return "UVB"
            case .uva: return "UVA"
            case .visible: return "Visible"
            case .nearIR: return "Near IR"
            case .farIR: return "Far IR"
            }
        }

        var title: String {
            switch self {
            case .uvb: return "UVB"
            case .uva: return "UVA"
            case .visible: return "Visible light"
            case .nearIR: return "Near infrared"
            case .farIR: return "Far infrared"
            }
        }

        var rangeText: String {
            switch self {
            case .uvb: return "290–315 nm"
            case .uva: return "315–400 nm"
            case .visible: return "400–700 nm"
            case .nearIR: return "700–1,400 nm"
            case .farIR: return "1,400–4,000 nm"
            }
        }

        var about: String {
            switch self {
            case .uvb:
                return "The only sunlight that makes vitamin D, and the main cause of sunburn. Ozone filters most of it out, and when the sun is low it all but disappears, which is why the middle of the day matters for vitamin D."
            case .uva:
                return "Most of the UV that reaches you. It goes deeper into skin, drives tanning and most skin ageing, and passes through cloud and window glass. It makes almost no vitamin D."
            case .visible:
                return "The light you see. Blue light around 480 nm is what sets your body clock, which is why daylight early in the day helps you sleep at night."
            case .nearIR:
                return "Invisible, felt as gentle warmth, and it reaches a few millimetres into skin. Red and near-infrared light are being studied for effects on mitochondria, the energy makers in your cells. Results so far are promising but mixed."
            case .farIR:
                return "The long tail of sunlight, felt as heat on your skin. Water vapour in the air soaks up much of it, which carves the notches in the curve. Scientists call this range short-wave infrared."
            }
        }
    }

    /// Band edges in nm.
    static let edges: [Double] = [290, 315, 400, 700, 1400, 4000]
    /// Share of chart width each band gets on the stretched axis. UV is given
    /// far more room than its share of wavelengths so it shows at all.
    static let stretchWeights: [Double] = [0.12, 0.15, 0.25, 0.21, 0.27]
    static let vitaminDWindow: ClosedRange<Double> = 295...315

    // MARK: Stretched axis

    /// Maps chart position to wavelength through a monotone cubic over the
    /// band edges up to `upper`, so the stretch changes smoothly across
    /// edges. A piecewise-linear map made the curve jump at every edge.
    final class StretchMap {
        let edges: [Double]
        let positions: [Double]
        private let tangents: [Double]

        static let card = StretchMap(upTo: 1400)
        static let wide = StretchMap(upTo: 4000)
        static func upTo(_ upper: Double) -> StretchMap { upper > 1400 ? wide : card }

        private init(upTo upper: Double) {
            let edges = SolarSpectrum.edges.filter { $0 <= upper }
            let weights = Array(SolarSpectrum.stretchWeights.prefix(edges.count - 1))
            let sum = weights.reduce(0, +)
            var positions = [0.0]
            for w in weights { positions.append(positions.last! + w / sum) }
            positions[positions.count - 1] = 1
            let n = edges.count - 1
            var d = [Double](), m = [Double](repeating: 0, count: n + 1)
            for k in 0..<n { d.append((edges[k + 1] - edges[k]) / (positions[k + 1] - positions[k])) }
            m[0] = d[0]; m[n] = d[n - 1]
            for k in 1..<n { m[k] = (d[k - 1] + d[k]) / 2 }
            for k in 0..<n {
                let a = m[k] / d[k], b = m[k + 1] / d[k], s = a * a + b * b
                if s > 9 { let q = 3 / s.squareRoot(); m[k] = q * a * d[k]; m[k + 1] = q * b * d[k] }
            }
            self.edges = edges; self.positions = positions; self.tangents = m
        }

        private func segment(_ x: Double) -> Int {
            for k in 0..<(edges.count - 1) where x <= positions[k + 1] { return k }
            return edges.count - 2
        }

        func wavelength(at x: Double) -> Double {
            let k = segment(x), h = positions[k + 1] - positions[k]
            let t = (x - positions[k]) / h, t2 = t * t, t3 = t2 * t
            return (2 * t3 - 3 * t2 + 1) * edges[k] + (t3 - 2 * t2 + t) * h * tangents[k]
                + (-2 * t3 + 3 * t2) * edges[k + 1] + (t3 - t2) * h * tangents[k + 1]
        }

        /// nm per unit of chart width at `x`.
        func stretch(at x: Double) -> Double {
            let k = segment(x), h = positions[k + 1] - positions[k]
            let t = (x - positions[k]) / h, t2 = t * t
            return ((6 * t2 - 6 * t) * edges[k] + (3 * t2 - 4 * t + 1) * h * tangents[k]
                + (-6 * t2 + 6 * t) * edges[k + 1] + (3 * t2 - 2 * t) * h * tangents[k + 1]) / h
        }

        func position(of wavelength: Double) -> Double {
            if let i = edges.firstIndex(of: wavelength) { return positions[i] }
            var lo = 0.0, hi = 1.0
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                if self.wavelength(at: mid) < wavelength { lo = mid } else { hi = mid }
            }
            return (lo + hi) / 2
        }
    }

    // MARK: Irradiance

    private static func bell(_ l: Double, _ centre: Double, _ width: Double) -> Double {
        let z = (l - centre) / width
        return exp(-z * z)
    }

    private static func planck(_ l: Double) -> Double {
        let u = l / 1000
        return 1 / (pow(u, 5) * (exp(14388 / (u * 5778)) - 1))
    }

    private static let planck500 = planck(500)

    private static func raw(_ l: Double, elevation: Double, cloud: Double) -> Double {
        guard elevation > 0 else { return 0 }
        let s = sin(elevation * .pi / 180)
        let airMass = min(1 / max(s, 0.05), 20)
        let ozone = 3 * exp((300 - l) / 9) + 0.03 * bell(l, 600, 80)
        let rayleigh = 0.0088 * pow(l / 1000, -4.05)
        let aerosol = 0.1 * pow(l / 500, -1.3)
        let water = 0.35 * bell(l, 940, 30) + 0.45 * bell(l, 1130, 35) + 2.5 * bell(l, 1400, 50)
            + 3 * bell(l, 1900, 60) + 5 * bell(l, 2750, 140) + 0.8 * bell(l, 3250, 120)
        let clouds = (1 - 0.75 * pow(cloud, 3.4)) * (l > 700 ? 1 - 0.12 * cloud : 1)
        let direct = exp(-(rayleigh + aerosol) * airMass)
        let sky = 0.5 * (1 - exp(-rayleigh * airMass)) + 0.25 * (1 - exp(-aerosol * airMass))
        return planck(l) / planck500 * s * exp(-(ozone + water) * airMass) * (direct + sky) * clouds
    }

    /// Scales the model so a clear sky with the sun overhead gives about
    /// 1,000 W/m², roughly what a pyranometer reads at sea level.
    private static let wattsScale: Double = {
        var total = 0.0
        var l = 290.0
        while l < 4000 { total += raw(l + 1, elevation: 90, cloud: 0) * 2; l += 2 }
        return 1000 / total
    }()

    /// CIE erythemal (sunburn) weighting, which the UV index is built on.
    private static func erythemalWeight(_ l: Double) -> Double {
        if l <= 298 { return 1 }
        if l <= 328 { return pow(10, 0.094 * (298 - l)) }
        if l <= 400 { return pow(10, 0.015 * (140 - l)) }
        return 0
    }

    /// W/m² per nm, with the UVB end scaled by `uvbScale`.
    static func irradiance(_ l: Double, elevation: Double, cloud: Double, uvbScale: Double) -> Double {
        let base = raw(l, elevation: elevation, cloud: cloud) * wattsScale
        guard l < 335 else { return base }
        if l <= 315 { return base * uvbScale }
        let f = (l - 315) / 20, smooth = f * f * (3 - 2 * f)
        return base * (uvbScale + (1 - uvbScale) * smooth)
    }

    /// How much to scale the model's UVB so its UV index matches the
    /// forecast. UVA's share of the index is left as modelled.
    private static func uvbScale(elevation: Double, cloud: Double, uvIndex: Double?) -> Double {
        guard let uvIndex else { return 1 }
        var fromUVB = 0.0, fromUVA = 0.0
        var l = 290.5
        while l < 400 {
            let e = raw(l, elevation: elevation, cloud: cloud) * wattsScale * erythemalWeight(l) * 40
            if l < 315 { fromUVB += e } else { fromUVA += e }
            l += 1
        }
        guard fromUVB > 1e-4 else { return uvIndex > 0 ? 1 : 0 }
        return min(6, max(0, (uvIndex - fromUVA) / fromUVB))
    }

    // MARK: Sky

    /// The conditions a spectrum is drawn for, settled once so every curve
    /// and total uses the same UVB scaling.
    struct Sky: Hashable {
        let elevation: Double
        let cloud: Double
        let uvbScale: Double

        func irradiance(_ l: Double) -> Double {
            max(0, SolarSpectrum.irradiance(l, elevation: elevation, cloud: cloud, uvbScale: uvbScale))
        }
    }

    /// Nil when the sun is down.
    static func sky(elevation: Double?, cloudPercent: Double, uvIndex: Double?) -> Sky? {
        guard let elevation, elevation > 0.5 else { return nil }
        let cloud = min(1, max(0, cloudPercent / 100))
        return Sky(elevation: elevation, cloud: cloud,
                   uvbScale: uvbScale(elevation: elevation, cloud: cloud, uvIndex: uvIndex))
    }

    /// Energy per unit of chart width (W/m² if the whole chart were at that
    /// height), sampled evenly across the chart. Its mean is the W/m² in the
    /// range the chart covers, whatever the axis.
    static func curve(samples n: Int, sky: Sky?, wavelength: (Double) -> Double,
                      stretch: (Double) -> Double) -> [Double] {
        guard let sky else { return Array(repeating: 0, count: n) }
        return (0..<n).map { i in
            let x = (Double(i) + 0.5) / Double(n)
            return sky.irradiance(wavelength(x)) * stretch(x)
        }
    }

    // MARK: Snapshot

    struct Snapshot: Equatable {
        var bandWatts: [Double]
        var vitaminDWatts: Double
        var total: Double
        var sunUp: Bool

        static let dark = Snapshot(bandWatts: Array(repeating: 0, count: Band.allCases.count),
                                   vitaminDWatts: 0, total: 0, sunUp: false)
    }

    static func snapshot(sky: Sky?) -> Snapshot {
        guard let sky else { return .dark }
        var bands = [Double](repeating: 0, count: Band.allCases.count)
        var vitaminD = 0.0
        var l = 290.0
        while l < 4000 {
            let step: Double = l < 400 ? 1 : (l < 1400 ? 2 : 5)
            let w = sky.irradiance(l + step / 2) * step
            let band = edges.lastIndex(where: { $0 <= l }).map { min($0, bands.count - 1) } ?? 0
            bands[band] += w
            if vitaminDWindow.contains(l + step / 2) { vitaminD += w }
            l += step
        }
        let total = bands.reduce(0, +)
        return Snapshot(bandWatts: bands, vitaminDWatts: vitaminD, total: total, sunUp: total > 0)
    }
}
