import SwiftUI

// Glossary for the Learn screen. One source of truth for the terms, one
// inline-link mechanism, one definition presentation; the Glossary tab lists
// every entry alphabetically.
//
// Inline usage: write body copy as markdown with links of the form
//   [display text](glossary://slug)
// rendered by `GlossaryText`. A container that applies `.glossaryTaps()`
// intercepts those taps and shows the definition; real http links pass through
// to the browser unchanged.

struct GlossaryEntry: Identifiable {
    let id: String          // slug used in glossary://<slug> links
    let term: String        // display name in the glossary list
    let definition: String
}

enum Glossary {
    static func entry(_ slug: String) -> GlossaryEntry? {
        all.first { $0.id == slug }
    }

    static let all: [GlossaryEntry] = [
        GlossaryEntry(id: "hormone", term: "Hormone",
                      definition: "A chemical messenger the body makes in one place and sends elsewhere to change what cells do. Hormones aren't fuel and aren't consumed like food; they carry instructions. Vitamin D qualifies on every count: your skin manufactures it, your liver and kidney switch it on, and it then travels through the blood to tissues all over the body and tells genes to turn up or down. Calling it a vitamin is really a historical accident. Vitamins are, by definition, things you have to eat because your body can't make them, and this one your body builds itself, given light."),
        GlossaryEntry(id: "uvb", term: "UVB",
                      definition: "The narrow slice of sunlight that makes vitamin D. Sunlight arrives as a spread of wavelengths: infrared at the long end, which you feel as heat; then visible light running red, orange, yellow, green, blue, violet; then ultraviolet beyond what the eye can see. Ultraviolet splits again. UVA is longer, penetrates deeper into the skin, and drives tanning and ageing. UVB is shorter and higher energy, and it's the one that counts here. Only a narrow band of it, around 295 to 300 nanometres, carries the exact energy needed to break open 7-DHC and start vitamin D. UVB is also stopped by glass, which is why a sunny window gives you plenty of warmth and light but essentially no vitamin D."),
        GlossaryEntry(id: "holick", term: "Holick",
                      definition: "Michael F. Holick, the American endocrinologist behind most of the science this app rests on. His group worked out the photochemistry through the late 1970s and 80s: that UVB opens 7-DHC into previtamin D3, that body heat rather than light completes the conversion, and that the whole process self-limits at photoequilibrium so sunlight cannot poison you. He also produced the rules of thumb still quoted everywhere, including that one whole-body minimal erythemal dose is worth roughly 10,000 to 25,000 IU. Those particular figures are widely used but not unchallenged: they were derived under fluorescent lamps rather than real sunlight, and later work argues they need correcting. This app uses his shape and his anchors, with that correction applied."),
        GlossaryEntry(id: "erythema", term: "Erythema (skin reddening)",
                      definition: "The medical word for reddening of the skin. In sun science it means the visible pinkness of sunburn, which appears some hours after exposure and peaks around a day later, caused by UV damaging DNA in skin cells and triggering inflammation. \"Erythemal\" describes anything weighted to that response, and the UV index itself is erythemally weighted: it was built to predict burning, not vitamin D. That distinction matters throughout this app, because the wavelengths that burn you and the wavelengths that make vitamin D are not quite the same, so burn risk is only ever a rough proxy for vitamin D gain."),
        GlossaryEntry(id: "uva", term: "UVA (longer-wavelength UV)",
                      definition: "The longer, lower-energy half of ultraviolet. UVA makes up roughly 95% of the UV that reaches the ground, penetrates deeper into the skin than UVB, and passes straight through cloud and window glass. It drives tanning and most of what we call photoageing: loss of collagen, leathery texture, pigment spots. What it does not do well is make vitamin D, and per unit of energy it is a far weaker cause of sunburn than UVB. It is not all downside, though. UVA releases nitric oxide stored in the skin, which relaxes blood vessels and lowers blood pressure in controlled studies, with no vitamin D involved. And UVA is largely what you are still getting once the vitamin D has gone: late in the day, deep in winter, or through a car window."),
        GlossaryEntry(id: "melanin", term: "Melanin",
                      definition: "The pigment that gives skin, hair and eyes their colour, and the body's own sunscreen. Cells deep in the skin manufacture it and pass it to their neighbours, where it forms little caps over the cell nuclei and absorbs UV before it can damage DNA. More melanin means more protection, which is why darker skin burns far more slowly. The trade-off is that the very same pigment also absorbs the UVB that makes vitamin D, so the same sunshine takes longer to reach the same result. What melanin changes is the clock, not the ceiling: for the same sunburn-equivalent dose, synthesis is broadly comparable across skin tones."),
        GlossaryEntry(id: "infrared", term: "Red and infrared light",
                      definition: "The part of sunlight at and beyond red, which you feel as warmth rather than use to see. It makes no vitamin D and carries no burn risk. It gets attention because red and near-infrared light is absorbed by an enzyme in your mitochondria, and in the laboratory that can nudge cellular energy production. Two caveats are worth holding onto. Almost all the human research uses lamps or lasers at controlled doses rather than sunlight, and the clinical results so far are mixed and mostly low-certainty. And while low sun is proportionally richer in red and infrared, which is exactly why sunsets look the way they do, the absolute amount of every wavelength is lower too, so \"more infrared in the morning\" is true as a ratio and not as a quantity."),
        GlossaryEntry(id: "secosteroid", term: "Secosteroid",
                      definition: "A steroid is a molecule built from four carbon rings fused together, and cholesterol, testosterone and cortisol are all steroids. A secosteroid is one where a saw has been taken to one of those rings, breaking it open (\"seco\" is Latin for cut). In vitamin D, that one broken ring is everything: it lets the otherwise rigid molecule flex into an open shape, and it's that shape that slots into the receptor which switches genes on. Weld the ring shut again and it stops working as a hormone."),
        GlossaryEntry(id: "sterol", term: "Sterol",
                      definition: "A family of waxy, fat-like molecules all built on the same four-ring skeleton, found in the membranes of nearly every living cell. Cholesterol is the famous animal one; plants make their own (phytosterols). 7-DHC and vitamin D belong to the same family. Sterols keep cell membranes firm and fluid at the same time, and they're the raw material every steroid hormone is carved from, vitamin D included."),
        GlossaryEntry(id: "7-dhc", term: "7-DHC (7-dehydrocholesterol)",
                      definition: "Chemically this is cholesterol with one extra double bond, sitting at the very last stop on the assembly line before finished cholesterol. Your skin deliberately keeps a pool of it, because that extra double bond is exactly the bond UVB light can break. It is also called provitamin D3: raw material stationed in the skin, waiting for light."),
        GlossaryEntry(id: "dietary-cholesterol", term: "Dietary cholesterol",
                      definition: "The cholesterol you eat, found only in animal foods: eggs, meat, shellfish, butter and other dairy. It's easy to assume it feeds vitamin D, but it barely does. Skin builds its own 7-DHC from scratch rather than importing finished cholesterol, and the step that makes 7-DHC runs one way only, so cholesterol from your plate can't be turned back into it. Dietary cholesterol matters for your blood lipids, not for how much vitamin D your skin can make."),
        GlossaryEntry(id: "blood-cholesterol", term: "Cholesterol in cells vs \"high cholesterol\"",
                      definition: "Worth being clear: the cholesterol on this page is the kind every cell makes and keeps inside itself, to build its membranes and molecules like vitamin D. \"High cholesterol\" on a blood test is a different quantity: cholesterol packaged into particles (LDL, HDL) and shipped around in the bloodstream. That blood number is set mostly by how well the liver clears LDL particles, plus diet and genetics.\n\nSunlight may still nudge it. Blood cholesterol runs a little higher in winter, by a few percent in a year-long study of healthy adults. One long-standing idea is that with less UVB, more of the skin's 7-DHC is finished into cholesterol instead of being turned into vitamin D. It's plausible but unproven, and part of the winter rise is simply blood becoming more concentrated as plasma volume shifts with the seasons."),
        GlossaryEntry(id: "dhcr7", term: "DHCR7",
                      definition: "The enzyme (7-dehydrocholesterol reductase) that carries out the final step of cholesterol production: it grabs 7-DHC and removes its extra double bond, turning it into finished cholesterol. Because it's the gatekeeper of that last step, how active it is decides the split: how much 7-DHC gets spent making cholesterol versus left in the skin for sunlight. Slow it down and 7-DHC piles up; speed it up and it's used up."),
        GlossaryEntry(id: "acetyl-coa", term: "Acetyl-CoA",
                      definition: "A tiny two-carbon molecule that is the universal currency of your metabolism. Whatever you eat, whether sugar, fat or protein, is broken down inside your cells into acetyl-CoA, which is then either burned for energy or used as a building block. Its two carbon atoms trace back through your food to plants, and through plants to carbon dioxide pulled out of the air by photosynthesis. Roughly eighteen of them are stitched together to build a single cholesterol molecule."),
        GlossaryEntry(id: "mevalonate", term: "Mevalonate pathway",
                      definition: "The long assembly line your cells use to build sterols from scratch, starting from tiny acetyl-CoA units. It runs acetyl-CoA → HMG-CoA → mevalonate → … → squalene → lanosterol → cholesterol, roughly thirty steps in all. Its slowest, controlling step is an enzyme called HMG-CoA reductase. It's the exact target of statin drugs, which is why statins lower cholesterol, and why in theory, though not in practice, they might touch vitamin D."),
        GlossaryEntry(id: "hmg-coa-reductase", term: "HMG-CoA reductase",
                      definition: "The enzyme that sets the pace of the entire sterol assembly line, converting HMG-CoA into mevalonate. Because it is the slowest step, it is the one the cell polices most tightly: when cholesterol is plentiful the cell destroys the enzyme, and when it runs short it builds more. It is also the target of statin drugs, which block it to lower cholesterol. In theory that should reduce 7-DHC and therefore vitamin D too. In practice trials have never convincingly shown statins lowering vitamin D, and a few report the opposite, which remains unexplained."),
        GlossaryEntry(id: "squalene", term: "Squalene",
                      definition: "A 30-carbon hydrocarbon, and the first molecule on the sterol line that is nearly the right size for the job. Six small five-carbon units join head to tail to build it. Then comes one of the more remarkable steps in biochemistry: the whole floppy chain folds up on itself and snaps closed into the four fused rings that every sterol carries. Your skin also secretes squalene onto its surface in sebum, where it acts as a natural emollient and antioxidant, and it is abundant in olive oil and, notoriously, in shark liver."),
        GlossaryEntry(id: "lanosterol", term: "Lanosterol",
                      definition: "The first true sterol on the line, formed the moment squalene folds and closes into its four rings. It is still a long way from finished. Turning lanosterol into cholesterol takes roughly nineteen further enzyme steps, trimming away three carbons and shuffling bonds around the skeleton. 7-DHC, the molecule your skin holds in reserve for sunlight, appears right at the end of that sequence, one single step before cholesterol itself."),
        GlossaryEntry(id: "previtamin-d3", term: "Previtamin D3",
                      definition: "The fleeting, unstable molecule created the instant UVB light snaps open 7-DHC's ring. It isn't vitamin D yet, and it doesn't sit still: over the next hours, warmed by your body heat, it slowly rearranges itself into actual vitamin D3. Meanwhile, if UVB keeps hitting it, some is shunted off into the dead-end molecules lumisterol and tachysterol instead. It sits at a three-way crossroads, and where it goes depends on heat, light and time."),
        GlossaryEntry(id: "photoequilibrium", term: "Photoequilibrium",
                      definition: "A balance point reached under steady sunlight, where the rate of making previtamin D3 exactly matches the rate of converting it away into other molecules. Past this point, extra UVB no longer raises previtamin D3; it just reshuffles it into lumisterol and tachysterol. This is the body's built-in overdose protection: however long you lie in the sun, only about 10–15% of your skin's 7-DHC is ever previtamin D3 at once, so you can burn but you can't reach a toxic dose of vitamin D from light."),
        GlossaryEntry(id: "isomerisation", term: "Isomerisation",
                      definition: "When a molecule rearranges its own atoms into a new shape without gaining or losing any: the same ingredients rebuilt into a different structure, which behaves differently. Previtamin D3 becoming vitamin D3 is an isomerisation driven by warmth rather than light: the atoms shuffle, a hydrogen hops across, and the floppy precursor settles into the stable vitamin your body can actually use."),
        GlossaryEntry(id: "photoproducts", term: "Lumisterol & tachysterol",
                      definition: "The two molecules previtamin D3 is pushed into once sunlight passes the ceiling. Neither is vitamin D, but they are not a dead end either. Under continued light the reaction runs both ways, so as previtamin D3 is drawn off to become vitamin D3, lumisterol and tachysterol can convert back into it. In effect they work as a buffer, soaking up the excess and releasing it again as room appears. They were also written off as inert waste for decades, and that turned out to be wrong too: skin enzymes convert them into a family of active compounds with antioxidant and skin-protective roles of their own. Either way, they exist only because of light, which is one reason a supplement cannot fully stand in for sun."),
        GlossaryEntry(id: "cholecalciferol", term: "Cholecalciferol (vitamin D3)",
                      definition: "Vitamin D3 itself: the molecule made in your skin and sold in supplement bottles. Despite the name it isn't active yet: it's an inactive precursor that must be modified twice, first in the liver and then in the kidney, before it can do anything. Think of it as the raw hormone, still needing two factory upgrades before it's switched on."),
        GlossaryEntry(id: "dbp", term: "DBP (vitamin D binding protein)",
                      definition: "Vitamin D and its relatives are fatty molecules that don't dissolve well in watery blood, so they travel clipped to a dedicated carrier, vitamin D binding protein, which ferries them from skin to liver to kidney to the tissues that need them. It also acts as a buffer, holding a reserve of vitamin D in circulation so levels don't swing wildly."),
        GlossaryEntry(id: "25ohd", term: "25(OH)D (calcifediol)",
                      definition: "25-hydroxyvitamin D, the stable storage form your liver makes from vitamin D3. It lingers in the blood for weeks, which is exactly why it's the number a lab reports as \"your vitamin D level\": it reflects your supply over the past month or two, not just today. It's a reservoir, not the working hormone. That comes one step later, in the kidney, and only on demand."),
        GlossaryEntry(id: "calcitriol", term: "1,25(OH)₂D (calcitriol)",
                      definition: "The fully active vitamin D hormone, switched on by the kidney only when it's needed. Its headline job is calcium: it tells your gut to absorb calcium and phosphate from food, and helps hold blood calcium in the narrow band your nerves, muscles and heart depend on, which is why it's essential for building and maintaining bone. Beyond that it helps regulate the immune system, dampens inflammation, and signals to cells when to grow and specialise. It's powerful, short-lived, and kept on a very tight leash."),
        GlossaryEntry(id: "hydroxylation", term: "Hydroxylation",
                      definition: "Bolting a single oxygen-plus-hydrogen (–OH) group onto a molecule: a small chemical tweak that can completely change what the molecule does. Vitamin D has to be hydroxylated twice to switch on: once in the liver (at a carbon called position 25) to make the storage form, then again in the kidney (at position 1) to make the active hormone."),
        GlossaryEntry(id: "cyp", term: "CYP enzymes",
                      definition: "Cytochrome P450s: a large family of workhorse enzymes that chemically modify molecules, usually by hydroxylation. Vitamin D passes through several by name: CYP2R1 in the liver switches on the storage form, CYP27B1 in the kidney makes the active hormone, CYP24A1 breaks it back down when there's enough, and CYP11A1 in skin turns the lumisterol/tachysterol overflow into active metabolites."),
        GlossaryEntry(id: "vdr", term: "VDR & RXR",
                      definition: "The vitamin D receptor (VDR) is the molecular lock that active vitamin D fits into. Once the hormone is bound, VDR teams up with a partner receptor (RXR, the retinoid X receptor) and the pair clamps onto specific spots on your DNA, switching nearby genes on or off. This is the final link in the chain: how a hormone that started as sunlight ends up changing which proteins your cells actually build."),
        GlossaryEntry(id: "pth-fgf23", term: "PTH & FGF23",
                      definition: "Two hormones that dial vitamin D activation up and down. Parathyroid hormone (PTH) is released when blood calcium drops, and it pushes the kidney to make more active vitamin D to pull calcium in. FGF23, released mainly by bone, does the opposite, reining activation back when phosphate runs high. Between them they keep the powerful active hormone from ever running away."),
        GlossaryEntry(id: "action-spectrum", term: "Action spectrum",
                      definition: "A graph of how effective each wavelength (colour) of light is at driving a particular reaction. It matters here because two processes, making vitamin D and getting sunburnt, respond to slightly different wavelengths. Vitamin D needs shorter, higher-energy UVB, which is filtered out more when the sun sits low. That mismatch is why a sunburn is only a rough guide to how much vitamin D you've made, and why this app adjusts for how high the sun is."),
        GlossaryEntry(id: "med", term: "MED (minimal erythemal dose)",
                      definition: "The smallest amount of UV that leaves your skin just visibly pink about a day later. It's a personal unit: fair skin reaches 1 MED far sooner than dark skin under the same sun. Because it already folds in both your skin type and the sun's current strength, it's a far fairer measure of exposure than counting minutes, and it's the unit this app tracks toward your burn limit."),
        GlossaryEntry(id: "half-life", term: "Half-life",
                      definition: "The time it takes for half of a substance to clear from your body. It tells you how long each form of vitamin D lingers, and the spread is huge: the active hormone (calcitriol) is largely gone within a day, so the body retunes it constantly, while the storage form (25(OH)D) lasts about three weeks. That's why a habit built over a month moves your blood level but a single sunny afternoon barely does."),
        GlossaryEntry(id: "solar-elevation", term: "Solar elevation",
                      definition: "How high the sun sits above the horizon, measured in degrees. It matters more than most people expect: when the sun is low, its light slices through far more atmosphere, and that thicker path soaks up the short-wavelength UVB that makes vitamin D. So the same time outdoors gives you much less vitamin D at 8am, or in midwinter, than at noon in summer, even though low sun can still burn you."),
        GlossaryEntry(id: "modelled-trend", term: "Modelled reserve",
                      definition: "The yellow line on the history chart. The bars show what you made each day; this line is a best-guess of the reserve those days have banked. Vitamin D's storage form (25(OH)D) has a roughly 2–3 week half-life, so what you make accumulates and clears slowly: a good run of days lifts the line, a lazy stretch lets it drop. It's shown in the same unit as everything else (mcg or IU), on its own scale on the right, because a reserve is much larger than a single day. It saturates too: twice the sun doesn't bank twice the reserve, because the real response is curvilinear. Most importantly it is an estimate, not a measurement. The app models skin synthesis, which isn't the same as the 25(OH)D a lab measures in your blood. Watch its direction, not the exact figure. Full detail is under the ⓘ button, in The Model."),
        GlossaryEntry(id: "one-compartment", term: "One-compartment model",
                      definition: "The simplest pharmacokinetic model: picture the body as a single tank that a substance flows into (intake) and drains from at a rate proportional to how full it is (clearance). It's the standard first-order description of how 25(OH)D builds and clears, and what the history trend line is based on: a deliberate simplification of a body that really has fat stores, protein binding and feedback."),
        GlossaryEntry(id: "clear-sky-uv", term: "Clear-sky UV",
                      definition: "The UV index the sky would show with no cloud at all. The app uses it as a physical ceiling: when you manually correct the cloud cover, it works back from the clear-sky value, so your override can never push the UV higher than the sun could actually deliver at that moment. It's what stops a cloud tweak from inventing impossible UV numbers.")
    ]
}

