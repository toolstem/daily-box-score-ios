import SwiftUI
import PDFKit
import UIKit

/// Who may print which paper. One switch for now: every paper prints.
/// A later version can limit printing here without touching the reader.
enum PrintAccess {
    /// Flip to false to hide printing everywhere.
    static let enabled = true

    /// True when the given edition (YYYY-MM-DD, or nil if unknown) may
    /// be printed. Allows every paper while `enabled` is true.
    static func canPrint(editionDate: String?) -> Bool {
        enabled
    }
}

/// Full-screen PDF reader that opens on a specific page, with Share in
/// the top bar and a big Print button along the bottom.
struct PDFReaderScreen: View {
    let url: URL
    let page: Int
    /// Opens the print dialog as soon as the paper is on screen (the
    /// reminder's "Print today's paper" action).
    var autoPrint: Bool = false

    @Environment(\.dismiss) private var dismiss
    @State private var didAutoPrint = false
    @State private var isPrinting = false

    /// "2026-09-24" from "boxscores_2026-09-24.pdf", else nil.
    private var editionDate: String? {
        let name = url.deletingPathExtension().lastPathComponent
        let prefix = "boxscores_"
        guard name.hasPrefix(prefix) else { return nil }
        let date = String(name.dropFirst(prefix.count))
        return FeedService.isValidDateString(date) ? date : nil
    }

    private var canPrint: Bool {
        PrintAccess.canPrint(editionDate: editionDate)
            && UIPrintInteractionController.isPrintingAvailable
    }

    var body: some View {
        NavigationStack {
            PDFReaderView(url: url, page: page)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) {
                    if canPrint {
                        printBar
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share")
                    }
                }
        }
        .task {
            guard autoPrint, !didAutoPrint, canPrint else { return }
            didAutoPrint = true
            // Let the reader finish appearing before the dialog opens.
            try? await Task.sleep(nanoseconds: 600_000_000)
            printPaper()
        }
    }

    /// Full-width Print button, sized for a thumb on the smallest
    /// iPhone and capped in width on iPad.
    private var printBar: some View {
        Button {
            printPaper()
        } label: {
            Label("Print", systemImage: "printer")
                .font(.system(.headline, design: .serif).weight(.bold))
                .frame(maxWidth: 560, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isPrinting)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func printPaper() {
        guard canPrint, !isPrinting else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = editionDate.map { "Daily Box Score \($0)" } ?? "Daily Box Score"
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = url
        isPrinting = true
        let done: UIPrintInteractionController.CompletionHandler = { _, _, _ in
            isPrinting = false
        }
        // iPad shows the print options as a popover, which needs an
        // anchor on the screen in front (this reader); iPhone shows
        // them as a sheet.
        let shown: Bool
        if UIDevice.current.userInterfaceIdiom == .pad, let view = Self.frontView() {
            let rect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60,
                              width: 1, height: 1)
            shown = controller.present(from: rect, in: view, animated: true, completionHandler: done)
        } else {
            shown = controller.present(animated: true, completionHandler: done)
        }
        // If the dialog could not open, the completion never runs.
        if !shown {
            isPrinting = false
        }
    }

    /// The view of the screen in front (the reader, shown over the
    /// app), used as the iPad popover anchor.
    private static func frontView() -> UIView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var front = window?.rootViewController
        while let next = front?.presentedViewController, !next.isBeingDismissed {
            front = next
        }
        if let view = front?.view {
            return view
        }
        return window
    }
}

struct PDFReaderView: UIViewRepresentable {
    let url: URL
    /// 1-based page number to open on.
    let page: Int

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        guard let document = view.document, page >= 1,
              let pdfPage = document.page(at: page - 1) else { return }
        // Only jump if we're not already there, so user scrolling isn't reset.
        if view.currentPage != pdfPage {
            view.go(to: pdfPage)
        }
    }
}

// MARK: - Reminder: open or print one day's paper

/// What a tapped reminder asked for: the paper for `date` (YYYY-MM-DD),
/// and whether to open the print dialog.
struct PaperRequest: Identifiable, Equatable {
    let id = UUID()
    let date: String
    let printNow: Bool
}

/// Carries a tapped reminder from the notification delegate to the
/// app's views. Set by NotificationDelegate, shown by ContentView.
@MainActor
final class PaperRouter: ObservableObject {
    static let shared = PaperRouter()

    @Published var request: PaperRequest?

    /// Ignores anything that is not a real YYYY-MM-DD date.
    func open(date: String, printNow: Bool) {
        guard FeedService.isValidDateString(date) else { return }
        request = PaperRequest(date: date, printNow: printNow)
    }
}

/// Opens the paper a reminder named, and only that paper. If it isn't
/// posted yet, it says so with Try Again, so the app never opens or
/// prints yesterday's paper by mistake.
struct TodayPaperView: View {
    let request: PaperRequest

    @EnvironmentObject var feed: FeedService
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case loading
        case ready(URL)
        case notUp
        case noPaper
        case failed
    }

    @State private var phase: Phase = .loading

    var body: some View {
        switch phase {
        case .ready(let url):
            PDFReaderScreen(url: url, page: 1, autoPrint: request.printNow)
        case .loading:
            NavigationStack {
                ProgressView("Getting the paper…")
                    .font(.system(.body, design: .serif))
                    .toolbar { closeButton }
            }
            .task { await find() }
        case .notUp:
            message(title: "Today's paper isn't up yet",
                    detail: "The paper for \(label) isn't posted yet. Please try again in a few minutes.")
        case .noPaper:
            message(title: "No paper for \(label)",
                    detail: "There were no games that day, so there's no paper.",
                    canRetry: false)
        case .failed:
            message(title: "Couldn't get the paper",
                    detail: "Check your connection and try again.")
        }
    }

    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }
        }
    }

    /// e.g. "Tuesday, December 15", from the request date.
    private var label: String {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.timeZone = TimeZone(secondsFromGMT: 0)
        input.dateFormat = "yyyy-MM-dd"
        let output = DateFormatter()
        output.locale = Locale(identifier: "en_US")
        output.timeZone = TimeZone(secondsFromGMT: 0)
        output.dateFormat = "EEEE, MMMM d"
        guard let date = input.date(from: request.date) else { return request.date }
        return output.string(from: date)
    }

    private func message(title: String, detail: String, canRetry: Bool = true) -> some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text(title)
                    .font(.system(.title3, design: .serif).weight(.bold))
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if canRetry {
                    Button("Try Again") {
                        phase = .loading
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(maxWidth: 480)
            .toolbar { closeButton }
        }
    }

    /// Refreshes the editions list, then opens the requested date only.
    private func find() async {
        await feed.load()
        guard let edition = feed.editions.first(where: { $0.date == request.date }) else {
            if feed.errorMessage != nil {
                phase = .failed
            } else if let newest = feed.editions.first?.date, newest > request.date {
                // A newer paper exists, so this day had no games.
                phase = .noPaper
            } else {
                phase = .notUp
            }
            return
        }
        do {
            let url = try await feed.localPDFURL(for: edition)
            phase = .ready(url)
        } catch {
            phase = .failed
        }
    }
}
