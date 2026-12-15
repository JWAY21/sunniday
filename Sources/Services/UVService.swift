import Foundation
import CoreLocation
import Combine
import UserNotifications
import SwiftData
import WidgetKit
import OSLog

struct OpenMeteoResponse: Codable {
    let daily: DailyData
    let hourly: HourlyData?
    
    struct DailyData: Codable {
        let time: [String]
        let uvIndexMax: [Double]
        let uvIndexClearSkyMax: [Double]?
        let sunrise: [String]
        let sunset: [String]
        
        enum CodingKeys: String, CodingKey {
            case time
            case uvIndexMax = "uv_index_max"
            case uvIndexClearSkyMax = "uv_index_clear_sky_max"
            case sunrise
            case sunset
        }
    }
    
    struct HourlyData: Codable {
        let time: [String]
        let uvIndex: [Double]
        let uvIndexClearSky: [Double]?
        let cloudCover: [Double]?

        enum CodingKeys: String, CodingKey {
            case time
            case uvIndex = "uv_index"
            case uvIndexClearSky = "uv_index_clear_sky"
            case cloudCover = "cloud_cover"
        }
    }
}

class UVService: ObservableObject {
    private static let logger = Logger(subsystem: "com.jway.sunniday", category: "UVService")
    #if DEBUG
    private let signposter = OSSignposter(subsystem: "com.jway.sunniday", category: "Networking")
    #endif
    @Published var currentUV: Double = 0.0
    @Published var maxUV: Double = 0.0
    /// Today's clear-sky max UV from the API — fallback ceiling for the
    /// cloud-override back-calculation when hourly clear-sky data is missing.
    private(set) var clearSkyMaxUV: Double = 0.0
    /// Clear-sky UV for the *current hour* (interpolated). This is the correct
    /// baseline for a cloud override: it already answers "what would the UV be
    /// right now with no cloud", so an override is a straight multiply with no
    /// back-calculation. 0 when unavailable (e.g. offline/cached path).
    private var apiClearSkyUV: Double = 0.0
    @Published var tomorrowMaxUV: Double = 0.0
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var burnTimeMinutes: [Int: Int] = [:]
    @Published var todaySunrise: Date?
    @Published var todaySunset: Date?
    @Published var tomorrowSunrise: Date?
    @Published var tomorrowSunset: Date?
    @Published var currentAltitude: Double = 0.0
    @Published var uvMultiplier: Double = 1.0
    @Published var currentCloudCover: Double = 0.0
    /// Non-nil when the user has manually overridden the cloud cover (0–100).
    @Published var cloudCoverOverride: Double? = nil
    @Published var currentMoonPhase: Double = 0.0
    @Published var currentMoonPhaseName: String = ""
    @Published var isVitaminDWinter = false
    /// Absolute latitude, used for the vitamin D winter check.
    @Published var currentLatitude: Double = 0.0
    /// Signed latitude (negative in the southern hemisphere). Required for solar
    /// elevation — using the absolute value would invert the seasons.
    @Published var signedLatitude: Double = 0.0
    @Published var isOfflineMode = false
    @Published var lastSuccessfulUpdate: Date?
    @Published var hasNoData = false
    private var lastMoonPhaseUpdate: Date?
    private var modelContext: ModelContext?
    private var lastRetryLocation: CLLocation?
    private var networkMonitor: NetworkMonitor?
    private var networkCancellable: AnyCancellable?
    /// UV and cloud cover values as received from the API (before any user override).
    private var apiUV: Double = 0.0
    private var apiCloudCover: Double = 0.0

    // MARK: Cloud Cover Override

    /// How much UV each percent of cloud removes, derived per-hour from the
    /// forecast rather than assumed.
    ///
    /// A fixed cloud-percent-to-transmission curve cannot work here. Measured
    /// against 10 days of Open-Meteo data for Byron Bay, the transmission
    /// actually delivered at a given cloud cover ranges enormously: at 63-87%
    /// cloud it fell anywhere between 0.10 and 0.99, and two hours with an
    /// identical 78% cover differed eightfold. The driver is cloud optical
    /// depth, which the API does not expose. Cloud layer does not rescue it
    /// either (low/mid/high correlate at best r = -0.54).
    ///
    /// So instead of assuming a curve, read the slope the forecast is already
    /// implying this hour: the API gives both `uv_index` and
    /// `uv_index_clear_sky`, and their ratio at the forecast cloud cover is one
    /// real point on today's curve. Anchor the other end at clear sky and scale.
    private enum CloudAttenuation {
        /// Bounds on the per-percent slope. A single (cover, transmission) pair
        /// cannot separate "little cloud" from "thin cloud", so an unclamped
        /// slope misbehaves at both ends: thin cloud reads as zero attenuation
        /// and implies overcast is harmless, while a sun already behind thick
        /// cloud implies overcast blocks everything. Bounds are the 10th-90th
        /// percentile of the measured sample.
        static let minSlope = 0.0015
        static let maxSlope = 0.0085
        /// Used when the forecast has too little cloud to infer a slope from.
        /// Median of the measured sample.
        static let defaultSlope = 0.0021
        /// Below this there is not enough cloud for the ratio to mean anything.
        static let minInferableCover = 5.0
        /// UV still reaches the ground under dense overcast, so never scale to
        /// nothing.
        static let minTransmission = 0.20
    }

