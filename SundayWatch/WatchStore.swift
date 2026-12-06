import Foundation
import CoreLocation
import HealthKit
import WatchConnectivity

/// Everything the watch app knows and does: where you are, the UV there, your
/// settings, today's vitamin D from Apple Health, and the running session.
///
/// Runs without the iPhone. It fetches its own UV, uses the same model as the
/// iPhone (SunModel, compiled into both), and saves sessions to Apple Health,
/// which syncs them to the phone. The phone only sends settings (WatchSync).
///
/// A session is stored as its start time and the day's dose at that moment,
/// and its amount is integrated from the hourly UV whenever it's needed. The
/// watch suspends apps almost as soon as the wrist drops, so anything driven by
/// a ticking timer would lose most of the session.
@MainActor
final class WatchStore: NSObject, ObservableObject {
    // MARK: Published state

    @Published private(set) var uvNow: Double = 0
    @Published private(set) var hourlyUV: [(Date, Double)] = []
    @Published private(set) var sunrise: Date?
    @Published private(set) var sunset: Date?
    @Published private(set) var latitude: Double?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var status: String?
    @Published private(set) var todayIU: Double = 0

    @Published private(set) var sessionStart: Date?
    @Published var review: SessionReview?

    @Published var skinType: SkinType { didSet { defaults.set(skinType.rawValue, forKey: Keys.skinType) } }
    @Published var clothing: ClothingLevel { didSet { defaults.set(clothing.rawValue, forKey: Keys.clothing) } }
    @Published var sunscreen: SunscreenLevel { didSet { defaults.set(sunscreen.rawValue, forKey: Keys.sunscreen) } }
    @Published var usesMCG: Bool { didSet { defaults.set(usesMCG, forKey: Keys.usesMCG) } }
    @Published private(set) var birthYear: Int?
    @Published private(set) var adaptationFactor: Double

    struct SessionReview: Identifiable {
        let id = UUID()
        let start: Date
        let end: Date
        let iu: Double
    }

    // MARK: Private

    private let defaults = UserDefaults.standard
    private let health = HKHealthStore()
    private let vitaminD = HKQuantityType(.dietaryVitaminD)
    private let locationManager = CLLocationManager()
    private var location: CLLocation?
    /// The day's dose (weighted MED) when the running session began.
    private var sessionBaseDose: Double = 0

    private enum Keys {
        static let skinType = "skinType", clothing = "clothingLevel", sunscreen = "sunscreenLevel"
        static let usesMCG = "usesMCG", birthYear = "birthYear", adaptation = "adaptationFactor"
        static let sessionStart = "sessionStart", sessionBase = "sessionBaseDose"
        static let lat = "lastLatitude", lon = "lastLongitude"
    }

    override init() {
        // object(forKey:) rather than integer(forKey:): 0 is a real clothing
        // level, so a missing key must not read as one.
        skinType = (defaults.object(forKey: Keys.skinType) as? Int).flatMap(SkinType.init) ?? .type3
        clothing = (defaults.object(forKey: Keys.clothing) as? Int).flatMap(ClothingLevel.init) ?? .light
        sunscreen = (defaults.object(forKey: Keys.sunscreen) as? Int).flatMap(SunscreenLevel.init) ?? .none
        usesMCG = defaults.object(forKey: Keys.usesMCG) as? Bool ?? true
        birthYear = defaults.object(forKey: Keys.birthYear) as? Int
        adaptationFactor = defaults.object(forKey: Keys.adaptation) as? Double ?? 1.0
        sessionStart = defaults.object(forKey: Keys.sessionStart) as? Date
        sessionBaseDose = defaults.double(forKey: Keys.sessionBase)
        if let lat = defaults.object(forKey: Keys.lat) as? Double,
           let lon = defaults.object(forKey: Keys.lon) as? Double {
            location = CLLocation(latitude: lat, longitude: lon)
            latitude = lat
        }
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: Model inputs

    private var age: Int? {
        birthYear.map { Calendar.current.component(.year, from: Date()) - $0 }
    }

    /// What scales the synthesised total: skin showing, age, recent sun.
    private var modifiers: Double {
        clothing.exposureFactor * SunModel.ageFactor(age: age) * adaptationFactor
    }

    var burnMinutes: Double? { SunModel.burnMinutes(uvIndex: uvNow, skinType: skinType, sunscreen: sunscreen) }

    // MARK: Refresh

    /// Ask for what's needed, then fetch location, UV and today's total.
    func refresh() {
        requestHealthAccess()
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = "Location is off. Turn it on for SUNniDAY in the Watch app on your iPhone."
            if let location { Task { await fetchUV(for: location) } }
        default:
            locationManager.requestLocation()
            if let location { Task { await fetchUV(for: location) } }
        }
        readTodayFromHealth()
    }

