import CoreLocation
import MapKit
import Observation
import UIKit

struct Destination: Hashable, Codable {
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

    /// Seconds to leave the buttons (on screen and on the lock screen) up after the spoken question ends
    /// without a yes or no, before the default applies. A rider who had the whole listening window is
    /// rerouted off a full dock right away; one who couldn't answer by voice (voice off, no mic) still
    /// gets time to tap Keep. A closer-dock offer, which only switches on yes, always waits for a tap.
    static func tapWindow(for kind: Kind, after answer: VoiceAnswer) -> TimeInterval {
        switch kind {
        case .targetFull:
            return answer == .unavailable ? 10 : 0
        case .betterDock:
            return 20
        }
    }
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
    /// True while the feed can't be reached, so the counts on screen are old.
    private(set) var isFeedStale = false
    private(set) var errorMessage: String?
    /// Shown on the ride screen when location is off or approximate, which rules out directions and arrival.
    private(set) var locationNotice: String?
    /// Shown on the ride screen when directions to the target didn't load.
    private(set) var routeError: String?
    private(set) var isMuted = false
    /// True at the target dock while the rider can still say it won't take the bike: until they walk off,
    /// tap Done, or `arrivedWatchSeconds` pass.
    private(set) var canReportBroken = false
    private(set) var preferences: DockPreferences
    /// Home, Work, favorites and recent destinations.
    private(set) var places: SavedPlaces

    @ObservationIgnored let location = LocationService()
    @ObservationIgnored let notifier = RerouteNotifier()
    @ObservationIgnored private let repository = DockRepository()
    @ObservationIgnored private let navigator = RouteNavigator()
    @ObservationIgnored private let voice = VoiceAssistant()
    @ObservationIgnored private let liveActivity = RideLiveActivity()
    /// Observed so the planning screen updates when live dock status arrives. These are the feed's docks
    /// with the spots of docks the rider found broken taken off.
    private var docks: [Dock] = []
    /// The docks exactly as the feed last gave them.
    @ObservationIgnored private var feedDocks: [Dock] = []
    @ObservationIgnored private var brokenDocks = BrokenDocks()
    /// Ends the time at the dock if the rider never walks off or taps Done.
    @ObservationIgnored private var arrivedWatch: Task<Void, Never>?
    /// The target whose backup dock was named as the rider pulled up, so it's said once.
    @ObservationIgnored private var backupNamedFor: String?
    /// Feed checks still running. A count, since a retry can overlap a check for a new destination.
    private var docksLoading = 0
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// Dock decisions run apart from the poll loop, so a question waiting on the rider never delays a feed check.
    @ObservationIgnored private var evaluationTask: Task<Void, Never>?
    @ObservationIgnored private var evaluationRun = 0
    @ObservationIgnored private var pendingAnswer: OnceResolver<PromptOutcome>?
    @ObservationIgnored private var declined: Set<String> = []
    /// A full dock the rider is still heading to; don't ask again every poll, but say when something opens.
    @ObservationIgnored private var keptTarget: KeptTarget?
    /// Full docks closer to the destination than the target, as of the last check.
    @ObservationIgnored private var watchedFullIds: Set<String> = []
    @ObservationIgnored private var announcedNoDock = false
    @ObservationIgnored private var feedFreshness = FeedFreshness()
    @ObservationIgnored private var lastStatusAt = Date.distantPast
    @ObservationIgnored private var lastAnnouncedCount: Int?
    /// Bumped on every route request so a slow, outdated request can't overwrite a newer one.
    @ObservationIgnored private var routeRequest = 0
    @ObservationIgnored private var routesInFlight = 0
    @ObservationIgnored private var lastRouteAttempt = Date.distantPast
    @ObservationIgnored private var rideStartedAt = Date.distantPast
    @ObservationIgnored private var arrival = ArrivalTracker()
    /// The location problem already spoken this ride, so it's said once, not on every change.
    @ObservationIgnored private var spokenLocationAccess: LocationAccess?

