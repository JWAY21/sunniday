import SwiftUI

// Steps 1 and 2 of the Learn path: what vitamin D is, what the app shows, and
// the everyday factors that change it. Plain language throughout; anything
// deeper is left to a later tab and pointed to by name rather than repeated.

// MARK: - Step 1: Basics

struct BasicsTab: View {
    var body: some View {
        VStack(spacing: 16) {
            StageCard(icon: "sun.max.fill",
                      title: "Your skin makes vitamin D",
                      body: "Vitamin D isn't really a vitamin. Vitamins are things you have to eat, and your body makes this one itself. It's a [hormone](glossary://hormone): your skin starts it, your liver stores it, your kidney switches it on, and then it travels around the body telling genes what to do.\n\nThe starting signal is sunlight. A narrow band of ultraviolet called [UVB](glossary://uvb) reaches a molecule waiting in your skin and changes its shape, and everything else follows from that. Food and supplements can top you up, but sunlight is the route our bodies evolved with.\n\nThe Journey tab follows that molecule the whole way.")

            StageCard(icon: "shield.lefthalf.filled",
                      title: "Sun can burn you, but it can't overdose you",
                      body: "Your skin has a built-in brake. In the sun, the raw material for vitamin D converts quickly at first, then [levels off](glossary://photoequilibrium). Past that point, extra sunlight makes other harmless molecules instead of more vitamin D.\n\nSo twice as long outside doesn't give you twice the vitamin D, and you can't make a toxic amount from sunshine. The real risk is burning.\n\nSUNniDAY follows that curve. Watch a long session: the numbers climb fast, then flatten. Every session in a day shares the same ceiling, so a second outing earns less than the first, and the ceiling resets at midnight.")

            StageCard(icon: "timer",
                      title: "We count sunburn, not minutes",
                      body: "\"Twenty minutes of sun\" means nothing on its own. Twenty minutes at midday in summer and twenty minutes at 8am in winter are worlds apart.\n\nSo the app measures how much of a sunburn you've had. One full unit, an [MED](glossary://med) (minimal erythemal dose), is the amount that would leave your skin just faintly pink the next day. It already allows for the strength of the sun and for your skin type, which makes it a far fairer yardstick than the clock.\n\nThe start of the curve is the steepest part. Half a sunburn's worth of midday sun earns over a third of the most the day can give, and a full one about 60%. You get a good share of the benefit well before you'd burn.")

            InfoCard(icon: "iphone", title: "Reading the main screen") {
                VStack(alignment: .leading, spacing: 11) {
                    ScreenRow(label: "UV index",
                              text: "How strong the sun's burning UV is where you are, from a weather forecast. Max UVI is today's expected peak; after sunset it shows tomorrow's.")
                    ScreenRow(label: "Clouds",
                              text: "The forecast cloud cover. If the sky looks different, tap it and set what you see. It turns yellow while your correction is in use.")
                    ScreenRow(label: "Burn limit",
                              text: "Roughly how long until one sunburn unit at the current UV, for your skin type and sunscreen. It assumes sunscreen goes on thinner than the label's test, as it usually does, so SPF 30 counts as about five times longer, not thirty. Reapply every two hours and after swimming.")
                    ScreenRow(label: "Potential, or Rate",
                              text: "How fast you'd be making vitamin D right now if you stepped outside with the settings below. While you're tracking, it's labelled Rate. It falls as the sun lowers, and as the day's ceiling fills.")
                    ScreenRow(label: "Session and Today",
                              text: "Session is what the outing you're tracking has made so far. Today is the whole day: everything saved to Apple Health, plus any session in progress.")
                    ScreenRow(label: "Begin and Log Past",
                              text: "Begin starts tracking. Log Past records a session you forgot to start, using the real recorded UV for that time and place. Ending a session from the widget opens the app, so you can check the amount, correct the times, or discard it.")
                    ScreenRow(label: "Clothing, sunscreen, skin type",
                              text: "Set these to match you. They change both how fast you make vitamin D and how fast you'd burn.")
                    ScreenRow(label: "Units",
                              text: "Switches between IU and micrograms (mcg). 40 IU is 1 mcg.")
                    ScreenRow(label: "History and Settings",
                              text: "The chart button at the top right shows each day's vitamin D, with a line estimating the reserve you've built. The gear at the top left holds your year of birth; a red dot means it hasn't been set yet.")
                }
            }

            InfoCard(icon: "questionmark.circle.fill", title: "Estimates, not measurements") {
                InfoText("Nothing in SUNniDAY reads your skin or your blood. Every number is modelled from a weather forecast, your settings and published research. Treat it as a well-informed ballpark: good for comparing days and building habits, not a reading to act on medically.\n\nThe Limits tab sets out exactly what the model can't see.")
            }
        }
    }
}

