import Foundation

// The vitamin D model, shared by the iPhone app and the watch app so the two
// can never disagree about the maths. Everything here is pure: no state, no
// UI, no platform frameworks. The model itself is explained on the Learn
// screen (The Model tab) and in VitaminDCalculator.

enum ClothingLevel: Int, CaseIterable {
    case none = -1
    case minimal = 0
    case light = 1
    case moderate = 2
    case heavy = 3
    
    var description: String {
        switch self {
        case .none: return "Nude!"
        case .minimal: return "Minimal (swimwear)"
        case .light: return "Light (shorts, tee)"
        case .moderate: return "Moderate (pants, tee)"
        case .heavy: return "Heavy (pants, sleeves)"
        }
    }
    
    var shortDescription: String {
        switch self {
        case .none: return "Nude!"
        case .minimal: return "Minimal"
        case .light: return "Light"
        case .moderate: return "Moderate"
        case .heavy: return "Heavy"
        }
    }
    
    var exposureFactor: Double {
        switch self {
        case .none: return 1.0
        case .minimal: return 0.80
        case .light: return 0.50
        case .moderate: return 0.30
        case .heavy: return 0.10
        }
    }
}

enum SunscreenLevel: Int, CaseIterable {
    case none = 0
    case spf15 = 15
    case spf30 = 30
    case spf50 = 50
    case spf100 = 100
    
    var description: String {
        switch self {
        case .none: return "None"
        case .spf15: return "SPF 15"
        case .spf30: return "SPF 30"
        case .spf50: return "SPF 50"
        case .spf100: return "SPF 100+"
        }
    }
    
    var uvTransmissionFactor: Double {
        switch self {
        case .none: return 1.0      // 100% UV passes through
        case .spf15: return 0.07    // ~7% UV passes through (blocks 93%)
        case .spf30: return 0.03    // ~3% UV passes through (blocks 97%)
        case .spf50: return 0.02    // ~2% UV passes through (blocks 98%)
        case .spf100: return 0.01   // ~1% UV passes through (blocks 99%)
        }
    }

    /// How many times longer it takes to burn while wearing this, as people
    /// really put it on. The label SPF is tested at 2 mg/cm²; most people use
    /// about half that or less, and in vivo SPF falls roughly exponentially
    /// with the amount applied (Faurschou & Wulf, Br J Dermatol 2007), so half
    /// the layer gives about the square root of the label: SPF 30 acts like ~5.
    /// Deliberately on the cautious side for a burn warning. The vitamin D
    /// side keeps the lab figure, which is cautious in the other direction.
    var burnProtectionFactor: Double {
        self == .none ? 1.0 : Double(rawValue).squareRoot()
    }
}

enum SkinType: Int, CaseIterable {
    case type1 = 1
    case type2 = 2
    case type3 = 3
    case type4 = 4
    case type5 = 5
    case type6 = 6
    
    var description: String {
        switch self {
        case .type1: return "Very fair"
        case .type2: return "Fair"
        case .type3: return "Light"
        case .type4: return "Medium"
        case .type5: return "Dark"
        case .type6: return "Very dark"
        }
    }
    
    var vitaminDFactor: Double {
        switch self {
        case .type1: return 1.25   // Very fair produces more
        case .type2: return 1.1    // Fair produces more
        case .type3: return 1.0    // Light skin is reference
        case .type4: return 0.7    // Medium skin
        case .type5: return 0.4    // Dark skin
        case .type6: return 0.2    // Very dark skin
        }
    }
}

enum SunModel {
    // Saturating synthesis curve: D(m) = Dmax × (1 − e^(−k·m)).
    //   Dmax = 20,000 × 1.25 = 25,000 IU (whole-body asymptote)
    //   k    = 0.92
    static let dmaxIU = 25000.0
    static let saturationK = 0.92

    /// IU per microgram of vitamin D3.
    static let iuPerMicrogram = 40.0

    /// MED minutes at UV index 1 by Fitzpatrick type.
    static let medMinutesAtUV1: [Int: Double] = [
        1: 150.0, 2: 250.0, 3: 425.0, 4: 600.0, 5: 850.0, 6: 1100.0
    ]

    /// Whole-body vitamin D (IU) at a cumulative weighted MED fraction, before
    /// body-surface and physiological modifiers.
    static func synthesisedIU(atMEDFraction m: Double) -> Double {
        dmaxIU * (1 - exp(-saturationK * max(0, m)))
    }

