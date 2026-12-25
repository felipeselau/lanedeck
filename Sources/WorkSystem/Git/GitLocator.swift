import Foundation

enum GitLocator {
    static let shim = URL(fileURLWithPath: "/usr/bin/git")
    static let installed = ["/opt/homebrew/bin/git", "/usr/local/bin/git"].map { URL(fileURLWithPath: $0) }

    static func find(
        installed: [URL] = installed, shim: URL = shim, developerDirectory: () -> String? = selectedDeveloperDirectory
    ) -> URL? {
        let shimPath = DiskPath.resolved(shim.path)
        for candidate in installed {
            guard isExecutable(candidate), DiskPath.resolved(candidate.path) != shimPath else { continue }
            return candidate
        }
        guard isExecutable(shim), let directory = developerDirectory(), DiskPath.isDirectory(directory),
              FileManager.default.isExecutableFile(atPath: directory + "/usr/bin/git") else { return nil }
        return shim
    }

    static func isExecutable(_ url: URL) -> Bool {
        guard let path = DiskPath.resolved(url.path), !DiskPath.isDirectory(path) else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    static func selectedDeveloperDirectory() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard ended.wait(timeout: .now() + 5) == .success, process.terminationStatus == 0 else { return nil }
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }
}
