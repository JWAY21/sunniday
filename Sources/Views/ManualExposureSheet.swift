import SwiftUI
import CoreLocation

struct ManualExposureSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var vitaminDCalculator: VitaminDCalculator
    @EnvironmentObject var uvService: UVService
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var healthManager: HealthManager
    
    @State private var sessionDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var startTime = Date()
    @State private var endTime = Date()
    @State private var selectedClothing: ClothingLevel = .light
    @State private var selectedSunscreen: SunscreenLevel = .none
    @State private var showClothingPicker = false
    @State private var showSunscreenPicker = false
    @State private var isCalculating = false
    @State private var calculatedVitaminD: Double = 0
    @State private var errorMessage: String?
    @State private var uvDataPoints: [(time: Date, uv: Double)] = []

    private let calendar = Calendar.current

    private var dateRange: ClosedRange<Date> {
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: Date()))!
        return sevenDaysAgo...Date()
    }

    private var startTimeRange: ClosedRange<Date> {
        let dayStart = calendar.startOfDay(for: sessionDate)
        let dayEnd = calendar.isDateInToday(sessionDate) ? Date() : calendar.date(byAdding: .day, value: 1, to: dayStart)!.addingTimeInterval(-60)
        return dayStart...dayEnd
    }

    private var endTimeRange: ClosedRange<Date> {
        let dayEnd = calendar.isDateInToday(sessionDate) ? Date() : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: sessionDate))!.addingTimeInterval(-60)
        let clampedStart = min(startTime, dayEnd)
        return clampedStart...dayEnd
    }

    /// Combines the selected day (sessionDate) with the hour/minute from a time picker value.
    private func combineDateAndTime(date: Date, time: Date) -> Date {
        var comps = calendar.dateComponents([.hour, .minute], from: time)
        comps.year  = calendar.component(.year,  from: date)
        comps.month = calendar.component(.month, from: date)
        comps.day   = calendar.component(.day,   from: date)
        return calendar.date(from: comps) ?? time
    }

    private var effectiveStartTime: Date { combineDateAndTime(date: sessionDate, time: startTime) }
    private var effectiveEndTime:   Date { combineDateAndTime(date: sessionDate, time: endTime) }
    
    private var formattedDuration: String {
        guard effectiveEndTime > effectiveStartTime else { return "--" }
        let minutes = Int(effectiveEndTime.timeIntervalSince(effectiveStartTime) / 60)
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let remaining = minutes % 60
        return remaining == 0 ? "\(hours) hr" : "\(hours) hr \(remaining) min"
    }

    private var formattedAmount: String {
        if calculatedVitaminD <= 0 { return "--" }
        if calculatedVitaminD < 1000 { return "\(Int(calculatedVitaminD)) IU" }
        if calculatedVitaminD < 100000 {
            let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
            return "\(f.string(from: NSNumber(value: calculatedVitaminD)) ?? "\(Int(calculatedVitaminD))") IU"
        }
        return String(format: "%.0fK IU", calculatedVitaminD / 1000)
    }

    var body: some View {
        NavigationView {
            ZStack {
                // Gradient background to match SessionCompletionSheet
                LinearGradient(
                    colors: [Color(hex: "7f92d6"), Color(hex: "a9a3e0")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                
                VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 24) {
                    // Header icon
                    VStack(spacing: 20) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 60))
                            .foregroundColor(.yellow)
                            .symbolEffect(.pulse)
                            .padding(.top, 10)
                    }
                    
                    // Date + time selection
                    VStack(spacing: 16) {
                        // Date picker
                        VStack(alignment: .leading, spacing: 8) {
                            Text("DATE")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.6))
                                .tracking(1.2)
                            DatePicker("", selection: $sessionDate, in: dateRange, displayedComponents: [.date])
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                                .frame(height: 100)
                                    .clipped()
                                .onChange(of: sessionDate) { _, newDate in
                                    // Clamp start/end into valid range for new date
                                    let dayStart = calendar.startOfDay(for: newDate)
                                    let isToday = calendar.isDateInToday(newDate)
                                    let dayEnd = isToday ? Date() : calendar.date(byAdding: .day, value: 1, to: dayStart)!.addingTimeInterval(-60)
                                    startTime = min(max(startTime, dayStart), dayEnd.addingTimeInterval(-300))
                                    endTime   = min(max(endTime,   startTime.addingTimeInterval(300)), dayEnd)
                                    calculateVitaminD()
                                }
                        }

                        // Start time
                        VStack(alignment: .leading, spacing: 8) {
                            Text("START TIME")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.6))
                                .tracking(1.2)
                            DatePicker("", selection: $startTime, in: startTimeRange, displayedComponents: [.hourAndMinute])
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                                .frame(height: 100)
                                    .clipped()
                                .onChange(of: startTime) { _, newValue in
                                    if endTime <= newValue {
                                        let range = endTimeRange
                                        endTime = min(newValue.addingTimeInterval(300), range.upperBound)
                                    }
                                    calculateVitaminD()
                                }
                        }

                        // End time
                        VStack(alignment: .leading, spacing: 8) {
                            Text("END TIME")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.6))
                                .tracking(1.2)
                            DatePicker("", selection: $endTime, in: endTimeRange, displayedComponents: [.hourAndMinute])
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                                .frame(height: 100)
                                    .clipped()
                                .onChange(of: endTime) { _, _ in
                                    calculateVitaminD()
                                }
                        }
                    }
                    .padding()
                    .background(Color.black.opacity(0.2))
                    .cornerRadius(12)
                    
                    // Duration displayed in header above
                    
                    // Clothing and Sunscreen selection
                    HStack(spacing: 12) {
                        // Clothing button
                        Button(action: { showClothingPicker.toggle() }) {
                            VStack(spacing: 10) {
                                Text("CLOTHING")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white.opacity(0.7))
                                    .tracking(1.5)
                                
                                HStack {
                                    Text(selectedClothing.shortDescription)
                                        .font(.system(size: 16, weight: .medium))
                                    
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 12))
                                }
                                .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Color.black.opacity(0.2))
                            .cornerRadius(15)
                        }
                        .sheet(isPresented: $showClothingPicker) {
                            ClothingPicker(selection: $selectedClothing)
                                .presentationDetents([.medium])
                                .presentationDragIndicator(.visible)
                        }
                        .onChange(of: selectedClothing) { _, _ in
                            calculateVitaminD()
                        }
                        
                        // Sunscreen button
                        Button(action: { showSunscreenPicker.toggle() }) {
                            VStack(spacing: 10) {
                                Text("SUNSCREEN")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white.opacity(0.7))
                                    .tracking(1.5)
                                
                                HStack {
                                    Text(selectedSunscreen.description)
                                        .font(.system(size: 16, weight: .medium))
                                    
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 12))
                                }
                                .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Color.black.opacity(0.2))
                            .cornerRadius(15)
                        }
                        .sheet(isPresented: $showSunscreenPicker) {
                            SunscreenPicker(selection: $selectedSunscreen)
                                .presentationDetents([.medium])
                                .presentationDragIndicator(.visible)
                        }
                        .onChange(of: selectedSunscreen) { _, _ in
                            calculateVitaminD()
                        }
                    }
                    
                    // Error message
                    if let error = errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                    }
                    
                    // Result display
                    if isCalculating {
                        ProgressView("Calculating...")
                            .progressViewStyle(CircularProgressViewStyle())
                            .padding()
                            .frame(maxWidth: .infinity)
                    } else {
                        if !uvDataPoints.isEmpty {
                        VStack(spacing: 16) {
                            Text("UV DURING EXPOSURE")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.6))
                                .tracking(1.2)
                            
                            // UV data points used
                            if !uvDataPoints.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(uvDataPoints, id: \.time) { point in
                                        HStack {
                                            Text(point.time, style: .time)
                                                .font(.caption2)
                                                .foregroundColor(.white.opacity(0.8))
                                            Spacer()
                                            Text("UV: \(String(format: "%.1f", point.uv))")
                                                .font(.caption2)
                                                .foregroundColor(.white)
                                        }
                                    }
                                }
                                .padding()
                                .background(Color.black.opacity(0.2))
                                .cornerRadius(12)
                            }
                        }
                        .padding()
                        .background(Color.black.opacity(0.2))
                        .cornerRadius(12)
                        }

                        // Summary + Save card. Deliberately outside any
                        // "estimate > 0" condition: a zero estimate is a real
                        // answer (the sun was down), and hiding the whole card
                        // left the sheet showing nothing but a Cancel button,
                        // which reads as the feature being broken.
                        VStack(spacing: 12) {
                            // Summary just above the Save button (no surrounding box)
                            VStack(spacing: 6) {
                                Text("VITAMIN D ESTIMATE")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white.opacity(0.6))
                                    .tracking(1.2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .allowsTightening(true)
                                Text(formattedAmount)
                                    .font(.system(size: 28, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .allowsTightening(true)
                                if calculatedVitaminD <= 0, let reason = zeroEstimateReason {
                                    Text(reason)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.7))
                                        .multilineTextAlignment(.center)
                                        .padding(.top, 2)
                                }
                            }
                            .frame(maxWidth: .infinity)

                            // Save button
                            Button(action: saveToHealth) {
                                Text("Save")
                                    .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color.white.opacity(0.2))
                                .cornerRadius(15)
                            }
                            .disabled(isCalculating || calculatedVitaminD <= 0)
                        }
                        .padding()
                        .background(Color.black.opacity(0.2))
                        .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 20)
                }
                .scrollBounceBehavior(.basedOnSize)

                // Cancel stays pinned below the scroll area. It used to sit
                // inside the ScrollView, so on a short window (an iPad
                // compatibility window, or landscape) it fell off the bottom
                // and the wheel pickers above swallowed the drag needed to
                // scroll down to it.
                Button(action: { dismiss() }) {
                    Text("Cancel")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                }
            }
            .navigationTitle("Log Past Exposure")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.clear)
        .onAppear {
            let now = Date()
            sessionDate = calendar.startOfDay(for: now)
            startTime   = now.addingTimeInterval(-3600) // 1 hour ago
            endTime     = now
            calculateVitaminD()
        }
    }
    
    /// Why an estimate came out at zero, so the sheet can say so rather than
    /// showing a dash and a disabled button.
    private var zeroEstimateReason: String? {
        guard calculatedVitaminD <= 0 else { return nil }
        if uvDataPoints.isEmpty { return nil }   // the error message covers this
        return uvDataPoints.allSatisfy { $0.uv <= 0 }
            ? "The sun was below the horizon for this whole period, so no vitamin D was made."
            : "The UV was too low over this period to produce a measurable amount."
    }

    private func calculateVitaminD() {
        errorMessage = nil
        isCalculating = true
        uvDataPoints.removeAll()
        
        // Ensure we have location
        guard let location = locationManager.location else {
            errorMessage = "Location not available"
            isCalculating = false
            return
        }

        let start = effectiveStartTime
        let end   = effectiveEndTime

        Task {
            let historicalUV = await fetchHistoricalUV(for: location, from: start, to: end)
            
            await MainActor.run {
                guard !historicalUV.isEmpty else {
                    errorMessage = "Could not fetch UV data for this time period"
                    isCalculating = false
                    return
                }
                
                // Store UV data points for display
                uvDataPoints = historicalUV
                
                // Sum the weighted dose across the whole session, then put it
                // on the curve once. Converting each stretch separately
                // restarted the saturation curve every hour.
                var totalDose = 0.0

                for i in 0..<historicalUV.count {
                    // Calculate duration for this interval
                    let intervalStart = historicalUV[i].time
                    let intervalEnd: Date

                    if i < historicalUV.count - 1 {
                        intervalEnd = historicalUV[i + 1].time
                    } else {
                        intervalEnd = end
                    }

                    let duration = intervalEnd.timeIntervalSince(intervalStart) / 60.0 // minutes

                    // Trapezoidal: the mean of the readings at either end, as
                    // the live and widget integrators use, rather than holding
                    // the opening reading for the whole stretch.
                    let uvIndex = i < historicalUV.count - 1
                        ? (historicalUV[i].uv + historicalUV[i + 1].uv) / 2.0
                        : historicalUV[i].uv

                    // Weight each interval by the sun's elevation at ITS OWN
                    // midpoint. Without this the estimate used the live
                    // factor for right now, so logging a morning session
                    // after sunset scaled every hour by ~0.
                    let midpoint = intervalStart.addingTimeInterval(
                        intervalEnd.timeIntervalSince(intervalStart) / 2.0)
                    let elevation = calculateSolarPosition(for: midpoint, at: location).elevation
                    let quality = vitaminDCalculator.vitaminDQualityFactor(
                        forElevationDegrees: elevation)

                    totalDose += vitaminDCalculator.loggedDose(
                        uvIndex: uvIndex,
                        exposureMinutes: duration,
                        qualityFactor: quality,
                        sunscreenLevel: selectedSunscreen
                    )
                }

                calculatedVitaminD = vitaminDCalculator.loggedSessionIU(
                    totalDose: totalDose,
                    clothingLevel: selectedClothing,
                    on: start
                )
                isCalculating = false
            }
        }
    }
    
    private func fetchHistoricalUV(for location: CLLocation, from startTime: Date, to endTime: Date) async -> [(time: Date, uv: Double)] {
        // Prefer cached hourly UV from UVService when available
        let cached = uvService.historicalUVPoints(from: startTime, to: endTime, near: location)
        if !cached.isEmpty {
            return cached.map { (time: $0.0, uv: $0.1) }
        }

        // Then the real archive. The cache only holds days UVService has
        // actually seen, so anything older than the last few days used to fall
        // straight through to estimation.
        let archived = await uvService.archivedHourlyUV(from: startTime, to: endTime, near: location)
        if !archived.isEmpty {
            return archived.map { (time: $0.0, uv: $0.1) }
        }

        // Last resort, offline or beyond the archive window: model it from
        // solar elevation. Approximate by construction — it knows nothing about
        // cloud — so it is only ever reached when real data is unavailable.
        var dataPoints: [(time: Date, uv: Double)] = []
        var currentTime = startTime
        let hourInterval: TimeInterval = 3600 // 1 hour
        while currentTime <= endTime {
            let uvIndex = await estimateUVForTime(currentTime, at: location)
            dataPoints.append((time: currentTime, uv: uvIndex))
            currentTime = currentTime.addingTimeInterval(hourInterval)
        }
        if dataPoints.last?.time != endTime {
            let uvIndex = await estimateUVForTime(endTime, at: location)
            dataPoints.append((time: endTime, uv: uvIndex))
        }
        return dataPoints
    }
    
    private func estimateUVForTime(_ time: Date, at location: CLLocation) async -> Double {
        // This is a simplified estimation based on solar elevation
        // In a real app, you'd fetch actual historical UV data from the API
        
        let solarData = calculateSolarPosition(for: time, at: location)
        
        // Simple UV estimation based on solar elevation
        if solarData.elevation <= 0 {
            return 0 // No UV when sun is below horizon
        }
        
        // Get the current day's max UV (this should come from API)
        let maxUV = await getCurrentDayMaxUV()
        
        // Estimate UV based on solar elevation
        // UV is roughly proportional to sin(elevation) with adjustments
        let elevationRadians = solarData.elevation * .pi / 180
        let uvFactor = max(0, sin(elevationRadians))
        
        return maxUV * uvFactor
    }
    
    private func getCurrentDayMaxUV() async -> Double {
        // In a real implementation, this would fetch from the API
        // For now, use current UV as a rough approximation
        return max(uvService.currentUV, 5.0) // Assume at least UV 5 for midday
    }
    
    private func calculateSolarPosition(for date: Date, at location: CLLocation) -> (elevation: Double, azimuth: Double) {
        // Simplified solar position calculation
        // In production, use a proper astronomy library
        
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        
        let calendar = Calendar.current
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        
        // Solar declination (simplified)
        let declination = 23.45 * sin(360.0 * Double(dayOfYear - 81) / 365.0 * .pi / 180.0)
        
        // Hour angle
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let hourOfDay = Double(components.hour ?? 12) + Double(components.minute ?? 0) / 60.0
        // Solar noon in LOCAL clock time. `12 - longitude/15` alone is solar
        // noon in UTC, but hourOfDay above is local, so omitting the zone
        // offset shifted the whole solar day by it — ten hours in eastern
        // Australia, which put the sun below the horizon for the entire real
        // day and reported a sunlit 5am with a dark 11am.
        let zoneOffsetHours = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600.0
        let solarNoon = 12.0 - longitude / 15.0 + zoneOffsetHours
        let hourAngle = 15.0 * (hourOfDay - solarNoon)
        
        // Solar elevation (simplified)
        let latRad = latitude * .pi / 180.0
        let decRad = declination * .pi / 180.0
        let hourRad = hourAngle * .pi / 180.0
        
        let elevation = asin(sin(latRad) * sin(decRad) + cos(latRad) * cos(decRad) * cos(hourRad)) * 180.0 / .pi
        
        return (elevation: elevation, azimuth: 0) // Azimuth calculation omitted for simplicity
    }
    
    private func saveToHealth() {
        let amount = calculatedVitaminD
        let date   = effectiveStartTime
        healthManager.saveVitaminD(amount: amount, date: date) { _ in
            // Update UI immediately with manual addition
            vitaminDCalculator.addManualEntry(amount: amount, on: date)
            // Refresh cached Health base and widget
            vitaminDCalculator.refreshTodayTotals(forceWidget: true)
        }
        
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.impactOccurred()
        
        // Dismiss after short delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            dismiss()
        }
    }
}
