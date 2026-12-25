# Lanedeck

Native macOS menu bar app for developers. One line per branch in progress, never one per module.
It answers three questions: what was I working on, what is left, what can I close.
SwiftUI and Swift Package Manager; there is no Xcode on this Mac.

- `swift build` works with the Command Line Tools. Run tests with `scripts/test.sh`, never with bare `swift test`. `#Preview` does not work: leave it out.
- `scripts/bundle.sh` builds and signs the app in `dist/`. The visible name and the bundle id are only in `identity.env`; code reads them from the bundle.
- No code comments. No third-party dependencies. Minimum macOS is 14; guard anything newer with `if #available`.
- Vocabulary is in `GLOSSARY.md`. Interfaces between modules are in `docs/CONTRACT.md`.
- Every user-facing sentence exists in `Resources/en.lproj` and `Resources/pt-BR.lproj`.
- Never use the name, text, artwork or code of another product. Prices, competitors and launch plans never go in this repository.

## Safety rules, not negotiable

- Reading a repository never changes it: no fetch, `GIT_OPTIONAL_LOCKS=0` always.
- `git worktree remove` is the only command that changes a repository. Never `--force`, never for the main worktree, always after a fresh check and a confirmation.
- A process gets a signal only after its PID, start time, command and port are checked again. SIGTERM first.
- The GitHub login belongs to `gh`. The app never reads, asks for or stores a token.
- Agents are only observed. Never install hooks or change their settings. Only `ClaudeUsageReader` opens session files, for identifiers, model and token counts, never text. Show "working" only when the agent itself says so.
- No telemetry. No Accessibility permission.
- Tests create their own temporary repositories and processes. They never touch real ones, and they clean up.
- Snapshots are drawn off screen. They open no visible window and never capture the screen.
