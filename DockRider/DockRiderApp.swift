import SwiftUI
import UIKit

@main
struct DockRiderApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appDelegate.session)
        }
    }
}

/// Owns the ride session so notification actions can answer reroute questions
/// even when they arrive before any view is on screen.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let session = RideSession()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        session.notifier.register()
        return true
    }
}

struct ContentView: View {
    @Environment(RideSession.self) private var session

    var body: some View {
        switch session.phase {
        case .planning:
            PlanView()
        case .riding, .arrived:
            RideView()
        }
    }
}
