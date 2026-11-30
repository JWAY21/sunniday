import Foundation
import HealthKit
import OSLog

class HealthManager: ObservableObject {
    private static let logger = Logger(subsystem: "com.jway.sunniday", category: "Health")
    @Published var isAuthorized = false
    @Published var lastError: String?
    
    private let healthStore = HKHealthStore()
    private let vitaminDType = HKQuantityType.quantityType(forIdentifier: .dietaryVitaminD)!
    private let fitzpatrickSkinType = HKObjectType.characteristicType(forIdentifier: .fitzpatrickSkinType)!
    /// Requested only on demand, never in the first-launch sheet. HealthKit has
    /// no "age" characteristic, so a birth year can only come from here.
    private let dateOfBirthType = HKObjectType.characteristicType(forIdentifier: .dateOfBirth)!

    init() {
        checkAuthorizationStatus()
    }
    
    /// - Parameter completion: called once the Health sheet has been dismissed,
    ///   whatever the user chose. Used to chain the notification prompt so the
    ///   two don't stack on top of each other at first launch.
    func requestAuthorization(completion: (() -> Void)? = nil) {
        guard HKHealthStore.isHealthDataAvailable() else {
            lastError = "Health data not available on this device"
            completion?()
            return
        }

        let typesToWrite: Set<HKSampleType> = [vitaminDType]
        // No dateOfBirth: the model only needs age in whole years, so the app
        // asks for a birth year instead of requesting a full date of birth on
        // the Health permission sheet.
        let typesToRead: Set<HKObjectType> = [vitaminDType, fitzpatrickSkinType]

        healthStore.requestAuthorization(toShare: typesToWrite, read: typesToRead) { [weak self] success, error in
            DispatchQueue.main.async {
                // `success` only means the sheet completed, not that the user
                // allowed anything. Treating it as permission sent every save
                // to Health, where it failed silently after a "Don't Allow".
                self?.refreshAuthorizationStatus()
                self?.lastError = error?.localizedDescription
                #if DEBUG
                if success {
                    Self.logger.debug("Health authorization granted")
                } else if let msg = error?.localizedDescription {
                    Self.logger.error("Health authorization failed: \(msg, privacy: .public)")
                }
                #endif
                completion?()
            }
        }
    }
    
    /// Asks Health for the date of birth and hands back the year only.
    ///
    /// Called only when the user taps Import in Settings, so the request never
    /// appears in the first-launch sheet. HealthKit has no age characteristic,
    /// so the sheet will say "Date of Birth" even though the app keeps nothing
    /// but the year.
    ///
    /// Why an import produced no year. The two failures need different advice,
    /// so they are reported separately rather than collapsed into "it failed".
    enum BirthYearImportResult {
        case imported(Int)
        /// Health holds no date of birth to read.
        case noDateInHealth
        /// Read access is off. iOS will not re-present the permission sheet for
        /// a type the user has already answered, so the only way back is the
        /// Health app itself.
        case accessDenied
        case healthUnavailable
    }

