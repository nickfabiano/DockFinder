# Dock Finder

An iPhone app that rides with you to the open Citi Bike dock closest to where you're going,
keeps watching live dock status, and talks you through changes so you don't have to look at the screen.

The app was first called Dock Rider, and the Xcode project, targets and folders keep that name (`DockRider`).

## What it does

- **Find a bike.** The button at the start of the bar under the map lists the nearest docks with a bike to rent,
  with classic and e-bike counts and an e-bike-only filter. Tap one for walking directions in Apple Maps.
- **Picks the dock.** Search for a destination; the app pulls Citi Bike's live dock status and picks the
  open dock closest to it. If the closest docks are full, it says so and names the next closest one:
  "W 21 Street and 6 Avenue, the closest dock to your destination, is full. The next closest dock is …,
  400 feet from your destination, with 5 spots left. Heading there. I'll let you know if W 21 Street and 6 Avenue opens up."
- **Bike directions to it.** Apple Maps cycling directions, drawn on the map and spoken turn by turn.
  Recalculates if you leave the route.
- **Watches docks every 30 seconds** while you ride, and **every 10 seconds** once your dock is down to its last 1–2 spots.
  - **Your dock fills up:** "… is now full. The next closest dock is …, 400 feet from your destination, with 5 spots left.
    I'll reroute you there unless you say no." It switches unless you say **no**. If you say no, it still tells you
    when a dock closer than yours opens up; if nothing else was open, it asks again as soon as something opens.
  - **A full dock closer to your destination opens up** (someone took a bike): "… just opened up, with 1 spot left.
    It's 300 feet closer to your destination. Want to switch? Say yes or no." It only switches if you say **yes**.
    Full docks closer than yours are always watched, including the one you were just rerouted away from,
    even when they're past your max walk.
  - Once you're within ~500 ft of your dock it stops offering "closer" switches, but still reroutes if the dock fills.
  - **Can't reach Citi Bike** for a couple of minutes: it says so once, marks the counts on screen as old and stops
    quoting them, then says "Dock updates are back." when they are.
- **A dock that won't take your bike.** Pulling up to a dock down to its last 1–2 spots, it names a backup:
  "… has only 1 spot. If it won't take your bike, tap Dock broken and I'll send you to …, 300 feet from there."
  At the dock, the ride stays open until you walk off (about 200 ft) or tap Done, with a **Dock broken** button.
  Tapping it sends you to the next closest open dock. For the rest of the ride the spots that dock showed don't
  count, until Citi Bike flags a broken dock there or it shows no open spots; a spot that opens up later does count.
- **On the Lock Screen and in the Dynamic Island** (a Live Activity): your dock, its open spots and the next turn,
  without unlocking. It goes away when the ride ends. Turn it off under Settings > Dock Finder > Live Activities.
- **Spoken status:** a short update every few minutes ("… has 6 open spots. It's 0.4 miles away."), a heads-up when
  your dock drops to its last couple of spots, and an arrival message with the walk to your destination.
- **Works with your music.** Music keeps playing. When the app talks or listens, it lowers the music for a moment
  and then brings it back. It keeps running with the screen locked or with Spotify/Music in front.
- **Three ways to answer** a reroute question: say "yes"/"no", tap the on-screen buttons, or use the
  **Switch docks / Keep my dock** buttons on the lock-screen notification (these also show on an Apple Watch).
  Spoken answers must be short ("yes", "no thanks", "don't switch"); longer speech, like a song or podcast the
  mic picks up, is ignored. With Voice off the question still shows, and a full-dock reroute waits 10 seconds
  for a tap on Keep.
- **Directions come first.** A turn instruction cuts in ahead of a status update or question (which is then
  repeated), and one that can't be said in time is skipped rather than said late.

Settings (gear icon): max walk from dock, minimum open docks, how much closer a dock must be to offer a switch,
how long to listen for an answer, status update frequency, and whether to speak turn-by-turn directions.

## Run it on your iPhone

You need a Mac with Xcode 26 (free from the App Store), an iPhone on iOS 17 or newer with its cable, and an
Apple ID. A free Apple ID is enough to run it on your own phone; a paid Apple Developer account ($99/yr) is only
needed for TestFlight or the App Store. (Xcode 16 also builds it for an iPhone on iOS 17 or 18, but then
directions fall back to walking routes because bike directions need the iOS 26 SDK. An iPhone on iOS 26 needs Xcode 26.)

