import SwiftUI
import CoreLocation

/// Set the app's location by typing a suburb, town or postcode, for anyone who
/// doesn't want to share their location. Without this, declining location
/// access left the app with no UV at all.
struct LocationSearchView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var locationManager: LocationManager

    @State private var query = ""
    @State private var matches: [LocationManager.PlaceMatch] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        TextField("Suburb or postcode, and country", text: $query)
                            .focused($fieldFocused)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit(search)
                        if isSearching {
                            ProgressView()
                        } else if !query.isEmpty {
                            Button("Search", action: search)
                        }
                    }
                } footer: {
                    Text("For example \"Byron Bay, Australia\" or \"2481 Australia\". It's looked up by Apple and used only to get the UV where you are.")
                }

                if !matches.isEmpty {
                    Section("Choose your location") {
                        ForEach(matches) { match in
                            Button {
                                locationManager.useManualPlace(match)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(match.name).foregroundColor(.primary)
                                    if !match.detail.isEmpty {
                                        Text(match.detail)
                                            .font(.footnote)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else if hasSearched && !isSearching {
                    Section {
                        Text("No places found. Try adding the state or country.")
                            .foregroundColor(.secondary)
                    }
                }

                if locationManager.manualPlace != nil {
                    Section {
                        Button {
                            locationManager.useCurrentLocation()
                            dismiss()
                        } label: {
                            Label("Use my current location instead", systemImage: "location.fill")
                        }
                    } footer: {
                        Text("SUNniDAY will ask for permission if it doesn't have it. If location access is off, turn it on in Settings, Privacy & Security, Location Services.")
                    }
                }
            }
            .navigationTitle("Your Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { fieldFocused = true }
        }
        .preferredColorScheme(.dark)
    }

    private func search() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        Task {
            let found = await locationManager.searchPlaces(query)
            matches = found
            hasSearched = true
            isSearching = false
        }
    }
}
