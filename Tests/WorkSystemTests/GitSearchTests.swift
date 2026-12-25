import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct GitSearchTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox(empty: true) }

    func found(_ folders: String...) async -> [Repository] {
        await box.reader.repositories(in: folders.map { URL(fileURLWithPath: box.root + $0) })
    }

    func make(_ folder: String) throws {
        try FileManager.default.createDirectory(atPath: box.root + folder, withIntermediateDirectories: true)
        try box.git(["init", "-q"], in: box.root + folder)
        try box.commit("First", in: box.root + folder)
    }

    @Test func findsRepositoriesUpToFiveLevelsAndNotBelow() async throws {
        try make("/r/a/b/c/d/five")
        try make("/r/a/b/c/d/e/six")
        try make("/r/ação com espaço")
        #expect(Set(await found("/r").map(\.name)) == ["five", "ação com espaço"])
    }

    @Test func skipsGeneratedHiddenBundledLinkedAndNestedFolders() async throws {
        for name in ["node_modules", "Library", "Pods", "build", "DerivedData", "vendor", ".hidden", "Tool.app"] {
            try make("/r/\(name)/inner")
        }
        try make("/r/outer")
        try make("/r/outer/inner")
        try make("/elsewhere")
        try FileManager.default.createSymbolicLink(atPath: box.root + "/r/link", withDestinationPath: box.root + "/elsewhere")
        #expect(await found("/r").map(\.name) == ["outer"])
    }

    @Test func theRootItselfCanBeARepositoryAndOverlappingRootsGiveItOnce() async throws {
        try make("/r/build")
        #expect(await found("/r/build", "/r/build", "/r") == [Repository(commonDirectory: box.root + "/r/build/.git", name: "build")])
    }

    @Test func aLinkedWorktreeLeadsToItsMainRepositoryOutsideTheRoot() async throws {
        try make("/main/project")
        try box.git(["worktree", "add", "-q", "-b", "one", box.root + "/r/one"], in: box.root + "/main/project")
        try box.git(["worktree", "add", "-q", "-b", "two", box.root + "/r/two"], in: box.root + "/main/project")
        #expect(await found("/r") == [Repository(commonDirectory: box.root + "/main/project/.git", name: "project")])
    }

    @Test func aSubmoduleIsNotARepositoryOfItsOwn() async throws {
        try make("/library")
        try make("/super")
        try box.git(["submodule", "add", "-q", box.root + "/library", "part"], in: box.root + "/super")
        #expect(await found("/super/part") == [])
        #expect(await found("/super").map(\.name) == ["super"])
    }

    @Test(arguments: ["/r/tool.git", "/r/tool/.bare"])
    func aBareRepositoryWithLinkedWorktreesWorks(_ bare: String) async throws {
        try make("/seed")
        try box.git(["clone", "-q", "--bare", box.root + "/seed", box.root + bare], in: box.root)
        #expect(await found("/r") == [])
        try box.git(["worktree", "add", "-q", "-b", "one", box.root + "/r/one"], in: box.root + bare)
        let repositories = await found("/r")
        #expect(repositories == [Repository(commonDirectory: box.root + bare, name: "tool")])
        let state = try await box.reader.state(of: repositories[0])
        #expect(state.branch("one")?.worktree?.isMain == false)
        #expect(state.branches.compactMap(\.worktree).count == 1)
    }

    @Test func aGitFileThatPointsAtABareFolderWorks() async throws {
        try make("/seed")
        try box.git(["clone", "-q", "--bare", box.root + "/seed", box.root + "/r/tool/.bare"], in: box.root)
        try box.write("gitdir: ./.bare\n", to: box.root + "/r/tool/.git")
        try box.git(["worktree", "add", "-q", "-b", "one", box.root + "/r/tool/one"], in: box.root + "/r/tool")
        #expect(await found("/r").map(\.name) == ["tool"])
    }

    @Test func aBrokenGitFileOrAMissingRootIsIgnored() async throws {
        try box.write("gitdir: /nowhere/at/all\n", to: box.root + "/r/broken/.git")
        #expect(await found("/r", "/missing") == [])
    }
}

@Suite struct GitLocatorTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox(empty: true) }

    func program(_ path: String) throws -> URL {
        try box.write("#!/bin/sh\n", to: box.root + path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.root + path)
        return URL(fileURLWithPath: box.root + path)
    }

    @Test func prefersAnInstalledBinaryWithoutAskingForDeveloperTools() throws {
        let brew = try program("/brew/git")
        let shim = try program("/usr/git")
        #expect(GitLocator.find(installed: [brew], shim: shim, developerDirectory: { Issue.record("asked"); return nil }) == brew)
    }

    @Test func usesTheShimOnlyWhenTheDeveloperFolderHasGit() throws {
        let shim = try program("/usr/git")
        let alias = URL(fileURLWithPath: box.root + "/alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: shim)
        _ = try program("/tools/usr/bin/git")
        let tools = box.root + "/tools"
        #expect(GitLocator.find(installed: [alias], shim: shim, developerDirectory: { nil }) == nil)
        #expect(GitLocator.find(installed: [alias], shim: shim, developerDirectory: { "/nowhere" }) == nil)
        #expect(GitLocator.find(installed: [alias], shim: shim, developerDirectory: { tools }) == shim)
    }

    @Test func aGivenPathThatIsNotAProgramIsRefused() {
        #expect(GitReader(git: URL(fileURLWithPath: box.root + "/missing")) == nil)
        #expect(GitReader(git: URL(fileURLWithPath: box.root)) == nil)
    }
}
