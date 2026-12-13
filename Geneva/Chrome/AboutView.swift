import GenevaCore
import SwiftUI

/// The app's name and version, then the credits: where the text, the notes and the voice come
/// from and under what licence. The credits are ATTRIBUTION.txt, set as headed sections; every
/// word of the file is shown (less the notes credit in a copy that carries no notes), so a new
/// source or voice needs no change here.
struct AboutView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let attribution = model.store.attribution()
        // A copy without the notes files does not credit them: the section headed "THE NOTES"
        // describes something this copy does not contain.
        let sections = (attribution.map { Credits.parse($0, omittingTitle: model.store.edition) } ?? [])
            .filter { model.store.hasNotes || $0.heading != Credits.notesHeading }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if sections.isEmpty {
                    Text("The credits are missing from this copy of the app.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        if let heading = section.heading {
                            Text(heading)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(heading.capitalized)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(Credits.styled(paragraph))
                                .lineSpacing(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 680, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The app's own name, as under its icon.
            Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Geneva")
                .font(.title.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(model.store.edition)
                .font(.title3)
            if let version {
                Text(version)
                    .foregroundStyle(.secondary)
            }
            // Only when a voice is bundled; the full credit is under its own heading below.
            if model.listening.timing.isAvailable {
                Text("The narration is a synthetic voice, not a person reading.")
                    .padding(.top, 6)
            }
            Text("If you use iCloud, your bookmarks, highlights, notes and reading plans are kept in your own iCloud, so a new device gets them back. Manu Games cannot read them.")
                .padding(.top, 6)
        }
    }

    /// "Version 1.0 (1)": the version and the build, from the bundle. nil if it names neither.
    private var version: String? {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (short?, build?): return String(localized: "Version \(short) (\(build))")
        case let (short?, nil): return String(localized: "Version \(short)")
        case let (nil, build?): return String(localized: "Build \(build)")
        case (nil, nil): return nil
        }
    }
}

/// ATTRIBUTION.txt as headed sections. The file is plain text: a title line, then sections that
/// each begin with a line in capitals ("THE TEXT"), with lines wrapped at about 95 characters.
/// Parsing only undoes the wrapping and finds the headings; no word is added, dropped or changed.
enum Credits {
    /// The heading of the credit for the Geneva marginal notes (tools/build_data.py writes it).
    static let notesHeading = "THE NOTES"

    struct Section: Identifiable {
        let id: Int
        /// The heading as written in the file, or nil for lines before the first heading.
        let heading: String?
        let paragraphs: [String]
    }

    /// `omittingTitle`: a paragraph before the first heading that says only this is left out,
    /// because the screen already shows it as its title.
    static func parse(_ text: String, omittingTitle title: String? = nil) -> [Section] {
        var sections: [Section] = []
        var heading: String?
        var paragraphs: [String] = []
        var current: [String] = []

        func endParagraph() {
            if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
            current = []
        }
        func endSection() {
            endParagraph()
            if heading == nil, let title {
                paragraphs.removeAll { $0.caseInsensitiveCompare(title) == .orderedSame }
            }
            if heading != nil || !paragraphs.isEmpty {
                sections.append(Section(id: sections.count, heading: heading, paragraphs: paragraphs))
            }
            paragraphs = []
        }

        for line in text.components(separatedBy: .newlines) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                endParagraph()
            } else if isHeading(line) {
                endSection()
                heading = line
            } else {
                // A wrapped line carries on the sentence before it. A line that follows a
                // finished sentence, or that opens with a label ("Licence:"), starts a new
                // paragraph, as it does in the file.
                if let last = current.last, endsSentence(last) || label(of: line) != nil { endParagraph() }
                current.append(line)
            }
        }
        endSection()
        return sections
    }

    /// A paragraph with its opening label ("Source:", "Licence:") in bold.
    static func styled(_ paragraph: String) -> AttributedString {
        var text = AttributedString(paragraph)
        if let label = label(of: paragraph), let range = text.range(of: label) {
            text[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return text
    }

    /// A line in capitals with at least one letter.
    private static func isHeading(_ line: String) -> Bool {
        line == line.uppercased() && line.contains(where: \.isLetter)
    }

    /// True when the line ends a sentence, allowing for a closing quote or bracket after the stop.
    private static func endsSentence(_ line: String) -> Bool {
        let closers: Set<Character> = ["\"", "'", ")", "]", "\u{201D}", "\u{2019}"]
        var end = line[...]
        while let last = end.last, closers.contains(last) { end = end.dropLast() }
        guard let last = end.last else { return false }
        return last == "." || last == "!" || last == "?"
    }

    /// "Source:" from "Source: eBible.org, ...": a few capitalised words, then a colon and a
    /// space. nil when the line does not open with one.
    private static func label(of line: String) -> String? {
        guard let colon = line.range(of: ": ") else { return nil }
        let name = line[..<colon.lowerBound]
        guard let first = name.first, first.isUppercase, name.count <= 30,
              name.allSatisfy({ $0.isLetter || $0 == " " || $0 == "-" }) else { return nil }
        return String(name) + ":"
    }
}
