import SwiftUI
import Charts

// Step 6 of the Learn path: the biochemistry. Builds on the Journey rather than
// retelling it: what happens upstream of the skin, how fast each step runs,
// how activation is regulated, and the molecules and enzymes involved.

struct DeepDiveTab: View {
    var body: some View {
        VStack(spacing: 16) {
            InfoCard(icon: "atom", title: "The Journey, at full resolution") {
                GlossaryText("Vitamin D is a [secosteroid](glossary://secosteroid), a steroid hormone with one ring cut open. The Journey followed it stop by stop. This tab adds what happens before your skin is involved, how fast each step runs, how the body regulates it, and the molecules and enzymes by name.")
            }

            StageCard(icon: "leaf.fill",
                      title: "Where the carbon comes from",
                      molecule: "acetyl-CoA → squalene → lanosterol → 7-DHC",
                      body: "Every carbon atom in vitamin D starts on your plate. Sugars, fats and proteins are broken down inside your cells into [acetyl-CoA](glossary://acetyl-coa), a two-carbon unit that is metabolism's universal building block. Trace those carbons back one more step and they were carbon dioxide in the air, pulled into plants by photosynthesis.\n\nAbout eighteen acetyl-CoA units are joined, step by step, into one 27-carbon [sterol](glossary://sterol) along the [mevalonate pathway](glossary://mevalonate): a 30-carbon chain, [squalene](glossary://squalene), folds and closes into four rings as [lanosterol](glossary://lanosterol), and about nineteen further steps trim it to 7-DHC.",
                      aside: "The pathway's pace-setting enzyme, [HMG-CoA reductase](glossary://hmg-coa-reductase), is the target of statin drugs. In theory that should lower vitamin D too; in practice trials have never convincingly shown it.")

            StageCard(icon: "arrow.triangle.2.circlepath",
                      title: "The branch regulates itself",
                      molecule: "DHCR7",
                      body: "[DHCR7](glossary://dhcr7) spends 7-DHC by turning it into cholesterol, so how active it is decides the split between cholesterol and vitamin D. When a cell already has plenty of cholesterol, it destroys some of its DHCR7. With fewer of those enzymes at work, less 7-DHC is used up, and more is left in the skin for sunlight.")

            photoequilibriumCard
            isomerisationCard
            halfLifeCard

            StageCard(icon: "slider.vertical.3",
                      title: "Activation is tightly governed",
                      molecule: "CYP27B1 · PTH · FGF23",
                      body: "The liver step is largely driven by supply, so sun and intake flow fairly directly into blood 25(OH)D. The kidney step is the opposite. CYP27B1 is pushed up by [parathyroid hormone](glossary://pth-fgf23) when blood calcium falls, and held back by FGF23 when phosphate runs high, and by calcitriol itself.\n\nCalcitriol also switches on CYP24A1, the enzyme that breaks it down, closing a negative feedback loop. Immune cells and skin run CYP27B1 locally, making calcitriol for their own use without changing the level in the blood.")

            StageCard(icon: "wand.and.stars",
                      title: "The overflow's second life",
                      molecule: "20S(OH)L3 · 25(OH)T3",
                      body: "Lumisterol3 and tachysterol3 were written off as inert for decades. The skin enzyme [CYP11A1](glossary://cyp), better known for the first step of all steroid hormone production, converts them into hydroxylated metabolites that have been detected in human skin and blood.\n\nIn laboratory work these act on several receptors, including the vitamin D receptor, with antioxidant, DNA-protective and anti-inflammatory activity. They arise only from light; no oral preparation contains them.")

            metaboliteTable
            enzymeTable
        }
    }

    // MARK: Photoequilibrium

    private struct PhotoPoint: Identifiable {
        let id = UUID()
        let dose: Double
        let species: String
        let percent: Double
    }

    private var photoData: [PhotoPoint] {
        var out: [PhotoPoint] = []
        var m: Double = 0
        while m <= 2.0 + 1e-9 {
            // Previtamin D3 rises to its ~15% ceiling, then eases back as it is
            // drawn off into the photoproducts. Lumisterol3 and tachysterol3 stay
            // near zero until the ceiling is approached (~0.55 MED), then climb,
            // lumisterol3 becoming the dominant product.
            let pre: Double = 17.5 * (1.0 - exp(-5.0 * m)) * exp(-0.20 * m)
            let onset: Double = max(0.0, m - 0.55)
            let lumi: Double = 38.0 * (1.0 - exp(-1.6 * onset))
            let tachy: Double = 14.0 * (1.0 - exp(-1.9 * onset))
            out.append(PhotoPoint(dose: m, species: "previtamin D3", percent: pre))
            out.append(PhotoPoint(dose: m, species: "tachysterol3", percent: tachy))
            out.append(PhotoPoint(dose: m, species: "lumisterol3", percent: lumi))
            m += 0.05
        }
        return out
    }

