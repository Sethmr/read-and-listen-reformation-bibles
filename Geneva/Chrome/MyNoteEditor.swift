import GenevaCore
import SwiftUI

/// Opens the editor for the reader's own note on a verse. Call it like a function:
/// `openMyNote(verse)`.
struct OpenMyNoteAction {
    var handler: (VerseRef) -> Void = { _ in }
    func callAsFunction(_ ref: VerseRef) { handler(ref) }
}

extension EnvironmentValues {
    /// Set once by RootView, which owns the sheet.
    @Entry var openMyNote = OpenMyNoteAction()
}

/// The reader's own note on one verse: the verse above a text field, saved as typed.
/// Presenting or dismissing it never touches the audio. Emptying the field never deletes a
/// note by itself: closing with an empty field asks first, and until then the note is kept.
struct MyNoteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    let ref: VerseRef

    @State private var text = ""
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?
    @State private var confirmingDelete = false
    @State private var detent: PresentationDetent = .large
    @State private var verseHeight: CGFloat = 0
    @FocusState private var focused: Bool

    /// Long enough to batch a burst of typing into one write, short enough that nothing is lost.
    private static let saveDelay: Duration = .milliseconds(400)

    var body: some View {
        let verseText = model.store.verse(ref).map(model.text(for:)) ?? ""
        let font = model.settings.font.font(size: 18, dynamicTypeSize: dynamicTypeSize)
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    Text(verseText)
                        .font(font)
                        .lineSpacing(4)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        // Scrolls in a short box above the note; the accessibility tests know it
                        // by this (docs/ACCESSIBILITY.md, "Audit exceptions").
                        .accessibilityIdentifier("note-verse")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { verseHeight = $0 }
                }
                // The verse is context: a long one scrolls rather than crowd out the field.
                .frame(height: min(max(verseHeight, 1), 140))
                .scrollBounceBehavior(.basedOnSize)

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Write a note on this verse")
                            .font(font)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $text)
                        .font(font)
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .focused($focused)
                        .accessibilityLabel("My note on \(model.format(ref))")
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            }
            .padding()
            .navigationTitle(model.format(ref))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Delete note", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              && model.note(for: ref) == nil)
                }
                DoneToolbarItem {
                    if clearsSavedNote { confirmingDelete = true } else { dismiss() }
                }
            }
            .alert("Delete this note?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) { deleteNote() }
                Button("Cancel", role: .cancel) {
                    // Closing with the field emptied asked this; keeping the note brings its text back.
                    if isBlank, let note = model.note(for: ref) { text = note.text }
                }
            } message: {
                Text("Your note on \(model.format(ref)) will be removed. This cannot be undone.")
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        // A swipe down cannot ask, so it is held while closing would delete the note.
        .interactiveDismissDisabled(clearsSavedNote)
        .defaultFocus($focused, true)
        .onAppear {
            if !loaded {
                text = model.note(for: ref)?.text ?? ""
                loaded = true
            }
            focused = true
        }
        .onChange(of: text) { _, newValue in
            guard loaded else { return }
            saveTask?.cancel()
            guard !isBlank else { return }
            saveTask = Task {
                try? await Task.sleep(for: Self.saveDelay)
                guard !Task.isCancelled else { return }
                model.setNote(newValue, for: ref)
            }
        }
        .onDisappear(perform: saveNow)
        // Going to the background does not close the sheet; write the last keystrokes now.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveNow() }
        }
    }

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The field is empty but a note is saved: closing now would delete it.
    private var clearsSavedNote: Bool { isBlank && model.note(for: ref) != nil }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        // An empty field is not saved: that would delete the note without asking.
        guard loaded, !isBlank else { return }
        // setNote ignores an unchanged text.
        model.setNote(text, for: ref)
    }

    private func deleteNote() {
        saveTask?.cancel()
        saveTask = nil
        text = ""
        model.deleteNote(ref)
        dismiss()
    }
}
