import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// The app pushes changes (it reloads the timelines when it writes a snapshot), so one entry is enough;
/// a running focus session adds an entry at its end so the widget flips back to "Start".
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? .preview : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        var entries = [SnapshotEntry(date: .now, snapshot: snapshot)]
        if let end = snapshot.focusEnd, end > .now {
            var after = snapshot
            after.focusEnd = nil
            entries.append(SnapshotEntry(date: end, snapshot: after))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

// MARK: - Now

/// The "Now" list: tick tasks off right from the Home Screen; on the Lock Screen, what's next.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.now, provider: SnapshotProvider()) { entry in
            NowWidgetView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { WidgetBackground() }
        }
        .configurationDisplayName("Now")
        .description("Your Now tasks. Tick them off without opening the app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: list
        }
    }

    private var rowLimit: Int {
        switch family {
        case .systemSmall: 3
        case .systemMedium: 4
        default: 9
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Now").font(.system(size: 17, weight: .bold))
                Text("\(snapshot.openCount)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 0)
                if family != .systemSmall {
                    Button(intent: StartFocusIntent()) {
                        Image(systemName: "timer")
                    }
                    .buttonStyle(CircleButtonStyle(prominent: false))
                    .accessibilityLabel("Start Focus Session")
                }
                Link(destination: WidgetLinks.newTask) {
                    Image(systemName: "plus")
                        .modifier(CircleLabel(prominent: true))
                }
                .accessibilityLabel("New Task")
            }
            .padding(.bottom, family == .systemSmall ? 6 : 8)

            if snapshot.tasks.isEmpty {
                Spacer(minLength: 0)
                Text("Nothing in Now.\nAdd what you want to get done today.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 7) {
                    ForEach(snapshot.tasks.prefix(rowLimit)) { task in
                        TaskRow(task: task, compact: family == .systemSmall)
                    }
                }
                Spacer(minLength: 0)
                let hidden = snapshot.tasks.filter { $0.state != .done }.count - rowLimit
                if hidden > 0 {
                    Text("+\(hidden) more")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .widgetURL(WidgetLinks.now)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let end = snapshot.focusEnd, end > .now {
                ProgressView(timerInterval: end.addingTimeInterval(-Double(snapshot.focusDuration))...end,
                             countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: "timer")
                }
                .progressViewStyle(.circular)
            } else {
                VStack(spacing: -2) {
                    Text("\(snapshot.openCount)")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("Now").font(.system(size: 10, weight: .medium))
                }
            }
        }
        .widgetURL(WidgetLinks.now)
        .accessibilityLabel("\(snapshot.openCount) open tasks in Now")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if let end = snapshot.focusEnd, end > .now {
                    Image(systemName: "timer")
                    Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit()
                } else {
                    Text("Now")
                    Text("\(snapshot.openCount)").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 15, weight: .semibold))
            let open = snapshot.tasks.filter { $0.state != .done }
            if open.isEmpty {
                Text("All done").foregroundStyle(.secondary)
            }
            ForEach(open.prefix(2)) { task in
                Text(task.title).lineLimit(1)
            }
        }
        .font(.system(size: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(WidgetLinks.now)
    }

    @ViewBuilder private var inline: some View {
        if let end = snapshot.focusEnd, end > .now {
            Label {
                Text(timerInterval: Date.now...end, countsDown: true)
            } icon: {
                Image(systemName: "timer")
            }
        } else if let next = snapshot.nextTask {
            Label(next.title, systemImage: "checklist")
        } else {
            Label("Now: all done", systemImage: "checkmark.circle")
        }
    }
}

private struct TaskRow: View {
    let task: WidgetSnapshot.Task
    let compact: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button(intent: ToggleTaskIntent(taskID: task.id)) {
                Checkbox(state: task.state)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.state == .done ? "Mark as not done" : "Complete")
            Text(task.title)
                .font(.system(size: compact ? 13 : 14))
                .foregroundStyle(task.state == .done ? .secondary : .primary)
                .strikethrough(task.state == .done)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The app's checkbox: open ring, half-filled orange while in progress, blue check when done.
private struct Checkbox: View {
    let state: WidgetSnapshot.Task.State

    var body: some View {
        ZStack {
            switch state {
            case .open:
                Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5)
            case .inProgress:
                Circle().strokeBorder(Color.orange, lineWidth: 1.5)
                Circle().trim(from: 0.25, to: 0.75).fill(Color.orange).padding(4)
            case .done:
                Circle().fill(Color.accentColor)
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 18, height: 18)
        .frame(width: 24, height: 24) // a bigger tap target
        .contentShape(Rectangle())
    }
}

// MARK: - Focus

/// Start a focus session from the Home Screen; while one runs, its countdown.
struct FocusLauncherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.focus, provider: SnapshotProvider()) { entry in
            FocusLauncherView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Focus")
        .description("Start a focus session with one tap.")
        .supportedFamilies([.systemSmall])
    }
}

private struct FocusLauncherView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                MiniOrb(progress: progress)
                    .frame(width: 52, height: 52)
                Spacer(minLength: 0)
                if !snapshot.isFocusing {
                    Button(intent: StartFocusIntent()) {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(CircleButtonStyle(prominent: true))
                    .accessibilityLabel("Start Focus Session")
                }
            }
            Spacer(minLength: 0)
            Group {
                if let end = snapshot.focusEnd, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                } else if let paused = snapshot.focusPaused {
                    Text(String(format: "%d:%02d", paused / 60, paused % 60))
                } else {
                    Text("Focus")
                }
            }
            .font(.system(size: 28, weight: .light, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .widgetURL(WidgetLinks.focus)
        .environment(\.colorScheme, .dark)
    }

    private var progress: Double {
        guard let end = snapshot.focusEnd, snapshot.focusDuration > 0 else {
            if let paused = snapshot.focusPaused, snapshot.focusDuration > 0 {
                return Double(paused) / Double(snapshot.focusDuration)
            }
            return 1
        }
        return max(0, min(1, end.timeIntervalSinceNow / Double(snapshot.focusDuration)))
    }

    private var subtitle: String {
        if snapshot.focusPaused != nil { return "Paused" }
        if let next = snapshot.nextTask { return next.title }
        return "25 minutes"
    }
}

/// A still water orb (widgets can't run the app's Metal shader): a glass sphere filled to the time left.
private struct MiniOrb: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            let size = geo.size.width
            ZStack {
                Circle().fill(Color.white.opacity(0.06))
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.35, green: 0.7, blue: 0.95),
                                                  Color(red: 0.1, green: 0.35, blue: 0.75)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: size * max(0.08, progress))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.5), .clear], center: .init(x: 0.32, y: 0.25),
                                         startRadius: 0, endRadius: size * 0.3))
                Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            }
            .clipShape(Circle())
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

// MARK: - Control Center

/// Start a focus session from Control Center, the Lock Screen or the Action button.
@available(iOS 18.0, *)
struct StartFocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OneListStartFocus") {
            ControlWidgetButton(action: StartFocusIntent()) {
                Label("Focus", systemImage: "timer")
            }
        }
        .displayName("Start Focus")
        .description("Starts a One List focus session.")
    }
}

// MARK: - Pieces

private struct WidgetBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        scheme == .dark ? Color(white: 0.1) : Color.white
    }
}

private struct CircleLabel: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .frame(width: 28, height: 28)
            .background(Circle().fill(prominent ? Color.accentColor : Color.primary.opacity(0.08)))
    }
}

private struct CircleButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(CircleLabel(prominent: prominent))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
