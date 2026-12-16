import SwiftUI

/// The app's time-of-day sky, shared by the main screen and its sheets so a
/// sheet never shows a different background from the screen behind it.
enum SkyGradient {
    /// Softer sky palette shared with the widgets: peach dawn → soft
    /// blue-violet midday → sunset/dusk. Keeps a subtle violet tint as
    /// SUNniDAY's signature without heavy purple.
    static func colors(at date: Date = Date()) -> [Color] {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let timeProgress = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60.0

        if timeProgress < 5 || timeProgress > 22 {
            // Night — soft dark indigo
            return [Color(hex: "1a2540"), Color(hex: "121a30")]
        } else if timeProgress < 7 {
            // Dawn — peach
            return [Color(hex: "e79a7c"), Color(hex: "f2b79c")]
        } else if timeProgress < 9 {
            // Sunrise — peach to soft blue
            return [Color(hex: "f2b79c"), Color(hex: "9db8e0")]
        } else if timeProgress < 11 {
            // Late morning — blue to soft violet
            return [Color(hex: "8fb0e2"), Color(hex: "a7a6dd")]
        } else if timeProgress < 16 {
            // Midday — soft blue-violet (SUNniDAY signature tint)
            return [Color(hex: "7f92d6"), Color(hex: "a9a3e0")]
        } else if timeProgress < 18 {
            // Afternoon — blue to peach
            return [Color(hex: "9db8e0"), Color(hex: "f2b79c")]
        } else if timeProgress < 20 {
            // Golden hour — warm peach to pink
            return [Color(hex: "f2a878"), Color(hex: "d76a86")]
        } else {
            // Dusk — pink to soft violet
            return [Color(hex: "c9557a"), Color(hex: "7a5fa8")]
        }
    }
}

/// A full-bleed sky background that follows the clock while it's showing.
struct SkyBackground: View {
    var startPoint: UnitPoint = .topLeading
    var endPoint: UnitPoint = .bottomTrailing

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            LinearGradient(colors: SkyGradient.colors(at: timeline.date),
                           startPoint: startPoint, endPoint: endPoint)
                .animation(.easeInOut(duration: 1.5), value: SkyGradient.colors(at: timeline.date))
        }
        .ignoresSafeArea()
    }
}
