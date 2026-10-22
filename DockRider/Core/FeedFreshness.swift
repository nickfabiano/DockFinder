import Foundation

/// Decides when dock counts are too old to present as live, so the rider hears once that the feed
/// can't be reached, and once that it's back.
struct FeedFreshness {
    /// Counts older than this aren't treated as live: four missed checks at the normal rate.
    static let staleAfterSeconds: TimeInterval = 120

    enum Change: Equatable {
        /// The feed hasn't loaded for a while (or ever). Say so once.
        case wentStale
        /// It loaded again after `wentStale`.
        case cameBack
    }

    /// True from `wentStale` until `cameBack`.
    private(set) var isStale = false

    static func isOutdated(lastUpdate: Date?, now: Date) -> Bool {
        guard let lastUpdate else { return true }
        return now.timeIntervalSince(lastUpdate) > staleAfterSeconds
    }

    /// Call after every feed check with the time of the last one that worked. Returns a change worth
    /// telling the rider about, or nil when nothing changed since the last call.
    mutating func update(lastUpdate: Date?, now: Date = Date()) -> Change? {
        let outdated = Self.isOutdated(lastUpdate: lastUpdate, now: now)
        guard outdated != isStale else { return nil }
        isStale = outdated
        return outdated ? .wentStale : .cameBack
    }
}
