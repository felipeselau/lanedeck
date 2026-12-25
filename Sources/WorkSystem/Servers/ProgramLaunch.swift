import Foundation

struct ProgramLaunch {
    let titles: [String]
    let program: String
    let runtime: Runtime?
    let script: Script?
    let isInsideApplication: Bool

    init(_ arguments: ProcessArguments) {
        let title = arguments.values.first ?? ""
        let firstWord = title.split(separator: " ").first.map(String.init) ?? ""
        titles = [title, firstWord].map { ($0 as NSString).lastPathComponent }
        program = (arguments.executable as NSString).lastPathComponent
        runtime = (titles + [program]).lazy.compactMap(Runtime.init).first
        script = runtime.flatMap { Script(arguments.values.dropFirst(), of: $0) }
        isInsideApplication = arguments.executable.contains(".app/")
            && ["/Applications/", NSHomeDirectory() + "/Applications/"].contains { arguments.executable.hasPrefix($0) }
    }
}

struct Runtime {
    let name: String

    init?(_ program: String) {
        let plain = program.lowercased().replacingOccurrences(of: "[0-9.]+$", with: "", options: .regularExpression)
        let name = plain == "nodejs" ? "node" : plain
        guard Self.names.contains(name) else { return nil }
        self.name = name
    }

    private static let names: Set = ["node", "bun", "deno", "python", "ruby", "perl", "php", "java"]

    var subcommands: Set<String> {
        switch name {
        case "bun": ["run", "x"]
        case "deno": ["run", "serve"]
        default: []
        }
    }

    var inlineCode: Set<String> {
        switch name {
        case "node", "bun": ["-e", "--eval", "-p", "--print"]
        case "python": ["-c"]
        case "ruby", "perl": ["-e"]
        case "php": ["-r", "-S"]
        default: []
        }
    }

    var optionsWithValue: Set<String> {
        switch name {
        case "node", "bun": ["-r", "--require", "--import", "--loader", "--experimental-loader", "-C", "--conditions", "--cwd"]
        case "deno": ["-c", "--config", "--import-map"]
        case "python": ["-W", "-X"]
        case "ruby", "perl": ["-I", "-r"]
        case "php": ["-c", "-d", "-t"]
        case "java": ["-cp", "-classpath", "--class-path"]
        default: []
        }
    }
}

struct Script {
    let path: String
    let identifier: String
    let package: String?
    private(set) var arguments: [String] = []

    init?(_ arguments: ArraySlice<String>, of runtime: Runtime) {
        var rest = arguments
        while let argument = rest.popFirst() {
            if runtime.inlineCode.contains(argument) { return nil }
            if runtime.name == "python", argument == "-m" {
                guard let module = rest.first else { return nil }
                self.init(module: module)
                self.arguments = Array(rest.dropFirst())
                return
            }
            if runtime.optionsWithValue.contains(argument) {
                rest = rest.dropFirst()
            } else if !argument.hasPrefix("-"), !runtime.subcommands.contains(argument) {
                self.init(path: argument)
                self.arguments = Array(rest)
                return
            }
        }
        return nil
    }

    private init(module: String) {
        path = ""
        identifier = module
        package = nil
    }

    private init(path: String) {
        self.path = path
        let parts = path.split(separator: "/").map(String.init)
        if path.hasPrefix("npm:") {
            let specifier = path.dropFirst(4)
            let version = specifier.dropFirst().firstIndex(of: "@") ?? specifier.endIndex
            identifier = String(specifier[..<version])
            package = identifier.split(separator: "/").last.map(String.init)
            return
        }
        if let modules = parts.lastIndex(of: "node_modules"), modules + 1 < parts.count {
            let inside = parts[(modules + 1)...]
            let scoped = inside.first?.hasPrefix("@") == true && inside.count > 1
            let entry = parts.last ?? ""
            if inside.first == ".bin" || entry == "tsserver.js" {
                identifier = entry
            } else {
                identifier = inside.prefix(scoped ? 2 : 1).joined(separator: "/")
            }
            package = identifier.split(separator: "/").last.map(String.init)
            return
        }
        identifier = path.hasSuffix("debugpy/adapter") ? "debugpy/adapter" : parts.last ?? path
        package = nil
    }
}
