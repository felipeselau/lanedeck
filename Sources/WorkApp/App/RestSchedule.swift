import Foundation

@MainActor
final class RestSchedule {
    private var timers: [Timer] = []

    func start(model: WorkModel) {
        repeatEvery(60) { Task { await model.restAgents() } }
        repeatEvery(600) { Task { await model.refresh() } }
        Task { await model.refresh() }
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
