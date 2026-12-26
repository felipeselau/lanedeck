import Foundation
import WorkCore

enum SampleWork {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let shop = GitHubSlug(owner: "acme", name: "storefront")
    static let api = GitHubSlug(owner: "acme", name: "orders-api")
    static let closing = CloseReview(
        path: "/Users/you/code/storefront-search", branch: "search-filters", head: "d4", blockers: [],
        ignored: [
            IgnoredEntry(path: ".env.local", isDirectory: false, bytes: 412),
            IgnoredEntry(path: ".next/", isDirectory: true, bytes: 88_400_000),
            IgnoredEntry(path: "node_modules/", isDirectory: true, bytes: 512_000_000),
        ]
    )
    static let blocked = CloseReview(
        path: closing.path, branch: "search-filters", head: "d4", blockers: [.untracked(2), .agentInUse(.claudeCode)], ignored: []
    )

    static func source() -> SampleSource {
        let source = SampleSource(
            states: [
                RepositoryState(
                    repository: Repository(commonDirectory: "/Users/you/code/storefront/.git", name: "storefront"),
                    defaultBranch: "main", hasRemote: true, github: shop,
                    branches: [
                        branch("checkout-pix", "a1", "Show the Pix code after the order", hours: 0.1, "/Users/you/code/storefront-pix") {
                            $0.worktree?.changed = 3
                        },
                        branch("cart-drawer", "b2", "Keep the cart open after adding an item", hours: 2, "/Users/you/code/storefront-cart"),
                        branch("new-product-page", "c3", "Rebuild the gallery", hours: 0.02, "/Users/you/code/storefront-product") {
                            $0.worktree?.changed = 7
                            $0.unpushed = 2
                        },
                        branch("holiday-banner", "h8", "Try a banner on the home page", hours: 600, nil),
                        branch("old-footer", "i9", "Move the links to columns", hours: 900, "/Users/you/code/storefront-footer"),
                        branch("search-filters", "d4", "Filter by size and colour", hours: 50, "/Users/you/code/storefront-search"),
                    ]
                ),
                RepositoryState(
                    repository: Repository(commonDirectory: "/Users/you/code/orders-api/.git", name: "orders-api"),
                    defaultBranch: "main", hasRemote: true, github: api,
                    branches: [
                        branch("refund-webhook", "e5", "Retry failed refunds", hours: 5, "/Users/you/code/orders-api") {
                            $0.worktree?.isMain = true
                        },
                        branch("faster-invoices", "f6", "Load invoices in one query", hours: 28, nil) { $0.unpushed = 1 },
                    ]
                ),
                RepositoryState(
                    repository: Repository(commonDirectory: "/Users/you/code/design-tokens/.git", name: "design-tokens"),
                    defaultBranch: "main", hasRemote: true, github: nil,
                    branches: [
                        branch("main", "g7", "Rename the spacing scale", hours: 200, "/Users/you/code/design-tokens") {
                            $0.isDefault = true
                            $0.worktree?.isMain = true
                        },
                    ]
                ),
            ],
            remote: [
                shop: [
                    "cart-drawer": remote(212, "b2", shop, checks: .failed(["test-e2e", "lint"])),
                    "checkout-pix": RemoteBranch(checks: .passed, checkedCommit: "a1"),
                    "search-filters": remote(198, "d4", shop, state: .merged, checks: .passed),
                ],
                api: ["refund-webhook": remote(87, "e5", api, review: .required, checks: .passed)],
            ],
            servers: [
                server(4101, "vite", 5173, "/Users/you/code/storefront-pix", cpu: 3, memory: 214_000_000),
                server(4102, "next", 3000, "/Users/you/code/storefront-search", cpu: 0, memory: 402_000_000),
                server(4103, "rails", 3001, "/Users/you/code/orders-api", cpu: 1, memory: 186_000_000),
                server(4104, "postgres", 5432, "/opt/homebrew/var/postgresql@17", cpu: 0, memory: 42_000_000),
            ],
            agents: [
                agent(.claudeCode, .waiting(.permission), "/Users/you/code/storefront-pix", session: "s1", host: terminal),
                agent(.claudeCode, .working, "/Users/you/code/storefront-product", session: "s2", host: .session("tmux")),
                agent(.claudeCode, .idle, "/Users/you/code"),
                agent(.codex, .open, "/Users/you/code/orders-api", host: editor),
            ],
            reviews: [closing]
        )
        source.usage = [
            "s1": SessionUsage(
                tokens: TokenUsage(input: 1_840, output: 41_200, cacheRead: 3_900_000, cacheWrite5m: 188_000, cacheWrite1h: 0),
                estimatedDollars: 4.18
            ),
            "s2": SessionUsage(
                tokens: TokenUsage(input: 920, output: 18_700, cacheRead: 1_200_000, cacheWrite5m: 96_000, cacheWrite1h: 0),
                estimatedDollars: 1.62
            ),
        ]
        return source
    }

    static var older: [RepositoryState] {
        [("aurora", "api", 0), ("borealis", "api", 2), ("aurora", "landing", 0), ("aurora", "mobile-app", 1)].map { place, name, changed in
            let folder = "/Users/you/code/\(place)/\(name)"
            return RepositoryState(
                repository: Repository(commonDirectory: folder + "/.git", name: name), defaultBranch: "main", hasRemote: true, github: nil,
                branches: [branch("main", "o1", "Update the dependencies", hours: 700, folder) {
                    $0.isDefault = true
                    $0.worktree?.isMain = true
                    $0.worktree?.changed = changed
                }]
            )
        }
    }

    private static func branch(
        _ name: String, _ head: String, _ subject: String, hours: Double, _ path: String?, _ change: (inout BranchState) -> Void = { _ in }
    ) -> BranchState {
        var state = BranchState(
            name: name, head: head, lastCommit: now.addingTimeInterval(-hours * 3600), lastSubject: subject,
            worktree: path.map { WorktreeState(path: $0, isMain: false) }
        )
        change(&state)
        return state
    }

    private static func remote(
        _ number: Int, _ head: String, _ slug: GitHubSlug, state: PullRequest.State = .open, review: PullRequest.Review = .none,
        checks: CheckState
    ) -> RemoteBranch {
        let request = PullRequest(
            number: number, title: "", url: slug.url.appendingPathComponent("pull/\(number)"), state: state, head: head, base: "main",
            review: review
        )
        return RemoteBranch(pullRequest: request, checks: checks, checkedCommit: head)
    }

    private static func server(_ pid: Int32, _ name: String, _ port: Int, _ path: String, cpu: Double, memory: UInt64) -> LocalServer {
        LocalServer(
            identity: ProcessIdentity(pid: pid, startSeconds: 1, startMicroseconds: 1, command: name), name: name, ports: [port],
            workingDirectory: path, usage: ServerUsage(cpu: cpu, memory: memory)
        )
    }

    private static let terminal = AgentHost.app(HostApp(pid: 501, bundle: "com.apple.Terminal", name: "Terminal"))
    private static let editor = AgentHost.app(HostApp(pid: 502, bundle: "com.microsoft.VSCode", name: "Visual Studio Code"))

    private static func agent(
        _ kind: AgentKind, _ activity: AgentActivity, _ path: String, session: String? = nil, host: AgentHost? = nil
    ) -> AgentPresence {
        AgentPresence(kind: kind, activity: activity, workingDirectory: path, session: session, host: host)
    }
}
