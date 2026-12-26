import Foundation

struct ServerProgram {
    let name: String
    let isKnown: Bool
    private let alwaysTool: Bool

    init(_ arguments: ProcessArguments) {
        let launch = ProgramLaunch(arguments)
        let script = launch.script
        let known = launch.titles + [launch.program] + (script.map { [$0.identifier] } ?? [])

        if let tool = known.lazy.compactMap(Self.toolName).first {
            name = tool
            isKnown = true
            alwaysTool = true
            return
        }
        let framework = known.lazy.compactMap { Self.frameworks[$0] }.first
        isKnown = framework != nil
        name = framework ?? script?.package ?? launch.runtime?.name ?? launch.program
        alwaysTool = launch.isInsideApplication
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
