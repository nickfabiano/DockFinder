import Foundation

/// What the planning screen says about the docks near a destination, besides listing them.
enum PlanDockStatus: Equatable {
    /// Live dock status is on its way and there's nothing to list yet.
    case loading
    /// The feed loaded, but no dock within `DockSelector.fallbackRadiusMeters` of the destination has room.
    case noDocksNearby
    /// The last feed check failed. Docks still listed are from an earlier check. Nothing checks again
    /// before a ride starts, so the screen offers a retry.
    case unreachable(showingOldCounts: Bool)

    /// Nil when the dock list speaks for itself.
    static func current(hasCandidates: Bool, hasFeed: Bool, isLoading: Bool, lastCheckFailed: Bool) -> PlanDockStatus? {
        if isLoading { return hasCandidates ? nil : .loading }
        if lastCheckFailed { return .unreachable(showingOldCounts: hasCandidates) }
        if hasCandidates { return nil }
        return hasFeed ? .noDocksNearby : .loading
    }

    func message(locale: Locale = .current) -> String {
        switch self {
        case .loading:
            return "Loading live dock status…"
        case .noDocksNearby:
            let radius = SpokenText.distance(DockSelector.fallbackRadiusMeters, locale: locale)
            return "No open Citi Bike docks within \(radius) of this place."
        case .unreachable(let showingOldCounts):
            return showingOldCounts ? "Can't reach Citi Bike, so these counts may be old." : "Can't reach Citi Bike right now."
        }
    }

    var offersRetry: Bool {
        if case .unreachable = self { return true }
        return false
    }
}
