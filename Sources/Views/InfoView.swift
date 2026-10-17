import SwiftUI
import Charts

/// Everything the app explains, behind the ⓘ button.
///
/// Organised as a learning path, simplest on the left: six numbered steps, then
/// two reference tabs. Each topic is covered once, at the depth of the tab it
/// lives in, and later tabs build on earlier ones rather than repeating them.
/// This replaces two separate screens ("How It Works" and "The Life of Vitamin
/// D"), each with its own Basics and Science depth, which between them
/// explained the photoequilibrium plateau six times and the sun-versus-
/// supplement comparison twice.
enum LearnTab: Int, CaseIterable, Identifiable {
    case basics, yourSun, journey, model, limits, deepDive, glossary, sources

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .basics:   return "Basics"
        case .yourSun:  return "Your Sun"
        case .journey:  return "Journey"
        case .model:    return "The Model"
        case .limits:   return "Limits"
        case .deepDive: return "Deep Dive"
        case .glossary: return "Glossary"
        case .sources:  return "Sources"
        }
    }

    /// One line under the strip saying what this tab is for.
    var subtitle: String {
        switch self {
        case .basics:   return "Start here. What vitamin D is, and what the app is telling you."
        case .yourSun:  return "What changes how much vitamin D you make, and what you can do about it."
        case .journey:  return "Follow one molecule from a flash of sunlight to a switch on your DNA."
        case .model:    return "How SUNniDAY turns sunlight into a number, step by step."
        case .limits:   return "What the estimates can't know. Read this before trusting any figure."
        case .deepDive: return "The biochemistry behind the Journey: the chemistry, the rates, the enzymes."
        case .glossary: return "Every highlighted term in one place. Tap a term to open it."
        case .sources:  return "The research behind every number, with a note on what each paper supports."
        }
    }

    /// Steps 1 to 6 form the path; glossary and sources are reference.
    var stepNumber: Int? { self.rawValue < LearnTab.glossary.rawValue ? rawValue + 1 : nil }

    var referenceIcon: String {
        self == .glossary ? "character.book.closed.fill" : "book.fill"
    }

    var next: LearnTab? { LearnTab(rawValue: rawValue + 1) }

    static let pathLength = 6
}

struct InfoView: View {
    @Environment(\.dismiss) var dismiss

    /// Opens on this tab instead of the last one visited (the wordmark easter
    /// egg goes straight to the Journey).
    var startAt: LearnTab? = nil

    @AppStorage("learnTab") private var storedTab = LearnTab.basics.rawValue
    @State private var tab: LearnTab = .basics

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(hex: "7f92d6"), Color(hex: "a9a3e0")],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    TabStrip(selection: $tab)
                        .background(Color(hex: "7f92d6"))

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 16) {
                                header.id("top")
                                content
                                nextButton
                                disclaimer
                            }
                            .padding(20)
                        }
                        .onChange(of: tab) { _, newTab in
                            storedTab = newTab.rawValue
                            proxy.scrollTo("top", anchor: .top)
                        }
                    }
                    .glossaryTaps()
                }
            }
            .navigationTitle("Learn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(hex: "7f92d6"), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                // Sources is a tab, but the strip scrolls and it sits last, so
                // it can be off-screen. A labelled shortcut keeps the citations
                // one tap away from anywhere (App Review 1.4.1 rejected an
                // earlier version for citations that weren't findable). An
                // explicit stack rather than Label, because the navigation bar
                // collapses a Label to an unlabelled icon.
                ToolbarItem(placement: .navigationBarLeading) {
                    if tab != .sources {
                        Button {
                            withAnimation { tab = .sources }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "book.fill")
                                    .font(.system(size: 13))
                                Text("Sources")
                            }
                            .foregroundColor(.white)
                            .fontWeight(.semibold)
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.white)
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                tab = startAt ?? LearnTab(rawValue: storedTab) ?? .basics
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .basics:   BasicsTab()
        case .yourSun:  YourSunTab()
        case .journey:  JourneyTab()
        case .model:    ModelTab()
        case .limits:   LimitsTab()
        case .deepDive: DeepDiveTab()
        case .glossary: GlossaryTab()
        case .sources:  SourcesTab()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tab.stepNumber.map { "STEP \($0) OF \(LearnTab.pathLength)" } ?? "REFERENCE")
                .font(.system(size: 11, weight: .bold))
                .tracking(1.2)
                .foregroundColor(.white.opacity(0.6))
            Text(tab.subtitle)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var nextButton: some View {
        if let next = tab.next {
            Button {
                withAnimation { tab = next }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.stepNumber == nil ? "REFERENCE" : "NEXT")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1)
                            .foregroundColor(.white.opacity(0.65))
                        Text(next.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white)
                    }
                    Spacer()
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 26))
                        .foregroundColor(Color(hex: "f5c842"))
                }
                .padding(16)
                .background(Color.white.opacity(0.2))
                .cornerRadius(16)
            }
            .buttonStyle(.plain)
        }
    }

    private var disclaimer: some View {
        Text("SUNniDAY gives estimates, not measurements. It is not medical advice. Talk to a doctor before changing sun habits or supplements.")
            .font(.system(size: 12))
            .foregroundColor(.white.opacity(0.75))
            .multilineTextAlignment(.center)
            .padding(.top, 4)
            .padding(.horizontal, 8)
    }
}

