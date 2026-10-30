import MapKit
import SwiftUI
import UIKit

/// The in-ride screen. Everything here is also spoken, so riders never need to look at it.
struct RideView: View {
    @Environment(RideSession.self) private var session
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        ZStack(alignment: .top) {
            Map(position: $camera) {
                UserAnnotation()
                if let route = session.route {
                    MapPolyline(route.polyline)
                        .stroke(.blue, lineWidth: 6)
                }
                ForEach(session.nearbyDocks) { dock in
                    Annotation(dock.name, coordinate: dock.coordinate.cl) {
                        DockBadge(dock: dock, isTarget: dock.id == session.target?.id)
                    }
                }
                if let destination = session.destination {
                    Marker(destination.name, systemImage: "flag.checkered", coordinate: destination.coordinate.cl)
                        .tint(.red)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                TargetCard()
                if let prompt = session.activePrompt {
                    PromptCard(prompt: prompt)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                BottomBar()
            }
            .padding()
            .animation(.default, value: session.activePrompt?.id)
        }
    }
}

private struct TargetCard: View {
    @Environment(RideSession.self) private var session
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let target = session.target {
                Text(session.phase == .arrived ? "Arrived at" : "Heading to")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(target.name)
                        .font(.title3.bold())
                        .lineLimit(2)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(target.openDocks)")
                            .font(.largeTitle.bold().monospacedDigit())
                            .foregroundStyle(session.isFeedStale ? Color.secondary : countColor(target))
                        Text("open docks").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let destination = session.destination {
                    Text("\(SpokenText.walkTime(target.coordinate.distance(to: destination.coordinate))) to \(destination.name)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if session.canReportBroken {
                    Button {
                        Task { await session.reportBrokenDock() }
                    } label: {
                        Label("Dock broken", systemImage: "exclamationmark.triangle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .controlSize(.large)
                    Text("Won't take your bike? Tap to go to the next closest dock.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(session.errorMessage ?? "Finding the best open dock…")
                    .font(.headline)
            }
            // Why there are no directions: location off or approximate, or the route didn't load.
            if session.phase == .riding, let notice = session.locationNotice ?? session.routeError {
                Label {
                    Text(notice)
                } icon: {
                    Image(systemName: session.locationNotice == nil ? "exclamationmark.triangle.fill" : "location.slash.fill")
                        .foregroundStyle(.orange)
                }
                .font(.footnote)
                if session.locationNotice != nil, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(settings) }
                        .font(.footnote.bold())
                }
            }
            if let updated = session.lastFeedUpdate {
                if session.isFeedStale {
                    // Old counts stay visible, but not as live ones.
                    Label {
                        Text("Can't reach Citi Bike. Dock counts are from \(updated, style: .relative) ago.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.footnote)
                } else {
                    Text("Live dock data, updated \(updated, style: .relative) ago")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func countColor(_ dock: Dock) -> Color {
        if !dock.acceptsReturns { return .red }
        return dock.openDocks <= 2 ? .orange : .green
    }
}

private struct PromptCard: View {
    @Environment(RideSession.self) private var session
    let prompt: ReroutePrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(prompt.title, systemImage: prompt.kind == .targetFull ? "exclamationmark.triangle.fill" : "sparkles")
                .font(.headline)
            Text(prompt.detail).font(.subheadline)
            Text("Say \"yes\" or \"no\", or tap.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button {
                    session.answerPrompt(id: prompt.id, accepted: false)
                } label: {
                    Text("Keep my dock").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    session.answerPrompt(id: prompt.id, accepted: true)
                } label: {
                    Text("Switch").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding()
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct BottomBar: View {
    @Environment(RideSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(session.log.prefix(2)) { entry in
                Text(entry.text)
                    .font(.footnote)
                    .lineLimit(2)
                    .foregroundStyle(entry.id == session.log.first?.id ? .primary : .secondary)
            }
            HStack {
                Button {
                    session.setMuted(!session.isMuted)
                } label: {
                    Label(session.isMuted ? "Voice off" : "Voice on",
                          systemImage: session.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button(role: .destructive) {
                    session.endRide()
                } label: {
                    Label(session.phase == .arrived ? "Done" : "End ride", systemImage: "xmark")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
