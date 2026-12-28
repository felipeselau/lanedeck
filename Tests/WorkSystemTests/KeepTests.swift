import Foundation
import Testing
import WorkCore
@testable import WorkSystem

func picture(of folder: String) throws -> [String: String] {
    var found: [String: String] = [:]
    for case let name as String in try #require(FileManager.default.enumerator(atPath: folder)) where name != ".git" {
        let path = folder + "/" + name
        let item = try #require(DiskPath.information(path))
        let mode = String(item.st_mode, radix: 8)
        switch item.st_mode & S_IFMT {
        case S_IFLNK: found[name] = mode + " to " + (try FileManager.default.destinationOfSymbolicLink(atPath: path))
        case S_IFDIR: found[name] = mode
        default: found[name] = mode + " " + (FileManager.default.contents(atPath: path) ?? Data("?".utf8)).base64EncodedString()
        }
        let size = getxattr(path, "user.note", nil, 0, 0, XATTR_NOFOLLOW)
        if size > 0 { found[name]? += " note \(size)" }
    }
    return found
}

extension GitSandbox {
    func furnished(_ branch: String = "topic", folder: String? = nil) throws -> String {
        let path = try merged(branch, folder: folder)
        try write("secret", to: path + "/.env")
        chmod(path + "/.env", 0o600)
        try write("#!/bin/sh\n", to: path + "/data/bin/run")
        chmod(path + "/data/bin/run", 0o755)
        try write("é", to: path + "/data/ação/nota é.txt")
        try write("locked", to: path + "/data/closed/file")
        chmod(path + "/data/closed/file", 0o444)
        chmod(path + "/data/closed", 0o750)
        try write("", to: path + "/data/empty")
        try FileManager.default.createDirectory(atPath: path + "/data/hollow", withIntermediateDirectories: false)
        symlink("../.env", path + "/data/link")
        symlink("/nowhere/at/all", path + "/data/broken")
        symlink(app, path + "/data/outside")
        setxattr(path + "/data/empty", "user.note", "hello", 5, 0, 0)
        return path
    }

    func closer(_ store: LaneStore? = nil, reader: GitReader? = nil) -> WorktreeCloser {
        WorktreeCloser(reader: reader ?? self.reader, store: store ?? self.store)
    }

    func restorer(_ store: LaneStore? = nil, reader: GitReader? = nil) -> LaneRestorer {
        LaneRestorer(reader: reader ?? self.reader, store: store ?? self.store)
    }

    func close(_ path: String, _ store: LaneStore? = nil, reader: GitReader? = nil, branch: Bool = false) async throws -> WorktreeCloser.Outcome {
        let item = try await item(path, remote: proof())
        let review = await self.reader.reviewClose(of: item)
        try #require(review.isAllowed)
        return await closer(store, reader: reader).close(item, confirmed: review, removingBranch: branch)
    }

    func proof(_ branch: String = "topic") throws -> RemoteBranch? {
        guard try git(["log", "-1", "--format=%s", "main"], in: app) == "Squashed" else { return nil }
        return RemoteBranch(pullRequest: PullRequest(
            number: 1, title: "", url: URL(string: "https://github.com/o/r/pull/1")!, state: .merged,
            head: try git(["rev-parse", branch], in: app), base: "main"
        ))
    }

    func closed(_ path: String) async throws -> KeptLane {
        #expect(try await close(path) == .closed(.untouched))
        #expect(!DiskPath.exists(path))
        return try #require(await store.lanes().first { $0.path == path })
    }

    func store(stoppingAt stage: KeepStage) -> LaneStore {
        var store = store
        store.pause = { if $0 == stage { throw Interruption() } }
        return store
    }

    var saved: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.root)) ?? []).filter { UUID(uuidString: String($0.prefix(36))) != nil }
    }
}

