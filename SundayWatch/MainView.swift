import SwiftUI

struct MainView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    uvHeader
                    statsRow
                    sessionCard
                    if let status = store.status {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("SUNniDAY")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .containerBackground(SunColors.background.gradient, for: .navigation)
            .sheet(item: $store.review) { review in
                ReviewView(review: review)
            }
        }
    }

    private var uvHeader: some View {
        VStack(spacing: 0) {
            Text("UV INDEX")
                .font(.system(size: 11, weight: .bold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.7))
            Text(String(format: "%.1f", store.uvNow))
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .foregroundStyle(SunColors.uv(store.uvNow))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    private var statsRow: some View {
        HStack {
            stat("BURN", value: store.burnMinutes.map(Self.duration) ?? "—")
            stat("TODAY", value: store.format(iu: store.todayIU))
        }
    }

    private func stat(_ label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.65))
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var sessionCard: some View {
        if let start = store.sessionStart {
            // Recomputed from timestamps each time it redraws, so it's right
            // however long the screen was off.
            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(spacing: 6) {
                    Text(store.format(iu: store.sessionIU(at: context.date)))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(start, style: .timer)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                    Button(role: .destructive) {
                        store.end()
                    } label: {
                        Label("End", systemImage: "stop.circle.fill")
                    }
                    .tint(SunColors.gold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }
        } else {
            Button {
                store.begin()
            } label: {
                Label(store.uvNow > 0 ? "Begin" : "No UV now", systemImage: "sun.max.fill")
            }
            .tint(SunColors.gold)
            .disabled(store.uvNow <= 0)
        }
    }

    static func duration(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return total < 60 ? "\(total)m" : "\(total / 60)h \(total % 60)m"
    }
}

/// End of a session: the amount and length, and a choice, before anything is
/// written to Health. The same review step the iPhone shows.
struct ReviewView: View {
    @EnvironmentObject private var store: WatchStore
    @Environment(\.dismiss) private var dismiss
    let review: WatchStore.SessionReview

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "sun.max.fill")
                    .font(.title2)
                    .foregroundStyle(SunColors.gold)
                Text(store.format(iu: review.iu))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(MainView.duration(review.end.timeIntervalSince(review.start) / 60))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if review.iu <= 0 {
                    Text("The sun was too low to make any vitamin D.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button("Save") { store.save(review) }
                    .tint(SunColors.gold)
                    .disabled(review.iu <= 0)
                Button("Keep Going") { dismiss() }
                Button("End and Don't Save", role: .destructive) { store.discard() }
            }
        }
        .navigationTitle("Session")
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        List {
            Picker("Skin type", selection: $store.skinType) {
                ForEach(SkinType.allCases, id: \.self) { Text($0.description).tag($0) }
            }
            Picker("Clothing", selection: $store.clothing) {
                ForEach(ClothingLevel.allCases, id: \.self) { Text($0.shortDescription).tag($0) }
            }
            Picker("Sunscreen", selection: $store.sunscreen) {
                ForEach(SunscreenLevel.allCases, id: \.self) { Text($0.description).tag($0) }
            }
            Toggle("Show mcg", isOn: $store.usesMCG)

            Section {
                if let year = store.birthYear {
                    LabeledContent("Born", value: String(year))
                }
            } footer: {
                Text("These follow your iPhone, and change there when you change them there. Set your year of birth in the iPhone app.")
            }
        }
        .navigationTitle("Settings")
    }
}

enum SunColors {
    static let gold = Color(red: 0.96, green: 0.78, blue: 0.26)
    static let background = Color(red: 0.36, green: 0.42, blue: 0.70)

    /// The standard UV index bands.
    static func uv(_ value: Double) -> Color {
        switch value {
        case ..<3:  return .green
        case ..<6:  return .yellow
        case ..<8:  return .orange
        case ..<11: return .red
        default:    return .purple
        }
    }
}
