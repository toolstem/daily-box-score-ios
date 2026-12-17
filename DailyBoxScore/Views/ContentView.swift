import SwiftUI

struct ContentView: View {
    /// A tapped reminder's paper, shown over whichever tab is open.
    @ObservedObject private var router = PaperRouter.shared

    var body: some View {
        TabView {
            EditionsListView()
                .tabItem {
                    Label("Editions", systemImage: "newspaper")
                }
            TeamsListView()
                .tabItem {
                    Label("Teams", systemImage: "baseball")
                }
            GlossaryView()
                .tabItem {
                    Label("Glossary", systemImage: "book")
                }
            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
        }
        .fullScreenCover(item: $router.request) { request in
            TodayPaperView(request: request)
        }
    }
}

struct EditionsListView: View {
    @EnvironmentObject var feed: FeedService

    @State private var selectedYear: Int?
    @State private var selectedMonth: Int?

    /// Years with editions, newest first.
    private var years: [Int] {
        let ys = Set(feed.editions.map { Int($0.date.prefix(4)) ?? 0 })
        return ys.filter { $0 > 0 }.sorted(by: >)
    }

    private var monthSymbols: [String] {
        DateFormatter().shortMonthSymbols
    }

    /// Months (1-12) with editions in the selected year.
    private func months(for year: Int) -> [Int] {
        let prefix = "\(year)-"
        let ms = Set(feed.editions
            .filter { $0.date.hasPrefix(prefix) }
            .compactMap { Int($0.date.dropFirst(5).prefix(2)) })
        return ms.sorted()
    }

    private var filteredEditions: [Edition] {
        guard let y = selectedYear, let m = selectedMonth else { return feed.editions }
        let prefix = String(format: "%d-%02d", y, m)
        // The latest edition already has its own section at the top; don't repeat it.
        let latestDate = feed.editions.first?.date
        return feed.editions.filter {
            $0.date.hasPrefix(prefix) && $0.date != latestDate
        }
    }

    /// Wheel pickers for year and month.
    @ViewBuilder
    private var yearMonthPicker: some View {
        HStack(spacing: 0) {
            Picker("Year", selection: $selectedYear) {
                ForEach(years, id: \.self) { y in
                    Text(y, format: .number.grouping(.never)).tag(Optional(y))
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .onChange(of: selectedYear) { _, newYear in
                guard let y = newYear else { return }
                let ms = months(for: y)
                if let m = selectedMonth, ms.contains(m) {
                    // keep the month
                } else {
                    selectedMonth = ms.last
                }
            }
            Picker("Month", selection: $selectedMonth) {
                ForEach(months(for: selectedYear ?? 0), id: \.self) { m in
                    Text(monthSymbols[m - 1]).tag(Optional(m))
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 110)
    }

    var body: some View {
        NavigationStack {
            Group {
                if feed.isLoading && feed.editions.isEmpty {
                    ProgressView("Loading editions…")
                } else if feed.editions.isEmpty {
                    VStack(spacing: 12) {
                        Text("Couldn't load editions")
                            .font(.system(.headline, design: .serif))
                        Text(feed.errorMessage ?? "Check your connection and try again.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Try Again") {
                            Task { await feed.load() }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            NameplateView()
                        }
                        if let latest = feed.editions.first {
                            Section {
                                NavigationLink(destination: EditionDetailView(edition: latest)) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(latest.label)
                                            .font(.system(.headline, design: .serif))
                                        Text("\(latest.games) \(latest.games == 1 ? "game" : "games")")
                                            .font(.system(.subheadline, design: .serif))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                            } header: {
                                SectionHeading(text: "Latest Edition")
                            }
                        }
                        Section {
                            yearMonthPicker
                        } header: {
                            SectionHeading(text: "Browse By Dates")
                        }
                        Section {
                            ForEach(filteredEditions) { edition in
                                NavigationLink(destination: EditionDetailView(edition: edition)) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(edition.label)
                                            .font(.system(.headline, design: .serif))
                                        Text("\(edition.games) \(edition.games == 1 ? "game" : "games")")
                                            .font(.system(.subheadline, design: .serif))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        } header: {
                            SectionHeading(text: "Editions")
                        }
                    }
                    .refreshable {
                        await feed.load()
                    }
                }
            }
            .navigationTitle("Box Scores")
        }
        .task {
            if feed.editions.isEmpty {
                await feed.load()
            }
            // Each time the app opens, fetch a week of MLB schedule and
            // keep reminders on the calendar for the mornings after game
            // days. A failed check leaves the reminders alone.
            await NotificationManager.shared.refreshReminders(using: feed)
            if let latest = feed.editions.first {
                let parts = latest.date.split(separator: "-").compactMap { Int($0) }
                if parts.count >= 2 {
                    selectedYear = parts[0]
                    selectedMonth = parts[1]
                }
            }
        }
    }
}