    private func fetchUV(for location: CLLocation) async {
        let lat = location.coordinate.latitude, lon = location.coordinate.longitude
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&hourly=uv_index&daily=sunrise,sunset&timezone=auto&forecast_days=1&past_days=1")!
        do {
            let (data, _) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15))
            let forecast = try JSONDecoder().decode(Forecast.self, from: data)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            formatter.timeZone = TimeZone(secondsFromGMT: forecast.utcOffsetSeconds) ?? .current
            hourlyUV = zip(forecast.hourly.time, forecast.hourly.uvIndex).compactMap { stamp, uv in
                formatter.date(from: stamp).map { ($0, uv ?? 0) }
            }
            // Daily arrays cover yesterday and today; today's are last.
            sunrise = forecast.daily.sunrise.last.flatMap(formatter.date(from:))
            sunset = forecast.daily.sunset.last.flatMap(formatter.date(from:))
            latitude = lat
            uvNow = uv(at: Date())
            lastUpdated = Date()
            status = nil
        } catch {
            if hourlyUV.isEmpty { status = "Couldn't get the UV. Check the watch has a connection." }
        }
    }

    // MARK: UV and dose over time

    /// UV at a moment, interpolated between the hourly readings.
    func uv(at date: Date) -> Double {
        guard let first = hourlyUV.first else { return 0 }
        if date <= first.0 { return first.1 }
        for i in 0..<(hourlyUV.count - 1) where date >= hourlyUV[i].0 && date < hourlyUV[i + 1].0 {
            let span = hourlyUV[i + 1].0.timeIntervalSince(hourlyUV[i].0)
            let frac = span > 0 ? date.timeIntervalSince(hourlyUV[i].0) / span : 0
            return hourlyUV[i].1 + (hourlyUV[i + 1].1 - hourlyUV[i].1) * frac
        }
        return hourlyUV.last?.1 ?? 0
    }

    private func quality(at date: Date) -> Double {
        guard let latitude else { return SunModel.legacyTimeOfDayQuality(at: date) }
        return SunModel.solarElevationDegrees(at: date, latitude: latitude, sunrise: sunrise, sunset: sunset)
            .map(SunModel.qualityFactor(forElevationDegrees:))
            ?? SunModel.legacyTimeOfDayQuality(at: date)
    }

    /// Weighted dose (MED) between two moments, in one-minute steps: UV for
    /// the skin type, weighted by sun angle and sunscreen, as a live tick does
    /// on the iPhone.
    private func dose(from start: Date, to end: Date) -> Double {
        guard end > start else { return 0 }
        var total = 0.0
        var t = start
        while t < end {
            let step = min(60, end.timeIntervalSince(t))
            let mid = t.addingTimeInterval(step / 2)
            total += SunModel.medFractionPerMinute(uvIndex: uv(at: mid), skinType: skinType)
                * (step / 60) * quality(at: mid) * sunscreen.uvTransmissionFactor
            t = t.addingTimeInterval(step)
        }
        return total
    }

    /// IU made by the running session so far.
    func sessionIU(at now: Date = Date()) -> Double {
        guard let start = sessionStart else { return 0 }
        return sessionIU(from: start, to: now)
    }

    /// IU for the running session over a corrected window, for when it was
    /// begun or ended late. Starts from the same point on the day's curve.
    func sessionIU(from start: Date, to end: Date) -> Double {
        let added = dose(from: start, to: end)
        return SunModel.incrementIU(from: sessionBaseDose, to: sessionBaseDose + added, modifiers: modifiers)
    }

    /// How fast vitamin D is being made right now, in IU per minute.
    func rateIUPerMinute(at now: Date = Date()) -> Double {
        let base = sessionStart == nil ? todayDose : sessionBaseDose + dose(from: sessionStart!, to: now)
        let perMinute = SunModel.medFractionPerMinute(uvIndex: uv(at: now), skinType: skinType)
            * quality(at: now) * sunscreen.uvTransmissionFactor
        return SunModel.marginalIUPerMED(atMEDFraction: base) * perMinute * modifiers
    }

    /// Today's dose implied by what Health already holds for today. Lets the
    /// watch start a session on the right part of the day's curve without
    /// sharing an accumulator with the phone.
    private var todayDose: Double {
        SunModel.doseYielding(todayIU, from: 0, modifiers: modifiers)
    }

    // MARK: Sessions

    func begin() {
        guard sessionStart == nil else { return }
        sessionStart = Date()
        sessionBaseDose = todayDose
        defaults.set(sessionStart, forKey: Keys.sessionStart)
        defaults.set(sessionBaseDose, forKey: Keys.sessionBase)
    }

    /// Show the review before anything is saved, as the iPhone does.
    func end() {
        guard let start = sessionStart else { return }
        let now = Date()
        review = SessionReview(start: start, end: now, iu: sessionIU(at: now))
    }

    func save(_ review: SessionReview) {
        clearSession()
        self.review = nil
        guard review.iu > 0 else { return }
        let sample = HKQuantitySample(
            type: vitaminD,
            quantity: HKQuantity(unit: .gramUnit(with: .micro), doubleValue: review.iu / SunModel.iuPerMicrogram),
            start: review.start, end: review.start,
            metadata: [HKMetadataKeyWasUserEntered: false,
                       "Source": "SUNniDAY - UV Exposure",
                       "Method": "Calculated from UV exposure",
                       "OriginalValueInIU": review.iu])
        todayIU += review.iu
        health.save(sample) { [weak self] _, _ in
            Task { @MainActor in self?.readTodayFromHealth() }
        }
    }

    func discard() {
        clearSession()
        review = nil
    }

    private func clearSession() {
        sessionStart = nil
        sessionBaseDose = 0
        defaults.removeObject(forKey: Keys.sessionStart)
        defaults.removeObject(forKey: Keys.sessionBase)
    }

    // MARK: Health

    private func requestHealthAccess() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        health.requestAuthorization(toShare: [vitaminD], read: [vitaminD]) { [weak self] _, _ in
            Task { @MainActor in self?.readTodayFromHealth() }
        }
    }

    private func readTodayFromHealth() {
        let start = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: vitaminD, quantitySamplePredicate: predicate,
                                      options: .cumulativeSum) { [weak self] _, stats, _ in
            let mcg = stats?.sumQuantity()?.doubleValue(for: .gramUnit(with: .micro)) ?? 0
            Task { @MainActor in self?.todayIU = mcg * SunModel.iuPerMicrogram }
        }
        health.execute(query)
    }

    // MARK: Settings from the iPhone

    fileprivate func apply(_ context: [String: Any]) {
        if let v = context["skinType"] as? Int, let s = SkinType(rawValue: v) { skinType = s }
        if let v = context["clothingLevel"] as? Int, let c = ClothingLevel(rawValue: v) { clothing = c }
        if let v = context["sunscreenLevel"] as? Int, let s = SunscreenLevel(rawValue: v) { sunscreen = s }
        if let v = context["usesMCG"] as? Bool { usesMCG = v }
        if let v = context["adaptationFactor"] as? Double {
            adaptationFactor = v
            defaults.set(v, forKey: Keys.adaptation)
        }
        birthYear = context["birthYear"] as? Int
        defaults.set(birthYear, forKey: Keys.birthYear)
    }

    // MARK: Formatting

    func format(iu: Double) -> String {
        if usesMCG {
            let mcg = iu / SunModel.iuPerMicrogram
            return mcg < 100 ? String(format: "%.1f mcg", mcg) : "\(Int(mcg.rounded())) mcg"
        }
        return "\(Int(iu.rounded()).formatted()) IU"
    }
}

// MARK: - Location

extension WatchStore: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedWhenInUse
                || manager.authorizationStatus == .authorizedAlways {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            location = latest
            defaults.set(latest.coordinate.latitude, forKey: Keys.lat)
            defaults.set(latest.coordinate.longitude, forKey: Keys.lon)
            await fetchUV(for: latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Settings sync

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        guard !context.isEmpty else { return }
        Task { @MainActor in apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in apply(context) }
    }
}

// MARK: - Open-Meteo response

private struct Forecast: Decodable {
    let utcOffsetSeconds: Int
    let hourly: Hourly
    let daily: Daily

    struct Hourly: Decodable {
        let time: [String]
        let uvIndex: [Double?]
        enum CodingKeys: String, CodingKey { case time, uvIndex = "uv_index" }
    }

    struct Daily: Decodable {
        let sunrise: [String]
        let sunset: [String]
    }

    enum CodingKeys: String, CodingKey {
        case utcOffsetSeconds = "utc_offset_seconds", hourly, daily
    }
}