    private var photoequilibriumCard: some View {
        InfoCard(icon: "chart.xyaxis.line", title: "Photoequilibrium, drawn") {
            VStack(alignment: .leading, spacing: 10) {
                InfoText("What happens to the 7-DHC in sunlit skin as dose builds. Previtamin D3 climbs to a ceiling of roughly 10 to 15%. Only as it nears that ceiling does further UVB divert into lumisterol3 and tachysterol3, and as they build, previtamin D3 eases back. Lumisterol3 ends up the dominant product.")

                Chart(photoData) { p in
                    LineMark(x: .value("Dose", p.dose),
                             y: .value("% of 7-DHC", p.percent))
                        .foregroundStyle(by: .value("Species", p.species))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.catmullRom)
                    RuleMark(y: .value("Ceiling", 15))
                        .foregroundStyle(.white.opacity(0.3))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("~15% ceiling")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.white.opacity(0.7))
                        }
                }
                .chartForegroundStyleScale([
                    "previtamin D3": Color(hex: "f5c842"),
                    "lumisterol3": Color(hex: "e0619b"),
                    "tachysterol3": Color(hex: "56c4d6")
                ])
                .chartLegend(position: .bottom, spacing: 8)
                .chartXScale(domain: 0...2)
                .chartXAxisLabel("Sun exposure (MED) →", alignment: .center)
                .chartYAxisLabel("% of initial 7-DHC")
                .chartXAxis {
                    AxisMarks(values: [0.0, 0.5, 1.0, 1.5, 2.0]) { _ in
                        AxisGridLine().foregroundStyle(.white.opacity(0.15))
                        AxisValueLabel().foregroundStyle(.white.opacity(0.8))
                    }
                }
                .chartYAxis { whiteAxisMarks() }
                .frame(height: 200)
                .chartLabelsLegible()

