import Foundation
import Testing
import WorkCore
@testable import WorkApp

@MainActor
@Suite struct WorkModelTests {
    private func make(_ change: (SampleSource) -> Void = { _ in }) async -> (WorkModel, SampleSource) {
        let store = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        let preferences = Preferences(store: store)
        preferences.addRoots([URL(fileURLWithPath: "/Users/you/code")])
        let source = SampleWork.source()
        change(source)
        let model = WorkModel(source: source, preferences: preferences, clock: { SampleWork.now }, calendar: SampleWork.calendar)
        await model.refresh(everything: true)
        return (model, source)
    }

    private func finished(_ model: WorkModel) throws -> WorkItem {
        try #require(model.items.first { $0.branch.name == "search-filters" })
    }

    @Test func listStartsWithTheAgentThatWaitsAndEndsWithWhatCanBeClosed() async {
        let (model, _) = await make()
        #expect(model.items.first?.branch.name == "checkout-pix")
        #expect(model.items.last?.branch.name == "search-filters")
        #expect(model.attentionCount == 2)
        #expect(model.items.first?.agentUsage?.estimatedDollars == 4.18)
    }

    @Test func anAgentAboveTheRepositoriesIsListedApart() async {
        let (model, _) = await make()
        #expect(model.unattached.map(\.workingDirectory) == ["/Users/you/code"])
        #expect(model.items.allSatisfy { item in !item.agents.contains { $0.workingDirectory == "/Users/you/code" } })
    }

    @Test func everyRepositoryIsListedEvenWithNothingInProgress() async {
        let (model, _) = await make()
        #expect(model.groups.map(\.repository.name) == ["storefront", "orders-api", "design-tokens"])
        #expect(model.groups.last?.current.isEmpty == true)
        #expect(model.groups.last?.quiet.map(\.branch.name) == ["main"])
        #expect(model.groups.map(model.isOpen) == [true, true, false])
    }

    @Test func agentsAndServersOutsideRepositoriesAreListedToo() async {
        let (model, _) = await make()
        #expect(model.agentRows.count == 4)
        #expect(model.agentRows.first?.value.isWaiting == true)
        #expect(model.agentRows.first?.item?.branch.name == "checkout-pix")
        #expect(model.agentRows.count { $0.item == nil } == 1)
        #expect(model.serverRows.map(\.value.name) == ["next", "rails", "vite", "postgres"])
        #expect(model.serverRows.last?.item == nil)
    }

    @Test func aRowLeadsToItsLaneAndOpensAClosedRepository() async throws {
        let (model, _) = await make()
        model.tab = .servers
        let group = try #require(model.groups.first { $0.repository.name == "design-tokens" })
        model.reveal(try #require(group.items.first))
        #expect(model.tab == .repositories)
        #expect(model.isOpen(group))
        #expect(model.expanded == group.items.first?.id)
    }

    @Test func theNoticeLeadsToALooseAgentWhenOnlyItWaits() async {
        let (model, source) = await make {
            $0.states = []
            $0.servers = []
            $0.agents = [AgentPresence(kind: .claudeCode, activity: .waiting(.permission), workingDirectory: "/tmp/x", session: "x")]
        }
        #expect(model.attentionCount == 1)
        model.tab = .servers
        model.revealAttention()
        #expect(model.tab == .repositories)
        #expect(model.looseWaiting.map(\.rowID) == ["x"])
        model.reveal(model.looseWaiting[0])
        #expect(model.tab == .agents)
        #expect(model.expandedAgent == "x")
        _ = source
    }

    @Test func anOpenAgentBringsItsRepositoryAndItIsRemembered() async throws {
        let (model, source) = await make { source in
            let moved = source.states.removeLast()
            source.elsewhere = [moved]
        }
        #expect(!model.groups.contains { $0.repository.name == "design-tokens" })
        source.agents.append(AgentPresence(kind: .codex, activity: .open, workingDirectory: "/Users/you/code/design-tokens/src"))
        await model.refreshActivity()
        #expect(model.groups.contains { $0.repository.name == "design-tokens" })
        #expect(model.preferences.known.contains("/Users/you/code/design-tokens/.git"))
        #expect(model.agentRows.contains { $0.item?.repository.name == "design-tokens" })
    }

    @Test func aRepositoryOpenedByHandStaysOpenWhenWorkStartsInIt() async throws {
        let (model, source) = await make()
        let quiet = try #require(model.groups.first { $0.current.isEmpty })
        model.toggle(quiet)
        source.agents.append(AgentPresence(kind: .codex, activity: .open, workingDirectory: "/Users/you/code/design-tokens"))
        await model.refreshActivity()
        let busy = try #require(model.groups.first { $0.id == quiet.id })
        #expect(!busy.current.isEmpty)
        #expect(model.isOpen(busy))
    }

    @Test func agentsAreNotCalledAbsentBeforeTheyWereRead() async throws {
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        let source = SampleWork.source()
        source.beforeAgents = { for await _ in gate {} }
        let model = WorkModel(source: source, preferences: Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!))
        let loading = Task { await model.refresh(everything: true) }
        for _ in 0..<500 where !model.hasReadServers { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.hasReadServers)
        #expect(!model.hasReadAgents)
        release.finish()
        await loading.value
        #expect(model.hasReadAgents)
    }

