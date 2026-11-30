import SwiftUI

/// Set-once personal values that feed the model.
///
/// These live behind the gear rather than on the main screen, which is for
/// things you change per session: clothing, sunscreen, starting and ending a
/// session.
struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var vitaminDCalculator: VitaminDCalculator
    @EnvironmentObject var healthManager: HealthManager
    @EnvironmentObject var locationManager: LocationManager

    @State private var showLocationSearch = false
    @State private var isMoving = false
    @State private var moveResult: String?

    @State private var showBirthYearPicker = false
    @State private var isImporting = false
    /// Nil until an import has actually been attempted, so the advice below
    /// only appears once the user has tried.
    @State private var lastImport: HealthManager.BirthYearImportResult?

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button(action: { showBirthYearPicker = true }) {
                        HStack {
                            Text("Year of birth")
                                .foregroundColor(.primary)
                            Spacer()
                            if let year = vitaminDCalculator.birthYear {
                                Text(String(year))
                                    .foregroundColor(.secondary)
                            } else {
                                // Called out rather than shown as ordinary
                                // placeholder text: unset means no age
                                // adjustment at all, which quietly inflates the
                                // estimate for anyone over 20.
                                HStack(spacing: 4) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                    Text("Not set")
                                }
                                .foregroundColor(.orange)
                                .fontWeight(.semibold)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                    }

                    Button(action: importFromHealth) {
                        HStack {
                            Image(systemName: "heart.fill")
                                .foregroundColor(.pink)
                            Text("Import from Apple Health")
                            Spacer()
                            if isImporting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isImporting)

                    if case .accessDenied = lastImport {
                        Button(action: openHealthApp) {
                            HStack {
                                Image(systemName: "arrow.up.forward.app.fill")
                                    .foregroundColor(.pink)
                                Text("Open Apple Health")
                            }
                        }
                    }
                } header: {
                    Text("About you")
                } footer: {
                    footerText
                }

                locationSection
                dataSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button("Done") { dismiss() })
            .preferredColorScheme(.dark)
            .sheet(isPresented: $showBirthYearPicker) {
                BirthYearPicker(selection: $vitaminDCalculator.birthYear)
            }
            .sheet(isPresented: $showLocationSearch) {
                LocationSearchView()
                    .environmentObject(locationManager)
            }
            .onAppear { healthManager.refreshAuthorizationStatus() }
        }
        .presentationBackground(Color(UIColor.systemBackground).opacity(0.99))
    }

    // MARK: Location

    private var locationSection: some View {
        Section {
            Button(action: { showLocationSearch = true }) {
                HStack {
                    Text("Location").foregroundColor(.primary)
                    Spacer()
                    Text(locationManager.manualPlace?.name ?? "Current location")
                        .foregroundColor(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.6))
                }
            }
        } header: {
            Text("Location")
        } footer: {
            if locationManager.manualPlace != nil {
                Text("Using a place you entered. UV is looked up for there, wherever you actually are, so change it when you travel.")
            } else {
                Text("Using your iPhone's location. Tap to enter a suburb or postcode instead.")
            }
        }
    }

    // MARK: Where sessions are saved

    private var dataSection: some View {
        Section {
            HStack {
                Image(systemName: healthManager.isAuthorized ? "heart.fill" : "iphone")
                    .foregroundColor(healthManager.isAuthorized ? .pink : .secondary)
                Text("Sessions saved to")
                Spacer()
                Text(healthManager.isAuthorized ? "Apple Health" : "This iPhone")
                    .foregroundColor(.secondary)
            }

            if healthManager.isAuthorized && healthManager.localEntryCount > 0 {
                Button(action: moveToHealth) {
                    HStack {
                        Image(systemName: "arrow.up.heart.fill").foregroundColor(.pink)
                        Text("Copy \(healthManager.localEntryCount) earlier \(healthManager.localEntryCount == 1 ? "session" : "sessions") to Apple Health")
                        Spacer()
                        if isMoving { ProgressView() }
                    }
                }
                .disabled(isMoving)
            }

            if !healthManager.isAuthorized {
                Button(action: openHealthApp) {
                    HStack {
                        Image(systemName: "arrow.up.forward.app.fill").foregroundColor(.pink)
                        Text("Open Apple Health")
                    }
                }
            }
        } header: {
            Text("Your data")
        } footer: {
            if let moveResult {
                Text(moveResult)
            } else if healthManager.isAuthorized {
                Text("Each session is saved to Apple Health, where other apps and your doctor can see it.")
            } else {
                Text("Apple Health isn't connected, so sessions are kept in SUNniDAY on this iPhone. They still count in Today and History. To use Health instead, turn on SUNniDAY in the Health app under Profile, Apps, SUNniDAY; earlier sessions can then be copied across.")
            }
        }
    }

    private func moveToHealth() {
        isMoving = true
        moveResult = nil
        healthManager.moveLocalEntriesToHealth { moved in
            isMoving = false
            let left = healthManager.localEntryCount
            moveResult = left == 0
                ? "Copied \(moved) \(moved == 1 ? "session" : "sessions") to Apple Health."
                : "Copied \(moved). \(left) couldn't be copied and are still on this iPhone, so nothing was lost; try again later."
        }
    }

    @ViewBuilder
    private var footerText: some View {
        switch lastImport {
        case .accessDenied:
            // iOS will not show the permission sheet again once this app has
            // been answered about date of birth, so pointing at the sheet would
            // be useless advice. The Health app is the only route back.
            Text("SUNniDAY does not have permission to read your date of birth, and iOS will not ask again. Turn it on in Apple Health under Profile, Apps and Services, SUNniDAY. Or just tap Year of birth above and choose it yourself.")
                .foregroundColor(.orange)
        case .noDateInHealth:
            Text("Apple Health does not have a date of birth set. You can add one in Health, or tap Year of birth above and choose it yourself.")
                .foregroundColor(.orange)
        case .healthUnavailable:
            Text("Apple Health is not available on this device. Tap Year of birth above to set it yourself.")
                .foregroundColor(.orange)
        case .imported, .none:
            if vitaminDCalculator.birthYear == nil {
                Text("Please set your year of birth. Vitamin D synthesis declines gradually with age, and until this is set SUNniDAY applies no age adjustment at all, which overestimates for anyone over 20. The year is enough; it never asks for a full date of birth, and importing keeps only the year.")
                    .foregroundColor(.orange)
            } else {
                Text("Vitamin D synthesis declines gradually with age, so SUNniDAY adjusts its estimate using your birth year. The year is enough; it never asks for a full date of birth, and importing keeps only the year.")
            }
        }
    }

    private func importFromHealth() {
        isImporting = true
        lastImport = nil
        healthManager.importBirthYearFromHealth { result in
            isImporting = false
            lastImport = result
            if case .imported(let year) = result {
                vitaminDCalculator.birthYear = year
            }
        }
    }

    private func openHealthApp() {
        if let url = URL(string: "x-apple-health://") {
            UIApplication.shared.open(url)
        }
    }
}
