---
name: overthink
description: Create, update, inspect and render OverThink .ot projects on macOS, including class, sequence and use case diagrams shared between developers and agents.
---

Use `overthink` from PATH or `~/.local/bin/overthink`. Run `overthink --version` and use `overthink doctor` to diagnose installation issues. A separately managed skill may report a missing app-managed link. In a source checkout, use `just build` and `.build/release/overthink` if needed. Keep the portable CLI beside its resource bundle.

1. Read `overthink schema` and, for an existing file, run `overthink inspect FILE --json`. Use the diagram UUID if a name is ambiguous. Read version 1 as the class-only subset. Version 2 also supports sequences. New projects use version 3, including useCase diagrams and visual containers.
2. Generate JSON directly. Keep each classifier once under model.classes. Reference its UUID through nodes[].elementId and participant.classId. Use operationId on messages so renames propagate. Use fresh UUIDs only for new declarations. For sequences set nodes and relations to empty arrays and put participants and ordered events inside sequence. Preserve free text, unknown keys, styles, coordinates, routes, hidden members and pinned nodes. Omit coordinates for new nodes unless a position is meaningful.
3. For an existing file work on a separate candidate. Keep a byte snapshot of the original. Before committing, exclusively create FILE.ot.lock beside the original with the writer PID and a unique token. If the lock exists or the disk snapshot changed, leave the original intact and report the conflict. Never remove another writer's lock. Recheck ownership and bytes immediately before replacing the original atomically. Release only your own lock. Do not write a project flagged read-only.
4. Check the candidate with `overthink validate FILE --json`. Review warnings even on success. Run `overthink render FILE --diagram ID --output NEW.png --json` and inspect the preview for crossings and clipped text. Render paths must be unused. Only use `layout` on a candidate when persisting coordinates is wanted. It rewrites the file in canonical v3 form.
5. For documentation use render with SVG or PDF, or `overthink export FILE --diagram ID --format mermaid --output NEW.mmd --json`. Report conversion losses. Open the GUI only when requested.
