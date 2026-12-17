# CLAUDE.md

This repo is a Claude Code plugin marketplace named `bovio-skills`. It has one plugin, `bovio`.

## Layout

- `.claude-plugin/marketplace.json` lists the plugin.
- `plugins/bovio/` is the only folder that ships to users:
	- `.claude-plugin/plugin.json` is the plugin manifest.
	- `skills/<name>/SKILL.md` is one skill, with its `scripts/`, `references/`, and `evals/`.
	- `agents/<name>.md` is one subagent.
	- `hooks/hooks.json` holds the hooks.
- `scripts/` holds the repo tools. They do not ship.

## Rules

- Run `scripts/check.sh` before each commit. CI runs it too.
- Do not add `version` to `plugin.json`. Without a version, Claude Code uses the git commit SHA, so every push is an update.
- In a `SKILL.md`, write the path to a bundled file as `${CLAUDE_SKILL_DIR}/scripts/x.py`. Claude Code replaces the variable with the skill folder.
- In `hooks/hooks.json`, write the path to a bundled file as `${CLAUDE_PLUGIN_ROOT}/skills/<name>/...`.
- For another checkout, such as the BoVio API, use an env var with a default: `${BOFH_API_DIR:-$HOME/work/bofh-api}`.
- Never write a path of one machine (`/Users/...`, `~/.claude/...`). `scripts/check.sh` fails on them.
- Users call a skill as `bovio:<name>`. Use that full name when a skill, an agent, or a doc points to another skill.
- A plugin cannot ship a `CLAUDE.md` or a `.claude/rules/` file. Put a rule that must always apply in the skill description or in a hook.
- Commit messages are one line, in English.

## Add a skill from ~/.claude/skills

1. Run `scripts/import-skill.sh <name>`. It copies the skill into `plugins/bovio/skills/<name>/` and runs `scripts/check.sh`.
2. Fix each `FINDING=` line. Run the script again until it prints `CHECK=OK`.
3. Add the skill to the table in `README.md`.
4. Test the skill as the next section shows.
5. Remove the old copy from `~/.claude/skills`. If you keep it, Claude Code loads the skill twice, as `<name>` and as `bovio:<name>`.

## Test a change before you push

From the root of your clone, install the plugin from the folder once:

```
claude plugin marketplace add "$PWD"
claude plugin install bovio@bovio-skills
```

Claude Code reads a local marketplace from the folder and does not copy it. After an edit, run `/reload-plugins` in the session, or start a new session.

To test in Codex, install the plugin the same way:

```
codex plugin marketplace add "$PWD"
codex plugin add bovio@bovio-skills
```

Codex copies the plugin when you add it, so run `codex plugin add bovio@bovio-skills` again after each edit. Codex does not replace `${CLAUDE_SKILL_DIR}`, so a `SKILL.md` that uses it says that the variable is the folder of the `SKILL.md`.
