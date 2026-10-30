import MapKit
import SwiftUI
import UIKit

/// Pick a destination and see which docks the app would use before riding.
struct PlanView: View {
    @Environment(RideSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var search = PlaceSearch()
    @State private var showSettings = false
    @State private var showFindBike = false
    @State private var isSearching = false
    /// Set while the rider is searching for a place to save as Home, Work or a favorite.
    @State private var savingSlot: SavedPlaces.Slot?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .region(PlaceSearch.nycRegion))

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Map(position: $camera) {
                    UserAnnotation()
                    if let destination = session.destination {
                        Marker(destination.name, systemImage: "flag.checkered", coordinate: destination.coordinate.cl)
                            .tint(.red)
                    }
                    ForEach(session.candidates, id: \.dock.id) { candidate in
                        Annotation(candidate.dock.name, coordinate: candidate.dock.coordinate.cl) {
                            DockBadge(dock: candidate.dock, isTarget: candidate.dock.id == session.candidates.first?.dock.id)
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))

                SavedPlacesBar { place in
                    Task { await go(to: place) }
                } startSaving: { slot in
                    savingSlot = slot
                    isSearching = true
                } findBike: {
                    showFindBike = true
                }

                List {
                    // Say before the ride that location is off or approximate, which rules out directions and arrival.
                    if search.results.isEmpty, let notice = session.locationNotice {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(notice)
                                if let settings = URL(string: UIApplication.openSettingsURLString) {
                                    Button("Open Settings") { openURL(settings) }
                                        .font(.footnote.bold())
                                }
                            }
                        } icon: {
                            Image(systemName: "location.slash.fill").foregroundStyle(.orange)
                        }
                        .font(.footnote)
                    }
                    if !search.results.isEmpty {
                        ForEach(search.results, id: \.self) { result in
                            Button {
                                Task { await choose(result) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(result.title)
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else if let destination = session.destination {
                        Section("Docks near \(destination.name)") {
                            SavePlaceMenu(destination: destination)
                            if let status = session.planDockStatus {
                                if status.offersRetry {
                                    Button {
                                        Task { await session.retryDocks() }
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Text(status.message()).foregroundStyle(.secondary)
                                            Text("Tap to retry").font(.caption.bold())
                                        }
                                    }
                                } else {
                                    Text(status.message())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            ForEach(session.candidates, id: \.dock.id) { candidate in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(candidate.dock.name)
                                        Text("\(SpokenText.distance(candidate.walkMeters)) from destination")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(candidate.dock.openDocks) open")
                                        .font(.headline.monospacedDigit())
                                }
                            }
                        }
                    } else {
                        if !session.places.unsavedRecents.isEmpty {
                            Section("Recent") {
                                ForEach(session.places.unsavedRecents, id: \.self) { place in
                                    Button {
                                        Task { await go(to: place) }
                                    } label: {
                                        Label(place.name, systemImage: "clock")
                                    }
                                }
                            }
                        }
                        Text("Search for where you're headed. You'll get directions to the open dock closest to it, updated live as docks fill and open.")
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
                .frame(height: 280)

                Button {
                    Task { await session.startRide() }
                } label: {
                    Label("Start ride", systemImage: "bicycle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(session.destination == nil)
                .padding()
            }
            .searchable(text: Binding(get: { search.query }, set: { search.update(query: $0) }),
                        isPresented: $isSearching,
                        prompt: searchPrompt)
            .onChange(of: isSearching) {
                if !isSearching { savingSlot = nil }
            }
            .navigationTitle("Dock Finder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showFindBike) {
                FindBikeView()
                    .presentationDetents([.medium, .large])
            }
            .onAppear { session.prepare() }
        }
    }

    private var searchPrompt: String {
        switch savingSlot {
        case .home: return "Search for your home address"
        case .work: return "Search for your work address"
        case .favorite, nil: return "Where are you riding to?"
        }
    }

    private func choose(_ result: MKLocalSearchCompletion) async {
        guard let destination = await search.resolve(result) else { return }
        if let savingSlot {
            session.savePlace(destination, as: savingSlot)
        }
        await go(to: destination)
    }

    private func go(to destination: Destination) async {
        search.update(query: "")
        isSearching = false // put the keyboard away so the map and docks show
        camera = .region(MKCoordinateRegion(center: destination.coordinate.cl,
                                            latitudinalMeters: 1_400, longitudinalMeters: 1_400))
        await session.setDestination(destination)
    }
}

/// Find a bike, then one-tap Home, Work and favorites under the map. An empty Home or Work offers to set it.
private struct SavedPlacesBar: View {
    @Environment(RideSession.self) private var session
    var choose: (Destination) -> Void
    var startSaving: (SavedPlaces.Slot) -> Void
    var findBike: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button(action: findBike) { Label("Find a bike", systemImage: "bicycle") }
                    .buttonStyle(.borderedProminent)
                shortcut(session.places.home, slot: .home, title: "Home", icon: "house.fill")
                shortcut(session.places.work, slot: .work, title: "Work", icon: "briefcase.fill")
                ForEach(session.places.favorites, id: \.self) { place in
                    Button { choose(place) } label: { Label(place.name, systemImage: "star.fill") }
                        .contextMenu {
                            Button("Remove from favorites", systemImage: "star.slash", role: .destructive) {
                                session.removePlace(place)
                            }
                        }
                }
            }
            .buttonStyle(.bordered)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func shortcut(_ place: Destination?, slot: SavedPlaces.Slot, title: String, icon: String) -> some View {
        if let place {
            Button { choose(place) } label: { Label(title, systemImage: icon) }
                .contextMenu {
                    Button("Change \(title)", systemImage: "pencil") { startSaving(slot) }
                    Button("Remove \(title)", systemImage: "trash", role: .destructive) { session.removePlace(place) }
                }
        } else {
            Button { startSaving(slot) } label: { Label("Set \(title)", systemImage: "plus") }
                .tint(.gray)
        }
    }
}

/// Saves the chosen destination as Home, Work or a favorite, and shows where it's saved.
private struct SavePlaceMenu: View {
    @Environment(RideSession.self) private var session
    let destination: Destination

    var body: some View {
        let slot = session.places.slot(of: destination)
        Menu {
            if slot != .home {
                Button("Set as Home", systemImage: "house") { session.savePlace(destination, as: .home) }
            }
            if slot != .work {
                Button("Set as Work", systemImage: "briefcase") { session.savePlace(destination, as: .work) }
            }
            if slot != .favorite {
                Button("Add to favorites", systemImage: "star") { session.savePlace(destination, as: .favorite) }
            }
            if slot != nil {
                Button("Remove from saved places", systemImage: "trash", role: .destructive) {
                    session.removePlace(destination)
                }
            }
        } label: {
            // Fill the row so a tap anywhere on it opens the menu, not just on the words.
            Label(title(for: slot), systemImage: slot == nil ? "star" : "star.fill")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private func title(for slot: SavedPlaces.Slot?) -> String {
        switch slot {
        case .home: return "Saved as Home"
        case .work: return "Saved as Work"
        case .favorite: return "In your favorites"
        case nil: return "Save this place"
        }
    }
}

/// A map pin showing how many docks are open.
struct DockBadge: View {
    let dock: Dock
    var isTarget = false

    var body: some View {
        Text("\(dock.openDocks)")
            .font(.caption.bold().monospacedDigit())
            .foregroundStyle(.white)
            .frame(minWidth: isTarget ? 34 : 24, minHeight: isTarget ? 34 : 24)
            .background(Circle().fill(color))
            .overlay(Circle().stroke(.white, lineWidth: isTarget ? 3 : 1.5))
            .shadow(radius: isTarget ? 4 : 1)
    }

    private var color: Color {
        if !dock.acceptsReturns { return .gray }
        if isTarget { return .green }
        return dock.openDocks <= 2 ? .orange : .blue
    }
}

extension Coordinate {
    var cl: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
