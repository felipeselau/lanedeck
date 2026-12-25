import Foundation

public struct CommandResult: Sendable {
    public var status: Int32
    public var output: Data
    public var errorText: String
    public var timedOut: Bool

    public var succeeded: Bool { status == 0 && !timedOut }
    public var text: String { String(decoding: output, as: UTF8.self) }
}

public enum CommandProblem: Error { case couldNotStart(String) }

public enum Command {
    private static let reading = DispatchQueue(label: "command.reading", qos: .userInitiated, attributes: .concurrent)
    private static let running: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "command.running"
        queue.maxConcurrentOperationCount = 6
        queue.qualityOfService = .userInitiated
        return queue
    }()

    public static func run(
        _ executable: URL, _ arguments: [String], in directory: URL? = nil, environment: [String: String] = [:],
        timeout: TimeInterval = 20
    ) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { continuation in
            running.addOperation {
                continuation.resume(with: Result {
                    try perform(executable, arguments, directory, environment, timeout)
                })
            }
        }
    }

    private static func perform(
        _ executable: URL, _ arguments: [String], _ directory: URL?, _ extra: [String: String], _ timeout: TimeInterval
    ) throws -> CommandResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment.merging(extra) { $1 }
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { throw CommandProblem.couldNotStart(error.localizedDescription) }

        let pipes = DispatchGroup()
        let box = OutputBox()
        reading.async(group: pipes) { box.output = output.fileHandleForReading.readDataToEndOfFile() }
        reading.async(group: pipes) { box.errors = errors.fileHandleForReading.readDataToEndOfFile() }

        var timedOut = false
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                finished.wait()
            }
        }
        if pipes.wait(timeout: .now() + 3) == .timedOut { timedOut = true }
        return CommandResult(
            status: process.terminationStatus, output: box.output, errorText: String(decoding: box.errors, as: UTF8.self),
            timedOut: timedOut
        )
    }
}

private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedOutput = Data()
    private var storedErrors = Data()

    var output: Data {
        get { lock.withLock { storedOutput } }
        set { lock.withLock { storedOutput = newValue } }
    }
    var errors: Data {
        get { lock.withLock { storedErrors } }
        set { lock.withLock { storedErrors = newValue } }
    }
}
