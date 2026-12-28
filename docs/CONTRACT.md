# Interfaces between modules

`WorkCore` holds values and decisions, with no I/O. `WorkSystem` reads the Mac and acts on it. `WorkApp` is the interface.
The types in `Sources/WorkCore/{Model,CloseReview}.swift` are fixed. All paths are absolute, with symlinks resolved.

## WorkSystem/Git

```swift
public struct GitReader: Sendable {
    public init?(git: URL? = nil)              // nil when no usable Git is installed; never triggers the "install developer tools" dialog
    public func repositories(in roots: [URL]) async -> [Repository]
    public func repositories(in search: RepositorySearch) async -> [Repository]
    public func repository(containing path: String, in search: RepositorySearch) async -> Repository?
    public func state(of repository: Repository) async throws -> RepositoryState
    public func reviewClose(of item: WorkItem) async -> CloseReview      // always fresh, read only
}
public struct WorktreeCloser: Sendable {
    public init(reader: GitReader)
    public enum Outcome: Equatable, Sendable { case closed, refused(CloseReview), failed(String) }
    public func close(_ item: WorkItem, confirmed review: CloseReview) async -> Outcome
}
```

- `state` lists every branch that has a worktree (detached ones too, with `name == nil`), and local branches without one that are not integrated and either had a commit in the last 30 days or have commits that are on no remote. It includes the default branch only when it has a worktree.
- `integration` here is what Git alone can prove against the REMOTE default branch. `unstarted` when the branch head is in the default branch and the reflog shows no commit made on it.
- `unpushed`: against the upstream; with no upstream, or one that is gone, commits that are on no remote-tracking branch. With no remote at all, 0 (`hasRemote` tells).
- `reviewClose` accepts a merged pull request (from `item.remote`) as proof of integration and of push only when its base is the default branch and its `head` equals the head just read.
- `close` reviews again and refuses if anything in the review differs from `confirmed`, then runs `git worktree remove` without `--force`.

## WorkSystem/Servers

```swift
public actor ServerScanner {
    public init()
    public struct Reading: Sendable { public var servers: [LocalServer]; public var tools: [LocalServer] }
    public func scan(inside directories: [String]) -> Reading      // cpu is nil on the first reading of a process
}
public struct ServerStopper: Sendable {
    public init()
    public enum Outcome: Equatable, Sendable { case stopped, stillRunning, changed, notAllowed }
    public func stop(_ server: LocalServer, force: Bool = false, patience: TimeInterval = 5) async -> Outcome
}
```

- `changed`: PID, start time, command, working directory or port no longer match, so nothing was signalled.
- `force` sends SIGKILL, after the same check. The interface offers it only after `stillRunning`, with its own confirmation.

## WorkSystem/Agents

```swift
public protocol AgentProbe: Sendable { func reading(near directories: [String], thorough: Bool) async -> AgentReading }
public struct AgentReader: Sendable {
    public init(probes: [any AgentProbe]? = nil)        // nil = one probe per agent this Mac can have
    public func reading(near directories: [String], thorough: Bool) async -> AgentReading   // isComplete is false when a probe did not answer
}
```

- `near` is inside one of the directories, or a folder above one. A session opened above the repositories belongs to no branch and is listed apart.
- `ClaudeCodeProbe` runs `claude agents --json`, the documented way to read sessions from outside. It joins the answer with live processes by PID. With `thorough: false` it runs the command only when a `claude` process of this person has its working directory inside one of the directories.
- `AgentReader` adds each agent's identity (PID, start and command) and host: an app, a named session such as tmux or ssh, or unknown. `AgentLocator.app(of:)` checks the identity and climbs again right before the app is brought to the front, and gives nothing if either changed. It needs no Accessibility permission and sends no Apple Events.
- Every other agent is only `open`: a process and its working directory. That does not prove work.
- It never reads an agent's files or conversations, and never installs a hook or changes a setting.

## WorkSystem/Usage

```swift
public actor ClaudeUsageReader {
    public init(projects: URL? = nil)                    // default ~/.claude/projects
    public func usage(ofSession id: String) -> SessionUsage?   // nil = unavailable, never a made-up zero
}
```

- The one place that opens Claude Code's session files, whose format is not promised to be stable. It decodes identifiers, model and token counts only. Conversation text is never decoded, kept, logged or shown. `~/.claude/jobs` is never opened.
- Money is an estimate from list prices in `WorkCore/ModelPrices.swift`, which carries the date they were checked. An unknown model gives tokens and no estimate.

## WorkSystem/GitHub

```swift
public struct GitHubReader: Sendable {
    public init(gh: URL? = nil)
    public enum Access: Equatable, Sendable { case ready, notInstalled, signedOut }
    public func access() async -> Access
    public enum Problem: Error, Equatable, Sendable { case notInstalled, signedOut, noAccess, offline, rateLimited, other(String) }
    public func branches(_ names: [String], in repository: GitHubSlug) async throws -> [String: RemoteBranch]
}
```

```swift
public struct ReleaseReader: Sendable {
    public init(load: Load? = nil)
    public enum Answer: Equatable, Sendable { case latest(AppVersion), nothing, unreachable }
    public func latest(of repository: GitHubSlug) async -> Answer
}
```

- `ReleaseReader` is the one place that goes online without `gh`: one GET, no cookies, no cache, no token. `unreachable` means that the request never left, so it can be tried again before a day passes. Drafts, prereleases and tags that are not plain versions are `nothing`.
- `AppUpdate` asks at most once a day, only after the introduction and only when the setting is on. It opens the release page and never downloads.
- The repository's address is only in `Info.plist`, as `SourceRepository`.

## WorkApp notifications

- `AlertWatch` compares each complete reading with the one before. What was already so in the first reading is never told, so reopening the app repeats nothing. An incomplete reading of agents is skipped.
- One notification per agent, replaced when its state changes and taken away when it is no longer waiting. Failed checks are told once per commit.
- `Notifier` is the only user of `UNUserNotificationCenter`. It asks for permission only when a kind is turned on, and shows branch, repository and state, nothing else.

## WorkCore decisions

```swift
public enum WorkList { public static func items(_ states: [RepositoryState], remote: [GitHubSlug: [String: RemoteBranch]], servers: [LocalServer], agents: [AgentPresence]) -> [WorkItem]
    public static func groups(_ states: [RepositoryState], remote: [GitHubSlug: [String: RemoteBranch]], servers: [LocalServer], agents: [AgentPresence], now: Date) -> [RepositoryGroup] }
public enum ActivityPeriod: String { case today, threeDays, sevenDays, thirtyDays, always }
extension RepositoryGroup { var isUnsaved: Bool; func fits(_ period: ActivityPeriod, now: Date, calendar: Calendar) -> Bool }
public enum RepositoryNames { public static func distinct(_ repositories: [Repository]) -> [Repository.ID: String] }
extension WorkItem { public var nextStep: NextStep; public var section: WorkSection }
```