    /// Slope of the curve: IU per additional MED fraction at dose m.
    static func marginalIUPerMED(atMEDFraction m: Double) -> Double {
        dmaxIU * saturationK * exp(-saturationK * max(0, m))
    }

    /// Synthesis earned moving along the day's curve from d0 to d1.
    static func incrementIU(from d0: Double, to d1: Double, modifiers: Double) -> Double {
        max(0, synthesisedIU(atMEDFraction: d1) - synthesisedIU(atMEDFraction: d0)) * modifiers
    }

    /// The most the rest of the day's curve can still yield from `base`.
    static func headroomIU(from base: Double, modifiers: Double) -> Double {
        dmaxIU * exp(-saturationK * max(0, base)) * modifiers
    }

    /// The dose that yields `iu` when added at `base`: the inverse of
    /// `incrementIU`. Capped just short of the ceiling, where it runs off to
    /// infinity.
    static func doseYielding(_ iu: Double, from base: Double, modifiers: Double) -> Double {
        let headroom = headroomIU(from: base, modifiers: modifiers)
        guard iu > 0, headroom > 0 else { return 0 }
        return -log(1 - min(iu / headroom, 0.999)) / saturationK
    }

    /// MED fraction accrued per minute at a UV index, for a skin type.
    static func medFractionPerMinute(uvIndex: Double, skinType: SkinType) -> Double {
        guard uvIndex > 0, let medAtUV1 = medMinutesAtUV1[skinType.rawValue], medAtUV1 > 0
        else { return 0 }
        return uvIndex / medAtUV1
    }

    /// Minutes to one MED (a just-pink burn) at a UV index, allowing for
    /// sunscreen as it's really worn.
    static func burnMinutes(uvIndex: Double, skinType: SkinType,
                            sunscreen: SunscreenLevel = .none) -> Double? {
        guard uvIndex > 0, let medAtUV1 = medMinutesAtUV1[skinType.rawValue] else { return nil }
        return medAtUV1 / uvIndex * sunscreen.burnProtectionFactor
    }

    /// How vitamin-D-effective an MED is at a solar elevation: full credit at
    /// 50° and above, falling away as the sun lowers.
    static func qualityFactor(forElevationDegrees elevation: Double) -> Double {
        guard elevation > 0 else { return 0.0 }
        let reference = sin(50.0 * .pi / 180.0)
        let ratio = sin(elevation * .pi / 180.0) / reference
        return min(1.0, pow(max(0.0, ratio), 1.5))
    }

    /// Solar elevation in degrees, with solar noon taken as the midpoint of
    /// sunrise and sunset (which handles daylight saving, position within the
    /// timezone, and the equation of time in one step). Nil without sun times.
    static func solarElevationDegrees(at date: Date, latitude: Double,
                                      sunrise: Date?, sunset: Date?) -> Double? {
        guard let sunrise, let sunset, sunset > sunrise else { return nil }
        let solarNoon = Date(timeIntervalSince1970:
            (sunrise.timeIntervalSince1970 + sunset.timeIntervalSince1970) / 2.0)
        let hoursFromNoon = date.timeIntervalSince(solarNoon) / 3600.0

        // Cooper's equation, accurate to about ±0.5°.
        let dayOfYear = Double(Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 172)
        let declination = 23.45 * sin(2.0 * .pi * (284.0 + dayOfYear) / 365.0)

        // Signed latitude: the absolute value would invert the southern seasons.
        let lat = latitude * .pi / 180.0
        let dec = declination * .pi / 180.0
        let hourAngle = 15.0 * hoursFromNoon * .pi / 180.0
        let sinElevation = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hourAngle)
        return asin(max(-1.0, min(1.0, sinElevation))) * 180.0 / .pi
    }

    /// Fallback quality before sun times are known: solar noon assumed at 12:00.
    static func legacyTimeOfDayQuality(at date: Date) -> Double {
        let calendar = Calendar.current
        let t = Double(calendar.component(.hour, from: date))
            + Double(calendar.component(.minute, from: date)) / 60.0
        return max(0.1, min(1.0, exp(-abs(t - 12.0) * 0.2)))
    }

    /// Full capacity to 20, then down 1.5% a year to a 25% floor at 70. No age
    /// known means no adjustment.
    static func ageFactor(age: Int?) -> Double {
        guard let age else { return 1.0 }
        return min(1.0, max(0.25, 1.0 - Double(age - 20) * 0.015))
    }
}
