import MapKit
import SwiftUI
import UIKit

/// Pick a destination and see which docks the app would use before riding.
struct PlanView: View {
    @Environment(RideSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var search = PlaceSearch()
    @State private var showSettings = false
    @State private var isSearching = false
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
                        prompt: "Where are you riding to?")
            .navigationTitle("Dock Rider")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onAppear { session.prepare() }
        }
    }

    private func choose(_ result: MKLocalSearchCompletion) async {
        guard let destination = await search.resolve(result) else { return }
        search.update(query: "")
        isSearching = false // put the keyboard away so the map and docks show
        camera = .region(MKCoordinateRegion(center: destination.coordinate.cl,
                                            latitudinalMeters: 1_400, longitudinalMeters: 1_400))
        await session.setDestination(destination)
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
