import Foundation

/// Docks the rider found broken on this ride. The spots a dock showed when it was reported don't count,
/// so the app won't send the rider back to them; a spot that opens up there later (someone takes a bike) does.
/// A mark goes away once Citi Bike's own count covers it: the station flags a broken dock, or shows no open
/// spots at all, so the broken one was either fixed and used or flagged.
struct BrokenDocks: Equatable {
    private struct Mark: Equatable {
        /// Spots that were open when the rider reported the dock and haven't been taken since.
        var suspectSpots: Int
        /// Citi Bike's count of broken docks at the station when the rider reported it, if the feed has one.
        let disabledAtReport: Int?
    }

    private var marks: [String: Mark] = [:]
    /// Every dock reported this ride, including ones whose mark has since gone away.
    private(set) var reported: Set<String> = []

    mutating func report(_ dock: Dock) {
        marks[dock.id] = Mark(suspectSpots: max(1, dock.openDocks), disabledAtReport: dock.disabledDocks)
        reported.insert(dock.id)
    }

    /// Checks the marks against a fresh feed and returns its docks with the broken spots taken off.
    mutating func apply(to docks: [Dock]) -> [Dock] {
        guard !marks.isEmpty else { return docks }
        return docks.map { dock in
            guard var mark = marks[dock.id] else { return dock }
            let flagged = mark.disabledAtReport.map { before in (dock.disabledDocks ?? 0) > before } ?? false
            guard dock.openDocks > 0, !flagged else {
                marks[dock.id] = nil
                return dock
            }
            mark.suspectSpots = min(mark.suspectSpots, dock.openDocks)
            marks[dock.id] = mark
            var adjusted = dock
            adjusted.openDocks -= mark.suspectSpots
            return adjusted
        }
    }
}
