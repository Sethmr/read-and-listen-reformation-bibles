import GenevaCore
import SwiftUI

/// The Geneva notes on one verse, set in the reading face; the book's Argument at chapter 1.
struct NotesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let ref: VerseRef
    @State private var showArgument = false

    var body: some View {
        let notes = model.notes(for: ref)
        let argument = ref.chapter == 1 ? model.store.argument(of: ref.book) : nil
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if notes.isEmpty {
                        Text("There are no notes on this verse.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        noteView(note)
                    }
                    if let argument {
                        Divider()
                        DisclosureGroup(isExpanded: $showArgument) {
                            Text(argument)
                                .font(readingFont)
                                .lineSpacing(lineSpacing)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                        } label: {
                            Text("The Argument of \(model.store.book(ref.book)?.name ?? ref.book)")
                                .font(.headline)
                                .frame(minHeight: chromeHitSize, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Notes on \(model.format(ref))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private var readingFont: Font {
        model.settings.font.font(size: 17, dynamicTypeSize: dynamicTypeSize)
    }

    private var lineSpacing: CGFloat { 17 * CGFloat(max(model.settings.leading.multiple - 1.15, 0.2)) }

    private func noteView(_ note: Note) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(note.key)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(minWidth: 16, alignment: .trailing)
            VStack(alignment: .leading, spacing: 4) {
                if let anchor = note.anchor, !anchor.isEmpty {
                    Text(anchor)
                        .font(readingFont)
                        .italic()
                        .foregroundStyle(.secondary)
                }
                Text(note.text)
                    .font(readingFont)
                    .lineSpacing(lineSpacing)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Note \(note.key). \(note.anchor.map { "\($0). " } ?? "")\(note.text)")
    }
}
