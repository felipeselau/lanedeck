import Darwin
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct AgentHostTests {
    private static let terminal = HostApp(pid: 10, bundle: "com.apple.Terminal", name: "Terminal")

    private func link(_ parent: pid_t, _ name: String, at seconds: UInt64 = 100) -> ProcessLink {
        ProcessLink(parent: parent, start: ProcessStart(seconds: seconds, microseconds: 0), name: name)
    }

    private func finder(_ tree: [pid_t: ProcessLink], apps: [HostApp] = [terminal], running: HostApp? = nil) -> AgentHostFinder {
        AgentHostFinder(
            link: { tree[$0] }, app: { pid in apps.first { $0.pid == pid } }, running: { $0 == running?.bundle ? running : nil }
        )
    }

    private var inTerminal: [pid_t: ProcessLink] {
        [10: link(1, "Terminal", at: 1), 20: link(10, "login", at: 2), 30: link(20, "zsh", at: 3), 40: link(30, "claude", at: 4)]
    }

    @Test func climbsThroughTheShellAndLoginToTheApp() {
        #expect(finder(inTerminal).host(of: 40) == .app(Self.terminal))
    }

    @Test func helpersInsideAnEditorLeadToTheEditor() {
        let editor = HostApp(pid: 5, bundle: "com.microsoft.VSCode", name: "Code")
        let tree: [pid_t: ProcessLink] = [5: link(1, "Code"), 6: link(5, "Code Helper (Plugin)"), 7: link(6, "zsh"), 8: link(7, "claude")]
        #expect(finder(tree, apps: [editor]).host(of: 8) == .app(editor))
    }

    @Test(arguments: [("tmux", "tmux"), ("SCREEN", "screen"), ("zellij", "zellij"), ("sshd-session", "ssh"), ("mosh-server", "mosh")])
    func aSessionWithoutAnAppIsNamed(_ process: String, _ name: String) {
        let tree: [pid_t: ProcessLink] = [50: link(1, process), 51: link(50, "zsh"), 52: link(51, "claude")]
        #expect(finder(tree).host(of: 52) == .session(name))
    }

    @Test func tmuxStartedFromATerminalIsStillTmux() {
        var tree = inTerminal
        tree[31] = link(30, "tmux", at: 5)
        tree[32] = link(31, "zsh", at: 6)
        tree[33] = link(32, "claude", at: 7)
        #expect(finder(tree).host(of: 33) == .session("tmux"))
    }

    @Test func iTermIsFoundThroughItsSessionServer() {
        let iterm = HostApp(pid: 90, bundle: "com.googlecode.iterm2", name: "iTerm2")
        let tree: [pid_t: ProcessLink] = [60: link(1, "iTermServer-3.5.4"), 61: link(60, "zsh"), 62: link(61, "claude")]
        #expect(finder(tree, running: iterm).host(of: 62) == .app(iterm))
        #expect(finder(tree).host(of: 62) == .unknown)
    }

    @Test func aBackgroundOrMissingProcessHasNoApp() {
        #expect(finder([70: link(1, "claude")]).host(of: 70) == .unknown)
        #expect(finder([:]).host(of: 70) == .unknown)
        #expect(finder([70: link(71, "claude")]).host(of: 70) == .unknown)
    }

    @Test func aParentYoungerThanItsChildIsAReusedNumber() {
        var tree = inTerminal
        tree[10]?.start.seconds = 50
        #expect(finder(tree).host(of: 40) == .unknown)
    }

    @Test func aLoopInTheTreeEnds() {
        #expect(finder([80: link(81, "a"), 81: link(80, "b")]).host(of: 80) == .unknown)
    }

    @Test func theAppIsGivenOnlyWhileTheAgentIsTheSameProcess() {
        let identity = ProcessIdentity(pid: 40, startSeconds: 4, startMicroseconds: 0, command: "claude")
        let agent = AgentLocator(finder: finder(inTerminal), identity: { _ in identity })
            .placed(AgentPresence(kind: .claudeCode, activity: .open, workingDirectory: "/a", pid: 40))
        #expect(agent.host == .app(Self.terminal))
        func app(_ tree: [pid_t: ProcessLink], apps: [HostApp] = [Self.terminal], _ change: (inout ProcessIdentity) -> Void = { _ in }) -> HostApp? {
            var now = identity
            change(&now)
            let current = now
            return AgentLocator(finder: finder(tree, apps: apps), identity: { _ in current }).app(of: agent)
        }
        #expect(app(inTerminal) == Self.terminal)
        #expect(app(inTerminal) { $0.startSeconds = 9 } == nil)
        #expect(app(inTerminal) { $0.command = "vim" } == nil)
        #expect(app([:]) == nil)
        #expect(app(inTerminal, apps: [HostApp(pid: 10, bundle: "other", name: "Other")]) == nil)
    }

    @Test func readsTheRealParent() throws {
        let own = try #require(ProcessTable.link(of: getpid()))
        #expect(own.parent == getppid())
        #expect(own.start == ProcessTable.start(of: getpid()))
        #expect(ProcessTable.link(of: 1)?.parent == 0)
    }
}
