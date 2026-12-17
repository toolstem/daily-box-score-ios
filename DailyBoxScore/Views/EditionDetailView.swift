import SwiftUI

/// One edition: the full box score PDF plus a per-game index.
/// Games involving the user's favorite teams are listed first and
/// jump straight to the right page of the PDF.
struct EditionDetailView: View {
    let edition: Edition

    @EnvironmentObject var feed: FeedService
    @EnvironmentObject var favorites: FavoritesStore

    @State private var games: [GameEntry] = []
    @State private var boxScores: [BoxScoreGame] = []
    @State private var isLoadingGames = true
    @State private var pdfURL: URL?
    @State private var pdfPage = 1
    @State private var showingPDF = false
    @State private var isDownloading = false
    @State private var downloadError: String?
    @State private var selectedBoxScore: BoxScoreGame?
    /// The edition entry behind the open box score, for its PDF page and
    /// era names. Set together with selectedBoxScore.
    @State private var selectedEntry: GameEntry?

    /// Games are keyed by their position in the edition, never by teams:
    /// a doubleheader has two entries with the same teams, and a shared
    /// key made both rows open game 1 and swap scores after Back.
    private var favoriteIndices: [Int] {
        let favs = Set(favorites.favoriteAbbrevs)
        guard !favs.isEmpty else { return [] }
        // Match on today's club, so a starred Red Sox also finds the 1901
        // Boston Americans and a starred Dodgers finds Brooklyn.
        return games.indices.filter { i in
            let game = games[i]
            return (game.awayToday.map { favs.contains($0.abbrev) } ?? false)
                || (game.homeToday.map { favs.contains($0.abbrev) } ?? false)
        }
    }

    private var otherIndices: [Int] {
        let favs = Set(favoriteIndices)
        return games.indices.filter { !favs.contains($0) }
    }

    var body: some View {
        Group {
            if isLoadingGames {
                ProgressView("Loading box scores…")
            } else {
                List {
                    Section {
                        Button {
                            pdfPage = 1
                            openPDF()
                        } label: {
                            HStack {
                                Spacer()
                                if isDownloading {
                                    ProgressView()
                                } else {
                                    Text("Read Full Edition")
                                        .font(.system(.headline, design: .serif).weight(.bold))
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isDownloading)
                    }

                    let favIndices = favoriteIndices
                    if !favIndices.isEmpty {
                        Section {
                            ForEach(favIndices, id: \.self) { index in
                                gameRow(at: index)
                            }
                        } header: {
                            SectionHeading(text: "Your Teams")
                        }
                    }

                    Section {
                        ForEach(otherIndices, id: \.self) { index in
                            gameRow(at: index)
                        }
                    } header: {
                        SectionHeading(text: favIndices.isEmpty ? "Box Scores" : "All Games")
                    }
                }
            }
        }
        .navigationTitle(edition.shortLabel)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Coming back from a game re-runs this task; keep the list
            // already on screen rather than risk emptying it.
            guard games.isEmpty else { return }
            do {
                games = try await feed.games(for: edition)
            } catch {
                games = []
            }
            do {
                // Codes from the fresh games index: a cached box score
                // file with older codes is downloaded again.
                let codes = Set(games.flatMap { [$0.awayAbbrev, $0.homeAbbrev] }.compactMap { $0 })
                boxScores = try await feed.boxScores(for: edition, expectedCodes: codes)
            } catch {
                boxScores = []
            }
            isLoadingGames = false
        }
        .navigationDestination(item: $selectedBoxScore) { boxScore in
            GameDetailView(
                game: boxScore,
                dateLabel: edition.label,
                pdfRemoteURL: edition.pdfURL,
                pdfPage: selectedEntry?.page,
                awayFullName: selectedEntry?.awayName,
                homeFullName: selectedEntry?.homeName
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

    @ViewBuilder
    private func gameRow(at index: Int) -> some View {
        let game = games[index]
        Button {
            if let boxScore = boxScore(forEntryAt: index) {
                selectedEntry = game
                selectedBoxScore = boxScore
            } else {
                // No native data; fall back to the PDF on the game's page.
                pdfPage = game.page ?? 1
                openPDF()
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.headline)
                        .font(.system(.body, design: .serif))
                    Text(game.matchup)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if game.awayTodayCaption != nil || game.homeTodayCaption != nil {
                        todayLine(game)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }

    /// The football-style note for an older edition: "Dodgers (now Los
    /// Angeles Dodgers)" for each side whose name has changed, away
    /// first, joined with a dot. Sides whose name is unchanged are left out.
    private func todayLine(_ game: GameEntry) -> some View {
        let parts = [
            game.awayTodayCaption.map { "\(game.awayTeam ?? game.awayAbbrev ?? "") \($0)" },
            game.homeTodayCaption.map { "\(game.homeTeam ?? game.homeAbbrev ?? "") \($0)" },
        ].compactMap { $0 }
        return Text(parts.joined(separator: " · "))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// The full box score for the entry at [index]. The games index and
    /// the box score file list the same games in the same order, so the
    /// nth game between two teams on a date is the nth box score between
    /// them. The score is checked too, in case a file was ever reordered.
    private func boxScore(forEntryAt index: Int) -> BoxScoreGame? {
        guard games.indices.contains(index) else { return nil }
        let game = games[index]
        let candidates = boxScores.filter {
            $0.away.abbrev == game.awayAbbrev && $0.home.abbrev == game.homeAbbrev
        }
        guard !candidates.isEmpty else { return nil }
        let sameTeams = games.filter {
            $0.awayAbbrev == game.awayAbbrev && $0.homeAbbrev == game.homeAbbrev
        }.count
        let occurrence = games[..<index].filter {
            $0.awayAbbrev == game.awayAbbrev && $0.homeAbbrev == game.homeAbbrev
        }.count
        func scoreMatches(_ box: BoxScoreGame) -> Bool {
            game.awayScore != nil && box.linescore.aR == game.awayScore
                && box.linescore.hR == game.homeScore
        }
        if candidates.indices.contains(occurrence), scoreMatches(candidates[occurrence]) {
            return candidates[occurrence]
        }
        if let byScore = candidates.first(where: scoreMatches) {
            return byScore
        }
        // A box score is missing for one game of a doubleheader: the
        // position no longer lines up, so open the PDF instead of
        // guessing the wrong game.
        guard candidates.count == sameTeams else { return nil }
        return candidates[occurrence]
    }

    private func openPDF() {
        Task {
            isDownloading = true
            defer { isDownloading = false }
            do {
                pdfURL = try await feed.localPDFURL(for: edition)
                downloadError = nil
                showingPDF = true
            } catch {
                downloadError = "The edition couldn't be downloaded. Check your connection and try again."
            }
        }
    }
}
