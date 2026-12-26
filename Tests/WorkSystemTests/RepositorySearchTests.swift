import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct RepositorySearchTests {
    let box: GitSandbox
    var home: String { box.root + "/home" }

    init() throws {
        box = try GitSandbox(empty: true)
        try FileManager.default.createDirectory(atPath: box.root + "/home", withIntermediateDirectories: true)
    }

    private func make(_ folder: String) throws {
        try FileManager.default.createDirectory(atPath: box.root + folder, withIntermediateDirectories: true)
        try box.git(["init", "-q"], in: box.root + folder)
    }

    private func names(personal: Bool = false, chosen: [String] = [], known: [String] = []) async -> [String] {
        let search = RepositorySearch(home: home, includesPersonalFolders: personal, chosen: chosen, known: known)
        return await box.reader.repositories(in: search).map(\.name).sorted()
    }

    @Test func findsRepositoriesAnywhereInTheHomeFolder() async throws {
        for name in ["one", "code/two", "work/client/apps/three"] { try make("/home/" + name) }
        #expect(await names() == ["one", "three", "two"])
    }

    @Test func leavesOutPrivateMediaHiddenAndGeneratedFolders() async throws {
        for name in ["Library/a", "Pictures/b", "Music/c", ".cache/d", "code/node_modules/e", "code/Caches/f", "Applications/g"] {
            try make("/home/" + name)
        }
        try make("/elsewhere")
        try FileManager.default.createSymbolicLink(atPath: home + "/link", withDestinationPath: box.root + "/elsewhere")
        #expect(await names() == [])
    }

    @Test func foldersThatNeedPermissionAreReadOnlyWhenIncluded() async throws {
        for name in ["Desktop/a", "Documents/b", "Downloads/c", "Library/Mobile Documents/com~apple~CloudDocs/d"] {
            try make("/home/" + name)
        }
        let store = home + "/Documents/b/.git"
        #expect(await names(known: [store]) == [])
        #expect(await names(personal: true) == ["a", "b", "c", "d"])
        #expect(await names(chosen: [home + "/Documents"]) == ["b"])
    }

    @Test func aLinkedWorktreeInAPersonalFolderIsNotRead() async throws {
        try make("/home/code/app")
        try box.commit("First", in: home + "/code/app")
        try box.git(["worktree", "add", "-q", "-b", "fix", home + "/Desktop/app-fix"], in: home + "/code/app")
        var search = RepositorySearch(home: home)
        let repository = try #require(await box.reader.repositories(in: search).first)
        let closed = try await box.reader.state(of: repository, in: search)
        #expect(closed.branches.compactMap(\.worktree?.path) == [home + "/code/app"])
        search.includesPersonalFolders = true
        #expect(try await box.reader.state(of: repository, in: search).branches.compactMap(\.worktree).count == 2)
    }

    @Test func aGitLinkIntoAPersonalFolderIsNotFollowed() async throws {
        try make("/home/Documents/app")
        try box.commit("First", in: home + "/Documents/app")
        try box.git(["worktree", "add", "-q", "-b", "fix", home + "/code/fix"], in: home + "/Documents/app")
        try FileManager.default.createDirectory(atPath: home + "/code/linked", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: home + "/code/linked/.git", withDestinationPath: home + "/Documents/app/.git")
        #expect(await names() == [])
        #expect(await names(personal: true) == ["app"])
    }

    @Test func otherVolumesAreReadOnlyWhenChosen() {
        #expect(!RepositorySearch(home: home, includesPersonalFolders: true).allows("/Volumes/Disk/app"))
        #expect(RepositorySearch(home: home, chosen: ["/Volumes/Disk"]).allows("/Volumes/Disk/app"))
    }

    @Test func aPersonalFolderThatCannotBeReadIsReported() throws {
        let folder = home + "/Desktop"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        #expect(RepositorySearch(home: home, includesPersonalFolders: true).deniedFolders() == [folder])
        #expect(RepositorySearch(home: home).deniedFolders() == [])
    }

    @Test func aRepositoryInTheHomeFolderItselfDoesNotHideTheOthers() async throws {
        try make("/home")
        try make("/home/code/app")
        #expect(await names() == ["app"])
    }

    @Test func rememberedRepositoriesStayWhileTheyExist() async throws {
        try make("/outside/app")
        let store = box.root + "/outside/app/.git"
        #expect(await names(known: [store, box.root + "/gone/.git"]) == ["app"])
        try FileManager.default.removeItem(atPath: box.root + "/outside")
        #expect(await names(known: [store]) == [])
    }

    @Test func aFolderLeadsToTheRepositoryAroundIt() async throws {
        try make("/outside/app")
        try make("/home/Documents/private")
        for folder in ["/outside/app/src/deep", "/home/Documents/private/src", "/outside/plain"] {
            try FileManager.default.createDirectory(atPath: box.root + folder, withIntermediateDirectories: true)
        }
        let search = RepositorySearch(home: home)
        #expect(await box.reader.repository(containing: box.root + "/outside/app/src/deep", in: search)?.name == "app")
        #expect(await box.reader.repository(containing: box.root + "/outside/plain", in: search) == nil)
        #expect(await box.reader.repository(containing: home + "/Documents/private/src", in: search) == nil)
        #expect(await box.reader.repository(containing: home, in: search) == nil)
    }
}
