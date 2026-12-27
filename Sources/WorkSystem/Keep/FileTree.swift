import CryptoKit
import Foundation
import WorkCore

struct TreeEntry: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case file, link, folder }

    var path: String
    var kind: Kind
    var mode: UInt16
    var bytes: UInt64 = 0
    var digest = ""
    var attributes = ""
    var isParent = false
}

struct FileTree: Equatable, Sendable {
    struct Stamp: Equatable, Sendable {
        var device: Int32
        var inode: UInt64
        var modified: [Int]
        var changed: [Int]
    }

    var entries: [TreeEntry] = []
    var stamps: [String: Stamp] = [:]

    var bytes: UInt64 { entries.reduce(0) { $0 + $1.bytes } }
    var own: [TreeEntry] { entries.filter { !$0.isParent } }

    static func read(_ tops: [String], in root: String) throws -> FileTree {
        var tree = FileTree()
        var parents: Set<String> = []
        for top in tops.sorted() {
            try check(top)
            var parent = DiskPath.parent(of: top)
            var above: [String] = []
            while !parent.isEmpty, parents.insert(parent).inserted {
                above.append(parent)
                parent = DiskPath.parent(of: parent)
            }
            for path in above.reversed() { try tree.add(path, in: root, isParent: true) }
            try tree.add(top, in: root)
        }
        return tree
    }

    static func check(_ path: String) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw KeepProblem.unreadable(path) }
    }

    private mutating func add(_ path: String, in root: String, isParent: Bool = false) throws {
        let full = root + "/" + path
        guard let found = DiskPath.information(full) else { throw KeepProblem.unreadable(path) }
        let mode = UInt16(found.st_mode & 0o7777)
        var entry = TreeEntry(path: path, kind: .folder, mode: mode, isParent: isParent)
        entry.attributes = try Self.attributes(of: full, named: path)
        if !isParent {
            stamps[path] = Stamp(
                device: found.st_dev, inode: found.st_ino, modified: [found.st_mtimespec.tv_sec, found.st_mtimespec.tv_nsec],
                changed: [found.st_ctimespec.tv_sec, found.st_ctimespec.tv_nsec]
            )
        }
        switch found.st_mode & S_IFMT {
        case S_IFDIR:
            entries.append(entry)
            guard !isParent else { return }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: full) else { throw KeepProblem.unreadable(path) }
            for name in names.sorted() { try add(path + "/" + name, in: root) }
        case S_IFREG where !isParent:
            entry.kind = .file
            entry.bytes = UInt64(max(0, found.st_size))
            entry.digest = try Self.digest(of: full, named: path)
            entries.append(entry)
        case S_IFLNK where !isParent:
            entry.kind = .link
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: full) else { throw KeepProblem.unreadable(path) }
            entry.digest = target
            entries.append(entry)
        case S_IFSOCK, S_IFIFO:
            stamps[path] = nil
        default:
            throw KeepProblem.unreadable(path)
        }
    }

    private static func digest(of path: String, named name: String) throws -> String {
        let file = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { throw KeepProblem.unreadable(name) }
        defer { close(file) }
        var hash = SHA256()
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let count = Darwin.read(file, &buffer, buffer.count)
            guard count >= 0 else { throw KeepProblem.unreadable(name) }
            if count == 0 { return hash.finalize().map { String(format: "%02x", $0) }.joined() }
            buffer.withUnsafeBytes { hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[..<count])) }
        }
    }

    private static let ofTheSystem: Set<String> = ["com.apple.provenance", "com.apple.macl"]

    private static func attributes(of path: String, named name: String) throws -> String {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { throw KeepProblem.unreadable(name) }
        guard size > 0 else { return "" }
        var list = [UInt8](repeating: 0, count: size)
        let filled = list.withUnsafeMutableBytes { listxattr(path, $0.baseAddress?.assumingMemoryBound(to: CChar.self), size, XATTR_NOFOLLOW) }
        guard filled >= 0 else { throw KeepProblem.unreadable(name) }
        let names = list.prefix(filled).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.filter { !ofTheSystem.contains($0) }
        guard !names.isEmpty else { return "" }
        var hash = SHA256()
        for key in names.sorted() {
            let length = getxattr(path, key, nil, 0, 0, XATTR_NOFOLLOW)
            guard length >= 0 else { throw KeepProblem.unreadable(name) }
            var value = [UInt8](repeating: 0, count: length)
            guard getxattr(path, key, &value, length, 0, XATTR_NOFOLLOW) == length else { throw KeepProblem.unreadable(name) }
            hash.update(data: Data("\(key)\u{0}\(length)\u{0}".utf8) + value)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

enum FileCopy {
    static let metadata = copyfile_flags_t(COPYFILE_ACL | COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_NOFOLLOW)

    static func copy(_ entries: [TreeEntry], from source: String, to target: String, through draft: String? = nil) throws -> [String] {
        var made: [String] = []
        var taken: [String] = []
        for entry in entries {
            try FileTree.check(entry.path)
            let destination = target + "/" + entry.path
            guard DiskPath.isRealDirectory(DiskPath.parent(of: destination)) else {
                taken.append(entry.path)
                continue
            }
            switch entry.kind {
            case .folder:
                let isNew = mkdir(destination, 0o700) == 0
                guard isNew || errno == EEXIST else { throw problem(entry.path) }
                if !DiskPath.isRealDirectory(destination) { taken.append(entry.path) } else if isNew || !entry.isParent { made.append(entry.path) }
            case .file, .link:
                let flags = copyfile_flags_t(COPYFILE_CLONE | COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
                let first = draft.map { DiskPath.parent(of: destination) + "/" + $0 } ?? destination
                if draft != nil { unlink(first) }
                if DiskPath.exists(destination) {
                    taken.append(entry.path)
                } else if copyfile(source + "/" + entry.path, first, nil, flags) != 0 {
                    let found = problem(entry.path)
                    if draft != nil { unlink(first) }
                    throw found
                } else if draft != nil, renamex_np(first, destination, UInt32(RENAME_EXCL)) != 0 {
                    let isTaken = errno == EEXIST
                    let found = problem(entry.path)
                    unlink(first)
                    guard isTaken else { throw found }
                    taken.append(entry.path)
                }
            }
        }
        for path in made.reversed() where copyfile(source + "/" + path, target + "/" + path, nil, metadata) != 0 { throw problem(path) }
        return taken
    }

    private static func problem(_ path: String) -> KeepProblem {
        switch errno {
        case ENOSPC, EDQUOT: .noSpace
        case EACCES, EPERM, ENOENT: .unreadable(path)
        default: .other(String(cString: strerror(errno)))
        }
    }
}
