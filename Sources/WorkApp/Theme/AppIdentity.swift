import Foundation
import WorkCore

enum AppIdentity {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static let repository = (Bundle.main.object(forInfoDictionaryKey: "SourceRepository") as? String).flatMap { text -> GitHubSlug? in
        let parts = text.split(separator: "/").map(String.init)
        return parts.count == 2 ? GitHubSlug(owner: parts[0], name: parts[1]) : nil
    }
}
