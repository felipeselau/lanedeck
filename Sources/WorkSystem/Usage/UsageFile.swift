import Foundation

struct UsageFile {
    struct Unreadable: Error {}

    private(set) var responses: [UsageResponse.Key: UsageResponse] = [:]
    private var inode: UInt64 = 0
    private var size: Int64 = 0
    private var offset: Int64 = 0

    private static let chunk = 1 << 20
    private static let mark = Array(#""usage""#.utf8)

    mutating func update(from file: URL) throws -> Bool {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw Unreadable() }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { throw Unreadable() }
        if status.st_ino != inode || status.st_size < size { self = UsageFile() }
        guard status.st_size != size else { return false }
        try readLines(from: descriptor)
        inode = status.st_ino
        size = status.st_size
        return true
    }

    private mutating func readLines(from descriptor: Int32) throws {
        var pending: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: Self.chunk)
        var position = offset
        while true {
            let count = pread(descriptor, &chunk, chunk.count, position)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw Unreadable() }
            guard count > 0 else { return }
            position += Int64(count)
            let searched = pending.count
            pending.append(contentsOf: chunk[..<count])
            let consumed = takeLines(of: pending, newlinesFrom: searched)
            pending.removeFirst(consumed)
            offset += Int64(consumed)
        }
    }

    private mutating func takeLines(of bytes: [UInt8], newlinesFrom first: Int) -> Int {
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return 0 }
            var start = 0
            var search = first
            while search < buffer.count, let newline = memchr(base + search, 10, buffer.count - search) {
                let end = base.distance(to: UnsafeRawPointer(newline))
                take(UnsafeRawBufferPointer(rebasing: buffer[start..<end]))
                start = end + 1
                search = start
            }
            return start
        }
    }

    private mutating func take(_ line: UnsafeRawBufferPointer) {
        guard let base = line.baseAddress, memmem(base, line.count, Self.mark, Self.mark.count) != nil,
              let (key, response) = UsageResponse.read(Data(bytes: base, count: line.count))
        else { return }
        responses[key] = responses[key].map { UsageResponse.larger($0, response) } ?? response
    }
}
