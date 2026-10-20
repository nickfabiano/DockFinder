# Dock Rider

An iPhone app that rides with you to the open Citi Bike dock closest to where you're going,
keeps watching live dock status, and talks you through changes so you don't have to look at the screen.

## What it does

- **Picks the dock.** Search for a destination; the app pulls Citi Bike's live dock status and picks the
  open dock closest to it. If the closest docks are full, it says so and names the next closest one:
  "W 21 Street and 6 Avenue, the closest dock to your destination, is full. The next closest dock is …,
  400 feet from your destination, with 5 spots left. Heading there. I'll let you know if W 21 Street and 6 Avenue opens up."
- **Bike directions to it.** Apple Maps cycling directions, drawn on the map and spoken turn by turn.
  Recalculates if you leave the route.
- **Watches docks every 30 seconds** while you ride, and **every 10 seconds** once your dock is down to its last 1–2 spots.
  - **Your dock fills up:** "… is now full. The next closest dock is …, 400 feet from your destination, with 5 spots left.
    I'll reroute you there unless you say no." It switches unless you say **no**.
  - **A full dock closer to your destination opens up** (someone took a bike): "… just opened up, with 1 spot left.
    It's 300 feet closer to your destination. Want to switch? Say yes or no." It only switches if you say **yes**.
    Full docks closer than yours are always watched, including the one you were just rerouted away from.
  - Once you're within ~500 ft of your dock it stops offering "closer" switches, but still reroutes if the dock fills.
- **Spoken status:** a short update every few minutes ("… has 6 open spots. It's 0.4 miles away."), a heads-up when
  your dock drops to its last couple of spots, and an arrival message with the walk to your destination.
- **Works with your music.** Music keeps playing. When the app talks or listens, it lowers the music for a moment
  and then brings it back. It keeps running with the screen locked or with Spotify/Music in front.
- **Three ways to answer** a reroute question: say "yes"/"no", tap the on-screen buttons, or use the
  **Switch docks / Keep my dock** buttons on the lock-screen notification (these also show on an Apple Watch).

Settings (gear icon): max walk from dock, minimum open docks, how much closer a dock must be to offer a switch,
how long to listen for an answer, status update frequency, and whether to speak turn-by-turn directions.

## Run it on your iPhone

You need a Mac with Xcode 26 (from the App Store) and an iPhone on iOS 17 or newer. Xcode 16 also builds it,
but then directions fall back to walking routes because bike directions need the iOS 26 SDK.

1. Install XcodeGen once: `brew install xcodegen`
2. In this folder run `xcodegen generate`, then open `DockRider.xcodeproj`.
3. Select the **DockRider** target → **Signing & Capabilities** → pick your Team. A free Apple ID works for
   running on your own phone (the app expires after 7 days and needs re-running from Xcode); a paid
   Apple Developer account ($99/yr) is needed for TestFlight or the App Store.
   If Xcode says the bundle ID is taken, change `com.nickfabiano.dockfinder` in `project.yml` to something unique.
4. On the iPhone, turn on Settings → Privacy & Security → Developer Mode (it restarts the phone).
5. Plug in your iPhone, pick it as the run destination, and press Run. On the phone, approve the developer
   in Settings → General → VPN & Device Management the first time.
6. When asked, allow Location (While Using), Microphone, Speech Recognition and Notifications.

Every push and pull request is also built and tested on GitHub's Macs (`.github/workflows/build.yml`).
Run the unit tests locally with ⌘U (dock choice and rerouting rules, feed parsing, spoken text, yes/no parsing).

## How it's built

| File | Role |
|---|---|
| `DockRider/Core/GBFS.swift` | Citi Bike GBFS feed models (handles Citi Bike's 0/1 booleans) |
| `DockRider/Core/DockSelector.swift` | Pure rules for picking a dock, watching full ones, and deciding when to reroute |
| `DockRider/Core/Announcements.swift` | Everything the app says about docks |
| `DockRider/Core/SpokenText.swift` | "W 21 St & 6 Ave" → "West 21 Street and 6 Avenue", distances, yes/no parsing |
| `DockRider/Services/GBFSClient.swift` | Fetches station info (cached hourly) and status (every poll) |
| `DockRider/Services/RouteNavigator.swift` | Cycling directions, turn announcements, off-route detection |
| `DockRider/Services/VoiceAssistant.swift` | Speech over music (ducking), listening for yes/no |
| `DockRider/Services/RerouteNotifier.swift` | Lock-screen notification with Switch/Keep buttons |
| `DockRider/RideSession.swift` | Runs the ride: polling, decisions, prompts, arrival |
| `DockRider/Views/` | Plan screen, ride screen, settings |

Dock data comes from Citi Bike's public GBFS feed
(`https://gbfs.lyft.com/gbfs/2.3/bkn/en/station_status.json`), no API key needed.

## Things to know

- **Not yet run on a device.** It builds and its unit tests pass on GitHub's Macs (iOS simulator), but the
  audio behavior (ducking, mic while backgrounded) and GPS directions need a real-device test.
- **Listening from the lock screen.** iOS sometimes refuses to start the microphone while an app is in the
  background. If that happens, the question is still spoken, the notification buttons still work, and the
  default applies (full dock → reroute; closer dock → stay).
- **AirPods.** While the app listens for "yes"/"no" it uses the AirPods mic, which briefly lowers music quality
  for those few seconds. Without headphones it uses the phone speaker and mic.
- **Battery.** Continuous GPS plus a feed check every 10–30 seconds uses roughly what a navigation app does.
- **Mobile data.** Citi Bike publishes every dock in the city as one 1 MB file that changes about once a
  minute. The app only downloads it when it has changed, so a ride uses about 1 MB a minute
  (roughly 20 MB for a 20-minute ride).
- Android or a cross-platform version (e.g. React Native) is possible; the dock rules in `Core/` are the part
  that would carry over.
