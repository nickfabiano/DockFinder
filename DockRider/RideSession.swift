import CoreLocation
import MapKit
import Observation
import UIKit

struct Destination: Equatable {
    let name: String
    let coordinate: Coordinate
}

/// A reroute question waiting on the rider (by voice, on screen, or from the lock screen).
struct ReroutePrompt: Identifiable, Equatable {
    enum Kind: Equatable {
        /// The target filled up. Switching happens unless the rider says no.
        case targetFull
        /// A better dock opened. Switching happens only if the rider says yes.
        case betterDock
    }

    let id = UUID()
    let kind: Kind
    let replacement: DockCandidate
    let spokenQuestion: String
    let title: String
    let detail: String

    var switchesByDefault: Bool { kind == .targetFull }
}

enum RidePhase: Equatable {
    case planning
    case riding
    case arrived
}

struct LogEntry: Identifiable {
    let id = UUID()
    let date: Date
    let text: String
}

/// Runs a ride: polls dock status, picks and re-picks the target dock, keeps directions
/// current, and talks to the rider.
@MainActor
@Observable
final class RideSession {
    private(set) var phase: RidePhase = .planning
    private(set) var destination: Destination?
    private(set) var target: Dock?
    private(set) var nearbyDocks: [Dock] = []
    private(set) var route: MKRoute?
    private(set) var riderLocation: CLLocation?
    private(set) var activePrompt: ReroutePrompt?
    private(set) var log: [LogEntry] = []
    private(set) var lastFeedUpdate: Date?
    private(set) var errorMessage: String?
    private(set) var isMuted = false
    private(set) var preferences: DockPreferences

    @ObservationIgnored let location = LocationService()
    @ObservationIgnored let notifier = RerouteNotifier()
    @ObservationIgnored private let repository = DockRepository()
    @ObservationIgnored private let navigator = RouteNavigator()
    @ObservationIgnored private let voice = VoiceAssistant()
    /// Observed so the planning screen updates when live dock status arrives.
    private var docks: [Dock] = []
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pendingAnswer: OnceResolver<PromptOutcome>?
    @ObservationIgnored private var declined: Set<String> = []
    /// A full dock the rider chose to keep heading to; don't ask again every poll.
    @ObservationIgnored private var keepingFullTargetId: String?
    /// Full docks closer to the destination than the target, as of the last check.
    @ObservationIgnored private var watchedFullIds: Set<String> = []
    @ObservationIgnored private var announcedNoDock = false
    @ObservationIgnored private var lastStatusAt = Date.distantPast
    @ObservationIgnored private var lastAnnouncedCount: Int?
    /// Bumped on every route request so a slow, outdated request can't overwrite a newer one.
    @ObservationIgnored private var routeRequest = 0
    @ObservationIgnored private var rideStartedAt = Date.distantPast

    static let arrivalMeters: CLLocationDistance = 30
    /// A forgotten ride ends itself so GPS doesn't run all day in the background.
    static let maxRideSeconds: TimeInterval = 3 * 60 * 60

    private enum PromptOutcome {
        case accepted
        case declined
        case noAnswer
    }

    init() {
        preferences = PreferencesStore.load()
        voice.onSpoken = { [weak self] text in self?.appendLog(text) }
        location.onUpdate = { [weak self] fix in self?.handleLocation(fix) }
        notifier.onAnswer = { [weak self] id, accepted in self?.answerPrompt(id: id, accepted: accepted) }
    }

    // MARK: Planning

    func prepare() {
        location.requestPermission()
        location.startPreview()
    }

    func setDestination(_ destination: Destination) async {
        self.destination = destination
        await refreshDocks()
    }

    /// The docks the app would pick right now, best first.
    var candidates: [DockCandidate] {
        guard let destination else { return [] }
        return Array(DockSelector(preferences: preferences)
            .rankedCandidates(docks: docks, destination: destination.coordinate)
            .prefix(5))
    }

    func updatePreferences(_ newValue: DockPreferences) {
        preferences = newValue
        PreferencesStore.save(newValue)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        voice.isMuted = muted
        if muted { voice.stopAll() }
    }

    // MARK: Ride lifecycle

    func startRide() async {
        guard destination != nil, phase != .riding else { return }
        errorMessage = nil
        _ = await voice.requestPermissions() // without these we still speak; answers come from buttons
        await notifier.requestPermission()

        phase = .riding
        target = nil
        route = nil
        declined = []
        keepingFullTargetId = nil
        watchedFullIds = []
        announcedNoDock = false
        lastAnnouncedCount = nil
        rideStartedAt = Date()
        location.startRide()

        await refreshDocks()
        await evaluateDocks()
        startPolling()
    }

