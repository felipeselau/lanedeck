import AppKit

@main
@MainActor
enum WorkAppMain {
    private static var delegate: NSApplicationDelegate?

    static func main() {
        let arguments = CommandLine.arguments
        func folder(after flag: String) -> URL? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        }
        if let folder = folder(after: "--icon") { return AppIcon.export(to: folder) }
        if let folder = folder(after: "--identity") { return AppIcon.exportIdentity(to: folder) }
        let app = NSApplication.shared
        if let folder = folder(after: "--snapshot") {
            app.setActivationPolicy(.prohibited)
            return Snapshot.export(to: folder)
        }
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        self.delegate = delegate
        app.delegate = delegate
        app.run()
    }
}