    @Test func theQuietCheckSeesAWaitingAgentWithNoRepository() async {
        let (model, source) = await make {
            $0.states = []
            $0.agents = []
        }
        source.agents = [AgentPresence(kind: .claudeCode, activity: .waiting(.permission), workingDirectory: "/tmp/x", session: "x")]
        await model.restAgents()
        #expect(model.attentionCount == 1)
    }

    @Test func aFullRefreshAskedDuringAnotherStillHappens() async throws {
        let (model, source) = await make()
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        source.beforeAgents = { for await _ in gate {} }
        let first = Task { await model.refresh(everything: true) }
        for _ in 0..<500 where !model.isRefreshing { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        source.states.removeLast()
        let second = Task { await model.refresh(everything: true) }
        try await Task.sleep(for: .milliseconds(50))
        release.finish()
        await first.value
        await second.value
        #expect(model.groups.count == 2)
        #expect(!model.isRefreshing)
    }

    @Test func whatNeedsYouIsShownOnceAboveTheRepositories() async {
        let (model, _) = await make()
        #expect(model.attention.map(\.branch.name) == ["checkout-pix", "cart-drawer"])
        let below = model.groups.flatMap { $0.current + $0.quiet + $0.inactive }
        #expect(!below.contains { model.attention.map(\.id).contains($0.id) })
    }

    @Test func showingAnInactiveBranchOpensItsGroup() async throws {
        let (model, _) = await make()
        let group = try #require(model.groups.first { $0.repository.name == "storefront" })
        #expect(group.inactive.map(\.branch.name) == ["holiday-banner", "old-footer"])
        #expect(!model.showsInactive(group))
        model.reveal(group.inactive[0])
        #expect(model.showsInactive(group))
        #expect(model.expanded == group.inactive[0].id)
    }

    @Test func foldingAServerCancelsTheQuestionAboutStoppingIt() async throws {
        let (model, source) = await make()
        let server = try #require(model.serverRows.first?.value)
        model.toggle(server)
        model.stopRequest = server.identity
        model.toggle(server)
        #expect(model.stopRequest == nil)
        #expect(source.log.isEmpty)
    }

    @Test func repositoriesOutsideThePeriodAreFoldedWithTheUnsavedFirst() async {
        let (model, _) = await make { $0.states += SampleWork.older }
        #expect(model.period == .sevenDays)
        #expect(model.shown.map(\.repository.name) == ["storefront", "orders-api"])
        #expect(model.others.count == 5)
        #expect(model.others.prefix(2).allSatisfy { $0.isUnsaved })
        #expect(model.others.dropFirst(2).allSatisfy { !$0.isUnsaved })
        #expect(StepText.others(model.others).contains("2"))
        model.toggleOthers()
        #expect(model.showsOthers)
        #expect(model.revealed == model.others.first.map { AnyHashable($0.id) })
        #expect(!model.isOpen(model.others[0]))
        model.panelClosed()
        #expect(!model.showsOthers)
    }

    @Test func thePeriodChangesNothingOutsideTheList() async {
        let (model, _) = await make { $0.states += SampleWork.older }
        func facts() -> [Int] { [model.attentionCount, model.items.count, model.agentRows.count, model.serverRows.count, model.groups.count] }
        let before = facts()
        for period in ActivityPeriod.allCases {
            model.period = period
            #expect(facts() == before)
            #expect(model.shown.count + model.others.count == model.groups.count)
        }
        #expect(model.others.isEmpty)
    }

    @Test func aRepositoryOnlyLeavesTheListWhenThePanelClosesOrThePeriodChanges() async {
        let preferences = Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        preferences.period = .today
        let source = SampleWork.source()
        source.agents = []
        source.servers = []
        source.states = [source.states[2]]
        source.states[0].branches[0].lastMove = SampleWork.now
        var now = SampleWork.now
        let model = WorkModel(source: source, preferences: preferences, clock: { now }, calendar: SampleWork.calendar)
        await model.refresh(everything: true)
        model.panelOpened()
        #expect(model.shown.count == 1)
        now = SampleWork.now.addingTimeInterval(86400)
        await model.refresh(everything: true)
        #expect(model.shown.count == 1)
        model.panelClosed()
        #expect(model.shown.isEmpty)
        model.panelOpened()
        source.states[0].branches[0].lastMove = now
        await model.refresh(everything: true)
        #expect(model.shown.count == 1)
        now = now.addingTimeInterval(86400)
        model.period = .today
        #expect(model.shown.isEmpty)
    }

    @Test func aHiddenRepositoryStillCountsForNamesThatRepeat() async throws {
        let (model, _) = await make { $0.states += SampleWork.older }
        #expect(model.groups.map(\.repository.name).contains("aurora/api"))
        let other = try #require(model.groups.first { $0.repository.name == "borealis/api" })
        await model.hide(other.repository)
        #expect(model.groups.map(\.repository.name).contains("aurora/api"))
        #expect(!model.areAllHidden)
        for group in model.groups { await model.hide(group.repository) }
        #expect(model.areAllHidden)
    }

    @Test func theAnswerAboutAFolderNoLongerAskedForIsIgnored() async throws {
        let (model, source) = await make()
        let first = try finished(model)
        let second = try #require(model.items.first { $0.branch.name == "cart-drawer" })
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        source.beforeReview = { item in
            guard item.id == first.id else { return }
            for await _ in gate { break }
        }
        let slow = Task { await model.askToClose(first) }
        while source.log.isEmpty { await Task.yield() }
        model.cancelClose()
        await model.askToClose(second)
        open.yield()
        await slow.value
        guard case .close(let request) = model.page else { Issue.record("expected a question"); return }
        #expect(request.item.id == second.id)
    }

    @Test func aPendingAnswerDoesNotReplaceTheNextQuestion() async throws {
        let (model, source) = await make()
        let first = try finished(model)
        let second = try #require(model.items.first { $0.branch.name == "cart-drawer" })
        let (firstGate, openFirst) = AsyncStream.makeStream(of: Void.self)
        let (secondGate, openSecond) = AsyncStream.makeStream(of: Void.self)
        source.beforeReview = { item in for await _ in item.id == first.id ? firstGate : secondGate { break } }
        let one = Task { await model.askToClose(first) }
        while source.log.count < 1 { await Task.yield() }
        model.cancelClose()
        let two = Task { await model.askToClose(second) }
        while source.log.count < 2 { await Task.yield() }
        openFirst.yield()
        await one.value
        #expect(model.page == .reviewing(second))
        openSecond.yield()
        await two.value
    }

    @Test func nothingNeedsYouIsOnlySaidWhenEverySourceAnswered() async {
        func quiet(_ source: SampleSource) {
            source.agents = []
            source.states.removeFirst()
        }
        let (calm, _) = await make(quiet)
        #expect(calm.attentionCount == 0)
        #expect(calm.unchecked.isEmpty)
        #expect(await make { quiet($0); $0.areAgentsRead = false }.0.unchecked == [.agents])
        #expect(await make { quiet($0); $0.problem = .offline }.0.unchecked == [.gitHub])
        #expect(await make { quiet($0); $0.gitHubAccess = .notInstalled }.0.unchecked == [.gitHub])
        let (local, _) = await make { quiet($0); $0.states = [$0.states[1]]; $0.problem = .offline }
        #expect(local.unchecked.isEmpty)
        let fresh = WorkModel(source: SampleWork.source(), preferences: Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!))
        #expect(fresh.unchecked.contains(.repositories))
        #expect(fresh.unchecked.contains(.agents))
        #expect(StepText.attention(fresh) != StepText.attention(calm))
    }