1. Open Xcode once and let it download the iOS platform when it offers (if you skipped that, it's under
   Xcode → Settings → Components). Install XcodeGen with `brew install xcodegen` (needs [Homebrew](https://brew.sh)).
2. In this folder run `xcodegen generate`, then open `DockRider.xcodeproj`.
3. Click **DockRider** at the top of the left sidebar, select the **DockRider** target → **Signing & Capabilities**,
   open the **Team** menu and choose **Add an Account…** to sign in with your Apple ID. Then pick
   "*Your Name* (Personal Team)" as the Team. Until the iPhone is plugged in (next step), Xcode may show a signing
   error about having no devices; that's expected.
   If Xcode says the bundle ID is taken, change `com.nickfabiano.dockfinder` in `project.yml` to something unique,
   run `xcodegen generate` again and pick your Team again.
4. Plug in the iPhone and unlock it. On the phone tap **Trust** and enter your passcode. In Xcode, pick the
   iPhone as the run destination at the top of the window, and wait while Xcode prepares it (a few minutes
   the first time).
5. On the iPhone, turn on Settings → Privacy & Security → Developer Mode (near the bottom). The switch only
   appears once the phone has been connected to Xcode, so it shows up now. Tap **Restart**; after the restart,
   unlock the phone, tap **Turn On** and enter your passcode.
6. Press Run (▶ or ⌘R). The first time, the app installs but Xcode can't open it because the phone doesn't
   trust you as a developer yet. On the iPhone go to Settings → General → VPN & Device Management, tap your
   Apple ID under **Developer App**, tap **Trust** and confirm (the phone needs internet for this). Press Run again.
7. When asked, allow Location (While Using, with Precise Location on), Microphone, Speech Recognition and Notifications.
   Without precise location the app still watches your dock, but it can't give directions or tell when you've arrived.
8. Save your Team in `project.yml`, so regenerating the project never undoes step 3. In this folder run
   `grep -m1 -o 'DEVELOPMENT_TEAM = [A-Z0-9]*;' DockRider.xcodeproj/project.pbxproj`, which prints something like
   `DEVELOPMENT_TEAM = AB12CD34EF;`. Put that ID in `project.yml` as `DEVELOPMENT_TEAM: "AB12CD34EF"`
   and run `xcodegen generate` once more.

**Later on**

- Run `xcodegen generate` again after pulling changes or editing `project.yml`; new files only show up in
  Xcode after that. With your Team saved in `project.yml` (step 8), that's all; nothing on the phone needs
  redoing. Without it, every regenerate clears the Team and the next build fails with "requires a development
  team" until you pick it again in Signing & Capabilities.
- With a free Apple ID the app stops opening after 7 days. Connect the phone and press Run again. (After the
  first time, Xcode can also reach the phone over Wi-Fi when both are on the same network.)

Every push and pull request is also built and tested on GitHub's Macs (`.github/workflows/build.yml`).
Run the unit tests locally with ⌘U (dock choice and rerouting rules, feed parsing, spoken text, yes/no parsing,
turn timing and arrival, plan screen messages).

## How it's built

| File | Role |
|---|---|
| `DockRider/Core/GBFS.swift` | Citi Bike GBFS feed models (handles Citi Bike's 0/1 booleans) |
| `DockRider/Core/DockSelector.swift` | Pure rules for picking a dock, watching full ones, and deciding when to reroute |
| `DockRider/Core/Announcements.swift` | Everything the app says about docks |
| `DockRider/Core/SpokenText.swift` | "W 21 St & 6 Ave" → "West 21 Street and 6 Avenue", distances, yes/no parsing |
| `DockRider/Core/TurnByTurn.swift` | When to say each turn: a heads-up ~150 m before it, then "now" ~35 m before |
| `DockRider/Core/ArrivalTracker.swift` | Arrival (two GPS fixes in a row at the dock) and noticing you docked somewhere else |
| `DockRider/Core/BikeFinder.swift` | The nearest docks with a bike (or an e-bike) to rent, for Find a bike |
| `DockRider/Core/BrokenDocks.swift` | Docks you said won't take your bike, and when Citi Bike's count takes over |
| `DockRider/Core/FeedFreshness.swift` | When dock counts are too old to treat as live (no feed for 2 minutes) |
| `DockRider/Core/PlanDockStatus.swift` | What the plan screen says with no dock to list: loading, none within 1.2 miles, or can't reach Citi Bike |
| `DockRider/Services/GBFSClient.swift` | Fetches station info (cached hourly) and status (every poll) |
| `DockRider/Services/RouteNavigator.swift` | Cycling directions, turn announcements, off-route detection |
| `DockRider/Services/VoiceAssistant.swift` | Speech over music (ducking), listening for yes/no |
| `DockRider/Services/RerouteNotifier.swift` | Lock-screen notification with Switch/Keep buttons |
| `DockRider/RideSession.swift` | Runs the ride: polling, decisions, prompts, arrival |
| `DockRider/Services/RideLiveActivity.swift` | Starts, updates and ends the ride's Live Activity |
| `DockRider/Views/` | Plan screen, ride screen, settings |
| `DockRiderWidgets/` | Widget extension that draws the Live Activity on the Lock Screen and in the Dynamic Island |
| `Shared/` | Code in both the app and the widget extension: the dachshund's outlines (`Dachshund.swift`), the logo and what the Live Activity shows |

Dock data comes from Citi Bike's public GBFS feed
(`https://gbfs.lyft.com/gbfs/2.3/bkn/en/station_status.json`), no API key needed.

## Things to know

- **Not yet run on a device.** It builds and its unit tests pass on GitHub's Macs (iOS simulator), but the
  audio behavior (ducking, mic while backgrounded) and GPS directions need a real-device test.
- **Listening from the lock screen.** iOS sometimes refuses to start the microphone while an app is in the
  background. If that happens, the question is still spoken (before the mic is switched on), the notification
  buttons stay up for a while (10 seconds for a full dock, 20 for a closer one), and then the default applies
  (full dock → reroute; closer dock → stay).
- **Music from the phone speaker.** The mic can hear it, so voice answers work best with headphones. Over loud
  music, tap instead.
- **AirPods.** While the app listens for "yes"/"no" it uses the AirPods mic, which briefly lowers music quality
  for those few seconds. Without headphones it uses the phone speaker and mic.
- **Battery.** Continuous GPS plus a feed check every 10–30 seconds uses roughly what a navigation app does.
- **Mobile data.** Citi Bike publishes every dock in the city as one 1 MB file that changes about once a
  minute. The app only downloads it when it has changed, so a ride uses about 1 MB a minute
  (roughly 20 MB for a 20-minute ride).
- Android or a cross-platform version (e.g. React Native) is possible; the dock rules in `Core/` are the part
  that would carry over.
