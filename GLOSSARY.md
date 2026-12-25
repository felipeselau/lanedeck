# Glossary

- **Root**: a folder the person chose. Repositories are looked for inside it.
- **Repository**: one Git object store, however many worktrees it has.
- **Main worktree**: the folder that holds the repository itself. It can never be closed.
- **Linked worktree**: a folder made by `git worktree add`.
- **Work item**: one branch in progress, with its worktree if it has one. One line in the panel. In Portuguese: frente.
- **Integrated**: the branch's own commits are in the default branch on the remote, or its pull request was merged with exactly this last commit. A branch that never had its own commits is **unstarted**, not integrated.
- **Server**: a process of this person that listens on a TCP port and whose working directory is inside a worktree.
- **Tool process**: an editor, agent or language server that listens on a port. It is never shown as a server and never stopped.
- **Agent**: a coding agent, such as Claude Code or Codex, whose working directory is inside a worktree. It is working, waiting for the person, idle, or just open when its activity cannot be known.
- **In use**: a worktree with an agent in it. It is always a work item and can never be closed.
- **Lane**: the line of a work item in the panel. In Portuguese: raia.
- **Usage**: the tokens an agent session used, and what they would cost at the API list price. Always an estimate, never a bill.
- **Next step**: the one thing that is left for a work item. It decides the sentence and the section.
- **Close**: stop the item's servers and remove its linked worktree. The branch itself stays in the repository.
- **Blocker**: a fact that makes closing impossible.
- **Close review**: everything found about a worktree just before closing, shown to the person and checked again before acting.
