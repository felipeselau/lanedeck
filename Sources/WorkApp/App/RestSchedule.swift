import Foundation

@MainActor
final class RestSchedule {
    private var timers: [Timer] = []

    func start(model: WorkModel, updates: AppUpdate) {
        repeatEvery(60) { Task { await model.restAgents() } }
        repeatEvery(600) { Task { await model.refresh() } }
        repeatEvery(120) { Task { await model.restChecks() } }
        repeatEvery(3600) { Task { await updates.check() } }
        Task {
            await model.refresh()
            await updates.check()
        }
    }

    private func repeatEvery(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in
            MainActor.assumeIsolated { if !ProcessInfo.processInfo.isLowPowerModeEnabled { work() } }
        }
        timer.tolerance = seconds / 4
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }
}