// MARK: - Tab strip

/// Horizontally scrolling chips. Numbered for the six path steps, iconned for
/// the two reference tabs, and kept scrolled so the current tab is in view.
private struct TabStrip: View {
    @Binding var selection: LearnTab

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LearnTab.allCases) { tab in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { selection = tab }
                        } label: {
                            chip(tab, selected: tab == selection)
                        }
                        .buttonStyle(.plain)
                        .id(tab)
                        .accessibilityLabel(tab.stepNumber.map { "Step \($0), \(tab.title)" } ?? tab.title)
                        .accessibilityAddTraits(tab == selection ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .onChange(of: selection) { _, newTab in
                withAnimation { proxy.scrollTo(newTab, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
    }

    private func chip(_ tab: LearnTab, selected: Bool) -> some View {
        HStack(spacing: 6) {
            Group {
                if let n = tab.stepNumber {
                    Text("\(n)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                } else {
                    Image(systemName: tab.referenceIcon)
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .foregroundColor(selected ? Color(hex: "7f92d6") : .white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(selected ? Color(hex: "7f92d6").opacity(0.18) : Color.white.opacity(0.22)))

            Text(tab.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(selected ? Color(hex: "4a5a9c") : .white)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.16)))
    }
}

// MARK: - Shared building blocks

extension View {
    /// Caps Dynamic Type growth inside a chart.
    ///
    /// Swift Charts sizes its axis tick labels from Dynamic Type, even though
    /// the rest of this app uses fixed point sizes and does not scale at all.
    /// At the accessibility sizes those labels grew until they overlapped each
    /// other and spilled across the plot area, so the charts became unreadable
    /// rather than merely large. Capping keeps some scaling for people who need
    /// it while keeping the axes legible, and matches the fixed sizing used
    /// everywhere else in the app.
    func chartLabelsLegible() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct InfoCard<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(.white)

            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.16))
        .cornerRadius(16)
    }
}

/// Plain body copy. Takes a String variable, so it is rendered verbatim and
/// never parsed as markdown (safe for D_max and other underscores).
struct InfoText: View {
    let text: String
    var size: CGFloat = 14
    init(_ text: String, size: CGFloat = 14) { self.text = text; self.size = size }
    var body: some View {
        Text(text)
            .font(.system(size: size))
            .foregroundColor(.white.opacity(0.92))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Bullet: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").font(.system(size: 14, weight: .bold))
            Text(text).font(.system(size: 13)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(.white.opacity(0.9))
    }
}

/// A labelled value row (parameter and reference tables).
struct SpecRow: View {
    let label: String
    let value: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 10)
            Text(value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// An equation set apart from the copy around it.
struct Formula: View {
    let text: String
    var size: CGFloat = 14
    init(_ text: String, size: CGFloat = 14) { self.text = text; self.size = size }
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .semibold, design: .monospaced))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(Color.black.opacity(0.16))
            .cornerRadius(8)
    }
}

struct MoleculeChip: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(.white.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.18))
            .cornerRadius(6)
    }
}

/// A side note: a consequence or a surprise, set off from the main copy.
struct Aside: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 11))
                .foregroundColor(Color(hex: "f5c842"))
            GlossaryText(text, size: 12.5, opacity: 0.88)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.13))
        .cornerRadius(10)
    }
}

/// A card of glossary-linked copy with an optional molecule chip and aside.
struct StageCard: View {
    let icon: String
    let title: String
    var molecule: String? = nil
    let text: String
    var aside: String? = nil

    init(icon: String, title: String, molecule: String? = nil, body: String, aside: String? = nil) {
        self.icon = icon
        self.title = title
        self.molecule = molecule
        self.text = body
        self.aside = aside
    }

    var body: some View {
        InfoCard(icon: icon, title: title) {
            if let molecule { MoleculeChip(text: molecule) }
            GlossaryText(text)
            if let aside { Aside(aside) }
        }
    }
}

/// A sub-heading that groups the cards beneath it.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .tracking(1.2)
            .foregroundColor(.white.opacity(0.7))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

/// Grid and label styling shared by every chart on these tabs. A function
/// rather than a custom AxisContent type, which iOS 17 doesn't support.
func whiteAxisMarks() -> some AxisContent {
    AxisMarks { _ in
        AxisGridLine().foregroundStyle(.white.opacity(0.15))
        AxisValueLabel().foregroundStyle(.white.opacity(0.8))
    }
}
