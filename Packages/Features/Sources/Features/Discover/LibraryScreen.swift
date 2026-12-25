import ContentPacks
import Core
import DesignSystem
import PDFKit
import SwiftUI

/// Free books from IslamHouse.com, by topic. The pack only holds the list; a book is loaded when it
/// is opened and then stays readable without network.
struct LibraryScreen: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(\.theme) private var theme

    /// Order of the topics; an unknown one from a newer pack comes last.
    static let topics = [
        "dua", "namaz", "oruc", "hac", "hadis", "siyer", "peygamberler", "kuran", "islam", "ahlak",
    ]

    var body: some View {
        let books = contentProvider?.library(language: translationLanguage()) ?? []
        List {
            if books.isEmpty {
                Text(app: "kitaplik.bos").foregroundStyle(theme.colors.text2)
            } else {
                Section { Text(app: "kitaplik.aciklama").typography(.secondary) }
                    .foregroundStyle(theme.colors.text2)
            }
            ForEach(Self.topics, id: \.self) { topic in
                let l = books.filter { $0.topic == topic }
                if !l.isEmpty {
                    Section {
                        ForEach(l) { row($0) }
                    } header: {
                        Text(verbatim: localized(key: "kitaplik.konu.\(topic)"))
                    }
                }
            }
            if !books.isEmpty {
                Section { Text(app: "kitaplik.kaynak").typography(.footnote) }
                    .foregroundStyle(theme.colors.text2)
            }
        }
        .pageBackground()
        .navigationTitle(localized("kitaplik.baslik"))
    }

    private func row(_ b: LibraryBook) -> some View {
        NavigationLink(value: Goal.freeBook(b.id)) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: b.title).typography(.emphasized).lineLimit(3)
                HStack(spacing: 6) {
                    if BookFiles.exists(b) {
                        Image(systemName: "arrow.down.circle.fill")
                            .accessibilityLabel(localized("kitaplik.indirildi"))
                    }
                    Text(verbatim: Self.details(b)).lineLimit(2)
                }
                .typography(.footnote).foregroundStyle(theme.colors.text2)
            }
        }
    }

    static func details(_ b: LibraryBook) -> String {
        [b.author ?? b.publisher, b.bytes > 0 ? b.bytes.formatted(.byteCount(style: .file)) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The loaded PDFs. They live under Caches: iOS may clear them, Depolama deletes them, and a book
/// can be loaded again at any time.
enum BookFiles {
    static let folderName = "Kitaplik"
    /// After that the file is fetched again, because IslamHouse corrects books in place.
    static let refreshAfter: TimeInterval = 30 * 86_400

    static func file(_ b: LibraryBook) -> URL {
        URL.cachesDirectory.appending(path: folderName).appending(path: "\(b.id).pdf")
    }

    static func exists(_ b: LibraryBook) -> Bool {
        FileManager.default.fileExists(atPath: file(b).path(percentEncoded: false))
    }

    static func isOutdated(_ b: LibraryBook, now: Date = .now) -> Bool {
        let date = try? file(b).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return date.map { now.timeIntervalSince($0) > refreshAfter } ?? true
    }

    /// Loads the book; the old file stays if anything but a readable PDF arrives.
    static func load(_ b: LibraryBook) async -> Bool {
        guard let (temporary, answer) = try? await URLSession.shared.download(from: b.url) else {
            return false
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200, PDFDocument(url: temporary) != nil else {
            return false
        }
        let goal = file(b)
        let files = FileManager.default
        try? files.createDirectory(at: goal.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: goal)
        guard (try? files.moveItem(at: temporary, to: goal)) != nil else { return false }
        // The moved file carries the server's or an old date; count from today.
        try? files.setAttributes(
            [.modificationDate: Date.now], ofItemAtPath: goal.path(percentEncoded: false))
        return true
    }
}

/// One book: load, read, continue where it was left.
struct LibraryBookScreen: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(\.theme) private var theme
    let identifier: Int
    @State private var document: PDFDocument?
    @State private var failed = false
    @State private var attempt = 0

    private var book: LibraryBook? {
        ["tr", "de", "en"].lazy.compactMap { l in
            contentProvider?.library(language: l).first { $0.id == identifier }
        }.first
    }

    var body: some View {
        if let book {
            Group {
                if let document {
                    PDFPages(document: document, pageKey: "kitaplik.sayfa.\(book.id)").ignoresSafeArea(
                        edges: .bottom)
                } else if failed {
                    VStack(spacing: 16) {
                        EmptyState(title: "kitaplik.hata.baslik", explanation: "kitaplik.hata")
                        Button(localized("kitaplik.tekrar")) { attempt += 1 }.buttonStyle(SecondaryButton())
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(verbatim: book.title).typography(.emphasized).multilineTextAlignment(.center)
                        Text(verbatim: LibraryScreen.details(book)).typography(.footnote)
                            .foregroundStyle(theme.colors.text2)
                    }
                    .padding(30)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageBackground()
            .navigationTitle(book.title)
            .smallTitle()
            .toolbar {
                if document != nil {
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: book.url) }
                }
            }
            .task(id: attempt) { await open(book) }
        } else {
            EmptyState(title: "kitaplik.baslik", explanation: "kitaplik.bos")
        }
    }

    private func open(_ book: LibraryBook) async {
        failed = false
        if BookFiles.exists(book) { document = PDFDocument(url: BookFiles.file(book)) }
        // An outdated file is shown at once; its replacement counts from the next opening.
        if document == nil || BookFiles.isOutdated(book) {
            let loaded = await BookFiles.load(book)
            guard !Task.isCancelled, document == nil else { return }
            document = loaded ? PDFDocument(url: BookFiles.file(book)) : nil
            failed = document == nil
        }
    }
}

/// PDFKit's view; remembers the page under `pageKey`.
private struct PDFPages {
    let document: PDFDocument
    let pageKey: String

    @MainActor final class Coordinator {
        var observer: (any NSObjectProtocol)?

        func watch(_ view: PDFView, key: String) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged, object: view, queue: .main
            ) { [weak view] _ in
                MainActor.assumeIsolated {
                    guard let view, let page = view.currentPage, let n = view.document?.index(for: page)
                    else { return }
                    UserDefaults.standard.set(n, forKey: key)
                }
            }
        }

        func stop() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }

    @MainActor func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor private func make(_ coordinator: Coordinator) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = document
        let last = UserDefaults.standard.integer(forKey: pageKey)
        if last > 0, let page = document.page(at: last) {
            // Only after the first layout does PDFKit know where the page lies.
            Task { view.go(to: page) }
        }
        coordinator.watch(view, key: pageKey)
        return view
    }
}

#if os(iOS)
    extension PDFPages: UIViewRepresentable {
        func makeUIView(context: Context) -> PDFView { make(context.coordinator) }
        func updateUIView(_: PDFView, context _: Context) {}
        static func dismantleUIView(_: PDFView, coordinator: Coordinator) { coordinator.stop() }
    }
#else
    extension PDFPages: NSViewRepresentable {
        func makeNSView(context: Context) -> PDFView { make(context.coordinator) }
        func updateNSView(_: PDFView, context _: Context) {}
        static func dismantleNSView(_: PDFView, coordinator: Coordinator) { coordinator.stop() }
    }
#endif