    @Test func agentsThatWaitComeBeforeEverythingElse() async {
        let loose = AgentPresence(kind: .claudeCode, activity: .waiting(.input), workingDirectory: "/elsewhere", session: "x")
        let (model, _) = await make { $0.agents.append(loose) }
        #expect(model.waiting.map(\.branch.name) == ["checkout-pix"])
        #expect(model.looseWaiting.map(\.rowID) == ["x"])
        #expect(model.blocked.map(\.branch.name) == ["cart-drawer"])
        #expect(model.attentionCount == 3)
    }

    @Test func onlyWhatStartsToNeedThePersonIsAnnounced() async throws {
        let (model, source) = await make()
        var said: [String] = []
        model.announce = { said.append($0) }
        await model.refreshActivity()
        #expect(said.isEmpty)
        source.agents[1].activity = .waiting(.permission)
        await model.refreshActivity()
        await model.refreshActivity()
        #expect(said.count == 1)
        #expect(said.first?.contains("new-product-page") == true)
        source.agents[1].activity = .working
        await model.refreshActivity()
        source.agents[1].activity = .waiting(.input)
        source.agents[2].activity = .waiting(.input)
        await model.refreshActivity()
        #expect(said.count == 2)
        #expect(said.last == StepText.attention(model))
        await model.rootsChanged()
        #expect(said.count == 2)
    }

