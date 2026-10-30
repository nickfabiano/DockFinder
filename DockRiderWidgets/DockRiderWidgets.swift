import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DockRiderWidgets: WidgetBundle {
    var body: some Widget {
        RideActivityWidget()
    }
}

/// The ride on the Lock Screen and in the Dynamic Island: the dock, its open spots and the next turn.
struct RideActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivityAttributes.self) { context in
            RideLockScreenView(state: context.state, destination: context.attributes.destinationName)
                .activityBackgroundTint(Palette.navy)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    OpenDockMark(size: 40)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    OpenCount(state: state, size: 28)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(Wording.heading(state)).font(.caption2).foregroundStyle(.secondary)
                        Text(state.dockName ?? context.attributes.destinationName)
                            .font(.headline).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let detail = Wording.detail(state) {
                        Label(detail.text, systemImage: detail.icon)
                            .font(.subheadline).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } compactLeading: {
                OpenDockMark(size: 22)
            } compactTrailing: {
                OpenCount(state: state, size: 15, label: false)
            } minimal: {
                OpenCount(state: state, size: 15, label: false)
            }
            .keylineTint(OpenDockMark.lime)
        }
    }
}

private struct RideLockScreenView: View {
    let state: RideActivityAttributes.ContentState
    let destination: String

    var body: some View {
        HStack(spacing: 14) {
            OpenDockMark(size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(Wording.heading(state))
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
                Text(state.dockName ?? destination)
                    .font(.headline).foregroundStyle(.white).lineLimit(1)
                if let detail = Wording.detail(state) {
                    Label(detail.text, systemImage: detail.icon)
                        .font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            OpenCount(state: state, size: 34)
        }
        .padding(16)
    }
}

/// The dock's open spots, colored like the ride screen: plenty, last few, or none.
private struct OpenCount: View {
    let state: RideActivityAttributes.ContentState
    let size: CGFloat
    var label = true

    var body: some View {
        if let open = state.openDocks {
            VStack(spacing: 0) {
                Text("\(open)")
                    .font(.system(size: size, weight: .bold).monospacedDigit())
                    .foregroundStyle(color(open))
                if label {
                    Text(open == 1 ? "open dock" : "open docks")
                        .font(.caption2).foregroundStyle(.white.opacity(0.7))
                }
            }
        } else {
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.7, weight: .semibold))
                .foregroundStyle(OpenDockMark.lime)
        }
    }

    private func color(_ open: Int) -> Color {
        if state.countIsOld { return .gray }
        if state.dockUnavailable { return Palette.red }
        return open <= 2 ? Palette.amber : OpenDockMark.lime
    }
}

private enum Palette {
    static let navy = Color(red: 29 / 255, green: 36 / 255, blue: 51 / 255)
    static let amber = Color(red: 255 / 255, green: 190 / 255, blue: 60 / 255)
    static let red = Color(red: 255 / 255, green: 105 / 255, blue: 97 / 255)
}

private enum Wording {
    static func heading(_ state: RideActivityAttributes.ContentState) -> String {
        switch state.stage {
        case .finding: return "Finding an open dock near"
        case .heading: return "Heading to"
        case .arrived: return "Arrived at"
        }
    }

    /// The line under the dock's name: a warning, the next turn, or what to do at the dock.
    static func detail(_ state: RideActivityAttributes.ContentState) -> (text: String, icon: String)? {
        if state.countIsOld, state.stage != .finding {
            return ("Can't reach Citi Bike. Count may be old.", "exclamationmark.triangle.fill")
        }
        switch state.stage {
        case .finding:
            return nil
        case .heading:
            if state.dockUnavailable { return ("Can't take a bike right now", "exclamationmark.triangle.fill") }
            return state.nextTurn.map { ($0, "arrow.turn.up.right") }
        case .arrived:
            return ("Dock broken? Open Dock Rider.", "exclamationmark.triangle")
        }
    }
}