@Suite struct KeepRoundTripTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test func aRemovedLaneComesBackIdentical() async throws {
        let path = try box.furnished("ação/dois", folder: "pasta com espaço é")
        let before = try picture(of: path)
        #expect(before.count == 16)
        let lane = try await box.closed(path)
        #expect(lane.state == .closed)
        #expect(lane.kept.map(\.path) == [".env", "data"])
        #expect(await box.restorer().review(lane) == .success(RestorePlan()))
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(try picture(of: path) == before)
        #expect(try box.git(["rev-parse", "HEAD"], in: path) == lane.head)
        #expect(try box.git(["symbolic-ref", "HEAD"], in: path) == "refs/heads/ação/dois")
        #expect(try box.git(["status", "--porcelain"], in: path) == "")
        #expect(try box.git(["rev-parse", "--abbrev-ref", "@{u}"], in: path) == "origin/ação/dois")
        #expect(await box.store.lanes().map(\.state) == [.restored])
        #expect(try box.contents(of: box.store.files(lane.id)).count == 13)
    }

    @Test func theCopyIsPrivateAndOutOfTheBackup() async throws {
        let lane = try await box.closed(box.furnished())
        for folder in [box.store.root, box.store.folder(lane.id), box.store.files(lane.id)] {
            #expect(DiskPath.information(folder).map { $0.st_mode & 0o777 } == 0o700)
        }
        #expect(DiskPath.information(box.store.folder(lane.id) + "/record.json").map { $0.st_mode & 0o777 } == 0o600)
        #expect(try URL(fileURLWithPath: box.store.root).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(DiskPath.text(box.app + "/README") == "readme\n")
    }

    @Test func onlyWhatIsProvenToBeRecreatedIsLeftOut() async throws {
        let path = try box.merged("topic")
        try box.write("target/\n.build/\n.venv/\nnode_modules/\npackage.json\n", to: box.app + "/.git/info/exclude")
        for folder in ["node_modules", "target", ".build", ".venv"] { try box.write("1", to: path + "/" + folder + "/x") }
        let item = try await box.item(path)
        #expect(await box.reader.reviewClose(of: item).left.isEmpty)
        try box.write("{}", to: path + "/package.json")
        try box.write("home", to: path + "/.venv/pyvenv.cfg")
        let review = await box.reader.reviewClose(of: item)
        #expect(review.left.map(\.path) == [".venv", "node_modules"])
        #expect(review.left.map(\.recipe) == ["pyvenv.cfg", "package.json"])
        #expect(review.kept.map(\.path) == ["package.json", ".build", "target"])
        #expect(await box.closer().close(item, confirmed: review) == .closed(.untouched))
        let lane = try #require(await box.store.lanes().first)
        #expect(lane.left.count == 2)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(DiskPath.exists(path + "/target/x"))
        #expect(!DiskPath.exists(path + "/node_modules"))
    }

    @Test func aLaneWithoutIgnoredFilesCanAlsoComeBack() async throws {
        let path = try box.merged("topic")
        let lane = try await box.closed(path)
        #expect(lane.kept.isEmpty)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(DiskPath.text(path + "/feature.txt") == "topic\n")
    }

    @Test func ordinaryCommandsOnly() async throws {
        let path = try box.furnished()
        let reader = try box.wrapper("")
        #expect(try await box.close(path, reader: reader) == .closed(.untouched))
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer(reader: reader).restore(lane.id, confirmed: RestorePlan()) == nil)
        let changing = box.calls.filter { $0.contains("worktree remove") || $0.contains("worktree add") }
        #expect(changing.count == 2)
        #expect(!box.calls.contains { $0.contains("--force") || $0.contains(" -f") || $0.contains("fetch") || $0.contains("prune") })
    }

    @Test func hooksDoNotRun() async throws {
        let marker = box.root + "/ran"
        for folder in [box.app + "/.git/hooks", box.root + "/hooks"] {
            try box.write("#!/bin/sh\ntouch '\(marker)'\n", to: folder + "/post-checkout")
            chmod(folder + "/post-checkout", 0o755)
        }
        let lane = try await box.closed(box.furnished())
        try? FileManager.default.removeItem(atPath: marker)
        try box.git(["config", "core.hooksPath", box.root + "/hooks"], in: box.app)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(!DiskPath.exists(marker))
    }

    @Test func largeFilesAndSubmodulesAreAnnouncedAndNeverFetched() async throws {
        let marker = box.root + "/filtered"
        let path = try box.started("topic")
        try box.write("*.bin filter=lfs\n", to: path + "/.gitattributes")
        let pointer = "version https://git-lfs.github.com/spec/v1\noid sha256:\(String(repeating: "a", count: 64))\nsize 9\n"
        try box.write(pointer, to: path + "/big.bin")
        try box.git(["update-index", "--add", "--cacheinfo", "160000,\(String(repeating: "b", count: 40)),lib"], in: path)
        try FileManager.default.createDirectory(atPath: path + "/lib", withIntermediateDirectories: false)
        try box.git(["add", ".gitattributes", "big.bin"], in: path)
        try box.git(["commit", "-q", "-m", "Large"], in: path)
        try box.git(["push", "-q", "-u", "origin", "topic"], in: path)
        try box.merge("topic")
        let lane = try await box.closed(path)
        #expect(lane.limits == [.largeFiles(1), .submodules(1)])
        for name in ["smudge", "process"] { try box.git(["config", "filter.lfs." + name, "touch '\(marker)'; cat"], in: box.app) }
        try box.git(["config", "filter.lfs.required", "true"], in: box.app)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(DiskPath.text(path + "/big.bin") == pointer)
        #expect(!DiskPath.exists(marker))
        #expect(DiskPath.isRealDirectory(path + "/lib"))
    }
}