    @Test func anAgentThatMovedIsReportedInsteadOfOpened() async throws {
        let (model, source) = await make()
        let agent = try #require(model.waiting.first?.agents.first)
        await model.open(agent)
        #expect(source.log == ["open s1"])
        #expect(model.notice == nil)
        source.canOpen = false
        await model.open(agent)
        #expect(model.notice == .agentNotFound("Claude Code"))
    }

    @Test func aRowOffersOnlyWhatItCanDo() async throws {
        let (model, _) = await make()
        let rows = RowActions(model: model, actions: PanelActions())
        func titles(_ actions: [RowAction]) -> [String] { actions.map(\.title) }
        let waiting = try #require(model.waiting.first)
        #expect(titles(rows.of(waiting)).first == L("Open %@", "Terminal"))
        #expect(titles(rows.of(waiting)).contains(L("New terminal here")))
        let inTmux = try #require(model.agentRows.first { $0.value.host == .session("tmux") })
        #expect(titles(rows.of(inTmux)) == [L("Show Branch")])
        let done = rows.of(try finished(model))
        #expect(done.last?.title == L("Remove Folder…"))
        #expect(done.last?.isDestructive == true)
        for item in model.items {
            let keys = rows.of(item).compactMap(\.key)
            #expect(Set(keys).count == keys.count)
        }
        let server = try #require(model.serverRows.first)
        let ask = try #require(rows.of(server).last)
        #expect(!ask.isDestructive)
        ask.run()
        #expect(model.stopRequest == server.value.identity)
        #expect(rows.of(server).contains { $0.isDestructive })
    }

    @Test func choicesOfWhatToShowAreKept() {
        let store = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        func choices() -> [Bool] {
            let kept = Preferences(store: store)
            return [
                kept.showsRepositoryPath, kept.showsServerPath, kept.showsServerService, kept.showsServerRepository, kept.showsAgentCost,
                kept.showsAgentTokens,
            ]
        }
        #expect(Preferences(store: store).period == .sevenDays)
        #expect(choices() == [false, false, true, true, true, false])
        let changed = Preferences(store: store)
        changed.period = .today
        changed.showsRepositoryPath = true
        changed.showsServerPath = true
        changed.showsServerService = false
        changed.showsServerRepository = false
        changed.showsAgentCost = false
        changed.showsAgentTokens = true
        #expect(Preferences(store: store).period == .today)
        #expect(choices() == [true, true, false, false, false, true])
        store.set("someday", forKey: "period")
        #expect(Preferences(store: store).period == .sevenDays)
    }

