import Foundation

/// One daily edition, as published in feed/editions.json on the website.
struct Edition: Identifiable, Codable, Hashable {
    let date: String          // "2026-09-24"
    let label: String         // "Thursday, September 24, 2026"
    let games: Int
    let pdfURL: URL
    let gamesURL: URL
    let size: Int

    var id: String { date }

    /// Short label for navigation titles, e.g. "Sep 24, 2026".
    var shortLabel: String {
        let input = DateFormatter()
        input.dateFormat = "yyyy-MM-dd"
        let output = DateFormatter()
        output.dateStyle = .medium
        output.timeStyle = .none
        if let d = input.date(from: date) {
            return output.string(from: d)
        }
        return date
    }

    enum CodingKeys: String, CodingKey {
        case date, label, games, size
        case pdfURL = "pdf_url"
        case gamesURL = "games_url"
    }
}

struct EditionsFeed: Codable {
    let updated: String
    let editions: [Edition]
}

/// One game in a club's season log, as published in feed/teams.json.
struct TeamGame: Codable, Identifiable {
    let date: String        // "2026-09-30"
    let label: String       // "Wednesday, September 30, 2026"
    let opp: String         // opponent abbrev, e.g. "NYY"
    let ha: String          // "vs" or "at"
    let scored: Int?
    let allowed: Int?
    let won: Bool
    let series: String?     // e.g. "AL Wild Card, G2"; nil for regular season
    let pdfURL: URL
    let page: Int?
    /// "W", "L" or "T" (old seasons had ties). Only the per-season files
    /// (feed/teams_<year>.json) carry it; teams.json leaves it out.
    let result: String?
    /// This club's own code in that game, as the box score file prints
    /// it (e.g. "LAA" before September 2, 1965, then "CAL"). Only the
    /// per-season files carry it.
    let code: String?

    var id: String { "\(date)-\(ha)-\(opp)-\(scored ?? -1)x\(allowed ?? -1)-\(page ?? 0)" }

    /// e.g. "Sep 30, 2026"
    var shortDate: String {
        let input = DateFormatter()
        input.dateFormat = "yyyy-MM-dd"
        let output = DateFormatter()
        output.dateStyle = .medium
        output.timeStyle = .none
        if let d = input.date(from: date) {
            return output.string(from: d)
        }
        return date
    }

    /// e.g. "W 4–3" from this team's perspective.
    var resultLine: String {
        let s = scored.map(String.init) ?? "-"
        let a = allowed.map(String.init) ?? "-"
        let letter: String
        if let result, ["W", "L", "T"].contains(result) {
            letter = result
        } else {
            letter = won ? "W" : "L"
        }
        return "\(letter) \(s)–\(a)"
    }

    enum CodingKeys: String, CodingKey {
        case date, label, opp, ha, scored, allowed, won, series, page, result, code
        case pdfURL = "pdf_url"
    }
}

/// One club's season entry in feed/teams.json.
struct TeamEntry: Codable, Identifiable {
    let abbrev: String
    let name: String        // "Boston Red Sox"
    let season: String      // "2026"
    let wins: Int
    let losses: Int
    let games: [TeamGame]
    /// The rest are only in the per-season files (feed/teams_<year>.json).
    let ties: Int?
    /// Today's club code, e.g. "LAD" for the Brooklyn Dodgers. "BLA"
    /// (the defunct 1901-02 Orioles) is not a club today.
    let franchise: String?
    /// Nickname in that season, e.g. "Superbas".
    let nick: String?
    let league: String?
    let division: String?

    var id: String { abbrev }

    /// Today's club for this entry, following moves and renames, or nil
    /// for a defunct franchise.
    var todayTeam: MLBTeam? {
        MLBTeam.today(code: abbrev, franchise: franchise, nickname: nick)
    }

    /// "(now Boston Red Sox)" under an older name, else nil.
    var todayCaption: String? {
        MLBTeam.todayCaption(code: abbrev, franchise: franchise,
                             nickname: nick, fullName: name)
    }

    /// Season record, or nil when unavailable (0–0 means "not computed").
    var record: String? {
        guard wins + losses > 0 else { return nil }
        return "\(wins)–\(losses)"
    }
}

struct TeamsFeed: Codable {
    let updated: String
    let teams: [TeamEntry]
}

/// One league or division of a past season, in display order.
/// Before 1969 each league is one group with an empty division.
struct SeasonGroupEntry: Codable {
    let league: String
    let division: String
    let abbrevs: [String]
}

/// A completed season's teams, as published in feed/teams_<year>.json.
struct SeasonTeamsFeed: Codable {
    let updated: String
    let season: String
    let groups: [SeasonGroupEntry]
    let teams: [TeamEntry]
}

/// One game inside an edition, as published in feed/games_<date>.json.
/// `page` is the 1-based page of the PDF this game's box score is printed on.
/// Not Identifiable on purpose: a doubleheader has two entries with the
/// same teams, so lists key these by their position in the edition.
struct GameEntry: Codable {
    let awayName: String?
    let awayTeam: String?
    let awayAbbrev: String?
    let homeName: String?
    let homeTeam: String?
    let homeAbbrev: String?
    let awayScore: Int?
    let homeScore: Int?
    let page: Int?
    /// Today's club for each side (e.g. "LAD" for the Brooklyn Superbas).
    /// Only archive editions carry it; older feeds simply leave it out.
    let awayFranchise: String?
    let homeFranchise: String?

    func involves(abbrev: String) -> Bool {
        awayToday?.abbrev == abbrev || homeToday?.abbrev == abbrev
    }

    /// Today's clubs, following moves and renames, so a favorite finds
    /// its team in any year.
    var awayToday: MLBTeam? { MLBTeam.today(code: awayAbbrev, franchise: awayFranchise, nickname: awayTeam) }
    var homeToday: MLBTeam? { MLBTeam.today(code: homeAbbrev, franchise: homeFranchise, nickname: homeTeam) }

    /// "(now Boston Red Sox)" when the away name is an older one, else nil.
    var awayTodayCaption: String? {
        MLBTeam.todayCaption(code: awayAbbrev, franchise: awayFranchise,
                             nickname: awayTeam, fullName: awayName)
    }

    var homeTodayCaption: String? {
        MLBTeam.todayCaption(code: homeAbbrev, franchise: homeFranchise,
                             nickname: homeTeam, fullName: homeName)
    }

    /// e.g. "Mets 1, Rangers 3"
    var headline: String {
        let a = "\(awayTeam ?? "?") \(awayScore.map(String.init) ?? "-")"
        let h = "\(homeTeam ?? "?") \(homeScore.map(String.init) ?? "-")"
        return "\(a), \(h)"
    }

    /// e.g. "New York Mets at Texas Rangers"
    var matchup: String {
        "\(awayName ?? awayTeam ?? "?") at \(homeName ?? homeTeam ?? "?")"
    }

    enum CodingKeys: String, CodingKey {
        case awayName = "away_name"
        case awayTeam = "away_team"
        case awayAbbrev = "away_abbrev"
        case homeName = "home_name"
        case homeTeam = "home_team"
        case homeAbbrev = "home_abbrev"
        case awayScore = "away_score"
        case homeScore = "home_score"
        case page
        case awayFranchise = "away_franchise"
        case homeFranchise = "home_franchise"
    }
}
