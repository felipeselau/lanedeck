import Foundation

enum GitMoves {
    private static let chunk = 64 * 1024

    static func last(in log: String) -> Date? {
        guard let information = DiskPath.information(log), information.st_mode & S_IFMT == S_IFREG,
              let file = FileHandle(forReadingAtPath: log) else { return nil }
        defer { try? file.close() }
        let size = Int(information.st_size)
        for length in [chunk, 64 * chunk] {
            let start = max(0, size - length)
            guard (try? file.seek(toOffset: UInt64(start))) != nil, let data = try? file.read(upToCount: length) else { return nil }
            var lines = data.split(separator: UInt8(ascii: "\n"))
            if start > 0, !lines.isEmpty { lines.removeFirst() }
            if let found = lines.reversed().lazy.compactMap(ownMove).first { return found }
            if start == 0 { return nil }
        }
        return nil
    }

    private static func ownMove(_ line: Data) -> Date? {
        guard let tab = line.firstIndex(of: UInt8(ascii: "\t")) else { return nil }
        let message = String(decoding: line[line.index(after: tab)...], as: UTF8.self)
        if message.hasPrefix("pull") || message.lowercased().hasSuffix(": fast-forward") { return nil }
        guard let end = line[..<tab].lastIndex(of: UInt8(ascii: ">")) else { return nil }
        let seconds = String(decoding: line[line.index(after: end)..<tab], as: UTF8.self).split(separator: " ").first
        return seconds.flatMap { TimeInterval($0) }.map(Date.init(timeIntervalSince1970:))
    }
}