    @Test(arguments: [
        (true, true, true, "storefront", "search-filters  ·  next  ·  3000"),
        (true, true, false, "storefront", "search-filters  ·  3000"),
        (true, false, true, "next", "3000"),
        (true, false, false, "3000", nil),
        (false, true, true, "postgres", "5432"),
        (false, true, false, "5432", nil),
        (false, false, true, "postgres", "5432"),
        (false, false, false, "5432", nil),
    ] as [(Bool, Bool, Bool, String, String?)])
    func aServerAlwaysHasAName(ofProject: Bool, repository: Bool, service: Bool, title: String, line: String?) async throws {
        let (model, _) = await make()
        model.preferences.showsServerRepository = repository
        model.preferences.showsServerService = service
        let row = try #require(model.serverRows.first { ($0.item != nil) == ofProject })
        let label = StepText.server(row.value, in: row.item, showing: model.preferences)
        #expect(label.title.replacingOccurrences(of: "Port ", with: "") == title)
        #expect(label.line?.replacingOccurrences(of: "port ", with: "") == line)
    }

    @Test func aServerWithoutPortKeepsItsServiceAsName() async throws {
        let (model, _) = await make()
        model.preferences.showsServerRepository = false
        model.preferences.showsServerService = false
        var server = try #require(model.serverRows.first?.value)
        server.ports = []
        #expect(StepText.server(server, in: nil, showing: model.preferences).title == "next")
    }

    @Test func aHiddenRepositoryStaysHiddenUntilShownAgain() async throws {
        let (model, _) = await make()
        let repository = try #require(model.groups.first?.repository)
        await model.hide(repository)
        await model.refresh(everything: true)
        #expect(!model.groups.contains { $0.repository == repository })
        model.preferences.unhide(repository.id)
        await model.refresh(everything: true)
        #expect(model.groups.contains { $0.repository == repository })
    }

    @Test func closingWarnsAboutAnAgentInAFolderAbove() async throws {
        let (model, _) = await make()
        await model.askToClose(try finished(model))
        guard case .close(let request) = model.page else { Issue.record("no close page"); return }
        #expect(request.agentsAbove.map(\.workingDirectory) == ["/Users/you/code"])
        #expect(request.review.isAllowed)
    }