@Suite struct KeepFailureTests {
    let box: GitSandbox
    let path: String
    let before: [String: String]
    init() throws {
        box = try GitSandbox()
        path = try box.furnished()
        before = try picture(of: path)
    }

    private func isUntouched(sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(try picture(of: path) == before, sourceLocation: sourceLocation)
        #expect(try box.git(["worktree", "list"], in: box.app).contains(path), sourceLocation: sourceLocation)
    }

    @Test func aFullDiskRemovesNothing() async throws {
        let image = box.root + "/small.dmg"
        let mount = box.root + "/small"
        func tool(_ arguments: [String]) throws {
            let process = try Process.run(URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: arguments + ["-quiet"])
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try tool(["create", "-size", "8m", "-fs", "HFS+", "-volname", "small", image])
        try tool(["attach", "-nobrowse", "-mountpoint", mount, image])
        defer { try? tool(["detach", mount]) }
        let store = LaneStore(root: URL(fileURLWithPath: mount + "/kept"))
        let block = Data((0..<(1 << 20)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        for number in 0..<12 { try block.write(to: URL(fileURLWithPath: path + "/data/block\(number)")) }
        let full = try picture(of: path)
        #expect(try await box.close(path, store) == .notKept(.noSpace))
        #expect(try picture(of: path) == full)
        #expect(await store.lanes().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.root) == ["lock"])
        for number in 0..<12 { try FileManager.default.removeItem(atPath: path + "/data/block\(number)") }
        #expect(try await box.close(path, store) == .closed(.untouched))
        let lane = try #require(await store.lanes().first)
        #expect(await box.restorer(store).restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(try picture(of: path) == before)
    }

    @Test func aFileThatCannotBeReadRemovesNothing() async throws {
        chmod(path + "/data/bin/run", 0)
        #expect(try await box.close(path) == .notKept(.unreadable("data/bin/run")))
        #expect(DiskPath.exists(path + "/feature.txt"))
        #expect(box.saved.isEmpty)
    }

    @Test func aPlaceThatCannotBeWrittenRemovesNothing() async throws {
        try FileManager.default.createDirectory(atPath: box.root + "/support", withIntermediateDirectories: false)
        chmod(box.root + "/support", 0o500)
        defer { chmod(box.root + "/support", 0o700) }
        guard case .notKept = try await box.close(path) else { Issue.record("closed"); return }
        try isUntouched()
    }

    @Test(arguments: [KeepStage.copying, .copied, .prepared, .reviewed])
    func aFileChangedDuringTheCopyRemovesNothing(_ stage: KeepStage) async throws {
        var store = box.store
        let path = path
        store.pause = { now in
            guard now == stage else { return }
            var times = [timespec(tv_sec: 1, tv_nsec: 0), timespec(tv_sec: 1, tv_nsec: 0)]
            utimensat(AT_FDCWD, path + "/.env", &times, 0)
            try Data("SECRET".utf8).write(to: URL(fileURLWithPath: path + "/.env"))
            chmod(path + "/.env", 0o600)
            utimensat(AT_FDCWD, path + "/.env", &times, 0)
        }
        let outcome = try await box.close(path, store)
        if stage == .copying {
            #expect(outcome == .closed(.untouched))
            let lane = try #require(await store.lanes().first)
            #expect(DiskPath.text(store.files(lane.id) + "/.env") == "SECRET")
        } else {
            #expect(outcome == .notKept(.changed))
            #expect(DiskPath.text(path + "/.env") == "SECRET")
            #expect(box.saved.isEmpty)
        }
    }

    @Test(arguments: ["new", "gone", "mode", "work"])
    func anyOtherChangeAfterTheCopyRemovesNothing(_ change: String) async throws {
        var store = box.store
        let path = path
        store.pause = { stage in
            guard stage == .prepared else { return }
            switch change {
            case "new": try Data("1".utf8).write(to: URL(fileURLWithPath: path + "/data/late"))
            case "gone": try FileManager.default.removeItem(atPath: path + "/data/link")
            case "mode": chmod(path + "/data/bin/run", 0o700)
            default: try Data("1".utf8).write(to: URL(fileURLWithPath: path + "/untracked.txt"))
            }
        }
        #expect(try await box.close(path, store) == .notKept(.changed))
        #expect(DiskPath.exists(path + "/feature.txt"))
        #expect(box.saved.isEmpty)
    }

    @Test func aDamagedCopyRemovesNothing() async throws {
        var store = box.store
        let root = store.root
        store.pause = { stage in
            guard stage == .copied, let id = try FileManager.default.contentsOfDirectory(atPath: root).first(where: { $0.count == 36 }) else { return }
            try Data("broken".utf8).write(to: URL(fileURLWithPath: root + "/" + id + "/files/.env"))
        }
        #expect(try await box.close(path, store) == .notKept(.changed))
        try isUntouched()
    }

    @Test func gitRefusingKeepsTheFolderAndDropsTheCopy() async throws {
        let reader = try box.wrapper("case \"$*\" in *'worktree remove'*) echo no >&2; exit 1;; esac")
        #expect(try await box.close(path, reader: reader) == .failed("no"))
        try isUntouched()
        #expect(box.saved.isEmpty)
    }

    @Test func aRemovalThatStopsHalfwayKeepsTheCopy() async throws {
        let reader = try box.wrapper("case \"$*\" in *'worktree remove'*) rm '\(path)/.env'; exit 1;; esac")
        #expect(try await box.close(path, reader: reader) == .interrupted)
        let lane = try #require(await box.store.lanes().first)
        #expect(lane.state == .interrupted)
        #expect(DiskPath.text(box.store.files(lane.id) + "/.env") == "secret")
        await box.store.tidy(with: box.reader)
        #expect(box.saved.count == 1)
    }

    @Test(arguments: [KeepStage.copying, .copied, .prepared, .reviewed])
    func stoppingBeforeTheRemovalLeavesTheFolderAndNoRecordAfterTheNextStart(_ stage: KeepStage) async throws {
        #expect(try await box.close(path, box.store(stoppingAt: stage)) != .closed(.untouched))
        try isUntouched()
        #expect(box.saved.count == 1)
        #expect(await box.store.lanes().isEmpty)
        await box.store.tidy(with: box.reader)
        #expect(box.saved.isEmpty)
        try isUntouched()
    }

    @Test func stoppingRightAfterTheRemovalKeepsTheCopy() async throws {
        #expect(try await box.close(path, box.store(stoppingAt: .removed)) == .interrupted)
        #expect(!DiskPath.exists(path))
        await box.store.tidy(with: box.reader)
        let lane = try #require(await box.store.lanes().first)
        #expect(lane.state == .closed)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(try picture(of: path) == before)
    }

    @Test func aHalfRemovedFolderFoundAtStartKeepsTheCopy() async throws {
        _ = try await box.close(path, box.store(stoppingAt: .reviewed))
        try FileManager.default.removeItem(atPath: path + "/.env")
        await box.store.tidy(with: box.reader)
        #expect(await box.store.lanes().map(\.state) == [.interrupted])
    }

    @Test func aFolderThatVanishedDuringTheCopyKeepsWhatWasCopied() async throws {
        _ = try await box.close(path, box.store(stoppingAt: .copied))
        try FileManager.default.removeItem(atPath: path)
        await box.store.tidy(with: box.reader)
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer().review(lane) == .failure(.copyIncomplete))
        #expect(DiskPath.text(box.store.files(lane.id) + "/.env") == "secret")
    }

    @Test func aSecondAppWaitsForTheFirst() async throws {
        let lock = try box.store.lock()
        #expect(try await box.close(path) == .notKept(.busy))
        lock.release()
        try isUntouched()
    }
}

@Suite struct RestoreRefusalTests {
    let box: GitSandbox
    let path: String
    let lane: KeptLane
    init() async throws {
        box = try GitSandbox()
        path = try box.furnished()
        lane = try await box.closed(path)
    }

    private func refuses(_ problem: RestoreProblem, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let refs = try box.git(["for-each-ref"], in: box.app)
        let trees = try box.git(["worktree", "list"], in: box.app)
        #expect(await box.restorer().review(lane) == .failure(problem), sourceLocation: sourceLocation)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == problem, sourceLocation: sourceLocation)
        #expect(try box.git(["for-each-ref"], in: box.app) == refs, sourceLocation: sourceLocation)
        #expect(try box.git(["worktree", "list"], in: box.app) == trees, sourceLocation: sourceLocation)
        #expect(await box.store.lanes().map(\.state) == [.closed], sourceLocation: sourceLocation)
    }

    @Test func somethingInThePlace() async throws {
        try box.write("mine", to: path + "/note")
        try await refuses(.pathTaken)
        #expect(try box.contents(of: path) == ["note": Data("mine".utf8)])
        try FileManager.default.removeItem(atPath: path)
        symlink(box.app, path)
        try await refuses(.pathTaken)
        unlink(path)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        #expect(await box.restorer().review(lane) == .success(RestorePlan()))
    }

    @Test func aBranchOpenSomewhereElse() async throws {
        try box.git(["worktree", "add", "-q", box.root + "/other", "topic"], in: box.app)
        try await refuses(.branchInUse(box.root + "/other"))
    }

    @Test func aBranchThatMoved() async throws {
        try box.git(["branch", "-f", "topic", "main"], in: box.app)
        try await refuses(.branchMoved)
    }

    @Test func aRepositoryOrCopyThatIsGone() async throws {
        try FileManager.default.removeItem(atPath: box.store.files(lane.id) + "/.env")
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == .copyDamaged)
        #expect(!DiskPath.exists(path))
        try FileManager.default.moveItem(atPath: box.app, toPath: box.app + "-moved")
        #expect(await box.restorer().review(lane) == .failure(.repositoryMissing))
    }

    @Test func aCommitThatNoLongerExists() async throws {
        var lost = lane
        lost.head = String(repeating: "c", count: 40)
        try box.git(["branch", "-D", "topic"], in: box.app)
        #expect(await box.restorer().review(lost) == .failure(.commitMissing))
    }

    @Test func aDeletedBranchIsMadeAgainOnlyAfterSayingSo() async throws {
        try box.git(["branch", "-D", "topic"], in: box.app)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == .changed)
        #expect(!DiskPath.exists(path))
        let plan = RestorePlan(recreatesBranch: true)
        #expect(await box.restorer().review(lane) == .success(plan))
        #expect(await box.restorer().restore(lane.id, confirmed: plan) == nil)
        #expect(try box.git(["rev-parse", "topic"], in: box.app) == lane.head)
    }

