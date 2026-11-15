import Foundation
import WidgetKit

/// Applies actions the user took on the interactive widget while the app wasn't running.
///
/// The widget's AppIntents run in the extension process, so they can't drive
/// VitaminDCalculator directly. Instead they write commands into the shared
/// app-group defaults and the app reconciles them whenever it becomes active:
/// - `widgetClothingChanged` + `clothingLevel`: clothing cycled on the widget
/// - `pendingWidgetSessions`: sessions begun AND ended on the widget (or ended
///   there after being started in the app) — saved to Health as-is
/// - `widgetCommand` == "begin" + `sessionStartDate`: a session started on the
///   widget that is still running — adopted into live in-app accounting
enum WidgetSessionBridge {
    private static let suiteName = "group.jway21.sunniday.widget"

    static func reconcile(calculator: VitaminDCalculator,
                          healthManager: HealthManager,
                          uvService: UVService) {
        guard let shared = UserDefaults(suiteName: suiteName) else { return }

        // 1. Clothing cycled on the widget
        if shared.bool(forKey: "widgetClothingChanged") {
            // Use object(forKey:) — integer(forKey:) yields 0 for a missing key,
            // and 0 is a real level (.minimal), so an unreadable key would
            // silently reset the user's clothing to Minimal.
            if let raw = shared.object(forKey: "clothingLevel") as? Int,
               let level = ClothingLevel(rawValue: raw) {
                calculator.clothingLevel = level
            }
            shared.set(false, forKey: "widgetClothingChanged")
        }

        // 2. Sessions ended from the widget. The widget records the window; the
        //    app works out what it produced. The widget's own figure is only a
        //    linear rate × time guess (see settleWidgetSession) and is used
        //    solely as a ceiling-clamped fallback.
        if let pending = shared.array(forKey: "pendingWidgetSessions") as? [[String: Any]] {
            for record in pending {
                guard let estimate = record["amount"] as? Double,
                      let start = record["start"] as? Date,
                      estimate > 0 else { continue }
                let end = record["end"] as? Date ?? Date()

                // If the app still has its own copy of this session running,
                // drop it so it isn't saved twice. Done here rather than in the
                // task below, which can wait on the network: step 3 and the
                // widget's End link both go by whether a session is running.
                let liveDose = calculator.dropLiveCopy(ofWidgetSessionStartedAt: start)

                Task { @MainActor in
                    let amount = await calculator.settleWidgetSession(
                        from: start, to: end, widgetEstimate: estimate,
                        replacingDose: liveDose)
                    guard amount > 0 else {
                        calculator.refreshTodayTotals(forceWidget: true)
                        return
                    }
                    // Save to Health, then refresh the base from Health. Do NOT
                    // call addManualEntry here — that would add the amount to
                    // the session accumulator on top of the freshly-read Health
                    // base and double-count the banked session.
                    healthManager.saveVitaminD(amount: amount, date: start) { _ in
                        calculator.refreshTodayTotals(forceWidget: true)
                    }
                }
            }
            shared.removeObject(forKey: "pendingWidgetSessions")
        }

        // 3. A session begun on the widget that is still running
        if shared.string(forKey: "widgetCommand") == "begin",
           let start = shared.object(forKey: "sessionStartDate") as? Date,
           Calendar.current.isDateInToday(start),
           !calculator.isInSun {
            calculator.adoptWidgetSession(startDate: start, uvIndex: uvService.currentUV)
        }
        shared.removeObject(forKey: "widgetCommand")
    }
}