    /// Transmission to apply at `cover`, given the slope implied by the forecast.
    private func transmission(at cover: Double, impliedBy slope: Double) -> Double {
        let bounded = min(max(slope, CloudAttenuation.minSlope), CloudAttenuation.maxSlope)
        return min(1.0, max(CloudAttenuation.minTransmission, 1.0 - bounded * cover))
    }

    /// Apply a user-selected cloud cover override (0, 25, 50, 75, or 100).
    ///
    /// The user is saying the sky does not match the forecast. Rather than
    /// substituting an assumed curve, this rescales using the attenuation the
    /// forecast itself is showing for the current hour, so the result stays
    /// consistent with the data source at every step. An override of 0% returns
    /// exactly the API's clear-sky figure.
    func applyCloudOverride(_ percent: Double) {
        guard apiClearSkyUV > 0 else {
            // Cached or offline: no clear-sky baseline to anchor against, so
            // fall back to the default slope applied to the observed UV.
            let observedSlope = CloudAttenuation.defaultSlope
            let assumedClearSky = min(apiUV / transmission(at: apiCloudCover, impliedBy: observedSlope),
                                      clearSkyMaxUV > 0 ? clearSkyMaxUV : apiUV)
            currentUV = assumedClearSky * transmission(at: percent, impliedBy: observedSlope)
            currentCloudCover = percent
            cloudCoverOverride = percent
            calculateSafeExposureTimes()
            return
        }

        // The slope today's forecast is implying, from its own two numbers.
        let observedTransmission = min(1.0, apiUV / apiClearSkyUV)
        let slope = apiCloudCover >= CloudAttenuation.minInferableCover
            ? (1.0 - observedTransmission) / apiCloudCover
            : CloudAttenuation.defaultSlope

        currentUV = apiClearSkyUV * transmission(at: percent, impliedBy: slope)
        currentCloudCover = percent
        cloudCoverOverride = percent
        // Burn time is derived from currentUV, so it has to move with the
        // override. Without this the limit stayed at the pre-override value:
        // overriding heavy cloud to clear sky could leave "4h 2m" on screen
        // while the UV it was based on had gone from 1.8 to 8.9.
        calculateSafeExposureTimes()
    }

    /// Multiplier the active manual cloud override applies to raw forecast UV
    /// (1.0 when no override). Used to re-integrate an adjusted session's window
    /// on the same "clearer/cloudier than forecast" basis the user tracked with.
    var cloudOverrideFactor: Double {
        guard cloudCoverOverride != nil, apiUV > 0 else { return 1.0 }
        return currentUV / apiUV
    }

    /// Remove the override and restore API values.
    func clearCloudOverride() {
        guard cloudCoverOverride != nil else { return }
        currentUV = apiUV
        currentCloudCover = apiCloudCover
        cloudCoverOverride = nil
        calculateSafeExposureTimes()
    }

    var shouldShowTomorrowTimes: Bool {
        guard let todaySunset = todaySunset else { return false }
        let now = Date()
        let calendar = Calendar.current
        // Show tomorrow's times if we're past sunset but not yet midnight
        return now > todaySunset && calendar.isDateInToday(now)
    }
    
    var displaySunrise: Date? {
        shouldShowTomorrowTimes ? tomorrowSunrise : todaySunrise
    }
    
    var displaySunset: Date? {
        shouldShowTomorrowTimes ? tomorrowSunset : todaySunset
    }
    
    var displayMaxUV: Double {
        shouldShowTomorrowTimes ? tomorrowMaxUV : maxUV
    }
    
    private var cancellables = Set<AnyCancellable>()
    private var notificationScheduled = false
    
    func setModelContext(_ context: ModelContext) {
        self.modelContext = context
    }
    