    func importBirthYearFromHealth(completion: @escaping (BirthYearImportResult) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else {
            completion(.healthUnavailable)
            return
        }

        healthStore.requestAuthorization(toShare: [], read: [dateOfBirthType]) { [weak self] _, _ in
            guard let self else {
                DispatchQueue.main.async { completion(.healthUnavailable) }
                return
            }
            // Attempt the read regardless of the reported success flag: that
            // flag only says the sheet completed, not that access was granted.
            // Note the sheet does not appear at all if this app has already been
            // asked about date of birth on this device, which is the usual cause
            // of a silent failure on an install that predates this feature.
            var result: BirthYearImportResult
            do {
                let components = try self.healthStore.dateOfBirthComponents()
                if let year = components.year {
                    result = .imported(year)
                } else {
                    result = .noDateInHealth
                }
            } catch {
                let code = (error as NSError).code
                #if DEBUG
                Self.logger.error("Birth year import failed: \(error.localizedDescription, privacy: .public) (code \(code))")
                #endif
                // HKError.errorAuthorizationDenied / errorAuthorizationNotDetermined
                if code == HKError.errorAuthorizationDenied.rawValue
                    || code == HKError.errorAuthorizationNotDetermined.rawValue {
                    result = .accessDenied
                } else {
                    result = .noDateInHealth
                }
            }
            let outcome = result
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    private func checkAuthorizationStatus() {
        refreshAuthorizationStatus()
    }

    /// Whether sessions can be written to Apple Health right now. Write access
    /// is the one HealthKit will reveal; read access is deliberately hidden.
    var canWriteToHealth: Bool {
        HKHealthStore.isHealthDataAvailable()
            && healthStore.authorizationStatus(for: vitaminDType) == .sharingAuthorized
    }

    /// Re-read permission, which the user can change in the Health app at any
    /// time while SUNniDAY is in the background.
    func refreshAuthorizationStatus() {
        isAuthorized = canWriteToHealth
    }

    // MARK: Records kept on this iPhone

    private let localStore = LocalVitaminDStore.shared

    /// Sessions saved on this iPhone because Health wasn't connected.
    var localEntryCount: Int { localStore.entries.count }

    /// Copy sessions saved on this iPhone into Apple Health, removing each from
    /// the iPhone only once Health has confirmed it, so a failure part-way
    /// through can't lose or duplicate anything.
    func moveLocalEntriesToHealth(completion: @escaping (_ moved: Int) -> Void) {
        guard canWriteToHealth else { completion(0); return }
        let pending = localStore.entries
        guard !pending.isEmpty else { completion(0); return }
        var moved = 0
        var remaining = pending.count
        for entry in pending {
            saveToHealth(iu: entry.iu, date: entry.date) { [weak self] saved in
                if saved {
                    self?.localStore.remove(entry.id)
                    moved += 1
                }
                remaining -= 1
                if remaining == 0 {
                    self?.objectWillChange.send()
                    completion(moved)
                }
            }
        }
    }
    
    /// Record a session. It goes to Apple Health if the app may write there,
    /// and is kept on this iPhone otherwise, or if Health refuses it. Either
    /// way it is stored, so the completion always reports success unless
    /// there was nothing to save.
    ///
    /// This used to require Health: without it, the save screen closed as if
    /// it had worked and the session was simply dropped.
    func saveVitaminD(amount: Double, date: Date = Date(), completion: ((Bool) -> Void)? = nil) {
        guard amount > 0 else { completion?(false); return }
        guard canWriteToHealth else {
            localStore.add(iu: amount, date: date)
            objectWillChange.send()
            completion?(true)
            return
        }
        saveToHealth(iu: amount, date: date) { [weak self] saved in
            if !saved {
                self?.localStore.add(iu: amount, date: date)
                self?.objectWillChange.send()
            }
            completion?(true)
        }
    }

    private func saveToHealth(iu amount: Double, date: Date, completion: @escaping (Bool) -> Void) {
        // Convert IU to micrograms (1 IU = 0.025 mcg)
        let micrograms = amount * 0.025
        let quantity = HKQuantity(unit: .gramUnit(with: .micro), doubleValue: micrograms)
        let sample = HKQuantitySample(
            type: vitaminDType,
            quantity: quantity,
            start: date,
            end: date,
            metadata: [
                HKMetadataKeyWasUserEntered: false,
                "Source": "SUNniDAY - UV Exposure",
                "Method": "Calculated from UV exposure",
                "OriginalValueInIU": amount
            ]
        )

        healthStore.save(sample) { [weak self] success, error in
            DispatchQueue.main.async {
                if let error = error {
                    self?.lastError = error.localizedDescription
                    #if DEBUG
                    Self.logger.error("Save vitamin D failed: \(error.localizedDescription, privacy: .public)")
                    #endif
                    completion(false)
                } else {
                    #if DEBUG
                    Self.logger.debug("Saved vitamin D sample: \(micrograms, privacy: .public) mcg at \(date.timeIntervalSince1970, privacy: .public)")
                    #endif
                    completion(true)
                }
            }
        }
    }

    func getTodaysVitaminD(completion: @escaping (Double?) -> Void) {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
        
        let predicate = HKQuery.predicateForSamples(
            withStart: startOfDay,
            end: endOfDay,
            options: .strictStartDate
        )
        
        let query = HKStatisticsQuery(
            quantityType: vitaminDType,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum
        ) { _, result, error in
            DispatchQueue.main.async {
                let local = self.localStore.total(from: startOfDay, to: endOfDay)
                if let sum = result?.sumQuantity() {
                    // Convert micrograms back to IU (1 mcg = 40 IU)
                    let micrograms = sum.doubleValue(for: .gramUnit(with: .micro))
                    completion(micrograms * 40.0 + local)
                } else {
                    completion(local > 0 ? local : nil)
                }
            }
        }
        
        healthStore.execute(query)
    }
    
    func getVitaminDHistory(days: Int, completion: @escaping ([Date: Double]) -> Void) {
        let calendar = Calendar.current
        let endDate = Date()
        guard let startDate = calendar.date(byAdding: .day, value: -days, to: endDate) else {
            completion([:])
            return
        }
        
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )
        
        var dailyTotals: [Date: Double] = [:]
        
        let query = HKSampleQuery(
            sampleType: vitaminDType,
            predicate: predicate,
            limit: HKObjectQueryNoLimit,
            sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
        ) { _, samples, error in
            guard let samples = samples as? [HKQuantitySample], error == nil else {
                // No Health access (or none granted): the iPhone's own records
                // are the whole history.
                DispatchQueue.main.async {
                    completion(self.localStore.dailyTotals(from: startDate, to: endDate))
                }
                return
            }
            
            // Group samples by day
            for sample in samples {
                let micrograms = sample.quantity.doubleValue(for: .gramUnit(with: .micro))
                let iuValue = micrograms * 40.0
                let dayStart = calendar.startOfDay(for: sample.startDate)
                
                dailyTotals[dayStart, default: 0] += iuValue
            }
            
            DispatchQueue.main.async {
                for (day, iu) in self.localStore.dailyTotals(from: startDate, to: endDate) {
                    dailyTotals[day, default: 0] += iu
                }
                completion(dailyTotals)
            }
        }
        
        healthStore.execute(query)
    }
    
    func getFitzpatrickSkinType(completion: @escaping (HKFitzpatrickSkinType?) -> Void) {
        do {
            let skinType = try healthStore.fitzpatrickSkinType()
            DispatchQueue.main.async {
                completion(skinType.skinType)
            }
        } catch {
            DispatchQueue.main.async {
                self.lastError = error.localizedDescription
                completion(nil)
            }
        }
    }
    

    
    func readVitaminDIntake(from startDate: Date, to endDate: Date, completion: @escaping (Double, Error?) -> Void) {
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )
        
        let query = HKStatisticsQuery(
            quantityType: vitaminDType,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum
        ) { _, result, error in
            DispatchQueue.main.async {
                let local = self.localStore.total(from: startDate, to: endDate)
                if let sum = result?.sumQuantity() {
                    // Convert micrograms back to IU (1 mcg = 40 IU)
                    let micrograms = sum.doubleValue(for: .gramUnit(with: .micro))
                    completion(micrograms * 40.0 + local, error)
                } else {
                    completion(local, error)
                }
            }
        }
        
        healthStore.execute(query)
    }
}
