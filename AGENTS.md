# OverThink

OverThink is an offline UML editor for macOS on Apple Silicon. The native
editor and CLI share a Swift core.

## Working agreements

- Read README.md and the relevant documentation before editing. Discussion
  and planning alone do not authorize changes.
- Follow explicit user requirements. Prefer small, maintainable changes
  consistent with the existing code.
- Before adding or replacing a production dependency, explain the need,
  check system alternatives and obtain approval.
- Report assumptions, compatibility risks and deviations from approved plans.
- Use English for AGENTS.md and Russian for user documentation.

## Where to start

| Area | Source | Guide |
|---|---|---|
| Model, layout, rendering, storage and sessions | Sources/OverThinkCore | docs/architecture.md |
| Document compatibility | Sources/overthink/ot.schema.json | docs/document-format.md |
| Native editor | Sources/OverThinkMac | docs/user-guide.md |
| Commands and protocol | Sources/overthink | docs/cli.md |
| Diagram agent workflows | skills/overthink/SKILL.md | docs/agents.md |
| Installation and releases | scripts, justfile, VERSION | docs/installation.md, docs/development.md |
| Verification | Tests, Examples | docs/testing.md |

## Invariants

- Keep validation, transactions, layout, rendering and export shared between
  the CLI and GUI. Keep SwiftUI and AppKit out of OverThinkCore.
- Preserve offline operation, atomic model edits, unknown-field protection
  and version checks. Use ProjectFile for coordinated writes.
- Preserve UUIDs, manual positions, pins, routes, styles and unrelated data
  during targeted edits.
- Update the schema, format guide, examples, fixtures and tests together
  when changing the document format. Explain compatibility implications.
- Keep CLI help, schemas, JSON responses, exit codes, tests and documentation
  consistent. Document each command with its arguments, effects and a working
  example. Update the bundled skill when agent workflows change.

## User projects

Follow skills/overthink/SKILL.md. Inspect the intended project, lock state,
active session and current revision with the matching CLI before editing.
Preview transactions with --dry-run. Respect session permissions and review
decisions. Proposals live only in the open editor session. Only the user
accepts or rejects them in the GUI. Never overwrite user JSON directly or
bypass locks.

## Verification

- For code changes run `just lint`, `swift test` and `swift build -c release`.
- For CLI changes run `sh Tests/cli.sh` against the updated release build.
  For session changes also run `sh Tests/session.sh` in a graphical session.
- For visual changes render representative examples and inspect the output
  before updating fixtures. Exercise affected GUI interactions.
- For packaging or installation changes run `just check`.
- For documentation changes verify links, examples and consistency with the
  implementation. Report checks performed and scenarios left unverified.
