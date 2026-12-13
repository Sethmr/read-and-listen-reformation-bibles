import GenevaCore
import SwiftUI
import UIKit

/// The long-press menu for one verse. The actions used most (listen, my note, highlight,
/// bookmark) come first so they show without scrolling at the sheet's medium height.
struct VerseActionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openMyNote) private var openMyNote
    @State private var listenProblem: String?
    /// The colour swatches grow with the text size.
    @ScaledMetric(relativeTo: .body) private var swatchSize: CGFloat = 40
    let ref: VerseRef

    var body: some View {
        let verseText = model.store.verse(ref).map(model.text(for:)) ?? ""
        let hasNotes = !model.notes(for: ref).isEmpty
        let current = model.highlightColor(for: ref)
        let bookmarked = model.isBookmarked(ref)
        let citation = model.citation(for: ref)
        let myNote = model.note(for: ref)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    mainActions(bookmarked: bookmarked, hasMyNote: myNote != nil)

                    highlightRow(current: current)

                    if let myNote {
                        Button { openMyNote(ref) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("My note")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(myNote.text)
                                    .lineLimit(4)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(14)
                            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit your note")
                    }

                    Text(verseText)
                        .font(model.settings.font.font(size: 18, dynamicTypeSize: dynamicTypeSize))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    let oldWords = model.oldWords(in: ref)
                    if !oldWords.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Old words")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(oldWords, id: \.entry.id) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(item.word).italic()
                                    Text(item.entry.meaning).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(OldWordMeaning.spoken(word: item.word, entry: item.entry))
                            }
                        }
                    }

                    VStack(spacing: 8) {
                        ActionRow(title: String(localized: "Copy"), systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = citation
                            dismiss()
                        }
                        ShareLink(item: citation) {
                            ActionLabel(title: String(localized: "Share"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.plain)
                        if hasNotes {
                            ActionRow(title: String(localized: "Geneva notes"), systemImage: "text.book.closed") {
                                // Switching the request swaps this sheet for the notes sheet.
                                model.notesRequest = ref
                                model.selection = nil
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(model.format(ref))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
            .alert("Cannot listen", isPresented: Binding(get: { listenProblem != nil },
                                                          set: { if !$0 { listenProblem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(listenProblem ?? "")
            }
        }
        .halfSheetDetents()
    }

    /// Listen from here, My note and Bookmark as one row of tiles, or a column of rows at the
    /// accessibility sizes.
    private func mainActions(bookmarked: Bool, hasMyNote: Bool) -> some View {
        // A book whose narration is not downloaded yet still shows the tile; it offers the download.
        let canListen = model.listening.canListen(at: ref) || model.needsNarrationDownload(at: ref)
        // Named for what pressing it does; the filled icon and the value carry the state.
        let bookmarkTitle = bookmarked ? String(localized: "Remove bookmark") : String(localized: "Add bookmark")
        let bookmarkValue = bookmarked ? String(localized: "Bookmarked") : String(localized: "Not bookmarked")
        let bookmarkImage = bookmarked ? "bookmark.fill" : "bookmark"
        let noteImage = hasMyNote ? "note.text" : "square.and.pencil"
        // Switched by the text size rather than ViewThatFits, whose unshown layout the
        // accessibility audit still reads (and finds cut short).
        return Group {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    if canListen {
                        ActionTile(title: String(localized: "Listen from here"), systemImage: "play.fill", action: listenFromHere)
                    }
                    ActionTile(title: String(localized: "My note"), systemImage: noteImage) { openMyNote(ref) }
                    ActionTile(title: bookmarkTitle, systemImage: bookmarkImage) { model.toggleBookmark(ref) }
                        .accessibilityValue(bookmarkValue)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    if canListen {
                        ActionRow(title: String(localized: "Listen from here"), systemImage: "play.fill", action: listenFromHere)
                    }
                    ActionRow(title: String(localized: "My note"), systemImage: noteImage) { openMyNote(ref) }
                    ActionRow(title: bookmarkTitle, systemImage: bookmarkImage) { model.toggleBookmark(ref) }
                        .accessibilityValue(bookmarkValue)
                }
            }
        }
    }

    private func listenFromHere() {
        if model.needsNarrationDownload(at: ref) {
            // The card replaces this sheet (RootView shows one sheet at a time).
            model.selection = nil
            model.narration.offer()
            return
        }
        if model.listening.start(at: ref) {
            dismiss()
        } else {
            listenProblem = model.listening.problem?.message ?? String(localized: "Listening could not start here.")
        }
    }

    /// The four colours and Remove, each named in words under its swatch: the fills are close
    /// in tone (most of all in the dark themes), so colour alone does not tell them apart. A
    /// row, or a column of named rows at the accessibility sizes.
    private func highlightRow(current: HighlightColor?) -> some View {
        Group {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(HighlightColor.allCases) { color in
                        highlightButton(color, selected: current == color) {
                            VStack(spacing: 4) {
                                swatch(color, selected: current == color)
                                Text(color.displayName)
                                    .font(.caption)
                                    .fontWeight(current == color ? .semibold : .regular)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .frame(minWidth: chromeHitSize, minHeight: chromeHitSize)
                            .contentShape(.rect)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    removeHighlightButton(current: current) {
                        VStack(spacing: 4) {
                            Image(systemName: "xmark.circle")
                                .font(.title2)
                                .frame(width: swatchSize, height: swatchSize)
                                .accessibilityHidden(true)
                            Text("Remove")
                                .font(.caption)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .frame(minWidth: chromeHitSize, minHeight: chromeHitSize)
                        .contentShape(.rect)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(HighlightColor.allCases) { color in
                        highlightButton(color, selected: current == color) {
                            HStack(spacing: 12) {
                                swatch(color, selected: current == color, size: min(swatchSize, 48))
                                Text(color.displayName)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if current == color {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                            .contentShape(.rect)
                        }
                    }
                    removeHighlightButton(current: current) {
                        ActionLabel(title: String(localized: "Remove highlight"), systemImage: "xmark.circle")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func highlightButton(_ color: HighlightColor, selected: Bool,
                                 @ViewBuilder label: () -> some View) -> some View {
        Button {
            model.highlight(ref, color: color)
            dismiss()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(color.displayName) highlight")
        .accessibilityInputLabels([color.displayName, String(localized: "\(color.displayName) highlight")])
        .accessibilityAddTraits(selected ? .isSelected : [])
        // A coloured swatch above its name; the tests know it by this (docs/ACCESSIBILITY.md).
        .accessibilityIdentifier("swatch")
    }

    private func removeHighlightButton(current: HighlightColor?, @ViewBuilder label: () -> some View) -> some View {
        Button {
            model.removeHighlight(ref)
            dismiss()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .disabled(current == nil)
        .opacity(current == nil ? 0.35 : 1)
        .accessibilityLabel("Remove highlight")
    }

    /// The fill as it looks behind verse text in the current theme, rimmed with the colour at
    /// full strength (the same mark the page draws on a highlight): the fills alone are muted
    /// and hard to tell apart, most of all in the dark themes. The chosen colour has a check
    /// mark and a ring, so the choice shows without telling hues apart.
    /// `size`: smaller in the rows at the accessibility sizes, so the colour's name has the
    /// width (at AX5 a full-size swatch broke "Green" mid-word).
    private func swatch(_ color: HighlightColor, selected: Bool, size: CGFloat? = nil) -> some View {
        let theme = model.settings.theme
        let palette = theme.palette
        let rim = Color(uiColor: color.markColor(isDark: theme.isDark))
        return Circle()
            .fill(palette.highlight(color).color)
            .overlay { Circle().strokeBorder(rim, lineWidth: 2) }
            .overlay {
                if selected {
                    // Sized to the swatch, which stops growing in the rows at the largest sizes.
                    Image(systemName: "checkmark")
                        .font(.system(size: (size ?? swatchSize) * 0.4, weight: .bold))
                        .foregroundStyle(palette.text.color)
                }
            }
            .padding(4)
            .overlay {
                if selected { Circle().strokeBorder(.primary, lineWidth: 2) }
            }
            .frame(width: size ?? swatchSize, height: size ?? swatchSize)
            .accessibilityHidden(true)
    }
}

/// A square-ish button with the icon above a short title, for the row of main actions.
private struct ActionTile: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.footnote)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity)
            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct ActionRow: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { ActionLabel(title: title, systemImage: systemImage) }
            .buttonStyle(.plain)
    }
}

private struct ActionLabel: View {
    let title: String
    let systemImage: String
    /// The icons' column grows with the text, so a large icon never runs into its title.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 24

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: iconWidth)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(.fill.tertiary, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
    }
}
