import GenevaCore
import SwiftUI
import UIKit

/// Bookmarks and highlights grouped by book in canonical order, and the reader's own notes.
struct SavedListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The colour marker on a highlight's row grows with the text beside it.
    @ScaledMetric(relativeTo: .subheadline) private var markerSize: CGFloat = 12
    @State private var kind: Kind = .bookmarks
    @State private var noteOrder: NoteOrder = .newestFirst
    @State private var noteQuery = ""
    @FocusState private var searching: Bool
    @State private var pendingNoteDelete: VerseRef?

    enum Kind: String, CaseIterable, Identifiable {
        case bookmarks = "Bookmarks"
        case highlights = "Highlights"
        case notes = "My notes"
        var id: String { rawValue }
        /// The name shown. The raw value stays English: the debug launch argument names a tab by it.
        var title: String {
            switch self {
            case .bookmarks: String(localized: "Bookmarks")
            case .highlights: String(localized: "Highlights")
            case .notes: String(localized: "My notes")
            }
        }
    }

    private struct Item: Identifiable {
        let ref: VerseRef
        let color: HighlightColor?
        var id: VerseRef { ref }
    }

    var body: some View {
        NavigationStack {
            Group {
                if kind == .notes {
                    notesList
                } else {
                    savedList
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { header }
            // The same word as the button that opens this sheet (ChromeOverlay).
            .navigationTitle("Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if kind == .notes && !model.library.notes.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        ShareLink(item: model.myNotesExport(order: noteOrder)) {
                            Label("Share all notes", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                DoneToolbarItem { dismiss() }
            }
            .alert("Delete this note?", isPresented: deleteAlertShown, presenting: pendingNoteDelete) { ref in
                Button("Delete", role: .destructive) { model.deleteNote(ref) }
                Button("Cancel", role: .cancel) {}
            } message: { ref in
                Text("Your note on \(model.format(ref)) will be removed. This cannot be undone.")
            }
        }
        .presentationDetents([.large])
        #if DEBUG
        .onAppear { if let tab = DebugLaunch.savedTab.flatMap(Kind.init(rawValue:)) { kind = tab } }
        #endif
    }

    /// The kind picker, and for notes the order, at full width so it fits the narrow window.
    /// Segments at ordinary text sizes; at the accessibility sizes a segment cuts its title
    /// short, so each choice becomes a menu whose button wraps onto as many lines as it needs.
    private var header: some View {
        VStack(spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                MenuPickerRow(title: String(localized: "Show"), selection: $kind, options: Kind.allCases, name: \.title)
            } else {
                Picker("Show", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if kind == .notes {
                if dynamicTypeSize.isAccessibilitySize {
                    MenuPickerRow(title: String(localized: "Order"), selection: $noteOrder, options: NoteOrder.allCases, name: \.displayName)
                } else {
                    Picker("Order", selection: $noteOrder) {
                        ForEach(NoteOrder.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                searchField
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: Bookmarks and highlights

    private var savedList: some View {
        let items = currentItems
        let groups = Dictionary(grouping: items, by: \.ref.book)
            .sorted { Canon.ordinal(of: $0.key) < Canon.ordinal(of: $1.key) }
        return List {
            ForEach(groups, id: \.key) { book, entries in
                Section(model.store.book(book)?.name ?? book) {
                    ForEach(entries) { item in
                        row(item)
                    }
                }
            }
        }
        .overlay {
            if items.isEmpty {
                if kind == .bookmarks {
                    ContentUnavailableView("No bookmarks", systemImage: "bookmark",
                                           description: Text("Press and hold a verse, then choose Add bookmark."))
                } else {
                    ContentUnavailableView("No highlights", systemImage: "highlighter",
                                           description: Text("Press and hold a verse, then pick a colour."))
                }
            }
        }
    }

    private var currentItems: [Item] {
        switch kind {
        case .bookmarks:
            model.library.bookmarks.map { Item(ref: $0.ref, color: nil) }.sorted { $0.ref < $1.ref }
        case .highlights:
            model.library.highlights.map { Item(ref: $0.ref, color: $0.color) }.sorted { $0.ref < $1.ref }
        case .notes:
            []
        }
    }

    private func row(_ item: Item) -> some View {
        let text = model.store.verse(item.ref).map(model.text(for:)) ?? ""
        return Button {
            model.go(to: item.ref)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                let reference = Text(model.format(item.ref))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let color = item.color {
                    // The colour is named in words: the fills are close in tone, so the dot
                    // alone does not say which it is. Beside the reference when there is room.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            reference
                            Spacer(minLength: 8)
                            colorMarker(color)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            reference
                            colorMarker(color)
                        }
                    }
                } else {
                    reference
                }
                // Whole at the accessibility sizes, where three lines hold only a few words.
                Text(text)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            }
            .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Go to the verse")
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                switch kind {
                case .bookmarks: model.removeBookmark(item.ref)
                case .highlights: model.removeHighlight(item.ref)
                case .notes: break
                }
            }
        }
    }

    /// A dot in the highlight's colour at full strength (the muted fill would hardly show at
    /// this size) and the colour's name; read as "Yellow highlight".
    private func colorMarker(_ color: HighlightColor) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color(uiColor: color.markColor(isDark: model.settings.theme.isDark)))
                .frame(width: markerSize, height: markerSize)
            Text(color.displayName)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(color.displayName) highlight")
    }

    // MARK: My notes

    private var notesList: some View {
        let notes = model.searchMyNotes(noteQuery, order: noteOrder)
        let trimmed = noteQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return List {
            ForEach(notes) { note in
                noteRow(note)
            }
        }
        .overlay {
            if notes.isEmpty {
                if model.library.notes.isEmpty {
                    ContentUnavailableView("No notes", systemImage: "square.and.pencil",
                                           description: Text("Press and hold a verse, then choose My note."))
                } else if !trimmed.isEmpty {
                    ContentUnavailableView.search(text: trimmed)
                }
            }
        }
    }

    /// A plain field rather than `.searchable`, so switching tabs does not move the bars.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            // Wraps rather than cutting the placeholder short at the large text sizes; Search
            // on the keyboard ends the search instead of starting a new line.
            TextField("Search my notes", text: $noteQuery, axis: .vertical)
                .lineLimit(1...4)
                .focused($searching)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onChange(of: noteQuery) {
                    guard noteQuery.contains("\n") else { return }
                    noteQuery = noteQuery.replacingOccurrences(of: "\n", with: "")
                    searching = false
                }
            if !noteQuery.isEmpty {
                Button {
                    noteQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: chromeHitSize, minHeight: chromeHitSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 10)
        .padding(.vertical, 4)
        .frame(minHeight: chromeHitSize)
        .background(.fill.tertiary, in: .rect(cornerRadius: chromeHitSize / 2))
    }

    private func noteRow(_ note: PersonalNote) -> some View {
        Button {
            model.go(to: note.ref)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.format(note.ref))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(note.text)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 6 : 2)
            }
            .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Go to the verse")
        .swipeActions {
            // Asks first; the row stays until the deletion is confirmed.
            Button("Delete", systemImage: "trash") { pendingNoteDelete = note.ref }
                .tint(.red)
        }
    }

    private var deleteAlertShown: Binding<Bool> {
        Binding(get: { pendingNoteDelete != nil }, set: { if !$0 { pendingNoteDelete = nil } })
    }
}

/// A full-width button that names a choice and opens a menu of the others. Used in place of a
/// segmented picker at the accessibility text sizes, where segment titles are cut short; this
/// wraps instead.
private struct MenuPickerRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { Text(name($0)).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    // In the text colour: grey on the grey field measured 3:1 in the dark themes.
                    Text(title)
                        .font(.footnote.weight(.semibold))
                    Text(name(selection))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
            .background(.fill.tertiary, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        // VoiceOver reads the two lines of the button as they stand: "Show, Bookmarks".
    }
}