    /// How often to retry directions that didn't load.
    static let routeRetrySeconds: TimeInterval = 15
    /// A forgotten ride ends itself so GPS doesn't run all day in the background.
    static let maxRideSeconds: TimeInterval = 3 * 60 * 60
    /// How close to a target down to its last spots the rider is when the backup dock is named.
    static let backupHeadsUpMeters: Double = 150
    /// At the dock, walking this far off, or this much time passing, means the bike is docked:
    /// Dock broken goes away and GPS stops.
    static let leftDockMeters: Double = 60
    static let arrivedWatchSeconds: TimeInterval = 10 * 60

    private enum PromptOutcome {
        case accepted
        case declined
        case noAnswer
        /// The question stopped mattering before it was answered.
        case superseded
    }

    private enum RouteOutcome {
        /// The navigator has a route to the current target.
        case ready
        case failed
        /// Not tried or not used: no target, no precise location (the rider was told), or a newer request took over.
        case skipped
    }

    init() {
        preferences = PreferencesStore.load()
        places = SavedPlacesStore.load()
        voice.onSpoken = { [weak self] text in self?.appendLog(text) }
        location.onUpdate = { [weak self] fix in self?.handleLocation(fix) }
        location.onAuthorizationChange = { [weak self] _ in self?.locationAccessChanged() }
        notifier.onAnswer = { [weak self] id, accepted in self?.answerPrompt(id: id, accepted: accepted) }
    }

    // MARK: Planning

    func prepare() {
        location.requestPermission()
        location.startPreview()
    }

    func setDestination(_ destination: Destination) async {
        self.destination = destination
        places.noteVisited(destination)
        SavedPlacesStore.save(places)
        await refreshDocks()
    }

    func savePlace(_ place: Destination, as slot: SavedPlaces.Slot) {
        places.save(place, as: slot)
        SavedPlacesStore.save(places)
    }

    func removePlace(_ place: Destination) {
        places.remove(place)
        SavedPlacesStore.save(places)
    }

    func clearRecentPlaces() {
        places.clearRecents()
        SavedPlacesStore.save(places)
    }

    /// Checks the feed again from the planning screen, after a check failed. (During a ride the poll retries.)
    func retryDocks() async {
        await refreshDocks()
    }

    /// Checks the feed for Find a bike, which can open before a destination has loaded any docks.
    func refreshBikes() async {
        await refreshDocks()
    }

    /// Docks with a bike to rent near the rider, nearest first, or nil until there's a location fix.
    func docksWithBikes(_ kind: BikeFinder.Kind) -> [BikeFinder.Pick]? {
        guard let riderLocation else { return nil }
        let rider = Coordinate(latitude: riderLocation.coordinate.latitude, longitude: riderLocation.coordinate.longitude)
        return BikeFinder.nearest(docks: docks, to: rider, kind: kind)
    }

    /// True while live dock status is being fetched.
    var isLoadingDocks: Bool { docksLoading > 0 }

    /// What the planning screen says about the docks near the destination, or nil when the list says it all.
    var planDockStatus: PlanDockStatus? {
        PlanDockStatus.current(hasCandidates: !candidates.isEmpty,
                               hasFeed: lastFeedUpdate != nil,
                               isLoading: isLoadingDocks,
                               lastCheckFailed: errorMessage != nil)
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
        // Stops any speech or listening at once; an open question falls back to the buttons.
        voice.isMuted = muted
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
        if let destination {
            liveActivity.start(destination: destination.name, state: activityState)
        }
        declined = []
        keptTarget = nil
        watchedFullIds = []
        announcedNoDock = false
        feedFreshness = FeedFreshness()
        isFeedStale = false
        lastAnnouncedCount = nil
        rideStartedAt = Date()
        arrival = ArrivalTracker()
        brokenDocks = BrokenDocks()
        backupNamedFor = nil
        canReportBroken = false
        arrivedWatch?.cancel()
        arrivedWatch = nil
        routeError = nil
        spokenLocationAccess = nil
        location.startRide()
        if location.access == .approximate {
            // Ask for Precise Location for this ride; the answer comes back through onAuthorizationChange.
            locationNotice = Self.locationNotice(for: .approximate)
            location.requestPrecise()
        } else {
            locationAccessChanged()
        }

        await refreshDocks()
        guard phase == .riding else { return } // ended while the feed loaded
        noteFeedFreshness()
        startEvaluation()
        startPolling()
    }