    func endRide() {
        pollTask?.cancel()
        pollTask = nil
        pendingAnswer?.resolve(.declined)
        voice.stopAll()
        location.stop()
        navigator.clear()
        phase = .planning
        target = nil
        route = nil
        activePrompt = nil
        location.startPreview()
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // Every 30 seconds, or every 10 while the target is down to its last spots.
                let interval = self.map { DockSelector(preferences: $0.preferences).refreshInterval(target: $0.target) }
                    ?? DockSelector.normalRefreshSeconds
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard let self, !Task.isCancelled, self.phase == .riding else { return }
                if Date().timeIntervalSince(self.rideStartedAt) > Self.maxRideSeconds {
                    await self.voice.say("This ride has been going for 3 hours, so I'm ending it to save your battery.")
                    self.endRide()
                    return
                }
                await self.refreshDocks()
                await self.evaluateDocks()
                await self.speakStatusIfDue()
            }
        }
    }

    private func arrive() {
        guard let target, phase == .riding else { return }
        phase = .arrived
        pollTask?.cancel()
        pendingAnswer?.resolve(.declined)
        location.stop()
        navigator.clear()
        let walk = destination.map { target.coordinate.distance(to: $0.coordinate) } ?? 0
        Task {
            await voice.say("You've arrived at \(SpokenText.stationName(target.name)). It has \(SpokenText.openDocks(target.openDocks)). Your destination is a \(SpokenText.walkTime(walk)).")
        }
    }

    // MARK: Dock data

    private func refreshDocks() async {
        do {
            let snapshot = try await repository.snapshot()
            docks = snapshot.docks
            lastFeedUpdate = snapshot.fetchedAt
            errorMessage = nil
            if let destination {
                let radius = max(preferences.maxWalkMeters * 1.5, 600)
                nearbyDocks = docks.filter { $0.coordinate.distance(to: destination.coordinate) <= radius }
            }
            if let current = target, let fresh = docks.first(where: { $0.id == current.id }) {
                target = fresh
            }
        } catch {
            errorMessage = "Can't reach Citi Bike right now. Retrying."
        }
    }

    private func evaluateDocks() async {
        guard phase == .riding, let destination, pendingAnswer == nil, !docks.isEmpty else { return }
        let selector = DockSelector(preferences: preferences)
        // Whatever happens below, re-list the full docks worth watching for the next check.
        defer {
            watchedFullIds = Set(selector.fullDocksCloser(than: target, docks: docks, destination: destination.coordinate).map(\.id))
        }
        let decision = selector.evaluate(
            currentTarget: target,
            docks: docks,
            destination: destination.coordinate,
            riderLocation: riderLocation.map { Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) },
            declined: declined,
            watched: watchedFullIds
        )

        switch decision {
        case .noChange:
            keepingFullTargetId = nil
            await announceCountChangeIfNeeded()

        case .noDockAvailable:
            guard !announcedNoDock else { return }
            announcedNoDock = true
            await voice.say("There are no open docks near \(destination.name) right now. I'll keep checking and tell you when one opens.")

        case .initial(let pick, let closerFull):
            await switchTarget(to: pick, announcement: Announcements.initialPick(pick, closerFull: closerFull))

        case .targetUnavailable(let old, let replacement):
            guard keepingFullTargetId != old.id else { return }
            let oldName = SpokenText.stationName(old.name)
            guard let replacement else {
                keepingFullTargetId = old.id
                await voice.say(Announcements.everythingFull(old: old))
                return
            }
            let prompt = ReroutePrompt(
                kind: .targetFull,
                replacement: replacement,
                spokenQuestion: Announcements.targetFull(old: old, replacement: replacement),
                title: "\(old.name) is \(Announcements.unavailableState(old))",
                detail: "Next closest: \(replacement.dock.name), \(SpokenText.spotsLeft(replacement.dock.openDocks)). Tap Keep to stay on course."
            )
            let outcome = await confirm(prompt)
            guard phase == .riding else { return } // ride ended while asking
            switch outcome {
            case .accepted, .noAnswer:
                await switchTarget(to: replacement,
                                   announcement: Announcements.rerouted(to: replacement, from: old, destination: destination.coordinate))
            case .declined:
                keepingFullTargetId = old.id
                await voice.say("Okay, still heading to \(oldName).")
            }

        case .betterDockAvailable(let current, let better, let wasFull):
            let newName = SpokenText.stationName(better.dock.name)
            let prompt = ReroutePrompt(
                kind: .betterDock,
                replacement: better,
                spokenQuestion: Announcements.closerDockOpened(better, current: current, wasFull: wasFull),
                title: wasFull ? "\(better.dock.name) opened up" : "Closer dock: \(better.dock.name)",
                detail: "\(SpokenText.spotsLeft(better.dock.openDocks)), \(SpokenText.distance(better.walkMeters)) from your destination. Switch?"
            )
            let outcome = await confirm(prompt)
            guard phase == .riding else { return } // ride ended while asking
            switch outcome {
            case .accepted:
                await switchTarget(to: better, announcement: "Switching to \(newName).")
            case .declined:
                declined.insert(better.dock.id)
                await voice.say("Okay, keeping \(SpokenText.stationName(current.dock.name)).")
            case .noAnswer:
                declined.insert(better.dock.id)
            }
        }
    }

    private func switchTarget(to pick: DockCandidate, announcement: String) async {
        target = pick.dock
        declined = []
        keepingFullTargetId = nil
        announcedNoDock = false
        lastAnnouncedCount = pick.dock.openDocks
        lastStatusAt = Date()

        await calculateRoute()
        var speech = announcement
        if preferences.speakDirections, let first = navigator.firstInstruction {
            speech += " \(first)."
        }
        await voice.say(speech)
    }

    private func announceCountChangeIfNeeded() async {
        guard let target else { return }
        let now = target.openDocks
        let previous = lastAnnouncedCount
        lastAnnouncedCount = now
        guard let previous,
              let sentence = Announcements.spotsChanged(target, from: previous, lowThreshold: preferences.lowDockThreshold) else { return }
        await voice.say(sentence)
    }

    private func speakStatusIfDue() async {
        let interval = preferences.statusIntervalSeconds
        guard interval > 0, phase == .riding, pendingAnswer == nil, let target,
              Date().timeIntervalSince(lastStatusAt) >= interval else { return }
        lastStatusAt = Date()
        var sentence = "\(SpokenText.stationName(target.name)) has \(SpokenText.openDocks(target.openDocks))."
        if let riderLocation {
            let meters = riderLocation.distance(from: CLLocation(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude))
            sentence += " It's \(SpokenText.distance(meters)) away."
        }
        await voice.say(sentence)
    }

    // MARK: Confirmation

    /// Ask by voice, show the question on screen, and (if the app is in the background)
    /// post a notification with buttons. The first answer from any of them wins.
    private func confirm(_ prompt: ReroutePrompt) async -> PromptOutcome {
        let resolver = OnceResolver<PromptOutcome>()
        pendingAnswer = resolver
        activePrompt = prompt
        if UIApplication.shared.applicationState != .active {
            notifier.post(prompt)
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let answer = await self.voice.ask(prompt.spokenQuestion, listenFor: self.preferences.listenSeconds)
            switch answer {
            case .yes:
                resolver.resolve(.accepted)
            case .no:
                resolver.resolve(.declined)
            case .noResponse, .unavailable:
                if !prompt.switchesByDefault {
                    // Leave the buttons up a little longer for a tap before giving up.
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                }
                resolver.resolve(.noAnswer)
            }
        }

        let outcome = await resolver.value()
        pendingAnswer = nil
        activePrompt = nil
        notifier.remove(prompt.id)
        return outcome
    }

    /// From the on-screen buttons or the notification actions.
    func answerPrompt(id: UUID, accepted: Bool) {
        guard activePrompt?.id == id, let pendingAnswer else { return }
        voice.cancelListening()
        pendingAnswer.resolve(accepted ? .accepted : .declined)
    }

    // MARK: Location and directions

    private func handleLocation(_ fix: CLLocation) {
        riderLocation = fix
        guard phase == .riding, let target else { return }

        let dockLocation = CLLocation(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude)
        if fix.distance(from: dockLocation) <= Self.arrivalMeters {
            arrive()
            return
        }

        switch navigator.update(location: fix) {
        case .instruction(let text)?:
            if preferences.speakDirections {
                Task { await voice.say(text) }
            }
        case .offRoute?:
            Task {
                await calculateRoute()
                if preferences.speakDirections, let first = navigator.firstInstruction {
                    await voice.say("Recalculating. \(first).")
                }
            }
        case nil:
            break
        }
    }

    private func calculateRoute() async {
        guard let target else { return }
        routeRequest += 1
        let request = routeRequest
        guard let origin = await location.currentLocation() else {
            errorMessage = "Waiting for your location."
            return
        }
        do {
            let dock = CLLocationCoordinate2D(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude)
            let newRoute = try await navigator.calculate(from: origin.coordinate, to: dock)
            // A newer request (for example after switching docks) owns the route now.
            guard request == routeRequest, self.target?.id == target.id else { return }
            navigator.start(newRoute)
            route = newRoute
        } catch {
            if request == routeRequest {
                errorMessage = "Couldn't get directions to \(target.name)."
            }
        }
    }

    private func appendLog(_ text: String) {
        log.insert(LogEntry(date: Date(), text: text), at: 0)
        if log.count > 50 { log.removeLast(log.count - 50) }
    }
}
