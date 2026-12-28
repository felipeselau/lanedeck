import Foundation
import Testing
import WorkCore
import WorkSystem
@testable import WorkApp

@MainActor
@Suite struct AppUpdateTests {
    private actor Site {
        private(set) var visits = 0
        private var answer: ReleaseReader.Answer
        init(_ answer: ReleaseReader.Answer) { self.answer = answer }
        func read() -> ReleaseReader.Answer {
            visits += 1
            return answer
        }
        func set(_ answer: ReleaseReader.Answer) { self.answer = answer }
    }

    private let slug = GitHubSlug(owner: "you", name: "app")
    private let start = SampleWork.now

    private func make(_ version: String?) throws -> (AppUpdate, Preferences, Site) {
        let preferences = Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        preferences.hasSeenWelcome = true
        let site = Site(version == nil ? .unreachable : .latest(try #require(version.flatMap(AppVersion.init))))
        return (AppUpdate(preferences: preferences, current: "0.9.0", repository: slug) { _ in await site.read() }, preferences, site)
    }

    @Test func aNewVersionIsShownUntilItIsDismissed() async throws {
        let (updates, preferences, site) = try make("0.9.1")
        await updates.check(now: start)
        #expect(updates.toShow?.text == "0.9.1")
        #expect(updates.page?.absoluteString == "https://github.com/you/app/releases/latest")
        updates.dismiss()
        #expect(updates.toShow == nil)
        #expect(updates.newer?.text == "0.9.1")
        await site.set(.latest(try #require(AppVersion("0.9.2"))))
        await updates.check(now: start.addingTimeInterval(90_000))
        #expect(updates.toShow?.text == "0.9.2")
        #expect(AppUpdate(preferences: preferences, current: "0.9.2", repository: slug).newer == nil)
    }

    @Test func gitHubIsAskedAtMostOnceADay() async throws {
        let (updates, preferences, site) = try make("0.9.0")
        await updates.check(now: start)
        await updates.check(now: start.addingTimeInterval(3_600))
        await AppUpdate(preferences: preferences, current: "0.9.0", repository: slug) { _ in await site.read() }.check(now: start.addingTimeInterval(80_000))
        #expect(await site.visits == 1)
        #expect(updates.newer == nil)
        await updates.check(now: start.addingTimeInterval(86_400))
        #expect(await site.visits == 2)
    }

    @Test func aRequestThatNeverLeftIsTriedAgain() async throws {
        let (updates, _, site) = try make(nil)
        await updates.check(now: start)
        await updates.check(now: start.addingTimeInterval(3_600))
        #expect(await site.visits == 2)
    }

    @Test func nothingIsAskedWhenOffOrBeforeTheIntroduction() async throws {
        let (updates, preferences, site) = try make("0.9.1")
        preferences.checksForUpdates = false
        await updates.check(now: start)
        preferences.checksForUpdates = true
        preferences.hasSeenWelcome = false
        await updates.check(now: start)
        #expect(await site.visits == 0)
        preferences.hasSeenWelcome = true
        await updates.check(now: start)
        preferences.checksForUpdates = false
        #expect(updates.newer == nil)
    }

    @Test func feedbackCarriesOnlyVersions() throws {
        let system = OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0)
        let page = try #require(Feedback.page(repository: slug, version: "0.9.0", system: system))
        #expect(page.absoluteString.hasPrefix("https://github.com/you/app/issues/new?body="))
        let parts = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(parts.map(\.name) == ["body"])
        let body = try #require(parts.first?.value)
        #expect(body.hasSuffix("\(AppIdentity.name) 0.9.0\nmacOS 26.1.0"))
        #expect(!body.contains(NSUserName()))
        #expect(!body.contains(NSHomeDirectory()))
        #expect(Feedback.page(repository: nil) == nil)
    }

    @Test func theIntroductionIsRememberedOnceFinished() {
        let preferences = Preferences(store: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let model = WorkModel(source: SampleWork.source(), preferences: preferences)
        model.isWelcoming = true
        model.finishWelcome()
        #expect(!model.isWelcoming)
        #expect(preferences.hasSeenWelcome)
    }
}