    func setNetworkMonitor(_ monitor: NetworkMonitor) {
        self.networkMonitor = monitor
        
        // Observe network changes
        networkCancellable = monitor.$isConnected
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isConnected in
                guard let self = self else { return }
                
                if isConnected && self.isOfflineMode {
                    // Clear offline mode immediately
                    self.isOfflineMode = false
                    // Network is back, fetch fresh data
                    if let location = self.lastRetryLocation {
                        self.fetchUVData(for: location)
                    }
                } else if !isConnected && !self.isOfflineMode {
                    // Network disconnected, switch to offline mode if we have data
                    if !self.hasNoData {
                        self.isOfflineMode = true
                    }
                }
            }
    }
    
    func fetchUVData(for location: CLLocation) {
        isLoading = true
        lastError = nil
        
        // Save location for potential retry
        lastRetryLocation = location
        
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        let altitude = location.altitude // Get altitude from location
        
        // Store latitude for vitamin D winter calculation
        currentLatitude = abs(latitude)
        signedLatitude = latitude
        
        // Always update altitude from GPS, even if network fails
        let validAltitude = altitude >= 0 ? altitude : 0
        currentAltitude = validAltitude
        let _ = validAltitude / 1000.0
        // Open-Meteo applies elevation when provided via `elevation`.
        // Keep uvMultiplier for reference but do not apply it to API UV values to avoid double counting.
        uvMultiplier = 1.0
        #if DEBUG
        Self.logger.debug("Fetch UV start lat=\(latitude, privacy: .public) lon=\(longitude, privacy: .public) elev=\(validAltitude, privacy: .public)m")
        let fetchInterval = signposter.beginInterval("FetchUV")
        #endif
        
        // Share with widget
        let sharedDefaults = UserDefaults(suiteName: "group.jway21.sunniday.widget")
        sharedDefaults?.set(validAltitude, forKey: "currentAltitude")
        sharedDefaults?.set(uvMultiplier, forKey: "uvMultiplier")
        
        // Get current time components for UV interpolation
        let now = Date()
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)
        
        // Open-Meteo API - completely free, no API key needed!
        // Include elevation for more accurate UV calculations
        // Get 2 days of data (today and tomorrow) to reduce bandwidth
        // A typed-in place has no measured altitude (verticalAccuracy < 0); leave
        // it to the forecast's own terrain height rather than claiming sea level.
        let elevationParam = location.verticalAccuracy >= 0 ? "&elevation=\(altitude)" : ""
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)\(elevationParam)&daily=uv_index_max,uv_index_clear_sky_max,sunrise,sunset&hourly=uv_index,uv_index_clear_sky,cloud_cover&timezone=auto&forecast_days=2"
        
        guard let url = URL(string: urlString) else {
            lastError = "Invalid URL"
            isLoading = false
            return
        }
        
        URLSession.shared.dataTaskPublisher(for: url)
            .map(\.data)
            .decode(type: OpenMeteoResponse.self, decoder: JSONDecoder())
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.isLoading = false
                    if case .failure(let error) = completion {
                        self?.lastError = error.localizedDescription
                        #if DEBUG
                        Self.logger.error("Fetch UV failed: \(error.localizedDescription, privacy: .public)")
                        self?.signposter.endInterval("FetchUV", fetchInterval)
                        #endif
                        // Try to load cached data in offline mode
                        self?.loadCachedData(for: location)
                    }
                },
                receiveValue: { [weak self] response in
                    guard let self = self else { return }
                    
                    
                    // Altitude already updated at the start of fetchUVData
                    
                    // Get today's data (first item in arrays)
                    if let todayMaxUV = response.daily.uvIndexMax.first {
                        self.maxUV = todayMaxUV
                    }

                    // Clear-sky ceiling for cloud-override back-calculation
                    if let clearSkyMax = response.daily.uvIndexClearSkyMax?.first {
                        self.clearSkyMaxUV = clearSkyMax
                    } else if let todayMaxUV = response.daily.uvIndexMax.first {
                        self.clearSkyMaxUV = todayMaxUV
                    }
                    
                    // Get tomorrow's max UV
                    if response.daily.uvIndexMax.count > 1 {
                        self.tomorrowMaxUV = response.daily.uvIndexMax[1]
                    }
                    
                    // Parse sunrise and sunset times for today and tomorrow
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
                    formatter.timeZone = TimeZone.current
                    
                    // Today's times
                    if response.daily.sunrise.count > 0,
                       response.daily.sunset.count > 0 {
                        self.todaySunrise = formatter.date(from: response.daily.sunrise[0])
                        self.todaySunset = formatter.date(from: response.daily.sunset[0])
                        
                        // Tomorrow's times
                        if response.daily.sunrise.count > 1,
                           response.daily.sunset.count > 1 {
                            self.tomorrowSunrise = formatter.date(from: response.daily.sunrise[1])
                            self.tomorrowSunset = formatter.date(from: response.daily.sunset[1])
                            
                        }
                        
                        // Schedule notifications
                        self.scheduleSunNotifications()
                    }
                    
                    // Always fetch moon phase on first load, then update every 6 hours
                    if self.lastMoonPhaseUpdate == nil || 
                       Date().timeIntervalSince(self.lastMoonPhaseUpdate!) > 21600 {
                        self.fetchMoonPhase(for: location)
                    } else {
                        // Ensure moon phase is shared with widget
                        if !self.currentMoonPhaseName.isEmpty {
                            UserDefaults(suiteName: "group.jway21.sunniday.widget")?.set(self.currentMoonPhaseName, forKey: "moonPhaseName")
                            WidgetCenter.shared.reloadAllTimelines()
                        } else {
                            self.fetchMoonPhase(for: location)
                        }
                    }
                    
                    // Get current hour's UV index with interpolation
                    if let hourlyUV = response.hourly?.uvIndex,
                       hour < hourlyUV.count {
                        let currentHourUV = hourlyUV[hour]

                        // Calculate interpolation factor (0.0 to 1.0 based on minutes)
                        let interpolationFactor = Double(minute) / 60.0

                        // Get next hour's UV for interpolation
                        var interpolatedUV = currentHourUV
                        if hour + 1 < hourlyUV.count {
                            let nextHourUV = hourlyUV[hour + 1]
                            // Linear interpolation between current and next hour
                            interpolatedUV = currentHourUV + (nextHourUV - currentHourUV) * interpolationFactor
                        }

                        // Always update the raw API baseline — needed to re-apply any active override
                        self.apiUV = interpolatedUV
                        // Only write currentUV from the API if the user hasn't manually overridden it
                        if self.cloudCoverOverride == nil {
                            self.currentUV = interpolatedUV
                        }

                        // Clear-sky UV for this hour, interpolated identically —
                        // the exact baseline for cloud overrides.
                        if let clearSky = response.hourly?.uvIndexClearSky,
                           hour < clearSky.count {
                            var interpolatedClearSky = clearSky[hour]
                            if hour + 1 < clearSky.count {
                                interpolatedClearSky += (clearSky[hour + 1] - clearSky[hour]) * interpolationFactor
                            }
                            self.apiClearSkyUV = interpolatedClearSky
                        } else {
                            self.apiClearSkyUV = 0
                        }
                    } else {
                        // Fallback: estimate current UV based on max and time of day
                        let estimated = self.estimateCurrentUV(maxUV: self.maxUV, hour: hour)
                        self.apiUV = estimated
                        if self.cloudCoverOverride == nil {
                            self.currentUV = estimated
                        }
                    }

                    // Get current hour's cloud cover
                    if let cloudCover = response.hourly?.cloudCover,
                       hour < cloudCover.count {
                        self.apiCloudCover = cloudCover[hour]
                        // Only update currentCloudCover from the API if no manual override is active
                        if self.cloudCoverOverride == nil {
                            self.currentCloudCover = cloudCover[hour]
                        }
                        // Share raw API baselines with the widget so its own override logic works correctly
                        sharedDefaults?.set(self.apiCloudCover, forKey: "forecastCloudCover")
                        sharedDefaults?.set(self.apiUV, forKey: "forecastUV")
                        if let override = self.cloudCoverOverride {
                            // Persist the active override so the widget reflects it too
                            sharedDefaults?.set(self.currentCloudCover, forKey: "currentCloudCover")
                            sharedDefaults?.set(override, forKey: "cloudOverride")
                        } else {
                            sharedDefaults?.set(self.currentCloudCover, forKey: "currentCloudCover")
                            sharedDefaults?.removeObject(forKey: "cloudOverride")
                        }
                    }

                    // If a manual override is active, re-apply it against the refreshed API baseline
                    // (clearSkyMaxUV was just updated above, so this stays self-consistent).
                    // Do NOT clear cloudCoverOverride on a background refresh — only the user can do that.
                    if let override = self.cloudCoverOverride {
                        self.applyCloudOverride(override)
                    }
                    
                    // Calculate safe exposure times
                    self.calculateSafeExposureTimes()
                    
                    // Check for vitamin D winter conditions
                    self.checkVitaminDWinter()
                    
                    // Clear offline mode on successful fetch
                    if self.isOfflineMode {
                        self.isOfflineMode = false
                    }
                    
                    // Trigger widget update
                    WidgetCenter.shared.reloadAllTimelines()
                    
                    // Cache the data for offline use
                    self.cacheUVData(response: response, location: location)
                    self.hasNoData = false
                    self.lastSuccessfulUpdate = Date()
                    #if DEBUG
                    Self.logger.debug("Fetch UV success maxUV=\(self.maxUV, privacy: .public) currentUV=\(self.currentUV, privacy: .public)")
                    self.signposter.endInterval("FetchUV", fetchInterval)
                    #endif
                }
            )
            .store(in: &cancellables)
    }
    
    private func estimateCurrentUV(maxUV: Double, hour: Int) -> Double {
        // UV follows a bell curve peaking around 1 PM
        let peakHour = 13.0
        let dayStart = 6.0
        let dayEnd = 19.0
        
        if Double(hour) < dayStart || Double(hour) > dayEnd {
            return 0.0
        }
        
        let hourFactor = 1.0 - (abs(Double(hour) - peakHour) / peakHour)
        return max(0, maxUV * hourFactor * 0.9)
    }
    
    private func calculateSafeExposureTimes() {
        // MED (Minimal Erythema Dose) times at UV index 1
        // Real-world values (not laboratory conditions)
        // These reflect actual outdoor exposure with natural cooling, movement, and typical base adaptation
        let medTimesAtUV1: [Int: Double] = [
            1: 150.0,  // Type I: Very fair skin (burns in ~30 min at UV 5)
            2: 250.0,  // Type II: Fair skin (burns in ~45-50 min at UV 5)
            3: 425.0,  // Type III: Light skin (burns in ~75-85 min at UV 5)
            4: 600.0,  // Type IV: Medium skin (burns in ~100-120 min at UV 5)
            5: 850.0,  // Type V: Dark skin (burns in ~150-180 min at UV 5)
            6: 1100.0  // Type VI: Very dark skin (rarely burns)
        ]
        
        let uvToUse = max(currentUV, 0.1)
        
        // Calculate burn time (full MED)
        burnTimeMinutes = [:]
        
        for (skinType, medTime) in medTimesAtUV1 {
            let fullMED = medTime / uvToUse
            burnTimeMinutes[skinType] = max(1, Int(fullMED))
        }
    }
    
    private func scheduleSunNotifications() {
        // Check if we already scheduled for today
        let calendar = Calendar.current
        let lastScheduledKey = "lastNotificationScheduledDate"
        let lastScheduledDate = UserDefaults.standard.object(forKey: lastScheduledKey) as? Date
        let isToday = lastScheduledDate.map { calendar.isDateInToday($0) } ?? false
        
        guard !isToday else { return }
        
        // Only schedule against permission the user has already given. This
        // used to call requestAuthorization, which fired the system alert as
        // soon as UV data loaded — landing it on top of the Health sheet at
        // first launch. The app now asks in context when a session starts, and
        // scheduling picks up from the next UV refresh once granted.
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional else { return }

            // Remove old notifications
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["sunrise", "sunset", "safeTimeReached", "solarNoon"])
            
            DispatchQueue.main.async {
                self.scheduleNotification(
                    at: self.todaySunrise,
                    title: "☀️ The sun is up!",
                    body: "Today's max UV index: \(Int(self.maxUV)). Start tracking your vitamin D!",
                    identifier: "sunrise"
                )
                
                // The sunset "check your progress" notification was removed: it
                // fired every evening with nothing actionable in it. Its
                // identifier stays in the removal list above so any already
                // scheduled on existing installs get cleared on next launch.

                // Schedule solar noon notification (30 minutes before)
                if let sunrise = self.todaySunrise, let sunset = self.todaySunset {
                    // Calculate solar noon as midpoint between sunrise and sunset
                    let sunriseTime = sunrise.timeIntervalSince1970
                    let sunsetTime = sunset.timeIntervalSince1970
                    let solarNoonTime = (sunriseTime + sunsetTime) / 2.0
                    let solarNoon = Date(timeIntervalSince1970: solarNoonTime)
                    
                    // Schedule notification 30 minutes before solar noon
                    let notificationTime = solarNoon.addingTimeInterval(-1800) // 30 minutes = 1800 seconds
                    
                    self.scheduleNotification(
                        at: notificationTime,
                        title: "☀️ Solar noon approaching!",
                        body: "Peak UV in 30 minutes (UV \(Int(self.maxUV))). Perfect time for vitamin D!",
                        identifier: "solarNoon"
                    )
                }
                
                UserDefaults.standard.set(Date(), forKey: lastScheduledKey)
                self.notificationScheduled = true
            }
        }
    }
    
    private func scheduleNotification(at date: Date?, title: String, body: String, identifier: String) {
        guard let date = date else { return }
        
        // Only schedule if the date is in the future
        if date <= Date() {
            return
        }
        
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        
        // Use time interval trigger for more reliable delivery
        let timeInterval = date.timeIntervalSinceNow
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeInterval, repeats: false)
        
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        
        UNUserNotificationCenter.current().add(request)
    }
    
    // Removed scheduleSafeTimeNotification and cancelSafeTimeNotification
    // Now using real-time MED tracking in VitaminDCalculator
    
    private func fetchMoonPhase(for location: CLLocation) {
        // Computed locally — the moon's phase is deterministic, no network needed.
        // (The previously used Farmsense API no longer exists.)
        let synodicMonth = 29.530588853 // days
        // Reference new moon: 6 January 2000, 18:14 UTC
        let referenceNewMoon = Date(timeIntervalSince1970: 947182440)
        let daysSince = Date().timeIntervalSince(referenceNewMoon) / 86400.0
        let age = daysSince.truncatingRemainder(dividingBy: synodicMonth)
        let phaseFraction = age / synodicMonth // 0 = new, 0.5 = full

        // Illuminated fraction of the disc (0–1)
        let illumination = (1 - cos(2 * .pi * phaseFraction)) / 2

        // Standard 8-phase names — matched via .contains() by the app and widget icons
        let phaseName: String
        switch phaseFraction {
        case ..<0.0339, 0.9661...: phaseName = "New Moon"
        case ..<0.2161:            phaseName = "Waxing Crescent"
        case ..<0.2839:            phaseName = "First Quarter"
        case ..<0.4661:            phaseName = "Waxing Gibbous"
        case ..<0.5339:            phaseName = "Full Moon"
        case ..<0.7161:            phaseName = "Waning Gibbous"
        case ..<0.7839:            phaseName = "Last Quarter"
        default:                   phaseName = "Waning Crescent"
        }

        DispatchQueue.main.async {
            self.currentMoonPhase = illumination
            self.currentMoonPhaseName = phaseName
            self.lastMoonPhaseUpdate = Date()
            // Share with widget
            UserDefaults(suiteName: "group.jway21.sunniday.widget")?.set(phaseName, forKey: "moonPhaseName")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    
    private func checkVitaminDWinter() {
        let calendar = Calendar.current
        let month = calendar.component(.month, from: Date())
        
        // Check for vitamin D winter conditions
        // Above 35° latitude: limited/no vitamin D synthesis in winter months
        if currentLatitude > 35 {
            switch month {
            case 11, 12, 1, 2:  // Nov-Feb
                isVitaminDWinter = true
            case 3, 10:  // Mar, Oct - marginal
                isVitaminDWinter = maxUV < 3.0
            default:
                isVitaminDWinter = false
            }
        } else {
            // Below 35° latitude - check if max UV is consistently below 3
            isVitaminDWinter = maxUV < 3.0
        }
    }
    
    private func cacheUVData(response: OpenMeteoResponse, location: CLLocation) {
        guard let modelContext = modelContext else { return }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone.current
        
        // Cache data for each day
        for (index, dateString) in response.daily.time.enumerated() {
            guard let date = formatter.date(from: dateString),
                  index < response.daily.uvIndexMax.count else { continue }
            
            // Extract hourly data for this day
            let startHour = index * 24
            let endHour = min((index + 1) * 24, response.hourly?.uvIndex.count ?? 0)
            
            let hourlyUV = response.hourly?.uvIndex[startHour..<endHour].map { $0 } ?? []
            let hourlyCloudCover = response.hourly?.cloudCover?[startHour..<endHour].map { $0 } ?? []
            
            // Parse sunrise/sunset
            let sunriseString = response.daily.sunrise[safe: index] ?? ""
            let sunsetString = response.daily.sunset[safe: index] ?? ""
            
            let sunriseFormatter = DateFormatter()
            sunriseFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            sunriseFormatter.timeZone = TimeZone.current
            let sunrise = sunriseFormatter.date(from: sunriseString) ?? date
            let sunset = sunriseFormatter.date(from: sunsetString) ?? date
            
            // Create or update cached data
            let cachedData = CachedUVData(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                date: date,
                hourlyUV: Array(hourlyUV),
                hourlyCloudCover: Array(hourlyCloudCover),
                maxUV: response.daily.uvIndexMax[index],
                sunrise: sunrise,
                sunset: sunset
            )
            
            modelContext.insert(cachedData)
        }
        
        // Save context
        do {
            try modelContext.save()
            // Clean up old cached data
            cleanupOldCachedData()
        } catch {
            // Failed to cache UV data
        }
    }
    
    private func loadCachedData(for location: CLLocation) {
        
        // Always ensure moon phase is available
        if currentMoonPhaseName.isEmpty {
            fetchMoonPhase(for: location)
        }
        
        guard let modelContext = modelContext else {
            isOfflineMode = true
            hasNoData = true
            return
        }
        
        // Always update altitude from GPS since it still works offline
        let validAltitude = location.altitude >= 0 ? location.altitude : 0
        currentAltitude = validAltitude
        let _ = validAltitude / 1000.0
        // In offline mode, also avoid scaling cached UV by altitude to prevent double counting.
        uvMultiplier = 1.0
        #if DEBUG
        Self.logger.debug("Offline with altitude: \(validAltitude, privacy: .public)m; using cached UV without extra scaling")
        #endif
        
        // Share with widget
        let sharedDefaults = UserDefaults(suiteName: "group.jway21.sunniday.widget")
        sharedDefaults?.set(validAltitude, forKey: "currentAltitude")
        sharedDefaults?.set(uvMultiplier, forKey: "uvMultiplier")
        
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        
        // Store values in local constants for use in predicate
        let targetLatitude = location.coordinate.latitude
        let targetLongitude = location.coordinate.longitude
        let startDate = today
        let endDate = tomorrow
        
        // Fetch cached data for today and tomorrow
        // Use approximate location matching (within ~1km)
        let latTolerance = 0.01  // ~1.1km
        let lonTolerance = 0.01
        let minLat = targetLatitude - latTolerance
        let maxLat = targetLatitude + latTolerance
        let minLon = targetLongitude - lonTolerance
        let maxLon = targetLongitude + lonTolerance
        
        let descriptor = FetchDescriptor<CachedUVData>(
            predicate: #Predicate<CachedUVData> { data in
                data.latitude >= minLat &&
                data.latitude <= maxLat &&
                data.longitude >= minLon &&
                data.longitude <= maxLon &&
                data.date >= startDate &&
                data.date <= endDate  // Include tomorrow
            },
            sortBy: [SortDescriptor(\.date)]
        )
        
        do {
            let cachedData = try modelContext.fetch(descriptor)
            
            if let todayData = cachedData.first(where: { calendar.isDateInToday($0.date) }) {
                // Use cached data
                isOfflineMode = true
                
                // Save location for potential network restoration
                lastRetryLocation = location
                
                // Set current UV based on cached hourly data
                let hour = calendar.component(.hour, from: Date())
                if hour < todayData.hourlyUV.count {
                    let cachedHourlyUV = todayData.hourlyUV[hour]
                    // Always update raw API baseline for override re-calculation
                    apiUV = cachedHourlyUV
                    // The cache doesn't store hourly clear-sky UV — drop any stale
                    // value so applyCloudOverride uses the fallback, not last
                    // fetch's figure for a different hour.
                    apiClearSkyUV = 0
                    if cloudCoverOverride == nil {
                        currentUV = cachedHourlyUV
                    }
                    if hour < todayData.hourlyCloudCover.count {
                        apiCloudCover = todayData.hourlyCloudCover[hour]
                        if cloudCoverOverride == nil {
                            currentCloudCover = apiCloudCover
                        }
                        // Share raw API baselines with the widget
                        sharedDefaults?.set(apiCloudCover, forKey: "forecastCloudCover")
                        sharedDefaults?.set(apiUV, forKey: "forecastUV")
                        if let override = cloudCoverOverride {
                            sharedDefaults?.set(currentCloudCover, forKey: "currentCloudCover")
                            sharedDefaults?.set(override, forKey: "cloudOverride")
                        } else {
                            sharedDefaults?.set(currentCloudCover, forKey: "currentCloudCover")
                            sharedDefaults?.removeObject(forKey: "cloudOverride")
                        }
                    }
                }
                // Re-apply any active manual override against the refreshed cached baseline
                if let override = cloudCoverOverride {
                    applyCloudOverride(override)
                }
                
                maxUV = todayData.maxUV
                // No cached clear-sky max — use the cloud-affected max as the ceiling
                clearSkyMaxUV = todayData.maxUV
                todaySunrise = todayData.sunrise
                todaySunset = todayData.sunset
                
                // Get tomorrow's data if available
                if let tomorrowData = cachedData.first(where: { calendar.isDateInTomorrow($0.date) }) {
                    tomorrowMaxUV = tomorrowData.maxUV
                    tomorrowSunrise = tomorrowData.sunrise
                    tomorrowSunset = tomorrowData.sunset
                }
                
                calculateSafeExposureTimes()
                checkVitaminDWinter()
                
                // Trigger widget update
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                isOfflineMode = true
                hasNoData = true
                // Save location for potential retry
                lastRetryLocation = location
            }
        } catch {
            isOfflineMode = true
            hasNoData = true
            // Save location for potential retry
            lastRetryLocation = location
        }
    }
    
    private func cleanupOldCachedData() {
        guard let modelContext = modelContext else { return }
        
        // Delete cached data older than 7 days
        let calendar = Calendar.current
        let cutoffDate = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        
        let descriptor = FetchDescriptor<CachedUVData>(
            predicate: #Predicate<CachedUVData> { data in
                data.date < cutoffDate
            }
        )
        
        do {
            let oldData = try modelContext.fetch(descriptor)
            for data in oldData {
                modelContext.delete(data)
            }
            
            if !oldData.isEmpty {
                try modelContext.save()
            }
        } catch {
            // Failed to clean up old data
        }
    }

    // MARK: - Historical UV for today (from cache)
    func historicalUVPoints(from start: Date, to end: Date, near location: CLLocation?) -> [(Date, Double)] {
        guard let modelContext = modelContext else { return [] }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: start)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? start

        // Resolve approximate coordinates for predicate
        let targetLatitude = location?.coordinate.latitude ?? currentLatitude
        // We don't store current longitude; prefer caller's location
        let targetLongitude = location?.coordinate.longitude ?? 0.0

        let latTolerance = 0.01
        let lonTolerance = 0.01
        let minLat = targetLatitude - latTolerance
        let maxLat = targetLatitude + latTolerance
        let minLon = targetLongitude - lonTolerance
        let maxLon = targetLongitude + lonTolerance

        let descriptor = FetchDescriptor<CachedUVData>(
            predicate: #Predicate<CachedUVData> { data in
                data.latitude >= minLat &&
                data.latitude <= maxLat &&
                data.longitude >= minLon &&
                data.longitude <= maxLon &&
                data.date >= dayStart &&
                data.date < dayEnd
            },
            sortBy: [SortDescriptor(\.date, order: .forward)]
        )

        do {
            let results = try modelContext.fetch(descriptor)
            guard let today = results.first else { return [] }

            // Build hourly timeline for the day
            var points: [(Date, Double)] = []
            let count = min(24, today.hourlyUV.count)
            for h in 0..<count {
                if let t = calendar.date(byAdding: .hour, value: h, to: dayStart) {
                    let uv = today.hourlyUV[h]
                    points.append((t, uv))
                }
            }

            return Self.uvWindow(hourly: points, from: start, to: end)
        } catch {
            return []
        }
    }

    /// Clip an hourly UV timeline to [start, end], interpolating the two
    /// boundary values so a session that begins at 9:20 is not credited with
    /// the 9:00 reading for its first forty minutes.
    ///
    /// Shared by the SwiftData cache path and the archive fetch so the two
    /// cannot drift apart.
    private static func uvWindow(hourly points: [(Date, Double)],
                                 from start: Date,
                                 to end: Date) -> [(Date, Double)] {
        guard !points.isEmpty else { return [] }
        let ordered = points.sorted(by: { $0.0 < $1.0 })

        func sample(at date: Date) -> Double {
            if date <= ordered[0].0 { return ordered[0].1 }
            if let last = ordered.last, date >= last.0 { return last.1 }
            for i in 0..<(ordered.count - 1) where date >= ordered[i].0 && date < ordered[i + 1].0 {
                let span = ordered[i + 1].0.timeIntervalSince(ordered[i].0)
                guard span > 0 else { return ordered[i].1 }
                let frac = date.timeIntervalSince(ordered[i].0) / span
                return ordered[i].1 + (ordered[i + 1].1 - ordered[i].1) * frac
            }
            return ordered[ordered.count - 1].1
        }

        var window: [(Date, Double)] = [(start, sample(at: start))]
        for (t, uv) in ordered where t > start && t < end {
            window.append((t, uv))
        }
        window.append((end, sample(at: end)))
        return window.sorted(by: { $0.0 < $1.0 })
    }

    /// The maximum number of past days Open-Meteo's forecast endpoint will
    /// serve alongside the forecast.
    private static let archiveWindowDays = 92

    /// Real hourly UV for a past day, fetched from Open-Meteo.
    ///
    /// Log Past previously modelled past days from a solar-elevation formula
    /// anchored to `max(currentUV, 5.0)` — that is, today's reading, or an
    /// invented 5.0, applied to a day that may have been overcast or in another
    /// season entirely. This asks what the sky actually did.
    ///
    /// Returns [] for dates in the future, dates outside the archive window, or
    /// any network or decoding failure; callers fall back to estimation.
    func archivedHourlyUV(from start: Date, to end: Date, near location: CLLocation) async -> [(Date, Double)] {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: start)
        let daysBack = calendar.dateComponents([.day], from: dayStart,
                                               to: calendar.startOfDay(for: Date())).day ?? 0
        guard daysBack >= 0, daysBack <= Self.archiveWindowDays else { return [] }

        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        // past_days must be at least 1; today's own hours come back either way.
        let pastDays = max(1, daysBack)
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&hourly=uv_index&timezone=auto&forecast_days=1&past_days=\(pastDays)"
        guard let url = URL(string: urlString) else { return [] }

        do {
            // A short timeout: callers show a spinner or hold a screen back
            // while this runs, and all of them have a fallback.
            let request = URLRequest(url: url, timeoutInterval: 10)
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(ArchiveUVResponse.self, from: data)

            // timezone=auto returns local wall-clock stamps for the requested
            // coordinates, so parse them in that zone rather than the device's.
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            formatter.timeZone = TimeZone(secondsFromGMT: decoded.utcOffsetSeconds) ?? .current

            var points: [(Date, Double)] = []
            for (stamp, uv) in zip(decoded.hourly.time, decoded.hourly.uvIndex) {
                guard let t = formatter.date(from: stamp) else { continue }
                points.append((t, uv))
            }
            guard !points.isEmpty else { return [] }
            return Self.uvWindow(hourly: points, from: start, to: end)
        } catch {
            return []
        }
    }
}

/// Minimal shape for the archive fetch: hourly UV plus the offset needed to
/// read its timestamps correctly.
private struct ArchiveUVResponse: Codable {
    let utcOffsetSeconds: Int
    let hourly: Hourly

    struct Hourly: Codable {
        let time: [String]
        let uvIndex: [Double]

        enum CodingKeys: String, CodingKey {
            case time
            case uvIndex = "uv_index"
        }
    }

    enum CodingKeys: String, CodingKey {
        case utcOffsetSeconds = "utc_offset_seconds"
        case hourly
    }
}