                InfoText("Schematic, drawn to the behaviour Holick described in 1981. Exact proportions vary with wavelength, temperature and skin.", size: 12)
            }
        }
    }

    // MARK: Isomerisation

    private struct IsoPoint: Identifiable {
        let id = UUID()
        let hours: Double
        let medium: String
        let converted: Double
    }

    private var isoData: [IsoPoint] {
        var out: [IsoPoint] = []
        let ln2: Double = 0.6931471805599453
        var h: Double = 0
        while h <= 72 {
            let skin: Double = 100.0 * (1.0 - exp(-ln2 * h / 8.0))
            let soln: Double = 100.0 * (1.0 - exp(-ln2 * h / 80.0))
            out.append(IsoPoint(hours: h, medium: "in skin (membrane)", converted: skin))
            out.append(IsoPoint(hours: h, medium: "in solution", converted: soln))
            h += 1
        }
        return out
    }

    private var isomerisationCard: some View {
        InfoCard(icon: "thermometer.medium", title: "Heat, not light, makes vitamin D3") {
            VStack(alignment: .leading, spacing: 10) {
                GlossaryText("Previtamin D3 is a floppy molecule, constantly twisting between shapes, and only one of those shapes can [isomerise](glossary://isomerisation) into vitamin D3. Packed into the orderly interior of a cell membrane, it's held in that productive shape much more of the time, so the conversion runs about ten times faster than in free solution.")

                Chart(isoData) { p in
                    LineMark(x: .value("Hours", p.hours),
                             y: .value("% converted", p.converted))
                        .foregroundStyle(by: .value("Medium", p.medium))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                .chartForegroundStyleScale([
                    "in skin (membrane)": Color(hex: "f5c842"),
                    "in solution": Color.white.opacity(0.75)
                ])
                .chartLegend(position: .bottom, spacing: 8)
                .chartXAxisLabel("Hours after exposure", alignment: .center)
                .chartYAxisLabel("% converted to D3")
                .chartXAxis { whiteAxisMarks() }
                .chartYAxis { whiteAxisMarks() }
                .frame(height: 180)
                .chartLabelsLegible()

                InfoText("Illustrative rates. The consequence is real: vitamin D3 keeps appearing in skin for a day or more after you leave the sun.", size: 12)
            }
        }
    }

    // MARK: Half-lives

    private struct DecayPoint: Identifiable {
        let id = UUID()
        let hours: Double
        let species: String
        let remaining: Double
    }

    private var decayData: [DecayPoint] {
        var out: [DecayPoint] = []
        let species: [(String, Double)] = [
            ("calcitriol (active)", 12.0),
            ("vitamin D3", 24.0),
            ("25(OH)D (store)", 480.0)
        ]
        for (name, halfLife) in species {
            var t: Double = 1
            while t <= 1200 {
                let rem: Double = 100.0 * pow(0.5, t / halfLife)
                out.append(DecayPoint(hours: t, species: name, remaining: rem))
                t *= 1.14
            }
        }
        return out
    }

    private func hourLabel(_ h: Double) -> String {
        switch h {
        case ..<1.5: return "1h"
        case ..<7:   return "6h"
        case ..<36:  return "1d"
        case ..<200: return "1wk"
        default:     return "6wk"
        }
    }

    private var halfLifeCard: some View {
        InfoCard(icon: "hourglass", title: "How long each form lasts") {
            VStack(alignment: .leading, spacing: 10) {
                InfoText("The three circulating forms clear at wildly different rates. Each curve shows how much of a single dose remains over time. The time axis is logarithmic, so each step along it is far longer than the last.")

                Chart(decayData) { p in
                    LineMark(x: .value("Time", p.hours),
                             y: .value("% left", p.remaining))
                        .foregroundStyle(by: .value("Form", p.species))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    RuleMark(y: .value("Half", 50))
                        .foregroundStyle(.white.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("one half-life")
                                .font(.system(size: 9))
                                .foregroundColor(.white.opacity(0.75))
                        }
                }
                .chartForegroundStyleScale([
                    "calcitriol (active)": Color(hex: "56c4d6"),
                    "vitamin D3": Color(hex: "f5c842"),
                    "25(OH)D (store)": Color(hex: "e0619b")
                ])
                .chartLegend(position: .bottom, spacing: 8)
                .chartXScale(type: .log)
                .chartXAxis {
                    AxisMarks(values: [1.0, 6.0, 24.0, 168.0, 1008.0]) { v in
                        AxisGridLine().foregroundStyle(.white.opacity(0.15))
                        AxisValueLabel {
                            if let h = v.as(Double.self) {
                                Text(hourLabel(h))
                            }
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .chartYAxisLabel("% of dose remaining")
                .chartYAxis { whiteAxisMarks() }
                .frame(height: 190)
                .chartLabelsLegible()

                InfoText("The active hormone is gone within a day, so the body retunes it hour to hour. The store lasts about three weeks, which is why a blood test reflects months of habit, and why the History line decays at that same rate.", size: 12)
            }
        }
    }

    // MARK: Tables

    private var metaboliteTable: some View {
        InfoCard(icon: "tablecells", title: "The molecules") {
            VStack(alignment: .leading, spacing: 8) {
                SpecRow(label: "Vitamin D3", value: "~24 h",
                        note: "Cholecalciferol · from skin or diet · the transported form")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "25(OH)D", value: "2–3 weeks",
                        note: "Calcifediol · liver · the store, and what a blood test measures")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "1,25(OH)₂D", value: "4–15 h",
                        note: "Calcitriol · kidney and local tissues · the active hormone")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "24,25(OH)₂D", value: "",
                        note: "The breakdown route, to calcitroic acid, excreted in bile")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "20S(OH)L3 · 25(OH)T3", value: "",
                        note: "Photoproduct metabolites · skin · found in skin and blood; light only")
            }
        }
    }

    private var enzymeTable: some View {
        InfoCard(icon: "gearshape.2.fill", title: "The enzymes") {
            VStack(alignment: .leading, spacing: 8) {
                SpecRow(label: "DHCR7", value: "skin, everywhere",
                        note: "7-DHC to cholesterol. The branch point; broken down when cholesterol is plentiful")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "CYP11A1", value: "skin",
                        note: "Turns lumisterol3 and tachysterol3 into active metabolites. Also the first step of all steroid hormones")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "CYP2R1", value: "liver",
                        note: "D3 to 25(OH)D. The main 25-hydroxylase; driven largely by supply")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "CYP27B1", value: "kidney, immune cells",
                        note: "25(OH)D to calcitriol. Governed by PTH, calcium, phosphate and FGF23")
                Divider().overlay(Color.white.opacity(0.2))
                SpecRow(label: "CYP24A1", value: "kidney",
                        note: "Breakdown. Switched on by calcitriol itself: a negative feedback loop")
            }
        }
    }
}