    @Test func aSlowRepositoryDoesNotHoldBackTheOthers() async throws {
        let preferences = Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        preferences.addRoots([URL(fileURLWithPath: "/Users/you/code")])
        let source = SampleWork.source()
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        source.beforeState = { repository in
            guard repository.name == "orders-api" else { return }
            for await _ in gate {}
        }
        let model = WorkModel(source: source, preferences: preferences, clock: { SampleWork.now }, calendar: SampleWork.calendar)
        let loading = Task { await model.refresh(everything: true) }
        for _ in 0..<500 where model.items.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!model.items.isEmpty)
        #expect(model.items.allSatisfy { $0.repository.name == "storefront" })
        #expect(!model.hasLoaded)
        release.finish()
        await loading.value
        #expect(model.items.contains { $0.repository.name == "orders-api" })
        #expect(model.hasLoaded)
    }

    @Test func closingStopsTheServerThenRemovesTheFolder() async throws {
        let (model, source) = await make()
        let item = try finished(model)
        await model.askToClose(item)
        #expect(source.log == ["review"])
        await model.confirmClose()
        #expect(source.log == ["review", "review", "stop next", "close"])
        #expect(model.notice == .closed("search-filters"))
        #expect(model.page == .list)
    }

    @Test func nothingHappensWithoutConfirmation() async throws {
        let (model, source) = await make()
        await model.askToClose(try finished(model))
        model.cancelClose()
        await model.confirmClose()
        #expect(source.log == ["review"])
    }

    @Test func aNewIgnoredFileAsksAgainAndStopsNothing() async throws {
        var changed = SampleWork.closing
        changed.ignored.append(IgnoredEntry(path: "secrets.env", isDirectory: false))
        let (model, source) = await make { $0.reviews = [SampleWork.closing, changed] }
        await model.askToClose(try finished(model))
        await model.confirmClose()
        #expect(source.log == ["review", "review"])
        guard case .close(let request) = model.page else { Issue.record("expected another question"); return }
        #expect(request.wasUpdated)
        #expect(request.review == changed)
    }

    @Test func anAgentThatArrivesAfterTheQuestionBlocksIt() async throws {
        let (model, source) = await make()
        await model.askToClose(try finished(model))
        source.agents.append(AgentPresence(kind: .claudeCode, activity: .idle, workingDirectory: SampleWork.closing.path + "/src"))
        await model.confirmClose()
        #expect(!source.log.contains("close"))
        #expect(!source.log.contains("stop next"))
        guard case .close(let request) = model.page else { Issue.record("expected a blocked page"); return }
        #expect(request.review.blockers == [.agentInUse(.claudeCode)])
        await model.confirmClose()
        #expect(!source.log.contains("close"))
    }

    @Test func aServerThatStartedAfterTheQuestionAsksAgain() async throws {
        let (model, source) = await make()
        await model.askToClose(try finished(model))
        var other = try #require(source.servers.first { $0.name == "next" })
        other.identity.pid = 999
        source.servers.append(other)
        await model.confirmClose()
        #expect(!source.log.contains("close"))
        #expect(!source.log.contains { $0.hasPrefix("stop") })
    }

    @Test func theFolderStaysWhenTheServerDoesNotStop() async throws {
        let (model, source) = await make { $0.stopOutcome = .stillRunning }
        await model.askToClose(try finished(model))
        await model.confirmClose()
        #expect(!source.log.contains("close"))
        guard case .serverStillRunning = model.notice else { Issue.record("expected a notice"); return }
    }

    @Test func forceIsNeverTheFirstAttempt() async throws {
        let (model, source) = await make { $0.stopOutcome = .stillRunning }
        let server = try #require(model.items.first?.servers.first)
        await model.stop(server)
        #expect(source.log == ["stop vite"])
    }

    @Test func lateReviewDoesNotReopenAClosedPanel() async throws {
        let (model, _) = await make()
        model.page = .reviewing(try finished(model))
        model.panelClosed()
        #expect(model.page == .list)
    }

    @Test func offlineKeepsWhatWasKnown() async throws {
        let (model, source) = await make()
        source.problem = .offline
        await model.refresh(everything: true)
        #expect(model.items.first { $0.branch.name == "cart-drawer" }?.nextStep == .fixChecks(["test-e2e", "lint"]))
        #expect(model.problems[SampleWork.shop] == .offline)
    }

    @Test func aBrokenInactiveAccountDoesNotHideGitHub() async {
        let (model, _) = await make { $0.gitHubAccess = .signedOut }
        #expect(model.access == .ready)
        #expect(model.items.contains { $0.pullRequest?.number == 212 })
    }

    @Test func aBranchGitHubDidNotAnswerForKeepsItsLastState() async {
        let (model, source) = await make()
        source.remote[SampleWork.shop]?["cart-drawer"] = nil
        await model.refresh(everything: true)
        #expect(model.items.first { $0.branch.name == "cart-drawer" }?.pullRequest?.number == 212)
    }

    @Test func signedOutStillShowsLocalWork() async {
        let (model, _) = await make { $0.gitHubAccess = .signedOut; $0.problem = .signedOut }
        #expect(model.access == .signedOut)
        #expect(model.items.count == 8)
        #expect(model.items.allSatisfy { $0.remote == nil })
    }

    @Test func noFolderHasToBeChosen() async {
        let model = WorkModel(source: SampleWork.source(), preferences: Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!))
        await model.refresh(everything: true)
        #expect(model.preferences.roots.isEmpty)
        #expect(!model.items.isEmpty)
    }

    @Test func branchNamesAreEscapedInAddresses() {
        let branch = BranchState(name: "fix/ação #2", head: "a", lastCommit: .now)
        let item = WorkItem(repository: Repository(commonDirectory: "/x", name: "x"), github: GitHubSlug(owner: "acme", name: "shop"), branch: branch)
        #expect(item.gitHubLink?.url.absoluteString == "https://github.com/acme/shop/compare/main...fix/a%C3%A7%C3%A3o%20%232?expand=1")
    }

    @Test func branchThatWasNeverPushedHasNoAddress() {
        let branch = BranchState(name: "x", head: "a", lastCommit: .now, hasRemoteBranch: false)
        let item = WorkItem(repository: Repository(commonDirectory: "/x", name: "x"), github: GitHubSlug(owner: "a", name: "b"), branch: branch)
        #expect(item.gitHubLink == nil)
    }
}
