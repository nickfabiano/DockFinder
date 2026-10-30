import Foundation

/// The rider's Home, Work, favorite places and recent destinations.
/// Each place is saved once: saving it as Home takes it out of Work and favorites, and the
/// recents shown leave out anything already saved.
struct SavedPlaces: Codable, Equatable {
    enum Slot: Equatable {
        case home, work, favorite
    }

    /// Recent destinations kept, and how many of the unsaved ones are shown.
    static let keptRecents = 10
    static let shownRecents = 5
    /// Places this close together count as the same place, whatever they're called.
    static let samePlaceMeters: Double = 50

    private(set) var home: Destination?
    private(set) var work: Destination?
    private(set) var favorites: [Destination] = []
    private(set) var recents: [Destination] = []

    /// Recent destinations that aren't already saved, newest first.
    var unsavedRecents: [Destination] {
        Array(recents.filter { slot(of: $0) == nil }.prefix(Self.shownRecents))
    }

    /// Where `place` is saved, if it is.
    func slot(of place: Destination) -> Slot? {
        if let home, Self.isSamePlace(home, place) { return .home }
        if let work, Self.isSamePlace(work, place) { return .work }
        if favorites.contains(where: { Self.isSamePlace($0, place) }) { return .favorite }
        return nil
    }

    /// Saves `place` as Home, Work or a favorite, replacing the old Home or Work.
    mutating func save(_ place: Destination, as slot: Slot) {
        remove(place)
        switch slot {
        case .home: home = place
        case .work: work = place
        case .favorite: favorites.append(place)
        }
    }

    /// Takes `place` out of Home, Work and favorites. It stays in the recents.
    mutating func remove(_ place: Destination) {
        if let home, Self.isSamePlace(home, place) { self.home = nil }
        if let work, Self.isSamePlace(work, place) { self.work = nil }
        favorites.removeAll { Self.isSamePlace($0, place) }
    }

    /// Puts `place` first in the recents.
    mutating func noteVisited(_ place: Destination) {
        recents.removeAll { Self.isSamePlace($0, place) }
        recents.insert(place, at: 0)
        recents = Array(recents.prefix(Self.keptRecents))
    }

    mutating func clearRecents() {
        recents = []
    }

    static func isSamePlace(_ a: Destination, _ b: Destination) -> Bool {
        a.coordinate.distance(to: b.coordinate) <= samePlaceMeters
    }
}
