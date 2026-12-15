import SwiftUI

// Step 3 of the Learn path: the life of vitamin D, told once at a single
// depth, then what a supplement does and doesn't replace.
//
// Merges what were two tellings of the same pathway ("The Basics" and "The
// Science" on the old Life of Vitamin D screen). The rates, charts and enzyme
// tables live in Deep Dive, which builds on this rather than repeating it.

struct JourneyTab: View {
    var body: some View {
        VStack(spacing: 16) {
            StageCard(icon: "sparkle.magnifyingglass",
                      title: "A molecule's journey",
                      body: "Most of what we call vitamin D happens out of sight, in a chain of steps that runs through four organs. Here's the whole trip, one stop at a time. Highlighted words open a short definition.")

            ForEach(Array(JourneyStop.all.enumerated()), id: \.offset) { i, stop in
                StageCard(icon: stop.icon,
                          title: "\(i + 1). \(stop.title)",
                          molecule: stop.molecule,
                          body: stop.body,
                          aside: stop.aside)
            }

            SectionLabel("Sun versus supplements")

            InfoCard(icon: "pills.fill", title: "So why not just take a pill?") {
                InfoText("Supplements work. They reliably raise your levels, and they matter for anyone who can't get enough sun: in winter, far from the equator, with darker skin, or indoors most of the day.\n\nBut a capsule joins this journey at stop 6, on its way to the liver, and skips everything before it. That turns out to matter in five ways.")
            }

            ForEach(SunVersusPill.all) { c in
                StageCard(icon: c.icon, title: c.title, body: c.body)
            }

            InfoCard(icon: "quote.closing", title: "The short version") {
                InfoText("Sunlight and vitamin D aren't the same thing. A capsule carries part of the parcel, not all of it.")
            }
        }
    }
}

private struct JourneyStop {
    let icon: String
    let title: String
    let molecule: String?
    let body: String
    var aside: String? = nil

    static let all: [JourneyStop] = [
        JourneyStop(icon: "arrow.branch",
                    title: "Built from the step before cholesterol",
                    molecule: "7-dehydrocholesterol (7-DHC)",
                    body: "You'll often hear that sunlight turns cholesterol into vitamin D. It's actually made from [7-DHC](glossary://7-dhc), the molecule your cells use one step before finishing cholesterol. An enzyme called [DHCR7](glossary://dhcr7) normally completes that last step, and vitamin D branches off just before it.\n\nThe step only runs one way, so [cholesterol from food](glossary://dietary-cholesterol) can't be turned back into 7-DHC.",
                    aside: "And this cholesterol, the kind every cell makes for itself, [isn't the \"high cholesterol\"](glossary://blood-cholesterol) a blood test reports."),
        JourneyStop(icon: "square.stack.3d.up.fill",
                    title: "Your skin keeps a supply ready",
                    molecule: nil,
                    body: "The outer layer of your skin has no blood vessels of its own, so it can't import finished building blocks. Instead it builds its own [sterols](glossary://sterol) from small nutrients that seep up from the layer below, including a standing pool of 7-DHC.\n\nThat pool sits in the living layers just beneath the surface: a light-sensitive stockpile, made on the spot, in the one organ that meets the sun.",
                    aside: "It was long assumed to thin with age, which would explain why older people make less vitamin D. A 2024 study that measured it directly found no difference between healthy older and younger adults. The Limits tab has more."),
        JourneyStop(icon: "sun.max.fill",
                    title: "Sunlight does the one thing your body can't",
                    molecule: "previtamin D3",
                    body: "Light at 295 to 300 nanometres, a narrow slice of [UVB](glossary://uvb), carries exactly the energy needed to break one bond in 7-DHC's ring and spring it open. The result is [previtamin D3](glossary://previtamin-d3), a [secosteroid](glossary://secosteroid): a steroid with one ring cut.\n\nNo enzyme in your body can do this. It's pure photochemistry, and it's the only reason sunshine is needed at all.",
                    aside: "The wavelengths that make vitamin D aren't quite the ones that burn you; each has its own [action spectrum](glossary://action-spectrum). That's why the app weights your dose by how high the sun sits rather than treating all UV alike."),
        JourneyStop(icon: "thermometer.medium",
                    title: "Your body heat finishes it",
                    molecule: "vitamin D3 (cholecalciferol)",
                    body: "Previtamin D3 isn't vitamin D yet. Over the following hours your body warmth slowly rearranges it into [vitamin D3](glossary://cholecalciferol), an [isomerisation](glossary://isomerisation) that needs heat, not light. Held in the orderly interior of your cell membranes, it happens about ten times faster than it would loose in a fluid.",
                    aside: "So you keep making vitamin D after you've come inside. The sun starts it, and your warmth finishes it over the next day or so."),
        JourneyStop(icon: "arrow.triangle.branch",
                    title: "The brake: why it levels off",
                    molecule: "lumisterol3 · tachysterol3",
                    body: "This is the plateau from Basics, up close. Under steady sunlight, previtamin D3 stops piling up and settles into a [photoequilibrium](glossary://photoequilibrium), where each new molecule made is matched by one diverted into [lumisterol3 or tachysterol3](glossary://photoproducts). The balance sits at only about 10 to 15% of your 7-DHC, and that's the ceiling the app models.\n\nThe overflow isn't wasted. As previtamin D3 is drawn off to become vitamin D3, the overflow can convert back, so it acts as a buffer. Skin enzymes also turn those two molecules into active compounds with protective roles of their own."),
        JourneyStop(icon: "drop.fill",
                    title: "Carried to the liver",
                    molecule: "vitamin D3 + binding protein",
                    body: "Vitamin D3 leaves the skin clipped to a carrier, [vitamin D binding protein](glossary://dbp), because fatty molecules don't dissolve well in blood. It seeps out gradually, so sunlight delivers a slow release over days rather than a spike."),
        JourneyStop(icon: "cross.case.fill",
                    title: "The liver makes the storage form",
                    molecule: "25(OH)D · calcifediol",
                    body: "The liver adds a [hydroxyl group](glossary://hydroxylation) to make [25(OH)D](glossary://25ohd), the storage form. It lasts in your blood for two to three weeks, and it's the number a blood test reports as \"your vitamin D level\".\n\nThat makes it a reserve tank rather than the working hormone. A single sunny weekend barely moves it; a habit kept up for weeks does. The line on the History chart estimates a version of this reserve."),
        JourneyStop(icon: "bolt.fill",
                    title: "The kidney switches it on",
                    molecule: "1,25(OH)₂D · calcitriol",
                    body: "When your body needs it, the kidney adds a second hydroxyl to make [calcitriol](glossary://calcitriol), the active hormone. Unlike the liver step, this one is tightly controlled, and calcitriol lasts only hours, so the body can retune it constantly.\n\nImmune cells, skin and other tissues make their own calcitriol too, for local use."),
        JourneyStop(icon: "dna",
                    title: "It talks to your genes",
                    molecule: "VDR · RXR",
                    body: "Calcitriol slips into cells and docks with its [receptor](glossary://vdr), which settles onto stretches of DNA and turns genes up or down: how much calcium your gut takes from food, whether your bones bank calcium or release it, how your immune system responds, and how cells grow and specialise.\n\nThat's why it behaves like a hormone rather than a nutrient. It isn't fuel; it's instructions."),
        JourneyStop(icon: "arrow.uturn.down",
                    title: "Then it tidies up",
                    molecule: "CYP24A1 → calcitroic acid",
                    body: "Finally, calcitriol switches on the very enzyme that dismantles it, and it's broken down and cleared. The hormone triggers its own removal, so the signal stays short and self-correcting.")
    ]
}

