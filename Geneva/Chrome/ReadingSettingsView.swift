import GenevaCore
import SwiftUI

/// "Aa": every change applies at once. Opens at a medium height so the page stays visible above it.
struct ReadingSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if DEBUG
    /// `-genevaStudyReminderPage 1` (with `-genevaSheet settings`): opens the study reminder's page.
    @State private var showsStudyReminder = UserDefaults.standard.bool(forKey: "genevaStudyReminderPage")
    /// `-genevaScripturePage 1` (with `-genevaSheet settings`): opens the verse notifications' page.
    @State private var showsScripture = UserDefaults.standard.bool(forKey: "genevaScripturePage")
    /// `-genevaAboutPage 1` and `-genevaOldWordsPage 1`: open those pages (the accessibility tests).
    @State private var showsAbout = UserDefaults.standard.bool(forKey: "genevaAboutPage")
    @State private var showsOldWords = UserDefaults.standard.bool(forKey: "genevaOldWordsPage")
    #endif

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    ThemeSwatches(theme: $model.settings.theme)
                }

                Section("Type") {
                    Picker("Typeface", selection: $model.settings.font) {
                        ForEach(FontChoice.allCases) { Text($0.displayName).tag($0) }
                    }
                    Stepper(value: $model.settings.fontSize, in: ReaderSettings.fontSizeRange, step: 1) {
                        Text("Size \(Int(model.settings.fontSize))")
                            .monospacedDigit()
                    }
                    sample
                    choicePicker(String(localized: "Line spacing"), selection: $model.settings.leading,
                                 options: Leading.allCases, name: \.displayName)
                }

                Section("Layout") {
                    choicePicker(String(localized: "Verses"), selection: $model.settings.verseLayout,
                                 options: VerseLayout.allCases, name: \.displayName)
                    Toggle("Verse numbers", isOn: $model.settings.showVerseNumbers)
                    Toggle("Justified", isOn: $model.settings.justified)
                    if model.store.hasNotes {
                        Toggle("Note markers", isOn: $model.settings.showNoteMarkers)
                    }
                }

                // Only an edition with an old spelling to modernise has this switch (the 1599 English).
                if model.store.hasModernLetters {
                    Section {
                        Toggle("Modern letters", isOn: $model.settings.modernLetters)
                    } footer: {
                        Text("Only u and v, and i and j, are changed: heauen becomes heaven, Iesus becomes Jesus. Every other 1599 spelling stays.")
                    }
                }

                // Only an edition with a glossary of its old words has these (the 1599 English).
                if model.glossary != nil {
                    Section {
                        Toggle("Mark old words", isOn: $model.settings.markOldWords)
                        NavigationLink("Old words") { OldWordsView() }
                    } footer: {
                        Text("A dotted line marks a word whose meaning has changed or gone out of use. Tap it to see what it meant.")
                    }
                }

                // Applies to any window wide enough for a spread, not only an open folding phone.
                // Without the Geneva notes the right-hand page can only be the next page, so
                // there is nothing to choose.
                if model.store.hasNotes {
                Section {
                    Picker("Right-hand page", selection: $model.settings.openLayout) {
                        ForEach(OpenLayout.allCases) { Text($0.displayName).tag($0) }
                    }
                    .largeTextPickerStyle()
                } header: {
                    Text("Two-page view")
                } footer: {
                    Text("Used when the window is wide enough for two pages. The right-hand page shows the next page, or the Geneva notes for the left page.")
                }
                }

                // Only when the narration is a download (docs/NARRATION_DOWNLOAD.md).
                NarrationSettingsSection()

                if model.listening.isAvailable {
                    Section {
                        Toggle("Announce each new chapter", isOn: $model.settings.announceChapters)
                    } header: {
                        Text("Listening with VoiceOver")
                    } footer: {
                        Text("VoiceOver says the name of each new chapter as the voice reaches it. Nothing else is said over the voice.")
                    }
                }

                Section {
                    StudyReminderRow()
                }

                Section {
                    Toggle("Keep screen on", isOn: $model.settings.keepScreenOn)
                    NavigationLink("About") { AboutView() }
                }
            }
            #if DEBUG
            .navigationDestination(isPresented: $showsStudyReminder) { StudyReminderView() }
            .navigationDestination(isPresented: $showsScripture) { ScriptureNoticeView() }
            .navigationDestination(isPresented: $showsAbout) { AboutView() }
            .navigationDestination(isPresented: $showsOldWords) { OldWordsView() }
            #endif
            // The same words as the button that opens this sheet (ChromeOverlay).
            .navigationTitle("Reading settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
        }
        .halfSheetDetents()
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    /// A choice among two or three short names. Segments at ordinary text sizes; at the
    /// accessibility sizes a segment cuts its title short, so the choice becomes a menu row,
    /// which shows its label and wraps.
    @ViewBuilder
    private func choicePicker<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [Value],
                                               name: @escaping (Value) -> String) -> some View {
        let picker = Picker(title, selection: selection) {
            ForEach(options, id: \.self) { Text(name($0)).tag($0) }
        }
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
        } else {
            picker
                .pickerStyle(.segmented)
                .controlSize(.extraLarge)
                .frame(minHeight: chromeHitSize)
        }
    }

    /// A live sample line in the chosen face, size and theme.
    private var sample: some View {
        let settings = model.settings
        let palette = settings.theme.palette
        let size = CGFloat(settings.fontSize)
        // The page sets each line to size x multiple; SwiftUI adds lineSpacing to the face's own
        // line height, so give it the difference.
        let natural = settings.font.unscaledFont(size: size).lineHeight
        return Text("In the beginning God created the heaven and the earth.")
            .font(settings.font.font(size: size, dynamicTypeSize: dynamicTypeSize))
            .lineSpacing(max(size * CGFloat(settings.leading.multiple) - natural, 0))
            .foregroundStyle(palette.text.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(palette.background.color, in: .rect(cornerRadius: 10))
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            .accessibilityLabel("Sample text")
            .accessibilityValue("In the beginning God created the heaven and the earth.")
    }
}

