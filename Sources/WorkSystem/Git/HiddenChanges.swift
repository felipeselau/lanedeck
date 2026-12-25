import CryptoKit
import Foundation

struct HiddenChanges: Sendable {
    let runner: GitRunner
    let folder: String

    func count(in entries: [IndexEntry]) async throws -> Int {
        var changed = 0
        var regular: [IndexEntry] = []
        for entry in entries where entry.isHidden {
            let path = folder + "/" + entry.path
            guard let information = DiskPath.information(path) else { continue }
            switch (entry.mode, information.st_mode & S_IFMT) {
            case ("120000", S_IFLNK):
                if try digest(ofLinkAt: path, length: entry.object.count) != entry.object { changed += 1 }
            case ("100644", S_IFREG), ("100755", S_IFREG):
                let isProgram = information.st_mode & S_IXUSR != 0
                if isProgram == (entry.mode == "100755") { regular.append(entry) } else { changed += 1 }
            default: changed += 1
            }
        }
        for start in stride(from: 0, to: regular.count, by: 400) {
            let batch = regular[start..<min(start + 400, regular.count)]
            let output = try await runner.read(["hash-object", "--"] + batch.map(\.path), in: folder)
            let objects = output.lines
            guard objects.count == batch.count else { throw GitProblem.unreadable("hash-object") }
            changed += zip(batch, objects).filter { $0.object != $1 }.count
        }
        return changed
    }

    private func digest(ofLinkAt path: String, length: Int) throws -> String {
        let target = Data(try FileManager.default.destinationOfSymbolicLink(atPath: path).utf8)
        let blob = Data("blob \(target.count)\0".utf8) + target
        let bytes = length == 64 ? Array(SHA256.hash(data: blob)) : Array(Insecure.SHA1.hash(data: blob))
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