// MARK: - Inline text with tappable glossary links

/// Renders body copy that may contain `[text](glossary://slug)` links (and
/// real http links). Glossary links are drawn gold + underlined; taps are
/// handled by the enclosing `.glossaryTaps()` container.
struct GlossaryText: View {
    let markdown: String
    var size: CGFloat = 14
    var opacity: Double = 0.92

    init(_ markdown: String, size: CGFloat = 14, opacity: Double = 0.92) {
        self.markdown = markdown
        self.size = size
        self.opacity = opacity
    }

    var body: some View {
        Text(attributed)
            .font(.system(size: size))
            .foregroundColor(.white.opacity(opacity))
            .tint(Color(hex: "f5c842"))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributed: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var a = try? AttributedString(markdown: markdown, options: options) else {
            return AttributedString(markdown)
        }
        for run in a.runs where run.link != nil {
            a[run.range].underlineStyle = .single
            a[run.range].foregroundColor = Color(hex: "f5c842")
        }
        return a
    }
}

// MARK: - Tap handling + definition presentation

private struct GlossaryModifier: ViewModifier {
    @State private var selected: GlossaryEntry?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "glossary", let e = Glossary.entry(url.host ?? "") {
                    selected = e
                    return .handled
                }
                return .systemAction   // real links open in the browser
            })
            .sheet(item: $selected) { entry in
                GlossaryDefinitionSheet(entry: entry)
            }
    }
}

extension View {
    /// Makes `glossary://slug` links inside this subtree open a definition card.
    func glossaryTaps() -> some View { modifier(GlossaryModifier()) }
}

private struct GlossaryDefinitionSheet: View {
    let entry: GlossaryEntry
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "6d7fc9"), Color(hex: "a9a3e0")],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                // Pinned header
                HStack(alignment: .top) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.top, 3)
                    Text(entry.term)
                        .font(.system(size: 20, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.white.opacity(0.7))
                    }
                }
                .foregroundColor(.white)

                // Scrollable definition — long entries don't get clipped
                ScrollView {
                    Text(entry.definition)
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.92))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 8)
                }
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
