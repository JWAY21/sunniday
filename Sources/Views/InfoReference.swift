import SwiftUI

// The two reference tabs at the end of the Learn path: the glossary, and every
// source. Not steps in the path; somewhere to look things up.

// MARK: - Glossary

struct GlossaryTab: View {
    @State private var query = ""

    /// Alphabetical, so a term can be found without knowing where it appears.
    private var entries: [GlossaryEntry] {
        let sorted = Glossary.all.sorted {
            $0.term.localizedStandardCompare($1.term) == .orderedAscending
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.term.localizedCaseInsensitiveContains(q)
                || $0.definition.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.white.opacity(0.7))
                TextField("", text: $query,
                          prompt: Text("Search terms").foregroundColor(.white.opacity(0.55)))
                    .foregroundColor(.white)
                    .tint(Color(hex: "f5c842"))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.16))
            .cornerRadius(12)

            InfoCard(icon: "character.book.closed.fill",
                     title: query.isEmpty ? "\(Glossary.all.count) terms" : "\(entries.count) found") {
                VStack(alignment: .leading, spacing: 8) {
                    if entries.isEmpty {
                        InfoText("Nothing matches \"\(query)\".", size: 13)
                    }
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                        GlossaryRow(term: e.term, definition: e.definition)
                        if i < entries.count - 1 {
                            Divider().overlay(Color.white.opacity(0.15))
                        }
                    }
                }
            }
        }
    }
}

/// An expandable glossary term.
private struct GlossaryRow: View {
    let term: String
    let definition: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { open.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Text(term)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: open ? "minus.circle" : "plus.circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(hex: "f5c842"))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                Text(definition)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.9))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Sources

/// Every source the app rests on, in one place, grouped by the tab it supports.
struct SourcesTab: View {
    var body: some View {
        VStack(spacing: 16) {
            InfoText("Every number in SUNniDAY traces back to published research. Each source links to the paper, with a note on what it establishes and which part of the app rests on it.", size: 13)
                .frame(maxWidth: .infinity, alignment: .leading)

            section("How the estimate is calculated", "function", AppReferences.model)
            section("The biology", "atom", AppReferences.biology)
            section("Where the UV data comes from", "antenna.radiowaves.left.and.right", AppReferences.data)

            InfoCard(icon: "chevron.left.forwardslash.chevron.right", title: "Open source") {
                VStack(alignment: .leading, spacing: 11) {
                    InfoText("SUNniDAY is based on Sun Day by Jack Dorsey, released into the public domain (Unlicense). The synthesis model has since been substantially reworked.", size: 13)
                    ForEach(AppReferences.attribution) { ReferenceLink(reference: $0) }
                }
            }
        }
    }

    private func section(_ title: String, _ icon: String, _ references: [Reference]) -> some View {
        InfoCard(icon: icon, title: title) {
            VStack(alignment: .leading, spacing: 11) {
                ForEach(references) { ReferenceLink(reference: $0) }
            }
        }
    }
}
