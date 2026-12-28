import Foundation
import WorkCore

enum KeepStage: CaseIterable, Sendable { case copying, copied, prepared, reviewed, removed, restoring, added, filled }

struct Interruption: Error {}

public struct LaneStore: Sendable {
    let root: String
    var now: @Sendable () -> Date = { Date() }
    var pause: @Sendable (KeepStage) throws -> Void = { _ in }

    public init(root: URL) { self.root = root.path }

    public func lanes() async -> [KeptLane] {
        await DiskPath.offCooperativePool { records().filter { $0.isSettled || $0.state == .restoring }.sorted { $0.date > $1.date } }
    }

    public func erase(_ id: UUID) async -> KeepProblem? {
        await DiskPath.offCooperativePool {
            do {
                let lock = try lock()
                defer { lock.release() }
                guard let lane = record(id), lane.isSettled else { return .busy }
                try remove(id)
                return nil
            } catch { return Self.problem(error) }
        }
    }

    public func tidy(with reader: GitReader?) async {
        let branches = await branchesLeft(with: reader)
        await DiskPath.offCooperativePool {
            guard DiskPath.exists(root), let lock = try? lock() else { return }
            defer { lock.release() }
            for name in names() where name.hasSuffix(Self.leaving) { Self.erase(root + "/" + name) }
            for lane in records() { try? settle(lane, branches[lane.id]) }
            for lane in records() where lane.hasExpired(at: now()) { try? remove(lane.id) }
        }
    }

    private func branchesLeft(with reader: GitReader?) async -> [UUID: Bool] {
        guard let reader else { return [:] }
        var found: [UUID: Bool] = [:]
        for lane in records() where !lane.hasFolder && lane.state == .prepared {
            let result = try? await reader.runner.run(
                ["for-each-ref", "--format=%(objectname)", GitRef.heads + lane.branch], in: lane.repository.commonDirectory
            )
            if let result, result.succeeded { found[lane.id] = !result.output.isEmpty }
        }
        return found
    }

    private func settle(_ lane: KeptLane, _ hasBranch: Bool?) throws {
        guard lane.state == .copying || lane.state == .prepared else { return }
        guard lane.hasFolder else {
            if lane.state == .copying || hasBranch == true { return try remove(lane.id) }
            guard hasBranch == false else { return }
            var lane = lane
            lane.state = .closed
            return try save(lane)
        }
        if lane.state == .copying ? DiskPath.exists(lane.path + "/.git") : isIntact(lane) { return try remove(lane.id) }
        var lane = lane
        lane.state = DiskPath.exists(lane.path) ? .interrupted : .closed
        try save(lane)
    }

    func isIntact(_ lane: KeptLane) -> Bool {
        guard DiskPath.exists(lane.path + "/.git"), let known = tree(of: lane.id),
              let found = try? FileTree.read(lane.kept.map(\.path), in: lane.path) else { return false }
        return found.own == known.own
    }

    static func problem(_ error: any Error) -> KeepProblem {
        if let problem = error as? KeepProblem { return problem }
        let cause = error as NSError
        let code = (cause.userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? cause.code
        return code == Int(ENOSPC) || cause.code == NSFileWriteOutOfSpaceError ? .noSpace : .other(cause.localizedDescription)
    }

    func folder(_ id: UUID) -> String { root + "/" + id.uuidString }

    func files(_ id: UUID) -> String { folder(id) + "/files" }

    func open(_ lane: KeptLane) throws {
        try Self.makePrivate(folder(lane.id))
        try Self.makePrivate(files(lane.id))
        try save(lane)
    }

    func save(_ lane: KeptLane) throws { try write(lane, to: folder(lane.id) + "/record.json") }

    func save(_ tree: FileTree, of id: UUID) throws { try write(tree.entries, to: folder(id) + "/files.json") }

    func tree(of id: UUID) -> FileTree? {
        guard let data = FileManager.default.contents(atPath: folder(id) + "/files.json") else { return nil }
        return (try? JSONDecoder().decode([TreeEntry].self, from: data)).map { FileTree(entries: $0) }
    }

    func record(_ id: UUID) -> KeptLane? {
        guard let data = FileManager.default.contents(atPath: folder(id) + "/record.json"),
              let lane = try? JSONDecoder().decode(KeptLane.self, from: data), lane.id == id else { return nil }
        return lane
    }

    func remove(_ id: UUID) throws {
        let leaving = folder(id) + Self.leaving
        guard rename(folder(id), leaving) == 0 else { throw KeepProblem.other(String(cString: strerror(errno))) }
        Self.erase(leaving)
    }

    private static let leaving = ".leaving"

    private static func erase(_ path: String) {
        if (try? FileManager.default.removeItem(atPath: path)) != nil { return }
        guard DiskPath.isRealDirectory(path) else { return }
        chmod(path, 0o700)
        for case let name as String in FileManager.default.enumerator(atPath: path) ?? .init() {
            let item = path + "/" + name
            lchflags(item, 0)
            if DiskPath.isRealDirectory(item) { chmod(item, 0o700) }
        }
        try? FileManager.default.removeItem(atPath: path)
    }

    private func names() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] }

    private func records() -> [KeptLane] { names().compactMap { UUID(uuidString: $0).flatMap(record) } }

    private func write(_ value: some Encodable, to path: String) throws {
        let data = try JSONEncoder().encode(value)
        let draft = path + ".new"
        unlink(draft)
        let file = Darwin.open(draft, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.failure() }
        defer { close(file) }
        try data.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let count = Darwin.write(file, bytes.baseAddress! + done, bytes.count - done)
                guard count > 0 else { throw Self.failure() }
                done += count
            }
        }
        guard fcntl(file, F_FULLFSYNC) == 0 || fsync(file) == 0, rename(draft, path) == 0 else { throw Self.failure() }
    }

    private static func failure() -> KeepProblem {
        errno == ENOSPC || errno == EDQUOT ? .noSpace : .other(String(cString: strerror(errno)))
    }

    func lock() throws -> StoreLock {
        try FileManager.default.createDirectory(atPath: DiskPath.parent(of: root), withIntermediateDirectories: true)
        try Self.makePrivate(root)
        var url = URL(fileURLWithPath: root, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return try StoreLock(root + "/lock")
    }

    private static func makePrivate(_ path: String) throws {
        if mkdir(path, 0o700) != 0, errno != EEXIST { throw failure() }
        guard let found = DiskPath.information(path), found.st_mode & S_IFMT == S_IFDIR, found.st_uid == getuid(), chmod(path, 0o700) == 0 else {
            throw KeepProblem.unreadable(path)
        }
    }
}

final class StoreLock: @unchecked Sendable {
    private var file: Int32

    init(_ path: String) throws {
        file = Darwin.open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw KeepProblem.unreadable(path) }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            close(file)
            file = -1
            throw KeepProblem.busy
        }
    }

    func release() {
        guard file >= 0 else { return }
        flock(file, LOCK_UN)
        close(file)
        file = -1
    }

    deinit { release() }
}
