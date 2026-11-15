import Foundation
import Combine
import CoreLocation
import HealthKit
import UserNotifications
import WidgetKit
import UIKit
import OSLog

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

class VitaminDCalculator: ObservableObject {
    @Published var isInSun = false
    @Published var clothingLevel: ClothingLevel = .light {
        didSet {
            UserDefaults.standard.set(clothingLevel.rawValue, forKey: "preferredClothingLevel")
        }
    }
    @Published var sunscreenLevel: SunscreenLevel = .none {
        didSet {
            UserDefaults.standard.set(sunscreenLevel.rawValue, forKey: "preferredSunscreenLevel")
        }
    }
    @Published var skinType: SkinType = .type3 {
        didSet {
            UserDefaults.standard.set(skinType.rawValue, forKey: "userSkinType")
            // Check if manually selected type matches HealthKit value
            if !isSettingFromHealth {
                checkIfMatchesHealthKitSkinType()
            }
        }
    }
    @Published var currentVitaminDRate: Double = 0.0
    @Published var sessionVitaminD: Double = 0.0
    @Published var sessionStartTime: Date?
    @Published var skinTypeFromHealth = false
    /// Erythemal dose accumulated this session — drives burn risk.
    @Published var cumulativeMEDFraction: Double = 0.0
    /// Vitamin-D-effective dose accumulated this session: the erythemal dose
    /// weighted per-increment by solar elevation and sunscreen. Integrated
    /// incrementally because those vary during a session — applying the current
    /// values to the whole session retroactively would (for example) zero out
    /// everything synthesised earlier once the sun sets.
    @Published var cumulativeVitaminDDose: Double = 0.0
    /// Year of birth, entered in the app.
    ///
    /// The model only ever uses age in whole years, so a full date of birth was
    /// more personal data than the calculation needs. Previously this was read
    /// from HealthKit's dateOfBirth, which put "Date of Birth" on the Health
    /// permission sheet for a one-decimal-place adjustment. A year is enough.
    @Published var birthYear: Int? = nil {
        didSet {
            if let year = birthYear {
                UserDefaults.standard.set(year, forKey: "birthYear")
            } else {
                UserDefaults.standard.removeObject(forKey: "birthYear")
            }
            // The age factor scales the live rate, so it has to be recomputed
            // here. The old HealthKit path did this from its completion
            // handler; without it the rate silently kept the previous age.
            updateVitaminDRate(uvIndex: lastUV)
        }
    }

    /// Age in whole years, derived from `birthYear`. Nil when unset, which
    /// leaves the age factor at 1.0.
    var userAge: Int? {
        guard let birthYear else { return nil }
        return Calendar.current.component(.year, from: Date()) - birthYear
    }
    @Published var currentUVQualityFactor: Double = 1.0
    @Published var currentAdaptationFactor: Double = 1.0
    
    private var timer: Timer?
    private var lastUV: Double = 0.0
    private var healthManager: HealthManager?
    private var isSettingFromHealth = false
    private weak var uvService: UVService?
    private var healthKitSkinType: SkinType?
    private var lastUpdateTime: Date?
    private var lastRateUpdateTime: Date?
    private var lastRateUV: Double = -1
    private let sharedDefaults = UserDefaults(suiteName: "group.jway21.sunniday.widget")
    private var appActiveObserver: NSObjectProtocol?
    private var appBackgroundObserver: NSObjectProtocol?
    private var wasTrackingBeforeBackground = false
    private var lastSessionSaveTime: Date?
    /// Manually logged amounts added during an active session. Kept separate so
    /// recomputing synthesis from the dose each tick can't wipe them.
    private var manualSessionAdjustment: Double = 0.0
    /// Ensures the approaching-burn notification fires once per session.
    private var hasWarnedApproachingBurn = false
    /// The day's accumulated dose at the moment this session began — the point
    /// on the shared daily curve this session starts climbing from.
    private var sessionStartDayDose: Double = 0
    /// Dose of a pending Log Past entry / adjusted window, committed on save.
    private var pendingLoggedDose: Double = 0
    private var pendingWindowDose: Double = 0
    private var lastWidgetUpdateTime: Date?
    private let widgetUpdateThrottle: TimeInterval = 60.0
    /// Today's total as last read from Health. Published so the main screen
    /// can refresh its Today figure as soon as a save lands, rather than on
    /// its next once-a-minute tick.
    @Published private(set) var todaysHealthBase: Double = 0.0
    private var lastHealthBaseRefreshTime: Date?
    private let healthBaseRefreshInterval: TimeInterval = 900.0 // 15 min
    #if DEBUG
    private var sessionInterval: OSSignpostIntervalState?
    private static let logger = Logger(subsystem: "com.jway.sunniday", category: "Calculator")
    private let signposter = OSSignposter(subsystem: "com.jway.sunniday", category: "Calculator")
    #endif
    
    // MARK: - Vitamin D synthesis model
    //
    // Dose is expressed as a fraction of an MED — the same unit the photobiology
    // literature uses — and synthesis SATURATES rather than accumulating
    // linearly:
    //
    //     D(m) = Dmax × (1 − e^(−k·m))        m = cumulative MED fraction
    //
    // The plateau reflects previtamin D3 reaching photoequilibrium at ~10–15%
    // conversion of 7-dehydrocholesterol, beyond which it photoisomerises to
    // lumisterol3 and tachysterol3 (Holick, Science 1981) — long assumed inert,
    // now known to yield bioactive metabolites, but they make no vitamin D.
    // That is the mechanism preventing vitamin D intoxication from prolonged
    // sun, so unbounded linear accumulation is not physiological.
    //
    // Calibration: Holick's figures are fluorescent-lamp derived, and solar UV
    // is ~1.32× more previtamin-D-effective per unit erythemal dose. We scale by
    // a deliberately conservative 1.25.
    //   Dmax = 20,000 × 1.25 = 25,000 IU (whole-body asymptote)
    //   k    = 0.92
    // Which reproduces the literature anchors:
    //   ¼ MED over ¼ body → ~1,280 IU   (Holick's rule ~1,000 lamp / ~1,250 solar)
    //   1 MED whole body  → ~15,000 IU  (Holick 10,000–25,000)
    private let vitaminDMaxIU = 25000.0
    private let vitaminDSaturationK = 0.92

    /// MED minutes at UV index 1 by Fitzpatrick type. Must match UVService.
    static let medMinutesAtUV1: [Int: Double] = [
        1: 150.0, 2: 250.0, 3: 425.0, 4: 600.0, 5: 850.0, 6: 1100.0
    ]
    
