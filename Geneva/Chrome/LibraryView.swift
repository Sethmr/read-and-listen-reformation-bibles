import GenevaCore
import SwiftUI

/// Pick a book, then a chapter. Grids adapt to the width, so the wide screen shows more per row.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !model.readingPlans.isEmpty {
                            PlansEntry(close: { dismiss() })
                        }
                        section(String(localized: "Old Testament"), books: model.store.oldTestament)
                        section(String(localized: "New Testament"), books: model.store.newTestament)
                    }
                    .padding()
                }
                .onAppear { proxy.scrollTo(model.position.book, anchor: .center) }
            }
            .navigationTitle("Books")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneToolbarItem { dismiss() } }
            .navigationDestination(for: String.self) { id in
                if let book = model.store.book(id) {
                    ChapterGrid(book: book, close: { dismiss() }) { chapter in
                        model.go(to: ChapterRef(book: book.id, chapter: chapter))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func section(_ title: String, books: [BookInfo]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            // At the accessibility sizes a name such as "1 Thessalonians" needs a whole row.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 300 : 132), spacing: 8)],
                      spacing: 8) {
                ForEach(books) { book in
                    BookCell(book: book, isCurrent: book.id == model.position.book) {
                        path.append(book.id)
                    }
                    .id(book.id)
                }
            }
        }
    }
}

/// The way into the reading plans, above the books. While a plan is followed it names where the
/// reader stands in it.
private struct PlansEntry: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void

    var body: some View {
        let followed = model.followedPlans
        NavigationLink { ReadingPlansView(close: close) } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reading plans")
                    if let first = followed.first {
                        Text(followed.count == 1
                             ? String(localized: "\(first.plan.displayName): \(PlanText.place(first))")
                             : String(localized: "Following \(followed.count) plans"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: chromeHitSize, alignment: .leading)
            .background { GridCellBackground(isCurrent: false) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The plans as a sheet of their own, for a reminder that was tapped: the plan named is shown
/// first, with the list of plans behind it.
struct PlansSheet: View {
    @Environment(\.dismiss) private var dismiss
    let initialPlan: String?
    @State private var showsPlan = false

    var body: some View {
        NavigationStack {
            ReadingPlansView(close: { dismiss() })
                .navigationDestination(isPresented: $showsPlan) {
                    if let initialPlan { PlanView(planID: initialPlan, close: { dismiss() }) }
                }
        }
        .presentationDetents([.large])
        .onAppear { showsPlan = initialPlan != nil }
    }
}

private struct BookCell: View {
    let book: BookInfo
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Full names on up to two lines: codes such as "Sng" or "1Th" are not how readers name books.
            Text(book.name)
            .font(.callout)
            .lineLimit(3)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: chromeHitSize)
            .padding(.horizontal, 6)
            .background { GridCellBackground(isCurrent: isCurrent) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(book.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct ChapterGrid: View {
    @Environment(AppModel.self) private var model
    /// Wide enough for "150" at every text size.
    @ScaledMetric(relativeTo: .body) private var cellWidth: CGFloat = 56
    let book: BookInfo
    let close: () -> Void
    let pick: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth), spacing: 8)], spacing: 8) {
                    ForEach(1...max(book.chapterCount, 1), id: \.self) { n in
                        let isCurrent = book.id == model.position.book && n == model.position.chapter
                        Button { pick(n) } label: {
                            Text("\(n)")
                                .font(.body.monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: chromeHitSize)
                                .background { GridCellBackground(isCurrent: isCurrent) }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: "\(book.chapterTitleName) \(n)"))
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        .id(n)
                    }
                }
                .padding()
            }
            .onAppear {
                if book.id == model.position.book { proxy.scrollTo(model.position.chapter, anchor: .center) }
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { DoneToolbarItem(action: close) }
    }
}

/// Content-layer fill for a grid cell; the current one is marked with the accent.
struct GridCellBackground: View {
    let isCurrent: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isCurrent ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.fill.tertiary))
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 1.5)
                }
            }
    }
}

/// A Done button that closes the sheet it sits in.
struct DoneToolbarItem: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            // In the text colour, not the accent: the gold on the button's grey glass measured
            // about 4.2:1 in the dark themes, under the 4.5:1 text needs.
            Button(action: action) {
                Text("Done").foregroundStyle(.primary)
            }
            .tint(.primary)
        }
    }
}