/// The three themes as swatches of their own page and text colours. A row, or a column of named
/// rows at the accessibility sizes (switched by the text size rather than ViewThatFits, whose
/// unshown layout the accessibility audit still reads).
private struct ThemeSwatches: View {
    @Binding var theme: Theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Grows with the text size, like the "Aa" inside it.
    @ScaledMetric(relativeTo: .body) private var swatchSize: CGFloat = 52

    var body: some View {
        Group {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Theme.allCases) { option in
                        button(option) {
                            VStack(spacing: 6) {
                                swatch(option)
                                name(option)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .frame(maxWidth: .infinity, minHeight: chromeHitSize)
                            .contentShape(.rect)
                        }
                    }
                }
            } else {
                VStack(spacing: 4) {
                    ForEach(Theme.allCases) { option in
                        button(option) {
                            HStack(spacing: 14) {
                                swatch(option)
                                name(option)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
                            .contentShape(.rect)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func button(_ option: Theme, @ViewBuilder label: () -> some View) -> some View {
        Button { theme = option } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel("\(option.displayName) theme")
            .accessibilityAddTraits(option == theme ? .isSelected : [])
            .accessibilityIdentifier("swatch")
    }

    private func name(_ option: Theme) -> some View {
        let selected = option == theme
        return Text(option.displayName)
            .font(.footnote)
            .fontWeight(selected ? .semibold : .regular)
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
    }

    /// The chosen theme has a ring and a check mark, so the choice does not rest on colour.
    private func swatch(_ option: Theme) -> some View {
        let palette = option.palette
        let selected = option == theme
        return Circle()
            .fill(palette.background.color)
            .overlay { Text("Aa").font(.system(.body, design: .serif)).foregroundStyle(palette.text.color) }
            .overlay { Circle().strokeBorder(palette.secondary.color, lineWidth: 1) }
            .padding(3)
            .overlay {
                if selected { Circle().strokeBorder(.tint, lineWidth: 2.5) }
            }
            .frame(width: swatchSize, height: swatchSize)
            .overlay(alignment: .bottomTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.tint)
                        .background(Circle().fill(.background))
                }
            }
            .accessibilityHidden(true)
    }
}