    init() {
        loadUserPreferences()
        setupAppLifecycleObservers()
        restoreActiveSession()
    }
    
    deinit {
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = appBackgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    func setHealthManager(_ healthManager: HealthManager) {
        self.healthManager = healthManager
        checkHealthKitSkinType()
        // Age is no longer read from Health; birthYear is set in the app.
        updateAdaptationFactor()
        // Prime today's base from Health
        refreshTodaysHealthBase(force: true)
    }
    
    func setUVService(_ uvService: UVService) {
        self.uvService = uvService
    }
    
    private func getSafeMinutes() -> Int {
        guard let uvService = uvService else { return 60 }
        return uvService.burnTimeMinutes[skinType.rawValue] ?? 60
    }
    
    private func loadUserPreferences() {
        if let savedClothingLevel = UserDefaults.standard.object(forKey: "preferredClothingLevel") as? Int,
           let clothing = ClothingLevel(rawValue: savedClothingLevel) {
            clothingLevel = clothing
        }
        
        if let savedSunscreenLevel = UserDefaults.standard.object(forKey: "preferredSunscreenLevel") as? Int,
           let sunscreen = SunscreenLevel(rawValue: savedSunscreenLevel) {
            sunscreenLevel = sunscreen
        }
        
        if let savedSkinType = UserDefaults.standard.object(forKey: "userSkinType") as? Int,
           let skin = SkinType(rawValue: savedSkinType) {
            skinType = skin
        }
        
        if let savedYear = UserDefaults.standard.object(forKey: "birthYear") as? Int {
            birthYear = savedYear
        } else if let legacyAge = UserDefaults.standard.object(forKey: "userAge") as? Int {
            // Existing installs stored an age derived from HealthKit's date of
            // birth. Convert once so those users keep their age factor without
            // being asked again, then drop the old key.
            birthYear = Calendar.current.component(.year, from: Date()) - legacyAge
            UserDefaults.standard.removeObject(forKey: "userAge")
        } else {
            birthYear = nil
        }
    }
    
    private func setupAppLifecycleObservers() {
        appBackgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            // Save tracking state and pause timer
            self.wasTrackingBeforeBackground = self.isInSun
            if self.isInSun {
                // Save session state before going to background
                self.saveActiveSession()
                self.timer?.invalidate()
                self.timer = nil
            }
        }
        
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            // Resume timer if was tracking
            if self.wasTrackingBeforeBackground && self.isInSun && self.timer == nil {
                // Resume with 1-second timer
                self.timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                    guard let self = self else { return }
                    let currentUV = self.lastUV
                    self.updateVitaminD(uvIndex: currentUV)
                }
                // Update immediately. The stretch spent in the background is
                // banked from its own hourly UV, not all at the one reading
                // held when the app was left.
                Task { @MainActor in await self.catchUp() }
            }
        }
    }
    
    func startSession(uvIndex: Double) {
        guard isInSun else { return }
        
        // Only reset session data if we're starting a new session (not resuming)
        if sessionStartTime == nil {
            sessionStartTime = Date()
            sessionVitaminD = 0.0
            cumulativeMEDFraction = 0.0
            cumulativeVitaminDDose = 0.0
            manualSessionAdjustment = 0.0
            hasWarnedApproachingBurn = false
            sessionStartDayDose = todaysDose   // pick up where the day left off
            lastUpdateTime = Date()
        }
        
        lastUV = uvIndex

        // Save initial session state
        saveActiveSession()
        writeSessionState()
        #if DEBUG
        let state = signposter.beginInterval("Session")
        sessionInterval = state
        Self.logger.debug("Session start UV=\(uvIndex, privacy: .public)")
        #endif
        
        // Update every second for real-time display. Invalidate first: this
        // is also called for a session that is already running (restored at
        // launch, or just adopted from the widget), and replacing the
        // reference alone left the old timer firing for the life of the app.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            // Use the current UV from UVService, not lastUV
            let currentUV = self.lastUV
            // updateVitaminD advances the MED dose and derives synthesis from it.
            self.updateVitaminD(uvIndex: currentUV)
        }
        
        updateVitaminDRate(uvIndex: uvIndex)
    }
    
    func stopSession() {
        timer?.invalidate()
        timer = nil
        sessionStartTime = nil
        cumulativeMEDFraction = 0.0
        cumulativeVitaminDDose = 0.0
        manualSessionAdjustment = 0.0
        hasWarnedApproachingBurn = false
        
        // Cancel any pending burn warnings
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["burnWarning"])
        
        // Clear saved session state
        saveActiveSession()

        // Authoritative "not tracking" write, then refresh the rest
        writeSessionState()
        updateWidgetData(force: true)
        #if DEBUG
        if let state = sessionInterval {
            signposter.endInterval("Session", state)
            sessionInterval = nil
        }
        Self.logger.debug("Session stop")
        #endif
    }

    /// The single source that writes tracking flag + session start to the app
    /// group. Only the session lifecycle calls this, so periodic widget
    /// refreshes can never flip a widget-initiated session off.
    private func writeSessionState() {
        sharedDefaults?.set(isInSun, forKey: "isTracking")
        if isInSun, let start = sessionStartTime {
            sharedDefaults?.set(start, forKey: "sessionStartDate")
        } else {
            sharedDefaults?.removeObject(forKey: "sessionStartDate")
        }
    }

    func updateUV(_ uvIndex: Double) {
        lastUV = uvIndex
        updateVitaminDRate(uvIndex: uvIndex)
    }
    
    private func updateVitaminDRate(uvIndex: Double) {
        // Calculate UV quality factor based on time of day. This is also the hook
        // for the erythemal→previtamin-D action-spectrum correction: UV index is
        // erythemally weighted, and wavelengths above 330 nm drive erythema but
        // not vitamin D synthesis, so erythemal dose over-credits synthesis at
        // low solar elevation (Young et al., PNAS 2021).
        currentUVQualityFactor = calculateUVQualityFactor()

        // Instantaneous rate is the slope of the saturating curve at the dose
        // accumulated so far, converted to IU/hr. As a session progresses the
        // marginal rate falls — approaching photoequilibrium.
        let medPerHour = medFractionPerMinute(uvIndex: uvIndex) * 60.0
        currentVitaminDRate = marginalIUPerMED(atMEDFraction: todaysDose)
            * medPerHour
            * doseWeighting
            * yieldModifiers

        // Throttled widget update
        updateWidgetData()
    }
    
    private func updateVitaminD(uvIndex: Double) {
        guard isInSun else { return }
        
        let now = Date()

        // Calculate actual time elapsed since last update (should be ~1 second)
        let elapsed = lastUpdateTime.map { now.timeIntervalSince($0) } ?? 1.0
        lastUpdateTime = now

        // Advance the dose FIRST — synthesis is a function of it. Uses real
        // elapsed time so a stuttering timer can't skew it.
        if uvIndex > 0 {
            let deltaMED = medFractionPerMinute(uvIndex: uvIndex) * (elapsed / 60.0)
            cumulativeMEDFraction += deltaMED
            // Weight this increment by the conditions during it, then bank it
            // into both the session and the shared daily accumulator.
            let deltaDose = deltaMED * doseWeighting
            cumulativeVitaminDDose += deltaDose
            todaysDose += deltaDose
            checkBurnWarning()
        }

        // Recalculate rate only when UV changed meaningfully or quality factor needs refresh (~60s)
        let uvChanged = abs(uvIndex - lastRateUV) > 0.01
        let needsQualityRefresh = lastRateUpdateTime == nil || now.timeIntervalSince(lastRateUpdateTime!) >= 60.0
        if uvChanged || needsQualityRefresh {
            updateVitaminDRate(uvIndex: uvIndex)
            lastRateUpdateTime = now
            lastRateUV = uvIndex
        }

        // Recompute from the dose rather than integrating a rate — this is what
        // makes synthesis saturate toward photoequilibrium instead of climbing
        // linearly for as long as the session runs.
        sessionVitaminD = incrementIU(from: sessionStartDayDose,
                                     to: todaysDose,
                                     modifiers: yieldModifiers)
            + manualSessionAdjustment

        // Save session state every 10 seconds
        if lastSessionSaveTime == nil || now.timeIntervalSince(lastSessionSaveTime!) >= 10.0 {
            saveActiveSession()
            lastSessionSaveTime = now
        }
        
        // Throttled widget update
        updateWidgetData()
    }
    
    func toggleSunExposure(uvIndex: Double) {
        isInSun.toggle()
        #if DEBUG
        Self.logger.debug("Toggle exposure -> isInSun=\(self.isInSun, privacy: .public) UV=\(uvIndex, privacy: .public)")
        #endif
        
        if isInSun {
            startSession(uvIndex: uvIndex)
        } else {
            stopSession()
        }
    }
    
    /// Adopt a session that was started from the widget while the app was closed.
    func adoptWidgetSession(startDate: Date, uvIndex: Double) {
        guard !isInSun else { return }
        isInSun = true
        // Begin a genuinely fresh session, then backdate it. Setting the start
        // time first made startSession skip its initialisation, so an adopted
        // session inherited the previous session's starting day-dose and its
        // total silently included that earlier session's synthesis again.
        sessionStartTime = nil
        startSession(uvIndex: uvIndex)
        sessionStartTime = startDate

        // Credit the time since the widget's Begin from that stretch's real
        // hourly UV. Left to the first tick, the whole gap was credited at the
        // one UV reading on hand when the app next opened: a session begun at
        // noon and picked up at dusk was credited entirely at dusk's near-zero
        // UV, so a long afternoon in the sun could record almost nothing.
        if !bankElapsedFromCachedUV(from: startDate, to: Date()) {
            // Not cached (the app hasn't fetched UV for today yet). Leave the
            // gap open and let the catch-up fetch that stretch's UV.
            lastUpdateTime = startDate
            Task { @MainActor in await self.catchUp() }
        }
        saveActiveSession()
        writeSessionState()
    }

    /// Bank [start, end] into the running session and the day from cached
    /// hourly UV, exactly as the per-second tick would have had it been running.
    /// Returns false, banking nothing, when that stretch's UV isn't cached.
    private func bankElapsedFromCachedUV(from start: Date, to end: Date) -> Bool {
        guard isInSun, end > start, let uvService = uvService else { return false }
        let points = uvService.historicalUVPoints(from: start, to: end, near: lastKnownLocation)
        guard points.count >= 2 else { return false }

        bank(windowDoses(over: points))
        lastUpdateTime = end
        return true
    }

    /// Add a dose to the running session and the day, as a tick does.
    private func bank(_ dose: (med: Double, weighted: Double)) {
        cumulativeMEDFraction += dose.med
        cumulativeVitaminDDose += dose.weighted
        todaysDose += dose.weighted
        sessionVitaminD = incrementIU(from: sessionStartDayDose,
                                      to: todaysDose,
                                      modifiers: yieldModifiers)
            + manualSessionAdjustment
        checkBurnWarning()
        updateVitaminDRate(uvIndex: lastUV)
    }

    /// Re-publish the session state to the widget. Used when the widget asked
    /// to end a session the app has no record of running (one begun on the
    /// widget on an earlier day, which is deliberately not adopted), so the
    /// widget isn't left showing an End button that can never end anything.
    func syncWidgetSessionState() {
        writeSessionState()
        updateWidgetData(force: true)
    }

    /// Bring a running session's total up to this moment.
    ///
    /// A stretch the timer was not running for (the app was suspended, was
    /// relaunched mid-session, or the session was begun on the widget) is
    /// banked from that stretch's own hourly UV: the cache first, then the
    /// archive. Left to a single tick it was credited entirely at whatever
    /// reading was on hand. A session begun at noon and opened at dusk was
    /// credited at dusk's UV; one opened on a cold launch, before the first
    /// fetch returned, was credited at zero and silently lost.
    ///
    /// Concurrent callers share one catch-up, so the widget's End link can
    /// await the one adoption already started.
    @MainActor
    func catchUp() async {
        if let running = catchUpTask {
            await running.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performCatchUp()
        }
        catchUpTask = task
        await task.value
        catchUpTask = nil
    }

    private var catchUpTask: Task<Void, Never>?

    @MainActor
    private func performCatchUp() async {
        guard isInSun else { return }
        let now = Date()
        guard let last = lastUpdateTime,
              now.timeIntervalSince(last) > Self.catchUpGapThreshold else {
            updateVitaminD(uvIndex: lastUV)
            return
        }
        if bankElapsedFromCachedUV(from: last, to: now) {
            saveActiveSession()
            return
        }

        // Not cached. Claim the gap now, so the timer's next tick doesn't
        // credit it at a single reading while the archive is being asked.
        let session = sessionStartTime
        lastUpdateTime = now
        var points: [(Date, Double)] = []
        if let uvService = uvService, let location = lastKnownLocation {
            points = await uvService.archivedHourlyUV(from: last, to: now, near: location)
        }
        // The session may have been ended or replaced while that was awaited.
        guard isInSun, sessionStartTime == session else { return }

        if points.count >= 2 {
            bank(windowDoses(over: points))
        } else {
            // No UV to be had for the stretch (offline, say). Credit it at the
            // reading on hand, as the tick would have.
            let med = medFractionPerMinute(uvIndex: lastUV) * now.timeIntervalSince(last) / 60.0
            bank((med: med, weighted: med * doseWeighting))
        }
        saveActiveSession()
    }

    /// Longest gap between ticks still credited at the single last UV reading.
    /// Anything longer means the timer was not running, and is integrated from
    /// hourly UV instead.
    private static let catchUpGapThreshold: TimeInterval = 60

    /// End the in-app session without saving — used when a widget End action
    /// already produced the authoritative record for the same session.
    /// Drop the app's own copy of a session without touching the day's dose.
    ///
    /// Used when the widget has already finalised and saved the same session:
    /// the exposure genuinely happened, so the banked dose must stay.
    func discardActiveSession() {
        guard isInSun else { return }
        // Cleared before isInSun flips. A non-zero total with tracking off is
        // what the main screen reads as "a session just ended, review it", so
        // leaving it set presented the completion sheet for a session that no
        // longer exists, and kept it in the widget's total for today on top of
        // the copy saved to Health.
        sessionVitaminD = 0
        isInSun = false
        stopSession()
    }

    /// Drop the app's own running copy of a session the widget has ended, and
    /// return the dose that copy banked into the day (0 when there is no such
    /// copy). `settleWidgetSession` replaces that dose with the window's own.
    ///
    /// Synchronous, and separate from the settling, because settling can wait
    /// on the UV archive. Left until then, the copy still counted as a running
    /// session for everything that ran in between: a newer session begun on the
    /// widget was not adopted, and the widget's End link opened the review
    /// screen for a session that was about to be saved without it.
    func dropLiveCopy(ofWidgetSessionStartedAt start: Date) -> Double {
        guard isInSun,
              let appStart = sessionStartTime,
              abs(appStart.timeIntervalSince(start)) < 120 else { return 0 }
        let banked = max(0, todaysDose - sessionStartDayDose)
        discardActiveSession()
        return banked
    }

    /// End a session and un-bank everything it accrued.
    ///
    /// For the user explicitly discarding one ("End and Don't Save"), which
    /// means the exposure should not count at all. The daily accumulator drives
    /// the saturation curve, so leaving it advanced suppressed every later
    /// estimate that day while nothing had been recorded: a Begin tapped by
    /// accident and noticed hours later left the app reporting a small fraction
    /// of the true rate, with no way for anyone to see why or undo it.
    ///
    /// sessionStartDayDose is persisted alongside the active session, so this
    /// still restores correctly if the app was relaunched mid-session.
    func discardSessionAndUnbankDose() {
        guard isInSun else { return }
        todaysDose = sessionStartDayDose
        sessionVitaminD = 0
        isInSun = false
        stopSession()
        // The rate is a function of the day's dose, so it has to be recomputed
        // now that the dose has been rolled back.
        updateVitaminDRate(uvIndex: lastUV)
    }

    /// Record a manually logged session.
    ///
    /// - Parameter date: when the logged exposure actually happened. Sun from an
    ///   earlier day has no bearing on today's photoequilibrium or on a session
    ///   in progress, so it must not advance either. Logging a session from
    ///   three days ago used to suppress today's rate and inflate the running
    ///   session's total. Health still receives it either way; the caller
    ///   handles that separately.
    func addManualEntry(amount: Double, on date: Date = Date()) {
        guard Calendar.current.isDateInToday(date) else {
            pendingLoggedDose = 0
            updateWidgetData(force: true)
            return
        }
        // The entry is its own Health record, and Today is read from Health.
        // It used to be added to the session total as well, which is shown on
        // top of the Health figure: with no session running to clear it, a
        // logged entry counted twice in Today (and on the widget) and sat in
        // the Session tile until the next session began.
        commitLoggedDose()

        // Update widget data to reflect the new total
        updateWidgetData(force: true)
    }
    
    /// Vitamin-D-weighted dose for one stretch of a logged session: the MED
    /// fraction accrued, weighted by that stretch's sun-angle quality and by
    /// sunscreen, exactly as a live tick banks it. Sum these across the whole
    /// session and convert the total once with `loggedSessionIU`.
    func loggedDose(uvIndex: Double, exposureMinutes: Double,
                    qualityFactor: Double, sunscreenLevel: SunscreenLevel) -> Double {
        guard uvIndex > 0, exposureMinutes > 0,
              let medAtUV1 = Self.medMinutesAtUV1[skinType.rawValue], medAtUV1 > 0
        else { return 0 }
        return (uvIndex / medAtUV1) * exposureMinutes
            * qualityFactor * sunscreenLevel.uvTransmissionFactor
    }

    /// What a logged session's total dose synthesises, placed on the right
    /// day's curve, and staged for `commitLoggedDose`.
    ///
    /// The dose has to be summed across the session before it meets the curve.
    /// Log Past used to convert each hourly stretch separately, each from the
    /// same starting point, so the curve restarted every hour and a long session
    /// never saturated: a five-hour log could exceed the most a whole day can
    /// produce. It also staged only the last stretch's dose for banking.
    ///
    /// A session today sits on top of the dose already banked today. An earlier
    /// day's accumulator isn't kept, so its curve starts fresh, rather than from
    /// today's dose as it used to.
    func loggedSessionIU(totalDose: Double, clothingLevel: ClothingLevel, on date: Date) -> Double {
        let dose = max(0, totalDose)
        let base = Calendar.current.isDateInToday(date) ? todaysDose : 0
        pendingLoggedDose = dose
        let modifiers = clothingLevel.exposureFactor * ageFactor * currentAdaptationFactor
        return incrementIU(from: base, to: base + dose, modifiers: modifiers)
    }

    /// Commit a Log Past entry's dose into the day once it's actually saved.
    func commitLoggedDose() {
        todaysDose += pendingLoggedDose
        pendingLoggedDose = 0
    }

    /// Commit an adjusted session window, replacing this session's contribution
    /// to the day rather than adding to it.
    func commitAdjustedSessionWindow() {
        guard pendingWindowDose > 0 else { return }
        todaysDose = sessionStartDayDose + pendingWindowDose
        pendingWindowDose = 0
    }
    
    private func checkHealthKitSkinType() {
        healthManager?.getFitzpatrickSkinType { [weak self] hkSkinType in
            guard let self = self, let hkSkinType = hkSkinType else { return }
            
            // Map HealthKit Fitzpatrick skin type to our SkinType enum
            let mappedSkinType: SkinType?
            switch hkSkinType {
            case .I:
                mappedSkinType = .type1
            case .II:
                mappedSkinType = .type2
            case .III:
                mappedSkinType = .type3
            case .IV:
                mappedSkinType = .type4
            case .V:
                mappedSkinType = .type5
            case .VI:
                mappedSkinType = .type6
            case .notSet:
                mappedSkinType = nil
            @unknown default:
                mappedSkinType = nil
            }
            
            // Store the HealthKit skin type for comparison
            self.healthKitSkinType = mappedSkinType
            
            // If we got a valid skin type from Health, use it
            if let mappedSkinType = mappedSkinType {
                self.isSettingFromHealth = true
                self.skinType = mappedSkinType
                self.skinTypeFromHealth = true
                self.isSettingFromHealth = false
            } else {
                self.skinTypeFromHealth = false
            }
        }
    }
    

    
    private func checkIfMatchesHealthKitSkinType() {
        // If user manually selects the same skin type as HealthKit, show the heart icon
        if let healthKitType = healthKitSkinType, healthKitType == skinType {
            skinTypeFromHealth = true
        } else {
            skinTypeFromHealth = false
        }
    }
    
    // MARK: - Synthesis model helpers

    /// Whole-body vitamin D (IU) synthesised at a cumulative MED fraction,
    /// before body-surface and physiological modifiers.
    private func synthesisedIU(atMEDFraction m: Double) -> Double {
        vitaminDMaxIU * (1 - exp(-vitaminDSaturationK * max(0, m)))
    }

    /// Marginal synthesis per additional MED fraction — the slope of the
    /// saturating curve, used for the live "potential" rate display.
    private func marginalIUPerMED(atMEDFraction m: Double) -> Double {
        vitaminDMaxIU * vitaminDSaturationK * exp(-vitaminDSaturationK * max(0, m))
    }

    /// Vitamin D synthesis decreases with age as cutaneous 7-dehydrocholesterol
    /// declines (~25% of youthful capacity by 70). Only applied when we have age.
    /// Declines linearly from full capacity at 20 to a 25% floor at 70 — a
    /// slope of 1.5%/year, so the ramp actually reaches the floor.
    ///
    /// (The previous 1%/year slope only reached 50% by 70 and was then clamped
    /// straight to 25%, which meant a 70th birthday halved the estimate
    /// overnight.) Note the age decline itself is contested — see the info
    /// screen's limitations.
    private var ageFactor: Double {
        guard let age = userAge else { return 1.0 }
        let declined = 1.0 - Double(age - 20) * 0.015
        return min(1.0, max(0.25, declined))
    }

    /// Weights an erythemal dose increment into a vitamin-D-effective one.
    /// Both terms describe how much vitamin-D-active UV actually reaches the
    /// skin *at this moment*, so they belong in the dose, not the output.
    private var doseWeighting: Double {
        currentUVQualityFactor * sunscreenLevel.uvTransmissionFactor
    }

    /// Scales the synthesised total: how much skin is exposed and how well it
    /// converts. These change rarely within a session, so applying them to the
    /// total is fine.
    ///
    /// There is deliberately NO skin-pigment term here. MED already encodes
    /// phototype — type VI takes ~7× longer to reach 1 MED than type I — and
    /// per MED, synthesis is broadly comparable across pigmentation (Holick,
    /// Science 1981: "skin pigment is not an essential regulator"). Applying
    /// `skinType.vitaminDFactor` on top would double-count melanin, compounding
    /// to a ~44× penalty for type VI.
    private var yieldModifiers: Double {
        clothingLevel.exposureFactor * ageFactor * currentAdaptationFactor
    }

    // MARK: - Daily dose: the plateau belongs to the day, not the session
    //
    // Photoequilibrium is a property of your skin over a day — the 7-DHC pool
    // and its ceiling don't reset because you came inside for lunch. So the
    // saturating curve is shared across every session in a day: a later session
    // starts where the earlier one left off and earns the flatter part of the
    // curve. Without this, three 1-MED sessions would yield 45,111 IU against
    // 23,418 IU for the same dose taken in one stretch — and would sail past
    // D_max, contradicting the whole "sunlight can't overdose you" claim.

    private static let dayDoseKey = "todaysVitaminDDose"
    private static let dayDoseStampKey = "todaysVitaminDDoseDate"

    /// Cumulative vitamin-D-weighted dose accrued today. Resets at local
    /// midnight (a simplification — real recovery is gradual over ~a day).
    var todaysDose: Double {
        get {
            let d = UserDefaults.standard
            guard let stamp = d.object(forKey: Self.dayDoseStampKey) as? Date,
                  Calendar.current.isDateInToday(stamp) else { return 0 }
            return d.double(forKey: Self.dayDoseKey)
        }
        set {
            let d = UserDefaults.standard
            d.set(max(0, newValue), forKey: Self.dayDoseKey)
            d.set(Date(), forKey: Self.dayDoseStampKey)
        }
    }

    /// Synthesis earned by moving along the shared daily curve from `d0` to `d1`.
    private func incrementIU(from d0: Double, to d1: Double, modifiers: Double) -> Double {
        max(0, synthesisedIU(atMEDFraction: d1) - synthesisedIU(atMEDFraction: d0)) * modifiers
    }

    /// Re-integrate synthesised vitamin D (IU) over an arbitrary window earlier
    /// today, using that day's cached hourly UV and the solar-elevation
    /// weighting — the same kinetics a live session uses.
    ///
    /// This replaces linearly scaling a logged session's amount by its duration.
    /// Linear scaling credits every added minute at the tracked-period rate, so
    /// extending a session back into weaker morning sun (lower UV, low sun angle)
    /// over-counts badly, and it ignores the saturation plateau. Integrating the
    /// real per-hour UV and elevation quality fixes both.
    ///
    /// Returns 0 when the day's UV isn't cached (caller should fall back).
    func synthesisedIU(from start: Date, to end: Date) -> Double {
        guard end > start, let uvService = uvService else { return 0 }

        let points = uvService.historicalUVPoints(from: start, to: end, near: lastKnownLocation)
        guard points.count >= 2 else { return 0 }

        let dose = windowDose(over: points)
        // Measured from where this session began on the day's curve, so an
        // adjusted window replaces (not stacks on) its own contribution.
        pendingWindowDose = dose
        return incrementIU(from: sessionStartDayDose,
                           to: sessionStartDayDose + dose,
                           modifiers: yieldModifiers)
    }

    /// The last location the app resolved, for looking up UV after the fact.
    private var lastKnownLocation: CLLocation? {
        let lat = UserDefaults.standard.double(forKey: "lastKnownLatitude")
        let lon = UserDefaults.standard.double(forKey: "lastKnownLongitude")
        return (lat != 0 || lon != 0) ? CLLocation(latitude: lat, longitude: lon) : nil
    }

    /// Vitamin-D-weighted MED dose over an hourly UV timeline, integrated
    /// trapezoidally with the same per-increment weighting a live session banks
    /// (`doseWeighting`): solar elevation quality and sunscreen.
    ///
    /// Sunscreen was previously missing here, so re-integrating an SPF 50
    /// session after editing its start time credited it as if bare-skinned,
    /// roughly fifty times over.
    private func windowDose(over points: [(Date, Double)]) -> Double {
        windowDoses(over: points).weighted
    }

    /// Both quantities a live tick advances: raw MED fraction, which drives
    /// the burn warning, and the vitamin-D-weighted dose, which drives synthesis.
    private func windowDoses(over points: [(Date, Double)]) -> (med: Double, weighted: Double) {
        guard points.count >= 2,
              let medAtUV1 = Self.medMinutesAtUV1[skinType.rawValue], medAtUV1 > 0
        else { return (0, 0) }

        // Keep the same manual cloud override the session tracked with.
        let overrideFactor = uvService?.cloudOverrideFactor ?? 1.0
        let sunscreen = sunscreenLevel.uvTransmissionFactor

        var med = 0.0
        var weighted = 0.0
        for i in 0..<(points.count - 1) {
            let (t0, uv0) = points[i]
            let (t1, uv1) = points[i + 1]
            let minutes = t1.timeIntervalSince(t0) / 60.0
            guard minutes > 0 else { continue }
            let mid = t0.addingTimeInterval(t1.timeIntervalSince(t0) / 2)
            let uv = ((uv0 + uv1) / 2.0) * overrideFactor
            // Sun times aren't loaded until the first UV fetch returns, and
            // widget sessions are adopted and settled at launch, before it
            // does. Fall back as the live tick does rather than to full
            // credit, which counted early-morning and evening sun as midday's.
            let quality = solarElevationDegrees(at: mid)
                .map { vitaminDQualityFactor(forElevationDegrees: $0) }
                ?? legacyTimeOfDayQualityFactor(at: mid)
            let stepMED = (uv / medAtUV1) * minutes
            med += stepMED
            weighted += stepMED * quality * sunscreen
        }
        return (med, weighted)
    }

    /// The most vitamin D the rest of the day's curve can still yield from
    /// `base`, under the current modifiers: the integral of the curve from
    /// `base` to infinity.
    ///
    /// Anything that estimates an amount without integrating the curve itself
    /// must be clamped to this. Otherwise it can record a day the model says is
    /// physically impossible, which is exactly how a single widget session came
    /// to write ~600 mcg to Health against a 500 mcg ceiling.
    private func headroomIU(from base: Double) -> Double {
        vitaminDMaxIU * exp(-vitaminDSaturationK * max(0, base)) * yieldModifiers
    }

    /// Ceiling for the session currently being finalised, for callers that
    /// fall back to scaling an amount rather than integrating it.
    var sessionHeadroomIU: Double { headroomIU(from: sessionStartDayDose) }

    /// Work out what a session ended from the widget really produced, bank it
    /// into the day, and return the IU to save to Health.
    ///
    /// The widget extension can't run this model, so its own figure is the last
    /// in-app rate multiplied by elapsed time: a straight line with no
    /// saturation and no sunset. A session begun at noon and ended from the
    /// widget hours later was credited every hour at the midday rate, and the
    /// app saved that to Health unchecked. This recomputes the window from real
    /// hourly UV instead, falling back to the widget's figure (clamped to the
    /// day's ceiling) only when no UV can be found for the window at all.
    ///
    /// - Parameter liveDose: what the app's own copy of this session had banked
    ///   into the day before it was dropped (`dropLiveCopy`). That dose belongs
    ///   to this same window, so the settled dose replaces it rather than
    ///   stacking on top of it.
    @MainActor
    func settleWidgetSession(from start: Date, to end: Date, widgetEstimate: Double,
                             replacingDose liveDose: Double = 0) async -> Double {
        let isToday = Calendar.current.isDateInToday(start)

        var points: [(Date, Double)] = []
        if end > start, let uvService = uvService {
            points = uvService.historicalUVPoints(from: start, to: end, near: lastKnownLocation)
            if points.count < 2, let location = lastKnownLocation {
                points = await uvService.archivedHourlyUV(from: start, to: end, near: location)
            }
        }
        let hasUV = points.count >= 2

        guard isToday else {
            // A past day's own accumulator isn't kept, so start its curve fresh.
            guard hasUV else { return min(max(0, widgetEstimate), headroomIU(from: 0)) }
            return incrementIU(from: 0, to: windowDose(over: points), modifiers: yieldModifiers)
        }

        // Where this window starts on today's curve. Read only now, after the
        // archive fetch: that can suspend, and another settled record or a
        // running session may have banked dose in the meantime, which a figure
        // captured beforehand would then overwrite.
        //
        // If a different session is running (one adopted from the widget, or
        // begun in the app since), this window came before it, so it takes that
        // session's place on the curve and the session moves along by the same
        // amount. Banked on top instead, the running session's total, measured
        // from its start to the day's dose, would absorb this window's dose and
        // save it to Health a second time.
        let otherSessionRunning = isInSun
        let base = max(0, (otherSessionRunning ? sessionStartDayDose : todaysDose) - liveDose)

        let amount: Double
        let dose: Double
        if hasUV {
            dose = windowDose(over: points)
            amount = incrementIU(from: base, to: base + dose, modifiers: yieldModifiers)
        } else {
            amount = min(max(0, widgetEstimate), headroomIU(from: base))
            // The amount still has to move the day along its curve, or later
            // sessions today would start from too low a point and the day could
            // total more than its ceiling. Keep what the app's own copy banked
            // if there was one; otherwise bank the dose the amount implies.
            dose = liveDose > 0 ? liveDose : doseYielding(amount, from: base)
        }

        let delta = dose - liveDose
        todaysDose += delta
        if otherSessionRunning {
            sessionStartDayDose = max(0, sessionStartDayDose + delta)
            saveActiveSession()
        }
        updateVitaminDRate(uvIndex: lastUV)
        return amount
    }

    /// The dose that yields `iu` when added at `base` on the day's curve: the
    /// inverse of `incrementIU`, for banking an amount that was estimated
    /// rather than integrated. Capped just short of the ceiling, where the
    /// inverse runs off to infinity.
    private func doseYielding(_ iu: Double, from base: Double) -> Double {
        let headroom = headroomIU(from: base)
        guard iu > 0, headroom > 0 else { return 0 }
        return -log(1 - min(iu / headroom, 0.999)) / vitaminDSaturationK
    }

    /// MED fraction accrued per minute of exposure at a given UV.
    private func medFractionPerMinute(uvIndex: Double) -> Double {
        guard uvIndex > 0,
              let medAtUV1 = Self.medMinutesAtUV1[skinType.rawValue],
              medAtUV1 > 0 else { return 0 }
        return uvIndex / medAtUV1
    }

    /// Warn once when approaching the burn threshold (80% MED). The dose itself
    /// is advanced in `updateVitaminD`, which owns the elapsed-time bookkeeping,
    /// so this only inspects it.
    private func checkBurnWarning() {
        guard isInSun, !hasWarnedApproachingBurn, cumulativeMEDFraction >= 0.8 else { return }
        hasWarnedApproachingBurn = true
        scheduleImmediateBurnWarning()
    }
    
    private func scheduleImmediateBurnWarning() {
        let content = UNMutableNotificationContent()
        content.title = "🔥 Approaching burn limit!"
        content.body = "You've reached 80% of your burn threshold. Consider seeking shade."
        content.sound = .default
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "burnWarning", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
    
    /// Vitamin-D-effective UV per unit erythemal UV, as a function of solar
    /// elevation.
    ///
    /// A low sun means a longer atmospheric path, which preferentially strips
    /// the short UVB that drives vitamin D synthesis while leaving the longer
    /// wavelengths that drive erythema. So an MED earned at 8am is worth far
    /// less vitamin D than one earned at midday — erythemally-weighted dose
    /// alone over-credits low sun (Young et al., PNAS 2021: "SED is a poor
    /// predictor of vitamin D synthesis").
    ///
    /// Normalised so 50°+ elevation is full synthesis: ~0.8 at 40°, ~0.5 at
    /// 30°, ~0.3 at 20°, ~0.1 at 10°, and nothing below the horizon. This is a
    /// deliberately simple approximation of the action-spectrum ratio.
    private func calculateUVQualityFactor() -> Double {
        let now = Date()
        guard let elevation = solarElevationDegrees(at: now) else {
            return legacyTimeOfDayQualityFactor(at: now)
        }
        return vitaminDQualityFactor(forElevationDegrees: elevation)
    }

    /// The elevation→yield curve itself. Exposed so the info screen can chart
    /// the exact function the model uses rather than re-deriving it.
    func vitaminDQualityFactor(forElevationDegrees elevation: Double) -> Double {
        guard elevation > 0 else { return 0.0 }   // sun below horizon
        let reference = sin(50.0 * .pi / 180.0)
        let ratio = sin(elevation * .pi / 180.0) / reference
        return min(1.0, pow(max(0.0, ratio), 1.5))
    }

    /// Synthesised IU for a given vitamin-D-effective dose, before yield
    /// modifiers. Exposed for the info screen's saturation chart.
    func synthesisCurveIU(atDose m: Double) -> Double {
        synthesisedIU(atMEDFraction: m)
    }

    /// The model's calibration constants, for display.
    var modelConstants: (dmax: Double, k: Double) { (vitaminDMaxIU, vitaminDSaturationK) }

    /// Solar elevation in degrees, or nil if we lack the location/sun times.
    ///
    /// Solar noon is taken as the midpoint of sunrise and sunset. Because those
    /// arrive from the API already in local time, that single step corrects for
    /// daylight saving, the location's longitude offset within its timezone,
    /// and the equation of time — all of which a clock-derived hour angle would
    /// get wrong (the previous hardcoded 13:00 solar noon was ~69 minutes late
    /// in Byron Bay outside DST).
    func solarElevationDegrees(at date: Date) -> Double? {
        guard let uvService = uvService,
              let sunrise = uvService.todaySunrise,
              let sunset = uvService.todaySunset,
              sunset > sunrise else { return nil }

        let solarNoon = Date(timeIntervalSince1970:
            (sunrise.timeIntervalSince1970 + sunset.timeIntervalSince1970) / 2.0)
        let hoursFromNoon = date.timeIntervalSince(solarNoon) / 3600.0

        // Solar declination — Cooper's equation, accurate to ~±0.5°
        let dayOfYear = Double(Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 172)
        let declination = 23.45 * sin(2.0 * .pi * (284.0 + dayOfYear) / 365.0)

        // Signed latitude: using the absolute value would invert the seasons
        // in the southern hemisphere.
        let lat = uvService.signedLatitude * .pi / 180.0
        let dec = declination * .pi / 180.0
        let hourAngle = 15.0 * hoursFromNoon * .pi / 180.0

        let sinElevation = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hourAngle)
        return asin(max(-1.0, min(1.0, sinElevation))) * 180.0 / .pi
    }

    /// Fallback for before sun times load. Assumes solar noon at 12:00 rather
    /// than the old 13:00, which was biased by daylight saving.
    private func legacyTimeOfDayQualityFactor(at date: Date) -> Double {
        let calendar = Calendar.current
        let t = Double(calendar.component(.hour, from: date))
            + Double(calendar.component(.minute, from: date)) / 60.0
        return max(0.1, min(1.0, exp(-abs(t - 12.0) * 0.2)))
    }
    
    private func updateAdaptationFactor() {
        healthManager?.getVitaminDHistory(days: 7) { [weak self] history in
            guard let self = self else { return }
            
            // Calculate average daily exposure over past 7 days
            let totalDays = 7.0
            let totalVitaminD = history.values.reduce(0, +)
            let averageDailyExposure = totalVitaminD / totalDays
            
            // Adaptation factor based on recent exposure
            // Low exposure (0-1000 IU/day avg) → 0.8x
            // Moderate exposure (5000 IU/day avg) → 1.0x  
            // High exposure (10000+ IU/day avg) → 1.2x
            let adaptationFactor: Double
            if averageDailyExposure < 1000 {
                adaptationFactor = 0.8
            } else if averageDailyExposure >= 10000 {
                adaptationFactor = 1.2
            } else {
                // Linear interpolation between 0.8 and 1.2
                adaptationFactor = 0.8 + (averageDailyExposure - 1000) / 9000 * 0.4
            }
            
            self.currentAdaptationFactor = adaptationFactor
            
            // Recalculate rate with new adaptation factor
            self.updateVitaminDRate(uvIndex: self.lastUV)
        }
    }
    
    private func refreshTodaysHealthBase(force: Bool = false) {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
        let now = Date()
        if !force, let last = lastHealthBaseRefreshTime, now.timeIntervalSince(last) < healthBaseRefreshInterval {
            return
        }
        healthManager?.readVitaminDIntake(from: startOfDay, to: endOfDay) { [weak self] total, _ in
            guard let self = self else { return }
            let changed = total != self.todaysHealthBase
            self.todaysHealthBase = total
            self.lastHealthBaseRefreshTime = Date()
            // The read is asynchronous, so whoever asked for it has already
            // written the widget's totals from the previous figure. Write them
            // again now that the real one is in.
            if changed { self.updateWidgetData(force: true) }
        }
    }

    // Expose a public refresh for callers after Health writes
    func refreshTodayTotals(forceWidget: Bool = false) {
        refreshTodaysHealthBase(force: true)
        if forceWidget { updateWidgetData(force: true) }
    }

    private func updateWidgetData() { updateWidgetData(force: false) }

    private func updateWidgetData(force: Bool) {
        guard let uvService = uvService else { return }

        // Cache latest simple values for widget.
        // NOTE: isTracking / sessionStartDate are written ONLY by the session
        // lifecycle methods (writeSessionState), never here — otherwise a
        // periodic refresh could clobber a session the widget just started
        // before the app has reconciled it.
        // Don't clobber the widget's last-known UV with a transient 0 during a
        // cold launch (currentUV is 0.0 until the first fetch returns). A real
        // 0 — night, sun down — only counts once we've actually loaded data
        // (lastSuccessfulUpdate != nil), so night still correctly shows "No UV".
        if uvService.currentUV > 0 || uvService.lastSuccessfulUpdate != nil {
            sharedDefaults?.set(uvService.currentUV, forKey: "currentUV")
        }
        sharedDefaults?.set(currentVitaminDRate, forKey: "vitaminDRate")
        // The most one day can produce under the current settings. The widget
        // estimates a running session as rate × time, a straight line, and
        // caps it at this so a long session can't show an impossible figure.
        sharedDefaults?.set(headroomIU(from: 0), forKey: "dayCeilingIU")
        // Don't clobber a clothing change made on the widget that the app
        // hasn't reconciled yet — same race as isTracking above, where a
        // periodic refresh would overwrite the widget's fresh value.
        if sharedDefaults?.bool(forKey: "widgetClothingChanged") != true {
            sharedDefaults?.set(clothingLevel.rawValue, forKey: "clothingLevel")
        }
        sharedDefaults?.set(UserDefaults.standard.bool(forKey: "usesMCG"), forKey: "usesMCG")

        // Ensure health base is reasonably fresh
        refreshTodaysHealthBase()

        // Compute today total without a Health read.
        // `todaysBase` is everything logged today EXCLUDING the current live
        // session; the widget adds its own live session estimate on top of it
        // so the day's total climbs in real time without double-counting.
        let todaysTotal = todaysHealthBase + sessionVitaminD
        sharedDefaults?.set(todaysHealthBase, forKey: "todaysBase")
        sharedDefaults?.set(todaysTotal, forKey: "todaysTotal")

        // Throttle widget timeline reloads
        let now = Date()
        if force || lastWidgetUpdateTime == nil || now.timeIntervalSince(lastWidgetUpdateTime!) >= widgetUpdateThrottle {
            WidgetCenter.shared.reloadAllTimelines()
            lastWidgetUpdateTime = now
            #if DEBUG
            Self.logger.debug("Widget reload (throttled): UV=\(uvService.currentUV, privacy: .public) rate=\(self.currentVitaminDRate, privacy: .public) today=\(todaysTotal, privacy: .public)")
            #endif
        }
    }
    
    private func saveActiveSession() {
        guard isInSun else {
            // Clear any saved session if not tracking
            UserDefaults.standard.removeObject(forKey: "activeSessionStartTime")
            UserDefaults.standard.removeObject(forKey: "activeSessionVitaminD")
            UserDefaults.standard.removeObject(forKey: "activeSessionMED")
            UserDefaults.standard.removeObject(forKey: "activeSessionVitDDose")
            UserDefaults.standard.removeObject(forKey: "activeSessionStartDayDose")
            UserDefaults.standard.removeObject(forKey: "activeSessionLastUV")
            UserDefaults.standard.removeObject(forKey: "activeSessionLastUpdate")
            return
        }
        
        // Save current session state
        UserDefaults.standard.set(sessionStartTime, forKey: "activeSessionStartTime")
        UserDefaults.standard.set(sessionVitaminD, forKey: "activeSessionVitaminD")
        UserDefaults.standard.set(cumulativeMEDFraction, forKey: "activeSessionMED")
        UserDefaults.standard.set(cumulativeVitaminDDose, forKey: "activeSessionVitDDose")
        UserDefaults.standard.set(sessionStartDayDose, forKey: "activeSessionStartDayDose")
        UserDefaults.standard.set(lastUV, forKey: "activeSessionLastUV")
        UserDefaults.standard.set(lastUpdateTime, forKey: "activeSessionLastUpdate")
    }
    
    private func restoreActiveSession() {
        // Check if there's a saved active session
        guard let savedStartTime = UserDefaults.standard.object(forKey: "activeSessionStartTime") as? Date else {
            return
        }
        
        // Check if session is from today (don't restore old sessions)
        let calendar = Calendar.current
        guard calendar.isDateInToday(savedStartTime) else {
            // Clear old session data
            UserDefaults.standard.removeObject(forKey: "activeSessionStartTime")
            UserDefaults.standard.removeObject(forKey: "activeSessionVitaminD")
            UserDefaults.standard.removeObject(forKey: "activeSessionMED")
            UserDefaults.standard.removeObject(forKey: "activeSessionVitDDose")
            UserDefaults.standard.removeObject(forKey: "activeSessionStartDayDose")
            UserDefaults.standard.removeObject(forKey: "activeSessionLastUV")
            UserDefaults.standard.removeObject(forKey: "activeSessionLastUpdate")
            return
        }
        
        // Restore session state
        sessionStartTime = savedStartTime
        sessionVitaminD = UserDefaults.standard.double(forKey: "activeSessionVitaminD")
        cumulativeMEDFraction = UserDefaults.standard.double(forKey: "activeSessionMED")
        cumulativeVitaminDDose = UserDefaults.standard.double(forKey: "activeSessionVitDDose")
        sessionStartDayDose = UserDefaults.standard.double(forKey: "activeSessionStartDayDose")
        lastUV = UserDefaults.standard.double(forKey: "activeSessionLastUV")
        lastUpdateTime = UserDefaults.standard.object(forKey: "activeSessionLastUpdate") as? Date
        
        // Mark as tracking but don't start timer yet (wait for app to be fully initialized)
        isInSun = true
        wasTrackingBeforeBackground = true
    }
}
