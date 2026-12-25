import Foundation

struct ServerProgram {
    let name: String
    private let alwaysTool: Bool

    init(_ arguments: ProcessArguments) {
        let program = (arguments.executable as NSString).lastPathComponent
        let title = arguments.values.first ?? ""
        let firstWord = title.split(separator: " ").first.map(String.init) ?? ""
        let own = [title, firstWord].map { ($0 as NSString).lastPathComponent } + [program]
        let runtime = own.lazy.compactMap(Runtime.init).first
        let script = runtime.flatMap { Script(arguments.values.dropFirst(), of: $0) }
        let known = own + (script.map { [$0.identifier] } ?? [])

        if let tool = known.lazy.compactMap(Self.toolName).first {
            name = tool
            alwaysTool = true
            return
        }
        name = known.lazy.compactMap { Self.frameworks[$0] }.first ?? script?.package ?? runtime?.name ?? program
        alwaysTool = Self.isInsideApplication(arguments.executable)
            || Self.isInsideEditorFolder(arguments.executable) || Self.isInsideEditorFolder(script?.path ?? "")
    }

    func isTool(listeningOn ports: [Int]) -> Bool {
        alwaysTool || (!ports.isEmpty && ports.allSatisfy(Self.inspectorPorts.contains))
    }

    private static let inspectorPorts = 9229...9230

    private static func toolName(_ identifier: String) -> String? {
        if let name = tools[identifier] { return name }
        return toolEndings.contains { identifier.hasSuffix($0) } ? identifier : nil
    }

    private static func isInsideApplication(_ path: String) -> Bool {
        ["/Applications/", NSHomeDirectory() + "/Applications/"].contains { path.hasPrefix($0) } && path.contains(".app/")
    }

    private static func isInsideEditorFolder(_ path: String) -> Bool {
        editorFolders.contains { path.hasPrefix(NSHomeDirectory() + "/" + $0 + "/") }
    }

    private static let editorFolders = [
        ".vscode/extensions", ".vscode-insiders/extensions", ".vscode-server", ".cursor/extensions", ".cursor-server",
        ".windsurf/extensions", ".local/share/nvim", "Library/Application Support/Zed", "Library/Application Support/Code",
        "Library/Application Support/Cursor",
    ]

    private static let toolEndings = ["-language-server", "-langserver", "-lsp"]

    private static let tools = [
        "claude": "claude", "@anthropic-ai/claude-code": "claude",
        "codex": "codex", "@openai/codex": "codex",
        "codex-aarch64-apple-darwin": "codex", "codex-x86_64-apple-darwin": "codex",
        "gemini": "gemini", "@google/gemini-cli": "gemini",
        "opencode": "opencode", "opencode-ai": "opencode", "aider": "aider",
        "cursor": "cursor", "cursor-agent": "cursor", "code": "code", "code-tunnel": "code", "code-server": "code-server",
        "windsurf": "windsurf", "zed": "zed", "nvim": "nvim", "vim": "vim", "emacs": "emacs",
        "copilot": "copilot", "@github/copilot": "copilot", "copilot-language-server": "copilot",
        "@github/copilot-language-server": "copilot", "copilot-agent": "copilot",
        "tsserver": "tsserver", "tsserver.js": "tsserver",
        "typescript-language-server": "tsserver", "vtsls": "tsserver", "@vtsls/language-server": "tsserver",
        "pyright": "pyright", "pyright-langserver": "pyright", "basedpyright": "pyright", "basedpyright-langserver": "pyright",
        "pylsp": "pylsp", "ruff": "ruff", "gopls": "gopls", "rust-analyzer": "rust-analyzer", "clangd": "clangd",
        "sourcekit-lsp": "sourcekit-lsp", "solargraph": "solargraph", "ruby-lsp": "ruby-lsp", "jdtls": "jdtls",
        "language_server_macos_arm": "language-server", "language_server_macos_x64": "language-server",
        "figma_agent": "figma_agent",
        "debugpy/adapter": "debugpy", "debugpy.adapter": "debugpy", "dlv": "dlv", "lldb-server": "lldb", "lldb-dap": "lldb",
        "debugserver": "lldb", "codelldb": "lldb", "rdbg": "rdbg",
    ]

    private static let frameworks = [
        "vite": "vite", "next": "next", "next-server": "next", "nuxt": "nuxt", "nuxi": "nuxt", "astro": "astro",
        "remix": "remix", "@remix-run/dev": "remix", "react-router": "react-router", "@react-router/dev": "react-router",
        "ng": "angular", "@angular/cli": "angular", "nest": "nest", "@nestjs/cli": "nest", "gatsby": "gatsby",
        "webpack": "webpack", "webpack-dev-server": "webpack", "webpack-cli": "webpack", "parcel": "parcel",
        "react-scripts": "react-scripts", "vue-cli-service": "vue", "@vue/cli-service": "vue",
        "storybook": "storybook", "expo": "expo", "metro": "metro", "wrangler": "wrangler", "workerd": "wrangler",
        "eleventy": "eleventy", "@11ty/eleventy": "eleventy", "docusaurus": "docusaurus", "@docusaurus/core": "docusaurus",
        "uvicorn": "uvicorn", "gunicorn": "gunicorn", "hypercorn": "hypercorn", "flask": "flask", "fastapi": "fastapi",
        "django": "django", "django-admin": "django", "manage.py": "django", "streamlit": "streamlit",
        "jupyter": "jupyter", "jupyter-lab": "jupyter", "jupyter-notebook": "jupyter",
        "rails": "rails", "puma": "puma", "rackup": "rack", "jekyll": "jekyll", "artisan": "laravel",
        "redis-server": "redis", "postgres": "postgres", "mysqld": "mysql", "mongod": "mongodb",
    ]
}

private struct Runtime {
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

private struct Script {
    let path: String
    let identifier: String
    let package: String?

    init?(_ arguments: ArraySlice<String>, of runtime: Runtime) {
        var rest = arguments
        while let argument = rest.popFirst() {
            if runtime.inlineCode.contains(argument) { return nil }
            if runtime.name == "python", argument == "-m" {
                guard let module = rest.first else { return nil }
                self.init(module: module)
                return
            }
            if runtime.optionsWithValue.contains(argument) {
                rest = rest.dropFirst()
            } else if !argument.hasPrefix("-"), !runtime.subcommands.contains(argument) {
                self.init(path: argument)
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
