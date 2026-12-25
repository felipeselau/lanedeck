# Lanedeck

A menu bar app for macOS 14 and later. One lane per branch in progress, with its agent, worktree, local server, Git state and pull request.

- Build the app: `scripts/bundle.sh`
- Run the tests: `scripts/test.sh`

It reads repositories and changes them in one way only: it removes the worktree of a merged branch, after checking it and asking. See `CLAUDE.md` for the safety rules and `docs/CONTRACT.md` for the modules.

The app icon is drawn by the app itself. `scripts/icon.sh` writes `Resources/AppIcon.icns`.
