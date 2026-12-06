import SwiftUI
import Charts

// Steps 4 and 5 of the Learn path: how SUNniDAY calculates, then everything
// that calculation can't know. The biology behind the curve is explained in
// the Journey and only referred to here.

// MARK: - Step 4: The Model

struct ModelTab: View {
    @EnvironmentObject var vitaminDCalculator: VitaminDCalculator
    @EnvironmentObject var uvService: UVService

    private var dmax: Double { vitaminDCalculator.modelConstants.dmax }
    private var k: Double { vitaminDCalculator.modelConstants.k }

    var body: some View {
        VStack(spacing: 16) {
            curveCard
            saturationCard
            dailyCeilingCard
            elevationCard
            todayCard
            cloudCard
            parametersCard
            calibrationCard
            loggedSessionsCard
            historyCard
        }
    }

    // MARK: The curve

    private var curveCard: some View {
        InfoCard(icon: "function", title: "The core equation") {
            VStack(alignment: .leading, spacing: 10) {
                GlossaryText("Everything starts from a dose, measured as a fraction of an [MED](glossary://med), the unit photobiology research uses. Vitamin D then follows a saturating curve rather than a straight line:")

                Formula("D(m) = D_max × (1 − e^(−k·m))", size: 15)

                VStack(alignment: .leading, spacing: 5) {
                    SpecRow(label: "D(m)", value: "IU",
                            note: "Whole-body vitamin D at dose m, before the adjustments below")
                    SpecRow(label: "D_max", value: "\(Int(dmax).formatted()) IU",
                            note: "The ceiling. However long you stay out, one day can't exceed it")
                    SpecRow(label: "m", value: "MED fraction",
                            note: "Today's dose so far, weighted for how much vitamin D that UV could make")
                    SpecRow(label: "k", value: String(format: "%.2f", k),
                            note: "How quickly you approach the ceiling")
                    SpecRow(label: "e", value: "2.718…",
                            note: "The base of natural logarithms, which makes the curve bend")
                }

                InfoText("Read plainly: start at zero, climb steeply, then flatten toward D_max. The bend is the skin's brake from the Journey (stop 5). UV index never appears as a multiplier of its own; it only sets how fast dose builds, so the only bend in the curve is the physiological one.\n\nEach slice of dose is weighted for the sun's angle and for sunscreen as it's added. The total is then scaled by how much skin is showing, by age if you've set it, and by a small adjustment for your recent sun.")
            }
        }
    }

    private var saturationData: [(m: Double, iu: Double)] {
        stride(from: 0.0, through: 3.0, by: 0.02).map {
            ($0, vitaminDCalculator.synthesisCurveIU(atDose: $0))
        }
    }

    private var saturationCard: some View {
        InfoCard(icon: "chart.line.uptrend.xyaxis", title: "The saturation curve") {
            VStack(alignment: .leading, spacing: 10) {
                InfoText("The equation drawn out: whole-body vitamin D against dose.")

                Chart {
                    ForEach(saturationData, id: \.m) { p in
                        LineMark(x: .value("MED", p.m), y: .value("IU", p.iu))
                            .foregroundStyle(.white)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }
                    RuleMark(y: .value("Asymptote", dmax))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .bottom, alignment: .trailing) {
                            Text(verbatim: "D_max")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.8))
                        }
                    PointMark(x: .value("MED", 1.0),
                              y: .value("IU", vitaminDCalculator.synthesisCurveIU(atDose: 1.0)))
                        .foregroundStyle(Color(hex: "f5c842"))
                        .symbolSize(70)
                }
                .chartXAxisLabel("MED fraction", alignment: .center)
                .chartYAxisLabel("IU (whole body)")
                .chartXAxis { whiteAxisMarks() }
                .chartYAxis { whiteAxisMarks() }
                .frame(height: 170)
                .chartLabelsLegible()

