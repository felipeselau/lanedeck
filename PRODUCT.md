# Product

<!-- impeccable:product-schema 1 -->

## Platform

Native macOS 14 and later, SwiftUI, menu bar only. Not a website.

## Stack

SwiftUI, AppKit where needed, Swift Package Manager.

## Users

The owner first. Later (inferred): developers who keep several branches, worktrees and local servers going at once, often with coding agents.

## Purpose

One line per branch in progress. What was I working on, what is left, what can I close.

## Capabilities

Finds repositories and worktrees in the home folder by itself, and in other folders on request. Separates repositories, agents and servers in three tabs. Shows uncommitted and unpushed work, the pull request, its checks, and the local server with its port, processor and memory use. Opens the browser, editor, terminal or GitHub. Stops a server. Closes a finished branch's worktree.

## Constraints

- Reads only, except for the two confirmed actions: stop a server, remove a worktree.
- Uses the `gh` login that already exists. Stores no token. No telemetry, no Accessibility permission.
- Low use of energy at rest.
- English and Brazilian Portuguese. Serious and modern, close to Apple's own apps.
- The name is Lanedeck: a lane for each branch, on a deck. A sibling of Trackdeck.
