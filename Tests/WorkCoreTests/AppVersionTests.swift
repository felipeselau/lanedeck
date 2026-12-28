import Testing
import WorkCore

@Suite struct AppVersionTests {
    @Test func versionsAreComparedByNumber() throws {
        let old = try #require(AppVersion("0.9.0")), new = try #require(AppVersion("v0.10"))
        #expect(old < new)
        #expect(new.text == "0.10.0")
        #expect(AppVersion("1.0") == AppVersion("v1.0.0"))
        #expect(try #require(AppVersion("1.0.0")) < #require(AppVersion("1.0.0.1")))
    }

    @Test(arguments: ["", "v", "1.0-beta", "latest", "1..2", "1.2.3.4.5", "-1.0", "1.0/../x", "9999999.0"])
    func anythingElseIsNotAVersion(_ text: String) { #expect(AppVersion(text) == nil) }
}
