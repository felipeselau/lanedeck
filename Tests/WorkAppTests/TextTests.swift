import Foundation
import Testing

@Suite struct TextTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func table(_ language: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    private static func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%@|%d|\{app\}/#).map { String($0.output) }.sorted()
    }

    @Test func everySentenceExistsInBothLanguages() throws {
        let english = try Self.table("en"), portuguese = try Self.table("pt-BR")
        let folder = Self.root.appendingPathComponent("Sources/WorkApp")
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        var used: Set<String> = []
        for file in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            used.formUnion(text.matches(of: #/\bL\("([^"]+)"/#).map { String($0.output.1) })
            used.formUnion(text.matches(of: #/(?:one|many): "([^"]+)"/#).map { String($0.output.1) })
        }
        #expect(used.count > 80)
        #expect(used.subtracting(english.keys).isEmpty)
        #expect(used.subtracting(portuguese.keys).isEmpty)
    }

    @Test func translationsKeepEveryPlaceholder() throws {
        for (key, text) in try Self.table("pt-BR") { #expect(Self.placeholders(key) == Self.placeholders(text), "\(key)") }
    }
}
