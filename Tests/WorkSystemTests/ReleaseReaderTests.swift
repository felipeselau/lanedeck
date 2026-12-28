import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct ReleaseReaderTests {
    private let slug = GitHubSlug(owner: "you", name: "app")

    private func answer(_ body: String, status: Int = 200) async -> ReleaseReader.Answer {
        await ReleaseReader { request in
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }.latest(of: slug)
    }

    @Test func theLatestPublicReleaseIsRead() async throws {
        #expect(await answer(#"{"tag_name":"v0.9.1","draft":false,"prerelease":false}"#) == .latest(try #require(AppVersion("0.9.1"))))
    }

    @Test func anythingUnexpectedIsNoNews() async {
        #expect(await answer(#"{"tag_name":"v0.9.1","prerelease":true}"#) == .nothing)
        #expect(await answer(#"{"tag_name":"nightly"}"#) == .nothing)
        #expect(await answer("<html>") == .nothing)
        #expect(await answer(#"{"tag_name":"v0.9.1"}"#, status: 403) == .nothing)
    }

    @Test func aRequestThatNeverLeftIsToldApart() async {
        #expect(await ReleaseReader { _ in throw URLError(.notConnectedToInternet) }.latest(of: slug) == .unreachable)
        #expect(await ReleaseReader { _ in throw URLError(.timedOut) }.latest(of: slug) == .nothing)
    }

    @Test func theRequestCarriesNothingAboutThePerson() {
        let request = ReleaseReader.request(for: slug)
        #expect(request.url?.absoluteString == "https://api.github.com/repos/you/app/releases/latest")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/vnd.github+json", "Accept-Language": "en", "User-Agent": "app"])
    }
}
