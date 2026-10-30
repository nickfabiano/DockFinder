import ActivityKit
import Foundation

/// What the Lock Screen and Dynamic Island show during a ride. The app keeps it current
/// (DockRider/Services/RideLiveActivity.swift) and the widget extension draws it (DockRiderWidgets).
struct RideActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Stage: String, Codable, Hashable {
            /// No dock picked yet, or none open.
            case finding
            case heading
            /// At the dock, while Dock broken is still offered.
            case arrived
        }

        var stage: Stage
        var dockName: String?
        var openDocks: Int?
        /// The dock can't take a bike right now (full or closed).
        var dockUnavailable = false
        /// The next turn, e.g. "Turn right onto Broadway".
        var nextTurn: String?
        /// Citi Bike can't be reached, so the count is old.
        var countIsOld = false
    }

    /// Where the rider is going.
    var destinationName: String
}