                InfoText("The gold point is 1 MED. Doubling the dose from there adds far less than the first MED did.")
            }
        }
    }

    // MARK: One ceiling per day

    private var dailyCeilingCard: some View {
        let oneLong = vitaminDCalculator.synthesisCurveIU(atDose: 3.0)
        let threeFresh = 3 * vitaminDCalculator.synthesisCurveIU(atDose: 1.0)
        return InfoCard(icon: "calendar", title: "One ceiling per day") {
            InfoText("The plateau belongs to the day, not the session. The brake is a property of your skin, and it doesn't reset because you came inside for lunch, so every session in a day shares one curve. A second session starts where the first left off and earns the flatter part.\n\nSo splitting your sun into chunks can't beat the ceiling. Three separate 1 MED sessions make about \(Int(oneLong.rounded(toNearest: 100)).formatted()) IU, the same as one 3 MED stretch, not the \(Int(threeFresh.rounded(toNearest: 100)).formatted()) IU they'd make if each started fresh.\n\nThe day's dose resets at local midnight. That's a simplification. Real recovery is gradual: previtamin D3 keeps converting for a day or more, the overflow drifts back, and fresh 7-DHC is made all the time. No published figure pins down when the pool is truly restored.")
        }
    }

    // MARK: Sun angle

    private var elevationData: [(elev: Double, q: Double)] {
        stride(from: 0.0, through: 90.0, by: 1.0).map {
            ($0, vitaminDCalculator.vitaminDQualityFactor(forElevationDegrees: $0))
        }
    }

    private var elevationCard: some View {
        InfoCard(icon: "angle", title: "Weighting for the sun's angle") {
            VStack(alignment: .leading, spacing: 10) {
                GlossaryText("An [MED](glossary://med) is weighted to sunburn, but vitamin D responds to slightly shorter UVB (Journey, stop 3). Low sun loses that short UVB first while keeping the wavelengths that burn, so an MED earned at 8am makes far less vitamin D than one earned at noon. Each slice of dose is scaled by:")

                Formula("quality = min(1, (sin θ ÷ sin 50°)^1.5)", size: 13)

                VStack(alignment: .leading, spacing: 5) {
                    SpecRow(label: "quality", value: "0 to 1",
                            note: "The multiplier applied to each slice of dose")
                    SpecRow(label: "θ", value: "sun angle",
                            note: "How high the sun sits above the horizon at that moment")
                    SpecRow(label: "sin 50°", value: "reference",
                            note: "At 50° or higher the sun earns full credit")
                    SpecRow(label: "^1.5", value: "falloff",
                            note: "How sharply yield drops as the sun gets lower. The uncertain one")
                    SpecRow(label: "min(1, …)", value: "cap",
                            note: "Stops very high sun scoring above full credit")
                }

                Chart {
                    ForEach(elevationData, id: \.elev) { p in
                        AreaMark(x: .value("Elevation", p.elev), y: .value("Quality", p.q))
                            .foregroundStyle(.linearGradient(
                                colors: [Color(hex: "f5c842").opacity(0.55), .clear],
                                startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Elevation", p.elev), y: .value("Quality", p.q))
                            .foregroundStyle(.white)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }
                    RuleMark(x: .value("Shadow rule", 45))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("45° · shadow = height")
                                .font(.system(size: 9))
                                .foregroundColor(.white.opacity(0.8))
                        }
                }
                .chartXAxisLabel("Sun elevation (°)", alignment: .center)
                .chartYAxisLabel("Vit D per MED")
                .chartYScale(domain: 0...1)
                .chartXAxis { whiteAxisMarks() }
                .chartYAxis { whiteAxisMarks() }
                .frame(height: 160)
                .chartLabelsLegible()

                InfoText("The 1.5 exponent is an engineering approximation, not a measured constant. It's the least certain number in the model.")
            }
        }
    }

    // MARK: Today

    private struct HourPoint: Identifiable {
        let id = UUID()
        let date: Date
        let elevation: Double
        let quality: Double
    }

    private var todayPoints: [HourPoint] {
        guard let sunrise = uvService.todaySunrise, let sunset = uvService.todaySunset,
              sunset > sunrise else { return [] }
        let start = sunrise.addingTimeInterval(-1800)
        let end = sunset.addingTimeInterval(1800)
        let step = end.timeIntervalSince(start) / 60.0
        return stride(from: 0.0, through: 60.0, by: 1.0).compactMap { i in
            let d = start.addingTimeInterval(step * i)
            guard let e = vitaminDCalculator.solarElevationDegrees(at: d) else { return nil }
            return HourPoint(date: d, elevation: e,
                             quality: vitaminDCalculator.vitaminDQualityFactor(forElevationDegrees: e))
        }
    }

    private var solarNoon: Date? {
        guard let sr = uvService.todaySunrise, let ss = uvService.todaySunset else { return nil }
        return Date(timeIntervalSince1970: (sr.timeIntervalSince1970 + ss.timeIntervalSince1970) / 2)
    }

    @ViewBuilder private var todayCard: some View {
        if !todayPoints.isEmpty {
            InfoCard(icon: "clock.fill", title: "Today, where you are") {
                VStack(alignment: .leading, spacing: 10) {
                    InfoText("The same weighting applied to today's sun at your location. Solar noon is taken as the midpoint of sunrise and sunset rather than read off the clock, which quietly handles daylight saving, where you sit within your timezone, and the sun's own seasonal drift of up to a quarter of an hour.")

                    Chart {
                        ForEach(todayPoints) { p in
                            AreaMark(x: .value("Time", p.date), y: .value("Quality", p.quality))
                                .foregroundStyle(.linearGradient(
                                    colors: [Color(hex: "f5c842").opacity(0.55), .clear],
                                    startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Time", p.date), y: .value("Quality", p.quality))
                                .foregroundStyle(.white)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                        if let noon = solarNoon {
                            RuleMark(x: .value("Solar noon", noon))
                                .foregroundStyle(.white.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        RuleMark(x: .value("Now", Date()))
                            .foregroundStyle(Color(hex: "f5c842"))
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .annotation(position: .top, alignment: .center) {
                                Text("now")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(Color(hex: "f5c842"))
                            }
                    }
                    .chartYAxisLabel("Vit D per MED")
                    .chartYScale(domain: 0...1)
                    .chartXAxis { AxisMarks { _ in
                        AxisGridLine().foregroundStyle(.white.opacity(0.15))
                        AxisValueLabel(format: .dateTime.hour())
                            .foregroundStyle(.white.opacity(0.8))
                    } }
                    .chartYAxis { whiteAxisMarks() }
                    .frame(height: 160)
                    .chartLabelsLegible()

                    if let noon = solarNoon {
                        VStack(alignment: .leading, spacing: 5) {
                            SpecRow(label: "Solar noon",
                                    value: noon.formatted(date: .omitted, time: .shortened))
                            if let peak = todayPoints.max(by: { $0.elevation < $1.elevation }) {
                                SpecRow(label: "Peak sun elevation",
                                        value: String(format: "%.1f°", peak.elevation))
                            }
                            SpecRow(label: "Right now",
                                    value: String(format: "%.0f%%",
                                                  vitaminDCalculator.currentUVQualityFactor * 100),
                                    note: "of peak vitamin D per MED")
                        }
                    }
                }
            }
        }
    }

    // MARK: Clouds

    private var cloudCard: some View {
        InfoCard(icon: "cloud.fill", title: "Correcting the clouds") {
            GlossaryText("Real clouds vary enormously. Thin high cloud barely dents UV, while a thick low deck at the same cover can cut it by nine tenths, so no fixed formula can turn a cloud percentage into UV.\n\nInstead, when you set the cloud cover yourself, the app reads how much the forecast's own cloud is cutting UV right now, by comparing the forecast UV with the [clear-sky UV](glossary://clear-sky-uv) the sun could deliver, and extends that rate to your figure. Guardrails keep it sensible: the effect of each percent of cloud is capped both ways, UV never drops below a fifth of clear sky, and it can never exceed it. The burn limit updates with it.")
        }
    }

    // MARK: Parameters

    private var parametersCard: some View {
        InfoCard(icon: "slider.horizontal.3", title: "Your settings, in numbers") {
            VStack(alignment: .leading, spacing: 12) {
                Group {
                    Text("Skin exposed, by clothing")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                    VStack(spacing: 4) {
                        ForEach(ClothingLevel.allCases, id: \.rawValue) { c in
                            SpecRow(label: c.description,
                                    value: "\(Int(c.exposureFactor * 100))%")
                        }
                    }
                }

                Divider().overlay(Color.white.opacity(0.25))

                Group {
                    Text("Minutes to 1 MED at UV 1")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                    VStack(spacing: 4) {
                        ForEach(SkinType.allCases, id: \.rawValue) { s in
                            SpecRow(label: "Type \(s.rawValue) · \(s.description)",
                                    value: "\(Int(VitaminDCalculator.medMinutesAtUV1[s.rawValue] ?? 0)) min")
                        }
                    }
                    InfoText("Divided by the UV: at UV 5 these are five times faster. No separate pigment multiplier is applied, because the MED already reflects skin type.", size: 12)
                }

                Divider().overlay(Color.white.opacity(0.25))

                Group {
                    Text("Sunscreen UV transmission")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                    VStack(spacing: 4) {
                        ForEach(SunscreenLevel.allCases, id: \.rawValue) { s in
                            SpecRow(label: s.description,
                                    value: "\(Int(s.uvTransmissionFactor * 100))%")
                        }
                    }
                }

                Divider().overlay(Color.white.opacity(0.25))

                SpecRow(label: "Age", value: "100% → 25%",
                        note: "Full capacity to 20, then down 1.5% a year to a floor of 25% at 70. Only applied once you've set a birth year. Contested; see Limits")
                SpecRow(label: "Recent sun", value: "0.8× → 1.2×",
                        note: "Scales with your average over the past seven days. A rough adjustment, not a validated one; see Limits")
            }
        }
    }

    // MARK: Calibration

    private var calibrationCard: some View {
        InfoCard(icon: "scalemass.fill", title: "Why trust the curve") {
            VStack(alignment: .leading, spacing: 8) {
                GlossaryText("[Holick](glossary://holick)'s figures come from fluorescent-lamp studies, and real sunlight is roughly 1.32 times more effective at making vitamin D per unit of [erythemal](glossary://erythema) dose. The app scales by a deliberately conservative 1.25.")

                Divider().overlay(Color.white.opacity(0.25))

                SpecRow(label: "¼ MED over ¼ of the body",
                        value: "\(Int((vitaminDCalculator.synthesisCurveIU(atDose: 0.25) * 0.25).rounded()).formatted()) IU",
                        note: "Holick's rule: about 1,000 under lamps, 1,250 in sunlight")
                SpecRow(label: "1 MED, whole body",
                        value: "\(Int(vitaminDCalculator.synthesisCurveIU(atDose: 1.0).rounded()).formatted()) IU",
                        note: "Published range: 10,000 to 25,000")
                SpecRow(label: "Prolonged exposure",
                        value: "\(Int(dmax).formatted()) IU",
                        note: "The plateau, at roughly 10 to 15% conversion")

                Divider().overlay(Color.white.opacity(0.25))

                InfoText("The curve has only two adjustable numbers, D_max and k, yet it lands on three independent published figures at once. A curve of the wrong shape would usually match one and miss the others, so hitting all three is the real reason to trust it.")
            }
        }
    }

    // MARK: Logged and widget sessions

    private var loggedSessionsCard: some View {
        InfoCard(icon: "clock.arrow.circlepath", title: "Sessions recorded afterwards") {
            InfoText("Log Past, and sessions ended from the widget, are worked out the same way as a live session: from the real recorded hourly UV for that stretch, weighted for the sun's angle, on the same daily curve. A session logged for an earlier day isn't added to today's curve, so it doesn't eat into today's ceiling.")
        }
    }

    // MARK: History line

    private var historyCard: some View {
        InfoCard(icon: "chart.bar.xaxis", title: "The History trend line") {
            VStack(alignment: .leading, spacing: 10) {
                GlossaryText("History shows each day's vitamin D as a bar. The line over the top estimates the reserve those days have built, in the same unit but on its own scale on the right, because a reserve is much larger than one day.\n\nThe storage form, [25(OH)D](glossary://25ohd), has a [half-life](glossary://half-life) of about two to three weeks, so it builds and clears slowly. The line uses the standard [one-compartment model](glossary://one-compartment): each day adds that day's vitamin D, and the store loses a fixed share.")

                Formula("store → store × 0.966 + today", size: 13)

                InfoText("So a good run of days lifts the line, and a quiet week lets it fall. It saturates too, because the real blood response curves rather than climbing straight: in supplement trials, going from 1,000 to 4,000 IU a day lifts blood levels by only about half as much per unit, and fuller stores clear faster. Doubling your sun doesn't double your reserve.")

                SpecRow(label: "Assumed 25(OH)D half-life", value: "20 days",
                        note: "A round figure in the reported two-to-three-week range; not personalised")

                InfoText("Deep Dive charts how long each form of vitamin D lasts.", size: 12)
            }
        }
    }
}

private extension Double {
    func rounded(toNearest step: Double) -> Double { (self / step).rounded() * step }
}

// MARK: - Step 5: Limits

struct LimitsTab: View {
    var body: some View {
        VStack(spacing: 16) {
            InfoCard(icon: "exclamationmark.triangle.fill", title: "Modelled, never measured") {
                InfoText("No sensor observes your skin, and nothing here reflects the vitamin D in your blood. Every figure is an estimate built from a forecast, your settings and the published research. The assumptions behind it, grouped by where they come from:")
            }

            InfoCard(icon: "cloud.sun.fill", title: "The inputs") {
                VStack(alignment: .leading, spacing: 8) {
                    Bullet("UV is a gridded forecast (Open-Meteo) for your coordinates, not a local reading. Shade, breaks in the cloud, buildings and trees are invisible to it.")
                    Bullet("A cloud correction replaces the forecast with your judgement, and the estimate follows it.")
                    Bullet("Reflection from snow, water, sand and concrete adds UV that isn't modelled.")
                    Bullet("Glass passes UVA but blocks UVB, so sun through a window makes almost no vitamin D.")
                    Bullet("Altitude is passed to the forecast, but no extra multiplier is applied, to avoid counting it twice.")
                }
            }

            InfoCard(icon: "person.fill", title: "You") {
                VStack(alignment: .leading, spacing: 8) {
                    Bullet("Clothing is treated as a straight share of skin, and assumes the setting really exposes that much.")
                    Bullet("Sunscreen assumes laboratory-standard application (2 mg/cm²). Real-world layers are far thinner, so true synthesis is likely higher than shown while you're wearing it.")
                    Bullet("People vary in skin 7-DHC, body fat, genetics and starting levels. None of that is represented.")
                    Bullet("The recent-sun adjustment is a heuristic, not a validated physiological term.")
                    Bullet("The age decline is contested. It follows MacLaughlin & Holick (1985), who found more than a twofold drop with age. But a 2024 study that measured skin 7-DHC directly found no significant difference between healthy older and younger adults, and a similar response to UV. Older adults' typically lower levels may owe more to habits, less skin exposed and less time outside, than to a fixed biological limit. Treat the age factor as one plausible model, not settled fact.")
                }
            }

            InfoCard(icon: "function", title: "The model") {
                VStack(alignment: .leading, spacing: 8) {
                    Bullet("The 1.5 sun-angle exponent approximates the gap between the sunburn and vitamin D action spectra. The vitamin D spectrum itself was still under formal revision in 2023.")
                    Bullet("Vitamin D per MED is treated as independent of skin tone, because the MED already encodes it; adding a pigment multiplier as well would count melanin twice. This follows Holick (1981), but it is a modelling choice.")
                    Bullet("The ceiling, 20,000 IU × 1.25, sits mid-range in a published spread of 10,000 to 25,000 that traces largely to one group's lamp-based work, and the underlying rule has a documented critique.")
                    Bullet("The burn limit takes sunscreen as really worn, at about half the test layer: roughly the square root of the label SPF, so SPF 30 gives about 5× longer. Studies disagree on how fast protection falls with a thinner layer; this takes the steeper estimate, so it stays on the cautious side. It assumes you reapply as directed.")
                    Bullet("The daily ceiling resets at local midnight. Real recovery is gradual, so that boundary is arbitrary: sun late one evening and early the next morning counts as two fresh starts after only a few hours, and several heavy days in a row carry nothing forward.")
                }
            }

            InfoCard(icon: "chart.bar.xaxis", title: "The History line") {
                VStack(alignment: .leading, spacing: 8) {
                    Bullet("It's a relative, modelled reserve, not a blood level. Vitamin D made in skin isn't calibrated to the 25(OH)D a lab measures.")
                    Bullet("It assumes the same 20-day half-life for everyone and a generic saturation. A real body has fat stores, protein binding, faster clearance at high levels and feedback the model doesn't capture.")
                    Bullet("Read the direction it's heading, not the exact number.")
                }
            }

            InfoCard(icon: "stethoscope", title: "When it matters, test") {
                InfoText("Only a blood test shows your actual vitamin D level. If you're worried about yours, or thinking about supplements, talk to a doctor.")
            }
        }
    }
}
