import Foundation
import Testing
import WorkCore
@testable import WorkApp

@MainActor
@Suite struct WorkAlertTests {
    private final class Heard {
        var changes: [AlertWatch.Change] = []
        var fresh: [WorkAlert] { changes.flatMap(\.fresh) }
    }

    private func make(_ kinds: Set<WorkAlert.Kind> = Set(WorkAlert.Kind.allCases)) async -> (WorkModel, SampleSource, Heard) {
        let preferences = Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        preferences.alerts = kinds
        let source = SampleWork.source()
        let model = WorkModel(source: source, preferences: preferences, clock: { SampleWork.now }, calendar: SampleWork.calendar)
        let heard = Heard()
        model.alert = { heard.changes.append($0) }
        await model.refresh(everything: true)
        return (model, source, heard)
    }

    private func agent(_ activity: AgentActivity, session: String = "s", at folder: String = "/tmp/x") -> WorkModel.Linked<AgentPresence> {
        WorkModel.Linked(value: AgentPresence(kind: .claudeCode, activity: activity, workingDirectory: folder, session: session), item: nil)
    }

    private func lane(_ checks: CheckState, commit: String = "a1") -> WorkItem {
        WorkItem(
            repository: Repository(commonDirectory: "/code/app/.git", name: "app"), github: GitHubSlug(owner: "you", name: "app"),
            branch: BranchState(name: "login", head: commit, lastCommit: SampleWork.now), remote: RemoteBranch(checks: checks, checkedCommit: commit)
        )
    }

    @Test func whatWasAlreadySoWhenTheAppOpenedIsNotTold() async {
        let (model, _, heard) = await make()
        #expect(model.attentionCount == 2)
        await model.restAgents()
        await model.refresh(everything: true)
        #expect(heard.fresh.isEmpty)
    }

    @Test func anAgentThatStartsWaitingIsToldOnce() async throws {
        let (model, source, heard) = await make()
        let index = try #require(source.agents.firstIndex { $0.activity == .working })
        source.agents[index].activity = .waiting(.permission)
        await model.restAgents()
        await model.restAgents()
        await model.refresh(everything: true)
        #expect(heard.fresh.map(\.kind) == [.waiting])
        let told = try #require(heard.fresh.first)
        await model.show(told.target)
        #expect(model.tab == .repositories)
        #expect(model.items.first { $0.id == model.expanded }?.agents.contains { $0.rowID == source.agents[index].rowID } == true)
    }

    @Test func aWaitingAgentThatIsAnsweredTakesItsNoticeAway() {
        var watch = AlertWatch()
        _ = watch.agents([agent(.working)])
        let id = watch.agents([agent(.waiting(.input))]).fresh.map(\.id)
        #expect(id.count == 1)
        #expect(watch.agents([agent(.working)]) == AlertWatch.Change(settled: id))
        #expect(watch.agents([agent(.waiting(.input))]).fresh.count == 1)
    }

    @Test func onlyWorkThatEndsIsToldAsStopped() {
        var watch = AlertWatch()
        _ = watch.agents([agent(.working), agent(.idle, session: "old")])
        #expect(watch.agents([agent(.idle), agent(.idle, session: "old"), agent(.idle, session: "new")]).fresh.map(\.kind) == [.stopped])
        #expect(watch.agents([agent(.idle)]).fresh.isEmpty)
        #expect(watch.agents([agent(.open)]).fresh.isEmpty)
    }

    @Test func anAgentMissingFromOneReadingIsNotToldAgain() {
        var watch = AlertWatch()
        _ = watch.agents([])
        #expect(watch.agents([agent(.waiting(.input))]).fresh.count == 1)
        _ = watch.agents([])
        #expect(watch.agents([agent(.waiting(.input))]).fresh.isEmpty)
    }

    @Test func aFailedReadingOfAgentsTellsNothing() async {
        let (model, source, heard) = await make()
        let agents = source.agents
        source.areAgentsRead = false
        source.agents = []
        await model.refresh(everything: true)
        source.areAgentsRead = true
        source.agents = agents
        await model.refresh(everything: true)
        #expect(heard.fresh.isEmpty)
    }

    @Test func failedChecksAreToldOncePerCommit() {
        var watch = AlertWatch()
        let slug: Set = [GitHubSlug(owner: "you", name: "app")]
        #expect(watch.checks([lane(.failed(["old"]))], answered: []).fresh.isEmpty)
        #expect(watch.checks([lane(.running)], answered: slug).fresh.isEmpty)
        #expect(watch.checks([lane(.failed(["test"]))], answered: slug).fresh.map(\.title) == ["login"])
        #expect(watch.checks([lane(.failed(["test"]))], answered: []).fresh.isEmpty)
        #expect(watch.checks([lane(.failed(["test", "lint"]))], answered: slug).fresh.isEmpty)
        #expect(watch.checks([lane(.failed(["test"]), commit: "b2")], answered: slug).fresh.count == 1)
    }

    @Test func checksThatHadFailedBeforeTheFirstAnswerAreNotTold() {
        var watch = AlertWatch()
        let slug: Set = [GitHubSlug(owner: "you", name: "app")]
        #expect(watch.checks([lane(.failed(["test"]))], answered: slug).fresh.isEmpty)
        #expect(watch.checks([lane(.failed(["test"]))], answered: slug).fresh.isEmpty)
    }

    @Test func nothingIsToldForAKindThatIsOffOrWithThePanelOpen() async throws {
        let (model, source, heard) = await make([.stopped])
        let index = try #require(source.agents.firstIndex { $0.activity == .working })
        source.agents[index].activity = .waiting(.permission)
        await model.restAgents()
        #expect(heard.fresh.isEmpty)
        source.agents[index].activity = .working
        await model.restAgents()
        model.panelOpened()
        source.agents[index].activity = .idle
        await model.restAgents()
        model.panelClosed()
        await model.restAgents()
        #expect(heard.fresh.isEmpty)
    }

    @Test func everyKindStartsOffAndTheChoiceIsKept() {
        let store = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        #expect(Preferences(store: store).alerts.isEmpty)
        Preferences(store: store).alerts = [.checks]
        #expect(Preferences(store: store).alerts == [.checks])
    }

    @Test func aNoticeKeepsWhereItLeads() {
        for target in [WorkAlert.Target.agent("x"), .lane(lane(.none).id), .lane(WorkItem.ID(repository: "r", branch: nil, path: "/p"))] {
            #expect(WorkAlert.Target(target.values) == target)
        }
        #expect(WorkAlert.Target(["other": 1]) == nil)
    }

    @Test func aNoticeAboutSomethingGoneOnlyOpensThePanel() async {
        let (model, _, _) = await make()
        await model.show(.agent("gone"))
        #expect(model.expandedAgent == nil)
        #expect(model.page == .list)
    }
}
