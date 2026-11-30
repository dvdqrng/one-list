#if os(iOS)
import AppIntents
import Foundation

/// What the Home Screen, Lock Screen and Control Center widgets show. The app writes it to the shared
/// app group whenever the "Now" tasks or the focus session change; the widget extension only reads it.
nonisolated struct WidgetSnapshot: Codable, Sendable {
    struct Task: Codable, Sendable, Hashable, Identifiable {
        enum State: String, Codable, Sendable { case open, inProgress, done }
        var id: String
        var title: String
        var state: State
    }

    /// "Now" tasks, open ones first (a few completed ones may follow).
    var tasks: [Task] = []
    var openCount = 0
    /// End of the running focus session; nil when no session runs or it's paused.
    var focusEnd: Date?
    /// Seconds left in a paused session.
    var focusPaused: Int?
    /// Length of the current session, for progress.
    var focusDuration = 25 * 60

    var isFocusing: Bool { focusEnd.map { $0 > .now } ?? false || focusPaused != nil }
    var nextTask: Task? { tasks.first { $0.state != .done } }

    static let appGroup = "group.com.davidquiring.onelist"
    private static let key = "widgetSnapshot"

    static func load() -> WidgetSnapshot {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        else { return WidgetSnapshot() }
        return snapshot
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroup)?.set(data, forKey: Self.key)
    }

    static let preview = WidgetSnapshot(
        tasks: [
            Task(id: "1", title: "Finish the sync engine", state: .inProgress),
            Task(id: "2", title: "Write release notes", state: .open),
            Task(id: "3", title: "Book dentist appointment", state: .open),
            Task(id: "4", title: "Call mom", state: .open),
            Task(id: "5", title: "Buy oat milk", state: .done),
        ],
        openCount: 4)
}

nonisolated enum WidgetKinds {
    static let now = "OneListNow"
    static let focus = "OneListFocus"
}

/// Deep links the widgets open.
nonisolated enum WidgetLinks {
    static let newTask = URL(string: "onelist://new")!
    static let focus = URL(string: "onelist://focus")!
    static let now = URL(string: "onelist://now")!
}

/// Bridges widget buttons to the app. The intents are Live Activity intents, so the system runs them in
/// the app's process (launching it in the background if needed) — the change lands in the real list and
/// syncs, instead of in a copy inside the widget. The app sets these handlers at launch.
@MainActor
enum WidgetControl {
    static var toggleTask: ((String) -> Void)?
    static var startFocus: (() -> Void)?
}

// Not a `nonisolated struct` like the others: that would make the parameter a nonisolated mutable
// stored property, which Swift rejects. The members are nonisolated one by one instead.
struct ToggleTaskIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = "Complete Task"
    nonisolated static let isDiscoverable = false

    @Parameter(title: "Task ID") var taskID: String

    nonisolated init() {}
    nonisolated init(taskID: String) { self.taskID = taskID }

    nonisolated func perform() async throws -> some IntentResult {
        let id = taskID
        await MainActor.run { WidgetControl.toggleTask?(id) }
        return .result()
    }
}

nonisolated struct StartFocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Focus Session"
    static let description = IntentDescription("Starts a focus session with your Now tasks.")

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run { WidgetControl.startFocus?() }
        return .result()
    }
}
#endif
