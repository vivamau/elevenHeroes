import Foundation

/// Shared squad-picking rules so the auto-pick, AI opponents, and any future
/// automated selection stay consistent.
enum SquadSelection {
    /// The default formation: 1 GK, 4 DEF, 4 MID, 2 FWD by rating, then fill
    /// any remaining slots with the best available players.
    static func starters(from club: Club, lineupSize: Int = 11) -> [Int] {
        var picked: [Int] = []
        for (role, count) in [("GK", 1), ("DEF", 4), ("MID", 4), ("FWD", 2)] {
            picked += club.players.filter { $0.role == role }
                .sorted { $0.rating > $1.rating }
                .prefix(count)
                .map(\.id)
        }
        if picked.count < lineupSize {
            picked += club.players.filter { !picked.contains($0.id) }
                .sorted { $0.rating > $1.rating }
                .prefix(lineupSize - picked.count)
                .map(\.id)
        }
        return Array(picked.prefix(lineupSize))
    }

    /// Up to `limit` substitutes: at most one goalkeeper plus the best outfield
    /// players, backfilled by rating when the squad cannot fill the bench.
    static func substitutes(from squad: [Footballer], excluding lineup: [Int], limit: Int = 5) -> [Int] {
        let remaining = squad.filter { !lineup.contains($0.id) }
        var result: [Int] = []
        if let goalkeeper = remaining.filter({ $0.role == "GK" }).sorted(by: { $0.rating > $1.rating }).first {
            result.append(goalkeeper.id)
        }
        result += remaining.filter { $0.role != "GK" && !result.contains($0.id) }
            .sorted { $0.rating > $1.rating }
            .prefix(limit - 1)
            .map(\.id)
        if result.count < limit {
            result += remaining.filter { !result.contains($0.id) }
                .sorted { $0.rating > $1.rating }
                .prefix(limit - result.count)
                .map(\.id)
        }
        return result
    }
}
