import Foundation

@MainActor
enum L10n {
    static var bundle = Bundle.main
    static var locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

    static func use(_ language: String) {
        locale = Locale(identifier: language)
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj"), let found = Bundle(path: path) else { return }
        bundle = found
    }
}

@MainActor
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = L10n.bundle.localizedString(forKey: key, value: key, table: nil)
    let name = arguments.isEmpty ? AppIdentity.name : AppIdentity.name.replacingOccurrences(of: "%", with: "%%")
    let text = format.replacingOccurrences(of: "{app}", with: name)
    return arguments.isEmpty ? text : String(format: text, locale: L10n.locale, arguments: arguments)
}

@MainActor
func L(_ count: Int, one: String, many: String) -> String { count == 1 ? L(one) : L(many, count) }
