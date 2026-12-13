import GenevaCore
import os
import SwiftUI

private let searchLog = Logger(subsystem: "com.manugames.geneva", category: "search")

/// One field: a reference goes straight there, words search the whole text.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    #if DEBUG
    // `-genevaSearch "<words>"` opens the sheet with a search already made and the keyboard down.
    @State private var query = DebugLaunch.searchText ?? ""
    @State private var isPresented = DebugLaunch.searchText == nil
    #else
    @State private var query = ""
    @State private var isPresented = true
    #endif
    @State private var phase: Phase = .idle

    private enum Phase {
        case idle
        case searching
        case done(SearchResults)
        /// The text could not be read. The cause is in the log, not on screen.
        case failed
    }

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = trimmed.isEmpty ? nil : model.parseReference(trimmed)
        NavigationStack {
            List {
                if let parsed {
                    Section {
                        Button { jump(to: parsed.target) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.right.circle")
                                    .accessibilityHidden(true)
                                Text("Go to \(title(for: parsed))")
                                Spacer(minLength: 0)
                            }
                            .font(.body.weight(.semibold))
                            .padding(.vertical, 4)
                            .frame(minHeight: chromeHitSize)
                        }
                    }
                }
                results(hasReference: parsed != nil)
            }
            .overlay { emptyState(trimmed: trimmed, hasReference: parsed != nil) }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
            .searchable(text: $query, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Words, or a reference like jn 3:16")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit(of: .search) {
                if let parsed { jump(to: parsed.target) }
            }
            .task(id: trimmed) { await run(trimmed) }
        }
    }

    @ViewBuilder
    private func results(hasReference: Bool) -> some View {
        switch phase {
        case .done(let results) where !results.hits.isEmpty:
            Section {
                ForEach(results.hits) { hit in
                    Button { jump(to: hit.ref) } label: { SearchRow(hit: hit) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text(countLine(results))
            }
        case .searching where !hasReference:
            HStack {
                Spacer()
                ProgressView()
                    .accessibilityLabel("Searching")
                Spacer()
            }
            .listRowBackground(Color.clear)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func emptyState(trimmed: String, hasReference: Bool) -> some View {
        if hasReference {
            EmptyView()
        } else if trimmed.count < 2 {
            ContentUnavailableView(
                "Search the Bible",
                systemImage: "magnifyingglass",
                description: Text("Type words to find, or a reference such as john 3:16, 1 cor 13 or ps 23. Add * to match word endings, as in lov*."))
        } else if case .done(let results) = phase, results.hits.isEmpty {
            ContentUnavailableView.search(text: trimmed)
        } else if case .failed = phase {
            ContentUnavailableView(
                "Search is not working",
                systemImage: "exclamationmark.triangle",
                description: Text("The Bible text could not be read. Close the app and open it again, then search once more."))
        }
    }

    private func countLine(_ results: SearchResults) -> String {
        // More are found than shown only past the limit of 500, so that line is always plural.
        if results.isTruncated {
            return String(localized: "\(results.totalCount) verses, showing the first \(results.hits.count)")
        }
        return results.totalCount == 1
            ? String(localized: "\(results.totalCount) verse")
            : String(localized: "\(results.totalCount) verses")
    }

    private func title(for parsed: ParsedReference) -> String {
        parsed.verse == nil ? model.format(parsed.chapter) : model.format(parsed.target)
    }

    private func run(_ text: String) async {
        guard text.count >= 2 else {
            phase = .idle
            return
        }
        // Results for the old text never stay under the new text.
        phase = .searching
        // Debounce: a new keystroke changes the task id and cancels this sleep.
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        do {
            let results = try await model.search.search(text, modernLetters: model.settings.modernLetters)
            guard !Task.isCancelled else { return }
            phase = .done(results)
        } catch is CancellationError {
            return
        } catch {
            searchLog.error("Search for \(text.count, privacy: .public) characters failed: \(String(describing: error), privacy: .public)")
            phase = .failed
        }
    }

    private func jump(to ref: VerseRef) {
        model.go(to: ref)
        dismiss()
    }
}

private struct SearchRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.format(hit.ref))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            // Whole at the accessibility sizes, where four lines hold only a few words.
            Text(emphasised)
                .font(.body)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 4)
        }
        .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var emphasised: AttributedString {
        var text = AttributedString(hit.text)
        for range in hit.ranges {
            guard let r = Range(range, in: text) else { continue }
            // Bold only: the accent is kept for note markers, the selection and active controls.
            text[r].inlinePresentationIntent = .stronglyEmphasized
        }
        return text
    }
}
