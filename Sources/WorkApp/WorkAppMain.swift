import Foundation

@main
@MainActor
enum WorkAppMain {
    static func main() {
        let arguments = CommandLine.arguments
        if let directory = value(after: "--icon", in: arguments) { return AppIcon.export(to: directory) }
        if let directory = value(after: "--identity", in: arguments) { return AppIcon.exportIdentity(to: directory) }
    }

    private static func value(after flag: String, in arguments: [String]) -> URL? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }
}