    @Test(arguments: [KeepStage.restoring, .added, .filled])
    func aRestoreThatStoppedCanContinue(_ stage: KeepStage) async throws {
        #expect(await box.restorer(box.store(stoppingAt: stage)).restore(lane.id, confirmed: RestorePlan()) != nil)
        await box.store.tidy(with: box.reader)
        let stopped = try #require(await box.store.lanes().first)
        #expect(stopped.state == .restoring)
        if stage == .added {
            try box.write("secret", to: path + "/.env")
            chmod(path + "/.env", 0o600)
            try FileManager.default.createDirectory(atPath: path + "/data", withIntermediateDirectories: false)
        }
        let plan = RestorePlan(isContinuing: stage != .restoring)
        #expect(await box.restorer().review(stopped) == .success(plan))
        #expect(await box.restorer().restore(lane.id, confirmed: plan) == nil)
        #expect(DiskPath.text(path + "/data/ação/nota é.txt") == "é")
        #expect(DiskPath.information(path + "/data/closed").map { $0.st_mode & 0o777 } == 0o750)
    }

    @Test func nothingIsOverwritten() async throws {
        #expect(await box.restorer(box.store(stoppingAt: .added)).restore(lane.id, confirmed: RestorePlan()) != nil)
        try box.write("mine", to: path + "/.env")
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan(isContinuing: true)) == .filesInTheWay([".env"]))
        #expect(DiskPath.text(path + "/.env") == "mine")
        #expect(DiskPath.text(box.store.files(lane.id) + "/.env") == "secret")
    }

    @Test func aFailedAddLeavesTheLaneAsItWas() async throws {
        let reader = try box.wrapper("case \"$*\" in *'worktree add'*) echo no >&2; exit 1;; esac")
        #expect(await box.restorer(reader: reader).restore(lane.id, confirmed: RestorePlan()) == .other("no"))
        #expect(await box.store.lanes().map(\.state) == [.closed])
        #expect(!DiskPath.exists(path))
    }

    @Test func aLeftoverOfTheSameLaneInGitDoesNotBlockIt() async throws {
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        try FileManager.default.removeItem(atPath: path)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan()) == nil)
        #expect(DiskPath.text(path + "/.env") == "secret")
    }

    @Test func copiesExpireAfterThirtyDaysButNeverDuringARestore() async throws {
        var later = box.store
        let date = lane.date
        later.now = { date.addingTimeInterval(30 * 86400 - 1) }
        await later.tidy(with: box.reader)
        #expect(box.saved.count == 1)
        later.now = { date.addingTimeInterval(30 * 86400) }
        let lock = try box.store.lock()
        await later.tidy(with: box.reader)
        #expect(box.saved.count == 1)
        lock.release()
        #expect(await box.restorer(box.store(stoppingAt: .added)).restore(lane.id, confirmed: RestorePlan()) != nil)
        await later.tidy(with: box.reader)
        #expect(box.saved.count == 1)
        #expect(await box.store.erase(lane.id) == .busy)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan(isContinuing: true)) == nil)
        await later.tidy(with: box.reader)
        #expect(box.saved.isEmpty)
        #expect(DiskPath.text(path + "/.env") == "secret")
    }

    @Test func erasingRemovesOnlyThatCopy() async throws {
        let other = try await box.closed(box.furnished("second"))
        #expect(await box.store.erase(lane.id) == nil)
        #expect(await box.store.lanes().map(\.id) == [other.id])
        #expect(box.saved == [other.id.uuidString])
    }
}
