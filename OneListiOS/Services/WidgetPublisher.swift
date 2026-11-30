import UIKit
import WidgetKit

/// Keeps the widgets current: writes a snapshot of the "Now" tasks and the focus session to the app group
/// and asks WidgetKit to redraw, and handles the widgets' buttons (complete a task, start a focus session).
final class WidgetPublisher {
    private let store: AppStore
    private let timer: FocusTimer
    private var last: Data?
    private var pending: DispatchWorkItem?

    init(store: AppStore, timer: FocusTimer) {
        self.store = store
        self.timer = timer
        WidgetControl.toggleTask = { [weak self] id in self?.toggle(id) }
        WidgetControl.startFocus = { [weak self] in self?.startFocus() }
    }

    /// Coalesces bursts (typing) into one write shortly after.
    func setNeedsPublish() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.publish() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func publish() {
        pending?.cancel()
        pending = nil
        let now = store.nowTodos.filter { !$0.title.isEmpty }
        let open = now.filter { !$0.completed }
        let recentlyDone = now.filter(\.completed).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        let tasks = (open + recentlyDone.prefix(3)).prefix(12).map { item in
            WidgetSnapshot.Task(id: item.id, title: item.title,
                                state: item.completed ? .done : item.status == .inProgress ? .inProgress : .open)
        }
        let snapshot = WidgetSnapshot(
            tasks: Array(tasks),
            openCount: open.count,
            focusEnd: timer.isActive && timer.isRunning ? timer.endDate : nil,
            focusPaused: timer.isActive && !timer.isRunning && !timer.isComplete ? timer.timeRemaining : nil,
            focusDuration: timer.duration)
        guard let data = try? JSONEncoder().encode(snapshot), data != last else { return }
        last = data
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Widget buttons

    private func toggle(_ id: String) {
        guard let item = store.item(id) else { return }
        store.setStatus(id, item.completed ? .due : .done)
        publish()
        Self.finishInBackground(store.sync)
    }

    private func startFocus() {
        if !timer.isActive { timer.start() }
        // Started from the Home Screen or Control Center: keep it on the Lock Screen / Dynamic Island
        // until the app is opened.
        if UIApplication.shared.applicationState != .active { timer.isMinimized = true }
        publish()
    }

    /// The app may have been launched just for the button; give the upload time to finish.
    private static func finishInBackground(_ sync: CloudSync) {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Widget sync")
        Task {
            await sync.syncNow()
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