private struct SunVersusPill: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let body: String

    static let all: [SunVersusPill] = [
        SunVersusPill(icon: "shield.lefthalf.filled",
                      title: "Sun has a brake; capsules don't",
                      body: "The skin's ceiling caps how much you can make, however long you stay out. Swallowed vitamin D has no such limit, which is why too much is possible from capsules but not from sunshine."),
        SunVersusPill(icon: "chart.line.flattrend.xyaxis",
                      title: "A trickle, not a flood",
                      body: "Skin releases vitamin D slowly over days, bound to its carrier. A capsule is absorbed all at once, and a good share is stashed in body fat on the way past. Same molecule, very different delivery."),
        SunVersusPill(icon: "wand.and.stars",
                      title: "Light makes more than one thing",
                      body: "The overflow molecules from stop 5, and the active compounds made from them, come only from light. A capsule contains one of the several things sunshine makes."),
        SunVersusPill(icon: "heart.fill",
                      title: "Light does jobs vitamin D doesn't",
                      body: "UVA, which makes no vitamin D at all, releases nitric oxide stored in the skin, relaxing blood vessels and lowering blood pressure in controlled studies, independently of vitamin D. In mice prone to heart disease, UVB on the skin slowed the build-up of artery plaque by calming the immune response in vessel walls, a striking result still waiting to be tested in people. Morning daylight is also the strongest signal your body clock receives, setting the timing of sleep, alertness and hormones for the day.\n\nYou'll also see claims that the [red and infrared](glossary://infrared) in low sun helps your mitochondria. The mechanism is real in the laboratory, but the human evidence is still thin."),
        SunVersusPill(icon: "questionmark.circle.fill",
                      title: "The uncomfortable evidence",
                      body: "People with low vitamin D get more heart disease, diabetes and cancer, yet large trials giving out supplements have mostly failed to prevent them.\n\nThe leading explanation is that low vitamin D is often a sign of poor health and little time outdoors rather than the cause. If so, topping up the blood reading was never going to deliver what the sunshine was doing.")
    ]
}
