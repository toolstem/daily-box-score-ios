import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var store: StoreManager
    @EnvironmentObject var feed: FeedService
    @AppStorage("dailyReminderEnabled") private var reminderEnabled = true
    @AppStorage("dailyReminderHour") private var reminderHour = 7
    @AppStorage("dailyReminderMinute") private var reminderMinute = 30

    /// The chosen reminder time as a Date, for the time picker.
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                var components = Calendar.current.dateComponents(
                    [.year, .month, .day], from: Date()
                )
                components.hour = reminderHour
                components.minute = reminderMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { newValue in
                let parts = Calendar.current.dateComponents(
                    [.hour, .minute], from: newValue
                )
                reminderHour = parts.hour ?? 7
                reminderMinute = parts.minute ?? 30
            }
        )
    }

    /// The chosen time in short form, e.g. "7:30 AM".
    private var reminderTimeText: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: reminderTime.wrappedValue)
    }

    /// Re-checks the MLB schedule for the coming week and puts reminders
    /// on the calendar for the mornings after game days, at the chosen
    /// time. Mornings with no game the day before get no reminder.
    private func refreshReminder() {
        Task {
            await NotificationManager.shared.refreshReminders(using: feed)
        }
    }

    /// The marketing version from the app bundle, e.g. "1.0.4".
    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("The Daily Box Score delivers complete Major League box scores in the classic newspaper style, every morning.")
                            .font(.system(.body, design: .serif))
                        // Retrosheet's required notice, shown once here
                        // rather than on every box score.
                        Text("Box scores from 1901 through 2000 are compiled from Retrosheet. The information used here was obtained free of charge from and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at www.retrosheet.org.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Version", value: appVersion)
                        .font(.system(.body, design: .serif))
                } header: {
                    SectionHeading(text: "About")
                }

                Section {
                    Toggle(isOn: $reminderEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily Reminder")
                                .font(.system(.body, design: .serif))
                            Text("Get updated box scores sent to your phone daily.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: reminderEnabled) { _, newValue in
                        if newValue {
                            refreshReminder()
                        } else {
                            NotificationManager.shared.cancelDailyReminder()
                        }
                    }
                    if reminderEnabled {
                        DatePicker(
                            "Reminder time",
                            selection: reminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .font(.system(.body, design: .serif))
                        .onChange(of: reminderHour) { _, _ in
                            refreshReminder()
                        }
                        .onChange(of: reminderMinute) { _, _ in
                            refreshReminder()
                        }
                        // Shown only while the reminder is on.
                        Text("A notification at \(reminderTimeText) when there's a new edition.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    SectionHeading(text: "Notifications")
                }

                if store.paywallEnabled {
                    Section {
                        if store.isUnlocked {
                            Label("Season Pass active", systemImage: "checkmark.seal")
                                .font(.system(.body, design: .serif))
                        } else {
                            ForEach(store.products) { product in
                                Button("Buy \(product.displayName) — \(product.displayPrice)") {
                                    Task { await store.purchase(product) }
                                }
                                .font(.system(.body, design: .serif))
                            }
                            Button("Restore Purchases") {
                                Task { await store.updatePurchasedProducts() }
                            }
                            .font(.system(.body, design: .serif))
                        }
                    } header: {
                        SectionHeading(text: "Season Pass")
                    }
                }

                Section {
                    Link(destination: URL(string: "https://www.toolstem.com/daily-box-score/")!) {
                        Text("Visit the website")
                            .font(.system(.body, design: .serif))
                    }
                    FeedbackButton(kind: .feedback) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Send Feedback")
                                .font(.system(.body, design: .serif))
                            Text("Questions, ideas, or something to fix.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Settings")
        }
        .task {
            await store.loadProducts()
        }
    }
}

// MARK: - Feedback form

/// Feedback and error reports are sent from a form inside the app to
/// toolstem.com, which emails them to admin@toolstem.com. Only what the
/// person types (and an optional reply address) is sent, with the app
/// version, iOS version and device model. Nothing is kept on the phone.
enum Feedback {
    /// The address shown if sending fails. Change it here.
    static let email = "admin@toolstem.com"

    /// Where the form posts. HTTPS only.
    static let endpoint = URL(string: "https://www.toolstem.com/api/app-feedback")!

    /// App id the server expects for this app.
    static let appID = "daily-box-score"

    static let maxMessage = 2000

    /// Cuts text to at most `max` UTF-16 units (how the server counts)
    /// without splitting a character.
    static func clip(_ text: String, _ max: Int) -> String {
        var out = ""
        var used = 0
        for ch in text {
            let n = ch.utf16.count
            if used + n > max { break }
            out.append(ch)
            used += n
        }
        return out
    }

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    @MainActor
    static var osVersion: String {
        "iOS \(UIDevice.current.systemVersion)"
    }

    /// Model identifier such as "iPhone16,1".
    static var deviceModel: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    /// A loose check that catches typos, not a full email validator.
    /// The same check the server uses, so a typo shows the hint under
    /// the email field instead of a failed send.
    static func looksLikeEmail(_ text: String) -> Bool {
        guard text.count <= 254, !text.contains("..") else { return false }
        let pattern = "^[A-Za-z0-9._%+'-]{1,64}@[A-Za-z0-9.-]{1,190}\\.[A-Za-z]{2,24}$"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    enum Kind: String {
        case feedback
        case error
    }

    enum SendResult {
        case sent
        case rateLimited
        case failed
    }

    private struct Payload: Encodable {
        let app: String
        let kind: String
        let message: String
        let email: String
        let appVersion: String
        let build: String
        let os: String
        let device: String
        let context: String
        let website: String
        let elapsedMs: Int
    }

    /// Posts the form. Never throws; returns what happened.
    @MainActor
    static func send(kind: Kind, message: String, email: String,
                     context: String, elapsedMs: Int) async -> SendResult {
        let payload = Payload(
            app: appID, kind: kind.rawValue,
            message: clip(message, maxMessage),
            email: email,
            appVersion: String(appVersion.prefix(40)),
            build: String(build.prefix(40)),
            os: String(osVersion.prefix(40)),
            device: String(deviceModel.prefix(40)),
            context: clip(context, 300),
            website: "",
            elapsedMs: max(0, elapsedMs)
        )
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpShouldHandleCookies = false
        guard let body = try? JSONEncoder().encode(payload) else { return .failed }
        request.httpBody = body
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            if http.statusCode == 200 { return .sent }
            if http.statusCode == 429 { return .rateLimited }
            return .failed
        } catch {
            return .failed
        }
    }
}

/// A button that opens the in-app feedback form.
struct FeedbackButton<Label: View>: View {
    let kind: Feedback.Kind
    /// For error reports: "Game: ...\nGame ID: ...". Empty for feedback.
    var context: String = ""
    @ViewBuilder let label: () -> Label

    @State private var showingForm = false

    var body: some View {
        Button {
            showingForm = true
        } label: {
            label()
        }
        .sheet(isPresented: $showingForm) {
            FeedbackFormView(kind: kind, context: context)
        }
    }
}

/// The feedback sheet. The X closes it without sending anything.
struct FeedbackFormView: View {
    let kind: Feedback.Kind
    let context: String

    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var email = ""
    @State private var isSending = false
    @State private var didSend = false
    @State private var showEmailHint = false
    @State private var failure: Feedback.SendResult?
    @State private var openedAt = Date()
    @FocusState private var messageFocused: Bool

    private var title: String {
        kind == .error ? "Report an Error" : "Send Feedback"
    }

    private var subtitle: String {
        guard kind == .error else { return "Questions, ideas, or something to fix." }
        let first = context.split(separator: "\n").first.map(String.init) ?? ""
        return first.hasPrefix("Game: ") ? String(first.dropFirst(6)) : first
    }

    private var placeholder: String {
        kind == .error ? "What looks wrong?" : "What's on your mind?"
    }

    private var trimmedMessage: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var remaining: Int {
        Feedback.maxMessage - message.utf16.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.system(.title2, design: .serif).weight(.bold))
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(.caption, design: .serif))
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .trailing, spacing: 4) {
                        TextField(placeholder, text: $message, axis: .vertical)
                            .font(.system(.body, design: .serif))
                            .lineLimit(5...10)
                            .focused($messageFocused)
                            .padding(12)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .onChange(of: message) { _, newValue in
                                if newValue.utf16.count > Feedback.maxMessage {
                                    message = Feedback.clip(newValue, Feedback.maxMessage)
                                }
                            }
                        if remaining < 200 {
                            Text("\(max(0, remaining)) left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Your email (optional)", text: $email)
                            .font(.system(.body, design: .serif))
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .onChange(of: email) { _, _ in showEmailHint = false }
                        if showEmailHint {
                            Text("Check the email address, or leave it blank.")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("Only if you'd like a reply.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Sends your message with the app version, iOS version and device model. Nothing else.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if didSend {
                        Text("Thanks! Your message was sent.")
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(Color.accentColor)
                    }

                    Button {
                        Task { await send() }
                    } label: {
                        Group {
                            if isSending {
                                ProgressView()
                            } else {
                                Text("Send")
                                    .font(.system(.headline, design: .serif).weight(.bold))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmedMessage.utf16.count < 2 || isSending || didSend)
                }
                .padding()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close without sending")
                    .disabled(isSending)
                }
            }
            .alert("Couldn't send", isPresented: Binding(
                get: { failure != nil },
                set: { if !$0 { failure = nil } }
            )) {
                Button("Copy Address") {
                    UIPasteboard.general.string = Feedback.email
                }
                Button("OK", role: .cancel) {}
            } message: {
                if failure == .rateLimited {
                    Text("Too many messages at once. Please try again in a minute.")
                } else {
                    Text("Please try again, or email us at \(Feedback.email).")
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .onAppear {
            openedAt = Date()
            messageFocused = true
        }
    }

    @MainActor private func send() async {
        guard trimmedMessage.utf16.count >= 2, !isSending else { return }
        if !trimmedEmail.isEmpty && !Feedback.looksLikeEmail(trimmedEmail) {
            showEmailHint = true
            return
        }
        isSending = true
        let elapsed = Int(Date().timeIntervalSince(openedAt) * 1000)
        let result = await Feedback.send(
            kind: kind, message: trimmedMessage, email: trimmedEmail,
            context: context, elapsedMs: elapsed
        )
        isSending = false
        switch result {
        case .sent:
            didSend = true
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            dismiss()
        case .rateLimited, .failed:
            failure = result
        }
    }
}