    func endRide() {
        pollTask?.cancel()
        pollTask = nil
        evaluationTask?.cancel()
        evaluationTask = nil
        arrivedWatch?.cancel()
        arrivedWatch = nil
        canReportBroken = false
        brokenDocks = BrokenDocks()
        liveActivity.end()
        pendingAnswer?.resolve(.declined)
        voice.stopAll()
        location.stop()
        navigator.clear()
        phase = .planning
        target = nil
        route = nil
        routeError = nil
        activePrompt = nil
        location.startPreview()
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            var lastCheck = Date() // startRide just checked
            while !Task.isCancelled {
                // Every 30 seconds, or every 10 while the target is down to its last spots,
                // counted from the start of the last check so a slow download doesn't stretch the gap.
                let interval = self.map { DockSelector(preferences: $0.preferences).refreshInterval(target: $0.target) }
                    ?? DockSelector.normalRefreshSeconds
                let wait = max(1, interval - Date().timeIntervalSince(lastCheck))
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !Task.isCancelled, self.phase == .riding else { return }
                if Date().timeIntervalSince(self.rideStartedAt) > Self.maxRideSeconds {
                    self.endRide()
                    self.voice.say("This ride has been going for 3 hours, so I've ended it to save your battery.")
                    return
                }
                lastCheck = Date()
                await self.refreshDocks()
                self.noteFeedFreshness()
                // Questions and speech run on their own, so this loop never waits on the rider or the voice.
                self.dropOutdatedPrompt()
                self.startEvaluation()
            }
        }
    }

    /// Runs `evaluateDocks` (then a status update, if due) unless the last run is still going,
    /// for example waiting on an answer.
    private func startEvaluation() {
        guard evaluationTask == nil else { return }
        evaluationRun += 1
        let run = evaluationRun
        evaluationTask = Task { @MainActor [weak self] in
            await self?.evaluateDocks()
            // endRide or arrive may have dropped this run, and a new ride may have started its own.
            guard let self, self.evaluationRun == run else { return }
            self.evaluationTask = nil
            self.speakStatusIfDue()
        }
    }

    /// A "closer dock" question stops mattering once the target itself fills up. End it, so the
    /// full-dock reroute isn't held up behind it. Not when the rider is keeping a full target: then
    /// a closer dock opening is exactly what the question is about.
    private func dropOutdatedPrompt() {
        guard activePrompt?.kind == .betterDock, let target, !docks.isEmpty, keptTarget?.dockId != target.id,
              docks.first(where: { $0.id == target.id })?.acceptsReturns != true else { return }
        voice.cancelQuestion()
        pendingAnswer?.resolve(.superseded)
    }

    /// Ends the ride at the target, or at `dock` when the rider docked somewhere else instead.
    private func arrive(at dock: Dock? = nil) {
        guard let target, phase == .riding else { return }
        let docked = dock ?? target
        phase = .arrived
        self.target = docked
        pollTask?.cancel()
        evaluationTask?.cancel()
        evaluationTask = nil
        pendingAnswer?.resolve(.declined)
        voice.cancelQuestion() // no more questions this ride, and the mic stays off
        navigator.clear()
        if dock == nil {
            // GPS stays on while the rider is at the dock, to notice them walking off. Until then they can say it's broken.
            canReportBroken = true
            watchArrival()
            syncLiveActivity()
        } else {
            location.stop()
            liveActivity.end()
        }
        let walk = destination.map { docked.coordinate.distance(to: $0.coordinate) } ?? 0
        // An old count isn't worth quoting when the feed can't be reached.
        let spots = isFeedStale ? "" : " It has \(SpokenText.openDocks(docked.openDocks))."
        let sentence = dock == nil
            ? "You've arrived at \(SpokenText.stationName(docked.name)).\(spots) Your destination is a \(SpokenText.walkTime(walk))."
            : Announcements.dockedElsewhere(docked, walkMeters: walk)
        voice.say(sentence)
    }

    private func watchArrival() {
        arrivedWatch?.cancel()
        arrivedWatch = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.arrivedWatchSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finishArrival()
        }
    }

    /// The bike is docked: no more Dock broken, and GPS goes off.
    private func finishArrival() {
        guard phase == .arrived, canReportBroken else { return }
        canReportBroken = false
        arrivedWatch?.cancel()
        arrivedWatch = nil
        location.stop()
        liveActivity.end()
    }

    /// The rider is at the target and it won't take the bike. Its spots stop counting for the rest of the ride,
    /// and the ride goes on to the next closest open dock.
    func reportBrokenDock() async {
        guard phase == .arrived, canReportBroken, let broken = target, let destination else { return }
        arrivedWatch?.cancel()
        arrivedWatch = nil
        canReportBroken = false
        brokenDocks.report(broken)
        docks = brokenDocks.apply(to: feedDocks)
        phase = .riding
        target = nil
        route = nil
        routeError = nil
        declined = []
        keptTarget = nil
        watchedFullIds = []
        announcedNoDock = false
        // A fresh tracker, so walking the bike over to the next dock isn't mistaken for having docked here.
        arrival = ArrivalTracker()
        location.startRide()
        syncLiveActivity()

        await refreshDocks()
        guard phase == .riding else { return } // ended while the feed loaded
        noteFeedFreshness()
        if let next = DockSelector(preferences: preferences)
            .rankedCandidates(docks: docks, destination: destination.coordinate, excluding: [broken.id]).first {
            await switchTarget(to: next, announcement: Announcements.dockBroken(next: next))
        } else {
            announcedNoDock = true
            voice.say(Announcements.dockBrokenNothingOpen(near: destination.name))
        }
        guard phase == .riding else { return }
        startEvaluation()
        startPolling()
    }

    // MARK: Dock data

    private func refreshDocks() async {
        docksLoading += 1
        defer { docksLoading -= 1 }
        do {
            let snapshot = try await repository.snapshot()
            feedDocks = snapshot.docks
            docks = brokenDocks.apply(to: snapshot.docks)
            lastFeedUpdate = snapshot.fetchedAt
            errorMessage = nil
            if let destination {
                let radius = max(preferences.maxWalkMeters * 1.5, 600)
                nearbyDocks = docks.filter { $0.coordinate.distance(to: destination.coordinate) <= radius }
            }
            if let current = target, let fresh = docks.first(where: { $0.id == current.id }) {
                target = fresh
            }
            syncLiveActivity()
        } catch {
            // Ending the ride cancels a check mid-download; that isn't Citi Bike being down.
            guard !Task.isCancelled else { return }
            // Only the ride screen shows this text, and there the poll does retry.
            errorMessage = "Can't reach Citi Bike right now. Retrying."
        }
    }

    /// Once the feed has been out of reach for a while, tells the rider once (spoken, or only logged with
    /// voice off) and marks the counts on screen as old. Says so again when updates are back.
    private func noteFeedFreshness() {
        guard phase == .riding, let change = feedFreshness.update(lastUpdate: lastFeedUpdate) else { return }
        isFeedStale = feedFreshness.isStale
        syncLiveActivity()
        switch change {
        case .wentStale:
            voice.say(Announcements.feedUnreachable(target: target, hasOldCounts: !docks.isEmpty))
        case .cameBack:
            voice.say(Announcements.feedBack)
        }
    }

    private func evaluateDocks() async {
        guard phase == .riding, let destination, pendingAnswer == nil, !docks.isEmpty else { return }
        let selector = DockSelector(preferences: preferences)
        // The poll keeps replacing `docks` while a question waits on the rider, so decide from one snapshot,
        // and list the docks to watch from it too: one that was full when asked and opens meanwhile stays watched.
        let checked = docks
        var relistWatched = true
        defer {
            if relistWatched {
                watchedFullIds = Set(selector.fullDocksCloser(than: target, docks: checked, destination: destination.coordinate).map(\.id))
            }
        }
        // The kept dock has room again. Say so (the rider was told it's full), and if it fills up again that's news.
        if let kept = keptTarget, let reopened = checked.first(where: { $0.id == kept.dockId }), reopened.acceptsReturns {
            keptTarget = nil
            if reopened.id == target?.id {
                lastAnnouncedCount = reopened.openDocks
                voice.say(Announcements.keptDockOpened(reopened))
            }
        }
        let decision = selector.evaluate(
            currentTarget: target,
            docks: checked,
            destination: destination.coordinate,
            riderLocation: riderLocation.map { Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) },
            declined: declined,
            watched: watchedFullIds,
            kept: keptTarget
        )

        switch decision {
        case .noChange:
            announceCountChangeIfNeeded()

        case .keepingFullTarget:
            break // already told; the selector speaks up when something opens

        case .noDockAvailable:
            guard !announcedNoDock else { return }
            announcedNoDock = true
            voice.say("There are no open docks near \(destination.name) right now. I'll keep checking and tell you when one opens.")

        case .initial(let pick, let closerFull):
            await switchTarget(to: pick, announcement: Announcements.initialPick(pick, closerFull: closerFull))

        case .targetUnavailable(let old, let replacement):
            let oldName = SpokenText.stationName(old.name)
            // A dock that dropped out of the feed has no count to go by (and can't be watched), so don't call it full.
            let reporting = checked.contains { $0.id == old.id }
            // Kept because nothing else was open: the rider already heard it's full, and now a dock opened.
            let alreadyTold = keptTarget?.dockId == old.id
            guard let replacement else {
                keptTarget = KeptTarget(dockId: old.id, riderSaidNo: false)
                voice.say(Announcements.everythingFull(old: old, reporting: reporting))
                return
            }
            let prompt = ReroutePrompt(
                kind: .targetFull,
                replacement: replacement,
                spokenQuestion: alreadyTold
                    ? Announcements.dockOpened(replacement, whileFull: old, reporting: reporting)
                    : Announcements.targetFull(old: old, replacement: replacement, reporting: reporting),
                title: reporting ? "\(old.name) is \(Announcements.unavailableState(old))" : "\(old.name) isn't reporting",
                detail: "Next closest: \(replacement.dock.name), \(SpokenText.spotsLeft(replacement.dock.openDocks)). Tap Keep to stay on course."
            )
            let outcome = await confirm(prompt)
            guard phase == .riding, !Task.isCancelled else { return } // ride ended while asking
            switch outcome {
            case .accepted, .noAnswer:
                await switchTarget(to: replacement,
                                   announcement: Announcements.rerouted(to: replacement, from: old, destination: destination.coordinate,
                                                                        reporting: reporting))
            case .declined:
                // Keep quiet about this dock from now on, but still offer a closer one if it opens up.
                keptTarget = KeptTarget(dockId: old.id, riderSaidNo: true)
                declined.insert(replacement.dock.id)
                voice.say("Okay, still heading to \(oldName).")
            case .superseded:
                break // only closer-dock offers are dropped this way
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
            guard phase == .riding, !Task.isCancelled else { return } // ride ended while asking
            switch outcome {
            case .accepted:
                await switchTarget(to: better, announcement: "Switching to \(newName).")
            case .declined:
                declined.insert(better.dock.id)
                voice.say("Okay, keeping \(SpokenText.stationName(current.dock.name)).")
            case .noAnswer:
                declined.insert(better.dock.id)
            case .superseded:
                // The target filled while asking: deal with that now rather than at the next check,
                // which also re-lists the docks to watch from the fresh snapshot.
                relistWatched = false
                await evaluateDocks()
            }
        }
    }

    private func switchTarget(to pick: DockCandidate, announcement: String) async {
        target = pick.dock
        // Drop the old route now so nothing keeps steering toward the old dock if the new one doesn't load.
        navigator.clear()
        route = nil
        routeError = nil
        declined = []
        keptTarget = nil
        announcedNoDock = false
        lastAnnouncedCount = pick.dock.openDocks
        lastStatusAt = Date()

        syncLiveActivity()
        let outcome = await calculateRoute()
        guard phase == .riding else { return } // ended or arrived while directions loaded
        syncLiveActivity()
        var speech = announcement
        if preferences.speakDirections, outcome == .failed {
            let dockLocation = CLLocation(latitude: pick.dock.coordinate.latitude, longitude: pick.dock.coordinate.longitude)
            speech += " " + Announcements.noDirections(dockMeters: riderLocation.map { $0.distance(from: dockLocation) })
        }
        voice.say(speech)
        if preferences.speakDirections, outcome == .ready, let first = navigator.firstInstruction {
            sayFirstTurn("\(first).")
        }
    }

    /// The new route's first turn, said after the dock announcement as its own line. A turn call cutting
    /// the announcement short means the rider is already at a turn, so the line is dropped rather than said late.
    private func sayFirstTurn(_ text: String) {
        let route = navigator.route
        voice.say(text) { [weak self] in
            guard let self else { return false }
            return self.phase == .riding && self.navigator.route === route && !self.navigator.hasAnnouncedTurn
        }
    }

    private func announceCountChangeIfNeeded() {
        guard let target else { return }
        let now = target.openDocks
        let previous = lastAnnouncedCount
        lastAnnouncedCount = now
        guard let previous,
              let sentence = Announcements.spotsChanged(target, from: previous, lowThreshold: preferences.lowDockThreshold) else { return }
        voice.say(sentence)
    }

    private func speakStatusIfDue() {
        let interval = preferences.statusIntervalSeconds
        // Not from old counts: the rider was told the feed is out of reach, and hears again once it's back.
        guard interval > 0, phase == .riding, pendingAnswer == nil, !isFeedStale, let target,
              Date().timeIntervalSince(lastStatusAt) >= interval else { return }
        lastStatusAt = Date()
        var sentence = "\(SpokenText.stationName(target.name)) has \(SpokenText.openDocks(target.openDocks))."
        if let riderLocation {
            let meters = riderLocation.distance(from: CLLocation(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude))
            sentence += " It's \(SpokenText.distance(meters)) away."
        }
        voice.say(sentence)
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
            // Already answered or the ride ended: don't ask at all. Nothing else runs between this check and
            // the question going into the voice queue, so a later End ride or tap drops it from there.
            guard let self, self.pendingAnswer === resolver, !resolver.isResolved, self.phase == .riding else { return }
            let answer = await self.voice.ask(prompt.spokenQuestion, listenFor: self.preferences.listenSeconds)
            switch answer {
            case .yes:
                resolver.resolve(.accepted)
            case .no:
                resolver.resolve(.declined)
            case .noResponse, .unavailable:
                let wait = ReroutePrompt.tapWindow(for: prompt.kind, after: answer)
                if wait > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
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
        // Stop asking now: no rest of the question, and no listening.
        voice.cancelQuestion()
        pendingAnswer.resolve(accepted ? .accepted : .declined)
    }

    // MARK: Location and directions

    private func handleLocation(_ fix: CLLocation) {
        riderLocation = fix
        if phase == .arrived, canReportBroken, let target {
            if fix.distance(from: CLLocation(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude)) > Self.leftDockMeters {
                finishArrival()
            }
            return
        }
        guard phase == .riding, let target else { return }

        let sample = ArrivalTracker.Fix(coordinate: Coordinate(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude),
                                        speed: fix.speed, time: fix.timestamp)
        // The rider can't have docked at a dock they said won't take the bike.
        let stations = brokenDocks.reported.isEmpty ? docks : docks.filter { !brokenDocks.reported.contains($0.id) }
        switch arrival.update(sample, target: target, stations: stations) {
        case .arrived:
            arrive()
            return
        case .dockedElsewhere(let dock):
            arrive(at: dock)
            return
        case .stillRiding:
            break
        }
        nameBackupIfNeeded(rider: fix, target: target)

        switch navigator.update(location: fix) {
        case .instruction(let text)?:
            if preferences.speakDirections {
                sayDirection(text)
            }
        case .offRoute?:
            // Off the line after stopping at a station means walking away from a docked bike, not a wrong turn.
            guard !arrival.mayHaveDocked else { break }
            Task {
                let outcome = await calculateRoute()
                // If it didn't load, the next off-route check tries again.
                guard outcome == .ready, preferences.speakDirections, let first = navigator.firstInstruction else { return }
                sayDirection("Recalculating. \(first).")
            }
        case nil:
            break
        }
        // A turn just called moves the Lock Screen on to the next one.
        syncLiveActivity()

        // Directions didn't load (weak signal, or no fix yet), so try again every so often.
        if route == nil, pendingAnswer == nil, routesInFlight == 0,
           Date().timeIntervalSince(lastRouteAttempt) >= Self.routeRetrySeconds {
            lastRouteAttempt = Date()
            Task {
                let outcome = await calculateRoute()
                guard outcome == .ready, preferences.speakDirections, let first = navigator.firstInstruction else { return }
                sayDirection("Directions are ready. \(first).")
            }
        }
    }

    /// As the rider pulls up to a target down to its last spots, names the next closest dock in case it won't take the bike.
    private func nameBackupIfNeeded(rider fix: CLLocation, target: Dock) {
        guard backupNamedFor != target.id, !isFeedStale, target.acceptsReturns,
              target.openDocks <= preferences.lowDockThreshold, let destination,
              fix.distance(from: CLLocation(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude))
                  <= Self.backupHeadsUpMeters else { return }
        backupNamedFor = target.id
        guard let backup = DockSelector(preferences: preferences)
            .rankedCandidates(docks: docks, destination: destination.coordinate, excluding: [target.id]).first else { return }
        voice.say(Announcements.backupDock(target: target, backup: backup.dock))
    }

    /// Speaks a turn instruction now, ahead of other speech, or not at all if it can't be said
    /// promptly or its route has been replaced by then.
    private func sayDirection(_ text: String) {
        let route = navigator.route
        voice.sayDirection(text) { [weak self] in
            guard let self else { return false }
            return self.phase == .riding && self.navigator.route === route
        }
    }

    @discardableResult
    private func calculateRoute() async -> RouteOutcome {
        guard let target else { return .skipped }
        routeRequest += 1
        let request = routeRequest
        lastRouteAttempt = Date()
        // Without precise location there's nothing to route from; locationNotice says why.
        guard location.access != .denied, location.access != .approximate else { return .skipped }
        routesInFlight += 1
        defer { routesInFlight -= 1 }
        guard let origin = await location.currentLocation() else {
            guard request == routeRequest else { return .skipped }
            // An off-route recalculation that fails keeps the route it had, which still works; no error for that.
            if navigator.route == nil { routeError = "Waiting for GPS to get directions." }
            return .failed
        }
        do {
            let dock = CLLocationCoordinate2D(latitude: target.coordinate.latitude, longitude: target.coordinate.longitude)
            let newRoute = try await navigator.calculate(from: origin.coordinate, to: dock)
            // A newer request (for example after switching docks) owns the route now, or the ride is over.
            guard request == routeRequest, phase == .riding, self.target?.id == target.id else { return .skipped }
            navigator.start(newRoute)
            route = newRoute
            routeError = nil
            syncLiveActivity()
            return .ready
        } catch {
            guard request == routeRequest else { return .skipped }
            if navigator.route == nil { routeError = "Couldn't get directions to \(target.name). Retrying." }
            return .failed
        }
    }

    /// Directions and arrival need precise location. Says so on screen, and out loud once per ride.
    private func locationAccessChanged() {
        let access = location.access
        locationNotice = Self.locationNotice(for: access)
        guard phase == .riding else { return }
        switch access {
        case .denied, .approximate:
            guard spokenLocationAccess != access else { return }
            spokenLocationAccess = access
            let what = access == .denied ? "Location is off" : "Precise Location is off"
            voice.say("\(what) for Dock Finder, so I can't give directions or tell when you've arrived. "
                      + "Tap End ride once you've docked. I'll still keep you posted on docks.")
        case .precise:
            // Get directions with the next fix rather than waiting out the retry pause.
            spokenLocationAccess = nil
            lastRouteAttempt = .distantPast
        case .notDetermined:
            break
        }
    }

    private static func locationNotice(for access: LocationAccess) -> String? {
        switch access {
        case .denied:
            return "Location is off for Dock Finder, so there are no directions and rides don't end on their own. Dock updates still work."
        case .approximate:
            return "Precise Location is off for Dock Finder, so there are no directions and rides don't end on their own. Dock updates still work."
        case .precise, .notDetermined:
            return nil
        }
    }

    // MARK: Lock Screen

    private var activityState: RideActivityAttributes.ContentState {
        RideActivityAttributes.ContentState(phase: phase, target: target, nextTurn: navigator.nextTurn, countIsOld: isFeedStale)
    }

    /// Brings the Lock Screen and Dynamic Island up to date. Cheap when nothing changed.
    private func syncLiveActivity() {
        guard phase != .planning else { return }
        liveActivity.update(activityState)
    }

    private func appendLog(_ text: String) {
        log.insert(LogEntry(date: Date(), text: text), at: 0)
        if log.count > 50 { log.removeLast(log.count - 50) }
    }
}
