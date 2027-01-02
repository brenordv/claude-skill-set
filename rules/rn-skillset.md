# Skill set rules after a compaction

The rules of the skill set are in the global instruction file, `~/.claude/CLAUDE.md`. They bind
in each session, before and after a compaction.

After a compaction, do these steps before the next action:

1. If the numbered rules of `~/.claude/CLAUDE.md` are not in context, read that file again.
2. If that file has the import line `@~/.claude/.rn-skillset/custom-instructions.md`, read
   `~/.claude/.rn-skillset/custom-instructions.md` too. Use that fixed path only. If the read
   fails, tell the user one time.
3. Do the re-anchor of `~/.claude/skills/brain/knowledge/task-workflows.md`, ⛔ Hard Rules,
   item 3.
