import ActivityKit
import Foundation

/// Keeps the ride on the Lock Screen and in the Dynamic Island (drawn by DockRiderWidgets).
/// Without Live Activities (turned off in Settings) the ride works the same, just without it.
@MainActor
final class RideLiveActivity {
    private var activity: Activity<RideActivityAttributes>?
    private var shown: RideActivityAttributes.ContentState?
    /// Updates go out one after another, so an older one can't land after a newer one.
    private var lastUpdate: Task<Void, Never>?

    /// Starts showing the ride. Only works with the app on screen, as it is when the rider taps Start ride.
    func start(destination: String, state: RideActivityAttributes.ContentState) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: RideActivityAttributes(destinationName: destination),
                                         content: ActivityContent(state: state, staleDate: nil))
        shown = state
    }

    /// Shows `state`, if it differs from what's showing.
    func update(_ state: RideActivityAttributes.ContentState) {
        guard let activity, state != shown else { return }
        shown = state
        let previous = lastUpdate
        lastUpdate = Task {
            await previous?.value
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        shown = nil
        let previous = lastUpdate
        lastUpdate = nil
        Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Clears a ride left on the Lock Screen when the app was closed mid-ride.
    static func endLeftovers() {
        for leftover in Activity<RideActivityAttributes>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
    }
}

extension RideActivityAttributes.ContentState {
    /// What to show for the ride as it stands.
    init(phase: RidePhase, target: Dock?, nextTurn: String?, countIsOld: Bool) {
        let stage: Stage
        switch (phase, target) {
        case (_, nil): stage = .finding
        case (.arrived, _): stage = .arrived
        default: stage = .heading
        }
        self.init(stage: stage,
                  dockName: target?.name,
                  openDocks: target?.openDocks,
                  dockUnavailable: target.map { !$0.acceptsReturns } ?? false,
                  nextTurn: stage == .heading ? nextTurn : nil,
                  countIsOld: countIsOld)
    }
}