/// A screen element and what it means.
private struct ScreenRow: View {
    let label: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.88))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Step 2: Your Sun

struct YourSunTab: View {
    var body: some View {
        VStack(spacing: 16) {
            StageCard(icon: "sun.haze.fill",
                      title: "Time of day matters most",
                      body: "When the sun sits low, its light crosses far more atmosphere to reach you, and the ozone up there is very good at absorbing exactly the short [UVB](glossary://uvb) that makes vitamin D. Longer-wavelength UV, called [UVA](glossary://uva), gets through far more easily. So early morning and late afternoon sun makes relatively little vitamin D, while still delivering plenty of UVA and visible light, which have benefits of their own.\n\nA rough field test is your shadow. If it's longer than you are tall, the sun is below 45° and vitamin D production is falling away fast. Around the middle of the day, when your shadow is shortest, the sun does the most for you.\n\nThe app follows the sun's true angle through the day and scales your vitamin D to match, down to almost nothing near the horizon.",
                      aside: "That doesn't make morning light worthless. It does other jobs for your body, covered at the end of the Journey.")

            StageCard(icon: "globe.asia.australia.fill",
                      title: "Season and latitude",
                      body: "The same geometry explains \"vitamin D winter\". The further you live from the equator, the lower the winter sun stays, and far enough out the midday sun never climbs high enough to make much at all, sometimes for months.\n\nNothing in the app is hard-coded for this. It falls straight out of the sun's angle where you are, so a winter week simply looks very different from a summer one in History.\n\nIn those months, food and supplements matter more, and it's worth talking to a doctor about them.")

            StageCard(icon: "person.2.fill",
                      title: "Skin tone changes the clock, not the ceiling",
                      body: "[Melanin](glossary://melanin) is natural sun protection. It absorbs UV before it reaches the vitamin D machinery, so darker skin needs considerably longer in the sun to reach the same point, and burns more slowly too.\n\nFor the same sunburn-equivalent dose, though, people of different skin tones make broadly similar amounts. Melanin changes how long it takes, not how much you can make in the end.\n\nThat's why your skin type setting matters: it sets the clock for both your vitamin D and your burn limit.")

            InfoCard(icon: "tshirt.fill", title: "Clothing and sunscreen") {
                InfoText("Vitamin D is made only where sun lands on skin, so the clothing setting really means \"how much of you is showing\". Shorts and a singlet expose far more than long sleeves.\n\nSunscreen blocks the same UVB that makes vitamin D. The app assumes it's applied the way it's tested, as a thick, even layer. Almost nobody uses that much, so in practice more gets through than the label suggests, and you probably make more vitamin D than the app shows while wearing it. Keep using it for the burn: that's the job it's there to do.")
            }

            InfoCard(icon: "cloud.sun.fill", title: "Clouds, shade, glass and water") {
                VStack(alignment: .leading, spacing: 8) {
                    Bullet("Clouds are in the forecast, but a forecast covers your area, not your patch of sky. If it looks different, tap the cloud figure on the main screen and correct it.")
                    Bullet("Shade from trees and buildings is invisible to the forecast. In shade you make less, often much less, than the app assumes.")
                    Bullet("Glass blocks UVB but lets UVA through. Sun through a window makes almost no vitamin D, though it still ages skin.")
                    Bullet("Water, sand and snow bounce extra UV onto you. The app doesn't add it, so near them you'll make more vitamin D, and burn sooner, than it shows.")
                }
            }

            InfoCard(icon: "birthday.cake.fill", title: "Age") {
                InfoText("Several studies find older adults make less vitamin D from the same sun, and the app can allow for that. Add your year of birth in Settings, the gear at the top left. Until you do, no age adjustment is made at all.\n\nWhether age itself is the cause is genuinely debated. It may be that older adults simply get less sun on less skin. The Limits tab has both sides.")
            }
        }
    }
}
