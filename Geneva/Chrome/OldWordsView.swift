import GenevaCore
import SwiftUI

/// The glossary as a list, from A to Z, with a search field: every old word the page marks and
/// what it meant. Reached from Reading settings.
struct OldWordsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""

    var body: some View {
        let entries = filtered
        List {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.word)
                        .italic()
                    Text(entry.meaning)
                        .foregroundStyle(.secondary)
                    if let verses = entry.verses, !verses.isEmpty {
                        Text(String(localized: "In \(places(verses))"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        }
        .overlay {
            if entries.isEmpty, !query.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Old words"))
        .navigationTitle("Old words")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Alphabetical; a word with two senses (one limited to some verses) shows both.
    private var filtered: [GlossaryEntry] {
        let all = (model.glossary?.entries ?? []).sorted {
            ($0.word.localizedLowercase, $0.verses == nil ? 0 : 1) < ($1.word.localizedLowercase, $1.verses == nil ? 0 : 1)
        }
        let typed = query.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return all }
        return all.filter {
            $0.word.localizedCaseInsensitiveContains(typed) || $0.meaning.localizedCaseInsensitiveContains(typed)
                || $0.forms.contains { $0.localizedCaseInsensitiveContains(typed) }
        }
    }

    private func places(_ verses: Set<VerseRef>) -> String {
        let sorted = verses.sorted {
            let a = model.store.book($0.book)?.ordinal ?? 0, b = model.store.book($1.book)?.ordinal ?? 0
            return (a, $0.chapter, $0.verse) < (b, $1.chapter, $1.verse)
        }
        return sorted.map { model.format($0) }.formatted(.list(type: .and))
    }
}
