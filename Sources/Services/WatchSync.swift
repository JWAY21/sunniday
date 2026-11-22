import Foundation
import WatchConnectivity

/// Sends the iPhone's settings to the watch app, so skin type, clothing,
/// sunscreen and birth year only need setting once.
///
/// One way only, and settings only. The watch runs sessions on its own and
/// writes them to Apple Health, which the iPhone already reads, so nothing
/// about a session needs to cross between the two devices.
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()

    private var pending: [String: Any]?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Replaces the context the watch reads on its next launch, or straight
    /// away if it's running. Held until the session is ready.
    func push(_ settings: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            pending = settings
            return
        }
        do {
            try session.updateApplicationContext(settings)
            pending = nil
        } catch {
            pending = settings
        }
    }

    /// Fires when a watch is paired or the watch app is installed or removed.
    /// The usual order is phone app first, watch app later, so without this
    /// the settings held back on launch were never sent: the watch kept its
    /// defaults until the next time a setting happened to change on the phone.
    func sessionWatchStateDidChange(_ session: WCSession) {
        guard let pending else { return }
        DispatchQueue.main.async { self.push(pending) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                 error: Error?) {
        guard state == .activated, let pending else { return }
        DispatchQueue.main.async { self.push(pending) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Happens when the user switches watches; reactivate for the new one.
        session.activate()
    }
}
