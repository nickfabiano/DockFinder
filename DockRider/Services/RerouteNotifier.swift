import UserNotifications

/// Lock-screen / Apple Watch fallback for reroute questions: a notification with
/// "Switch" and "Keep" buttons, posted when the app isn't on screen.
@MainActor
final class RerouteNotifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let categoryId = "DOCK_REROUTE"
    nonisolated static let acceptActionId = "ACCEPT"
    nonisolated static let declineActionId = "DECLINE"

    private let center = UNUserNotificationCenter.current()
    var onAnswer: ((UUID, Bool) -> Void)?

    func register() {
        center.delegate = self
        let accept = UNNotificationAction(identifier: Self.acceptActionId, title: "Switch docks", options: [])
        let decline = UNNotificationAction(identifier: Self.declineActionId, title: "Keep my dock", options: [])
        let category = UNNotificationCategory(identifier: Self.categoryId, actions: [accept, decline],
                                              intentIdentifiers: [], options: [])
        center.setNotificationCategories([category])
    }

    func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func post(_ prompt: ReroutePrompt) {
        let content = UNMutableNotificationContent()
        content.title = prompt.title
        content.body = prompt.detail
        content.categoryIdentifier = Self.categoryId
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: prompt.id.uuidString, content: content, trigger: nil)
        center.add(request)
    }

    func remove(_ id: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let id = UUID(uuidString: response.notification.request.identifier) else { return }
        let action = response.actionIdentifier
        let accepted: Bool
        switch action {
        case Self.acceptActionId: accepted = true
        case Self.declineActionId: accepted = false
        default: return // plain tap just opens the app, where the question is still on screen
        }
        await MainActor.run { self.onAnswer?(id, accepted) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // In the foreground the question is already on screen.
        []
    }
}

enum PreferencesStore {
    private static let key = "dockPreferences"

    static func load() -> DockPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let prefs = try? JSONDecoder().decode(DockPreferences.self, from: data) else {
            return .default
        }
        return prefs
    }

    static func save(_ prefs: DockPreferences) {
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// Home, Work, favorites and recent destinations, kept on this phone only.
enum SavedPlacesStore {
    private static let key = "savedPlaces"

    static func load() -> SavedPlaces {
        guard let data = UserDefaults.standard.data(forKey: key),
              let places = try? JSONDecoder().decode(SavedPlaces.self, from: data) else {
            return SavedPlaces()
        }
        return places
    }

    static func save(_ places: SavedPlaces) {
        if let data = try? JSONEncoder().encode(places) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
