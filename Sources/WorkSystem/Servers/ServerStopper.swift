import Darwin
import Foundation
import WorkCore

public struct ServerStopper: Sendable {
    public enum Outcome: Equatable, Sendable { case stopped, stillRunning, changed, notAllowed }

    public init() {}

    public func stop(_ server: LocalServer, force: Bool = false, patience: TimeInterval = 5) async -> Outcome {
        let pid = server.identity.pid
        guard pid > 1, pid != getpid() else { return .notAllowed }
        switch ProcessTable.presence(of: pid) {
        case .missing: return .changed
        case .someoneElses: return .notAllowed
        case .mine: break
        }
        guard let current = ListeningProcess(pid: pid), current.identity == server.identity,
              current.workingDirectory == server.workingDirectory,
              !Set(current.ports).isDisjoint(with: server.ports) else { return .changed }
        guard !current.isTool else { return .notAllowed }
        guard kill(pid, force ? SIGKILL : SIGTERM) == 0 else { return errno == EPERM ? .notAllowed : .changed }
        return await isGone(server.identity, within: patience) ? .stopped : .stillRunning
    }

    private func isGone(_ identity: ProcessIdentity, within patience: TimeInterval) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(max(0, patience))
        while true {
            if !isAlive(identity) { return true }
            guard clock.now < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func isAlive(_ identity: ProcessIdentity) -> Bool {
        switch ProcessTable.presence(of: identity.pid) {
        case .missing, .someoneElses: return false
        case .mine:
            guard let start = ProcessTable.start(of: identity.pid) else {
                return ProcessTable.presence(of: identity.pid) != .missing
            }
            return start == ProcessStart(seconds: identity.startSeconds, microseconds: identity.startMicroseconds)
        }
    }
}
