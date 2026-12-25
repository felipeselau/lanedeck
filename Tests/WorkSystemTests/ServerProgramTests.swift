import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct ServerProgramTests {
    struct Example: CustomTestStringConvertible {
        var executable: String
        var arguments: [String]
        var name: String
        var tool = false
        var ports = [3000]
        var testDescription: String { "\(arguments.joined(separator: " ")) on \(ports)" }

        init(_ executable: String, _ arguments: [String], _ name: String, tool: Bool = false, ports: [Int] = [3000]) {
            self.executable = executable
            self.arguments = arguments
            self.name = name
            self.tool = tool
            self.ports = ports
        }
    }

    private static let home = NSHomeDirectory()
    private static let node = "/opt/homebrew/Cellar/node/24.1.0/bin/node"
    private static let python = "/opt/homebrew/Frameworks/Python.framework/Versions/3.13/Resources/Python.app/Contents/MacOS/Python"

    static let servers = [
        Example(node, ["node", "/x/node_modules/.bin/vite", "--port", "3000"], "vite"),
        Example(node, ["node", "/x/node_modules/.pnpm/vite@6.0.0/node_modules/vite/bin/vite.js"], "vite"),
        Example(node, ["next-server (v15.1.0)"], "next"),
        Example(node, ["node", "/x/node_modules/next/dist/server/lib/start-server.js"], "next"),
        Example(node, ["node", "--inspect", "-r", "dotenv/config", "/x/node_modules/.bin/astro", "dev"], "astro"),
        Example(node, ["node", "/x/node_modules/@angular/cli/bin/ng.js", "serve"], "angular"),
        Example(node, ["node", "/x/.claude/worktrees/one/node_modules/.bin/vite"], "vite"),
        Example(node, ["node", "server.js"], "node"),
        Example(node, ["node", "/x/claude/cursor.js"], "node"),
        Example(node, ["node", "-e", "require('/x/node_modules/vite')"], "node"),
        Example(node, ["node", "server.js"], "node", ports: [3000, 9229]),
        Example("/x/.bun/bin/bun", ["bun", "run", "dev"], "bun"),
        Example("/x/.bun/bin/bun", ["bun", "--bun", "/x/node_modules/.bin/vite"], "vite"),
        Example("/opt/homebrew/bin/deno", ["deno", "run", "-A", "main.ts"], "deno"),
        Example("/opt/homebrew/bin/deno", ["deno", "run", "-A", "npm:vite@6"], "vite"),
        Example(python, ["python3", "-m", "http.server", "8000"], "python"),
        Example(python, ["/x/.venv/bin/python3.13", "/x/.venv/bin/uvicorn", "app:app"], "uvicorn"),
        Example(python, ["python", "-m", "flask", "run"], "flask"),
        Example(python, ["python", "manage.py", "runserver"], "django"),
        Example(python, ["python", "-m", "debugpy", "--listen", "5678", "app.py"], "python"),
        Example("/x/ruby/3.4/bin/ruby", ["ruby", "bin/rails", "server"], "rails"),
        Example("/x/ruby/3.4/bin/ruby", ["puma 6.4.2 (tcp://localhost:3000) [shop]"], "puma"),
        Example("/opt/homebrew/bin/php", ["php", "artisan", "serve"], "laravel"),
        Example("/x/target/debug/shop-api", ["target/debug/shop-api"], "shop-api"),
        Example("/x/api", [], "api"),
    ]

    static let tools = [
        Example("\(home)/.local/share/claude/versions/2.1.3", ["claude", "--resume"], "claude", tool: true),
        Example(node, ["node", "/x/node_modules/@anthropic-ai/claude-code/cli.js"], "claude", tool: true),
        Example("/opt/homebrew/bin/codex", ["codex"], "codex", tool: true),
        Example("/x/vendor/codex-aarch64-apple-darwin", ["codex-aarch64-apple-darwin"], "codex", tool: true),
        Example(node, ["node", "/x/node_modules/typescript/lib/tsserver.js"], "tsserver", tool: true),
        Example(node, ["node", "/x/node_modules/.bin/pyright-langserver", "--stdio"], "pyright", tool: true),
        Example(node, ["node", "\(home)/.vscode/extensions/some.tool-1.0/server.js"], "node", tool: true),
        Example("/x/go/bin/gopls", ["gopls", "serve"], "gopls", tool: true),
        Example("/x/bin/rust-analyzer", ["rust-analyzer"], "rust-analyzer", tool: true),
        Example("/Library/Developer/usr/bin/sourcekit-lsp", ["sourcekit-lsp"], "sourcekit-lsp", tool: true),
        Example("/x/copilot-language-server", ["copilot-language-server"], "copilot", tool: true),
        Example("/x/bin/lua-language-server", ["lua-language-server"], "lua-language-server", tool: true),
        Example("\(home)/Library/Application Support/Figma/FigmaAgent.app/Contents/MacOS/figma_agent", ["figma_agent"], "figma_agent", tool: true),
        Example("/Applications/Cursor.app/Contents/Frameworks/Cursor Helper.app/Contents/MacOS/Cursor Helper", ["Cursor Helper"], "Cursor Helper", tool: true),
        Example("\(home)/Applications/Some.app/Contents/MacOS/some", ["some"], "some", tool: true),
        Example(python, ["python", "/x/site-packages/debugpy/adapter", "--port", "5678"], "debugpy", tool: true),
        Example("/x/go/bin/dlv", ["dlv", "dap"], "dlv", tool: true),
        Example(node, ["node", "--inspect", "script.js"], "node", tool: true, ports: [9229]),
        Example(node, ["node", "--inspect", "script.js"], "node", tool: true, ports: [9229, 9230]),
    ]

    @Test(arguments: servers + tools) func recognises(_ example: Example) {
        let program = ServerProgram(ProcessArguments(executable: example.executable, values: example.arguments))
        #expect(program.name == example.name)
        #expect(program.isTool(listeningOn: example.ports) == example.tool)
    }
}
