import SwiftUI

/// All 30 clubs grouped by league and division, with favorites pinned to
/// the top. The standard Teams tab: one tab, no separate My Teams tab.
/// Favorites rows carry a filled star that removes the favorite; the
/// league and division rows show an empty star only for clubs that are
/// not favorites yet, so a favorite is not starred twice. Favorite rows match the
/// football app: abbreviation, full name, and season W-L record only.
/// Tapping any row, favorite or not, opens that team's season log.
/// A Standings row at the top opens the division tables, like football.
struct TeamsListView: View {
    @EnvironmentObject var feed: FeedService
    @EnvironmentObject var favorites: FavoritesStore

    /// The season on the wheel. nil until the current season loads.
    @State private var wheelSeason: String?

    private var favoriteTeams: [MLBTeam] { favorites.favoriteTeams }

    /// True when the wheel shows an older season.
    private var isPastSeason: Bool { feed.teamsSeason != nil }

    /// An older season's entries for today's favorite clubs, in the
    /// order the user starred them (the Brooklyn Dodgers for a starred
    /// Dodgers). A defunct club (BLA) is never a favorite.
    private var favoritePastEntries: [TeamEntry] {
        favorites.favoriteAbbrevs.compactMap { fav in
            feed.teamEntries.first { $0.todayTeam?.abbrev == fav }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if feed.teamsSeasons.isEmpty && feed.isLoadingTeams {
                    ProgressView("Loading teams…")
                } else if feed.teamsSeasons.isEmpty {
                    errorView
                } else {
                    List {
                        Section {
                            seasonWheel
                        } header: {
                            SectionHeading(text: "Season")
                        }
                        if feed.isLoadingTeams && feed.teamEntries.isEmpty {
                            Section {
                                loadingLine
                            }
                        } else if feed.teamEntries.isEmpty {
                            Section {
                                seasonErrorRow
                            }
                        } else {
                            Section {
                                NavigationLink(destination: StandingsView()) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Standings")
                                            .font(.system(.headline, design: .serif))
                                        Text(StandingsView.throughLabel(feed: feed))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            if isPastSeason {
                                pastSeasonSections
                            } else {
                                currentSeasonSections
                            }
                        }
                    }
                    .refreshable {
                        await feed.reloadTeams()
                    }
                }
            }
            .navigationTitle("Teams")
        }
        .task {
            await feed.loadTeams()
            if wheelSeason == nil {
                wheelSeason = feed.teamsSeason ?? feed.currentTeamsSeason
            }
        }
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Text("Couldn't load teams")
                .font(.system(.headline, design: .serif))
            Text(feed.teamsErrorMessage ?? "Check your connection and try again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task {
                    await feed.loadTeams()
                    if wheelSeason == nil {
                        wheelSeason = feed.teamsSeason ?? feed.currentTeamsSeason
                    }
                }
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }

    /// One wheel, 1901 to the current season, like the Year wheel on
    /// the Box Scores tab. The season loads when the wheel settles.
    private var seasonWheel: some View {
        Picker("Season", selection: $wheelSeason) {
            ForEach(feed.teamsSeasons, id: \.self) { season in
                Text(season).tag(Optional(season))
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 110)
        .task(id: wheelSeason) {
            guard let season = wheelSeason else { return }
            // Wait for the wheel to come to rest, so spinning from 2026
            // to 1975 loads one season, not fifty. A newer pick cancels
            // this task before the wait ends.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await feed.selectTeamsSeason(season)
        }
    }

    /// "Loading the 1975 season…" while an older season downloads.
    private var loadingLine: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Loading the \(feed.teamsSeason ?? wheelSeason ?? "") season…")
                .font(.system(.body, design: .serif))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private var seasonErrorRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(feed.teamsErrorMessage ?? "Couldn't load this season. Check your connection and try again.")
                .font(.system(.body, design: .serif))
            Button("Try Again") {
                Task { await feed.loadTeams() }
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    // MARK: Current season

    @ViewBuilder
    private var currentSeasonSections: some View {
        if !favoriteTeams.isEmpty {
            Section {
                ForEach(favoriteTeams) { team in
                    teamRow(team, inFavorites: true)
                }
            } header: {
                SectionHeading(text: "Favorites")
            }
        }
        ForEach(MLBTeam.standingsGroups, id: \.title) { group in
            Section {
                ForEach(group.teams) { team in
                    teamRow(team, inFavorites: false)
                }
            } header: {
                SectionHeading(text: group.title)
            }
        }
    }

    private func teamRow(_ team: MLBTeam, inFavorites: Bool) -> some View {
        NavigationLink(destination: TeamDetailView(abbrev: team.abbrev)) {
            HStack {
                Text(team.abbrev)
                    .font(.system(.body, design: .serif).weight(.bold))
                    .frame(width: 44, alignment: .leading)
                Text(team.fullName)
                    .font(.system(.body, design: .serif))
                Spacer()
                if let record = feed.team(abbrev: team.abbrev)?.record {
                    Text(record)
                        .font(.system(.caption, design: .serif))
                        .foregroundStyle(.secondary)
                }
                if inFavorites || !favorites.isFavorite(team) {
                    starButton(for: team, name: team.fullName)
                } else {
                    // Same width as a star, so records stay lined up.
                    starButton(for: team, name: team.fullName).hidden()
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Older seasons

    @ViewBuilder
    private var pastSeasonSections: some View {
        let favoriteEntries = favoritePastEntries
        if !favoriteEntries.isEmpty {
            Section {
                ForEach(favoriteEntries) { entry in
                    pastTeamRow(entry, inFavorites: true)
                }
            } header: {
                SectionHeading(text: "Favorites")
            }
        }
        ForEach(feed.teamGroups ?? [], id: \.title) { group in
            Section {
                ForEach(pastEntries(in: group)) { entry in
                    pastTeamRow(entry, inFavorites: false)
                }
            } header: {
                SectionHeading(text: group.title)
            }
        }
    }

    /// A group's clubs in that season, alphabetical by name.
    private func pastEntries(in group: StandingsGroup) -> [TeamEntry] {
        group.abbrevs.compactMap { feed.team(abbrev: $0) }
            .sorted { $0.name < $1.name }
    }

    /// The season's name (e.g. Brooklyn Dodgers), its record, and a
    /// grey "(now Los Angeles Dodgers)" line when the name has changed,
    /// as in the football app. The star favorites today's club.
    private func pastTeamRow(_ entry: TeamEntry, inFavorites: Bool) -> some View {
        NavigationLink(destination: TeamDetailView(abbrev: entry.abbrev)) {
            HStack {
                Text(entry.abbrev)
                    .font(.system(.body, design: .serif).weight(.bold))
                    .frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(.body, design: .serif))
                    if let caption = entry.todayCaption {
                        Text(caption)
                            .font(.system(.caption, design: .serif))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let record = entry.record {
                    Text(record)
                        .font(.system(.caption, design: .serif))
                        .foregroundStyle(.secondary)
                }
                if let today = entry.todayTeam {
                    if inFavorites || !favorites.isFavorite(today) {
                        starButton(for: today, name: today.fullName)
                    } else {
                        starButton(for: today, name: today.fullName).hidden()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func starButton(for team: MLBTeam, name: String) -> some View {
        Button {
            favorites.toggle(team)
        } label: {
            Image(systemName: favorites.isFavorite(team) ? "star.fill" : "star")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(
            favorites.isFavorite(team)
                ? "Remove \(name) from favorites"
                : "Add \(name) to favorites"
        )
    }
}

/// One club's full season game log, with an opponent filter.
/// Tapping a game opens the native box score; the edition PDF stays one tap away.
struct TeamDetailView: View {
    let abbrev: String

    @EnvironmentObject var feed: FeedService

    @State private var opponentFilter = "All"
    @State private var pdfURL: URL?
    @State private var pdfPage = 1
    @State private var showingPDF = false
    @State private var isDownloading = false
    @State private var downloadError: String?
    @State private var selectedBoxScore: BoxScoreGame?
    @State private var selectedDateLabel = ""
    @State private var selectedPdfURL: URL?
    @State private var selectedPdfPage: Int?
    @State private var selectedAwayFullName: String?
    @State private var selectedHomeFullName: String?

    private var entry: TeamEntry? { feed.team(abbrev: abbrev) }

    private var opponents: [String] {
        guard let games = entry?.games else { return [] }
        return Array(Set(games.map(\.opp))).sorted()
    }

    private var games: [TeamGame] {
        guard let all = entry?.games else { return [] }
        if opponentFilter == "All" { return all }
        return all.filter { $0.opp == opponentFilter }
    }

    var body: some View {
        Group {
            if let entry = entry {
                List {
                    Section {
                        HStack {
                            if let record = entry.record {
                                Text(record)
                                    .font(.system(.title3, design: .serif).weight(.bold))
                                Text("\(entry.season) regular season")
                                    .font(.system(.subheadline, design: .serif))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("Opponent", selection: $opponentFilter) {
                                Text("All teams").tag("All")
                                ForEach(opponents, id: \.self) { opp in
                                    Text(opp).tag(opp)
                                }
                            }
                            .pickerStyle(.menu)
                            .font(.system(.subheadline, design: .serif))
                        }
                    }
                    let shown = games
                    Section {
                        // Indexed, so two games with the same date and
                        // score (a doubleheader) never share an id.
                        ForEach(shown.indices, id: \.self) { index in
                            gameRow(shown[index], twinsBefore: Self.twinsBefore(index, in: shown))
                        }
                    } header: {
                        SectionHeading(
                            text: "\(shown.count) game\(shown.count == 1 ? "" : "s")")
                    }
                }
            } else if feed.isLoadingTeams {
                ProgressView("Loading \(abbrev)…")
            } else {
                VStack(spacing: 12) {
                    Text("Couldn't load this team")
                        .font(.system(.headline, design: .serif))
                    Button("Try Again") {
                        Task { await feed.loadTeams() }
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
        }
        .navigationTitle(entry?.name ?? abbrev)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await feed.loadTeams()
        }
        .navigationDestination(item: $selectedBoxScore) { boxScore in
            GameDetailView(
                game: boxScore,
                dateLabel: selectedDateLabel,
                pdfRemoteURL: selectedPdfURL,
                pdfPage: selectedPdfPage,
                awayFullName: selectedAwayFullName,
                homeFullName: selectedHomeFullName
            )
        }
        .fullScreenCover(isPresented: $showingPDF) {
            if let url = pdfURL {
                PDFReaderScreen(url: url, page: pdfPage)
            }
        }
        .alert("Couldn't open the PDF", isPresented: Binding(
            get: { downloadError != nil },
            set: { if !$0 { downloadError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloadError ?? "Please try again.")
        }
    }

    /// How many earlier rows are the same game on paper: same date,
    /// opponent, side and score. Nonzero only for the second game of a
    /// doubleheader that ended with the same score as the first.
    static func twinsBefore(_ index: Int, in games: [TeamGame]) -> Int {
        let game = games[index]
        return games[..<index].filter {
            $0.date == game.date && $0.opp == game.opp && $0.ha == game.ha
                && $0.scored == game.scored && $0.allowed == game.allowed
        }.count
    }

    @ViewBuilder
    private func gameRow(_ game: TeamGame, twinsBefore: Int) -> some View {
        Button {
            openBoxScore(for: game, twinsBefore: twinsBefore)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(game.shortDate)
                            .font(.system(.subheadline, design: .serif))
                            .foregroundStyle(.secondary)
                        Text("\(game.ha) \(game.opp)")
                            .font(.system(.body, design: .serif))
                        if let series = game.series {
                            Text(series)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .italic()
                        }
                    }
                    Text(game.resultLine)
                        .font(.system(.body, design: .serif).weight(.bold))
                }
                Spacer()
                if isDownloading {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isDownloading)
    }

    private func openBoxScore(for game: TeamGame, twinsBefore: Int) {
        Task {
            isDownloading = true
            defer { isDownloading = false }
            do {
                // This club's code in that game: older seasons can change
                // codes mid-season (LAA to CAL in September 1965).
                let ownCode = game.code ?? abbrev
                let scores = try await feed.boxScores(
                    forDate: game.date, expectedCodes: [ownCode, game.opp])
                // Match by teams: ha == "vs" means we're home, else away.
                let candidates = scores.filter {
                    game.ha == "vs"
                        ? ($0.home.abbrev == ownCode && $0.away.abbrev == game.opp)
                        : ($0.away.abbrev == ownCode && $0.home.abbrev == game.opp)
                }
                // A doubleheader has two games with the same teams: pick
                // the one whose score matches this row. When both games
                // ended with the same score, the log and the box score
                // file are both in game order, so the second such row
                // opens the second such game.
                let byScore = candidates.filter { box in
                    let ours = game.ha == "vs" ? box.linescore.hR : box.linescore.aR
                    let theirs = game.ha == "vs" ? box.linescore.aR : box.linescore.hR
                    return ours != nil && ours == game.scored && theirs == game.allowed
                }
                let match: BoxScoreGame? = byScore.indices.contains(twinsBefore)
                    ? byScore[twinsBefore]
                    : (byScore.first ?? candidates.first)
                if let match {
                    // Full names as printed that day ("Brooklyn Dodgers"),
                    // so the game page reads the same as from Box Scores.
                    // Optional: without them the page still opens.
                    let names = await fullNames(date: game.date,
                                                away: match.away.abbrev,
                                                home: match.home.abbrev)
                    selectedAwayFullName = names.away
                    selectedHomeFullName = names.home
                    selectedDateLabel = game.label
                    selectedPdfURL = game.pdfURL
                    selectedPdfPage = game.page
                    selectedBoxScore = match
                } else {
                    // No native data; fall back to the PDF on the game's page.
                    openPDF(for: game)
                }
            } catch {
                openPDF(for: game)
            }
        }
    }

    /// Away and home full names from that date's games index, matched by
    /// team codes. Both games of a doubleheader carry the same names, so
    /// the first match is right. Nil names if the index can't be read.
    @MainActor
    private func fullNames(date: String, away: String?, home: String?) async
        -> (away: String?, home: String?) {
        guard let away, let home,
              let entries = try? await feed.games(forDate: date),
              let entry = entries.first(where: { $0.awayAbbrev == away && $0.homeAbbrev == home })
        else { return (nil, nil) }
        return (entry.awayName, entry.homeName)
    }

    private func openPDF(for game: TeamGame) {
        Task {
            isDownloading = true
            defer { isDownloading = false }
            do {
                pdfURL = try await feed.localPDFURL(for: game)
                downloadError = nil
                showingPDF = true
            } catch {
                downloadError = "The box score couldn't be downloaded. Check your connection and try again."
            }
        }
    }
}
