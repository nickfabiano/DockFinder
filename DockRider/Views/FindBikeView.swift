import MapKit
import SwiftUI

/// Docks with a bike to rent near the rider, for getting a bike before the ride.
struct FindBikeView: View {
    @Environment(RideSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var kind: BikeFinder.Kind = .any

    var body: some View {
        NavigationStack {
            List {
                Picker("Bike", selection: $kind) {
                    Text("Any bike").tag(BikeFinder.Kind.any)
                    Text("E-bike").tag(BikeFinder.Kind.ebike)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                Section {
                    if let picks = session.docksWithBikes(kind), session.lastFeedUpdate != nil {
                        if picks.isEmpty {
                            Text(kind == .ebike ? "No e-bikes nearby right now." : "No bikes nearby right now.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(picks, id: \.dock.id) { pick in
                            Button { walk(to: pick.dock) } label: { BikeDockRow(pick: pick) }
                        }
                    } else if session.isLoadingDocks {
                        ProgressView("Checking Citi Bike…")
                    } else if session.lastFeedUpdate == nil, session.errorMessage != nil {
                        Button("Can't reach Citi Bike. Tap to retry.") {
                            Task { await session.refreshBikes() }
                        }
                    } else {
                        Text(session.locationNotice ?? "Finding your location…")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if let updated = session.lastFeedUpdate {
                        Text("Tap a dock for walking directions in Maps. Counts from Citi Bike, updated \(updated, style: .relative) ago.")
                    }
                }
            }
            .navigationTitle("Find a bike")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await session.refreshBikes() }
        }
    }

    private func walk(to dock: Dock) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: dock.coordinate.cl))
        item.name = dock.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

private struct BikeDockRow: View {
    let pick: BikeFinder.Pick

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(pick.dock.name).foregroundStyle(.primary)
                Text(SpokenText.walkTime(pick.walkMeters))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let ebikes = pick.dock.ebikesAvailable {
                HStack(spacing: 10) {
                    Label("\(pick.dock.classicBikes)", systemImage: "bicycle")
                    Label("\(ebikes)", systemImage: "bolt.fill")
                }
                .font(.headline.monospacedDigit())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(pick.dock.classicBikes) classic, \(ebikes) e-bikes")
            } else {
                Label("\(pick.dock.bikesAvailable)", systemImage: "bicycle")
                    .font(.headline.monospacedDigit())
                    .accessibilityLabel("\(pick.dock.bikesAvailable) bikes")
            }
        }
    }
}
