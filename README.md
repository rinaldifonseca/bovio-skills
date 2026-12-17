# bovio-skills

Skills for work on the BoVio API and the other Elixir projects of the BoVio team at Vio.com, in
one plugin named `bovio`. The plugin works in Claude Code, in OpenAI Codex (the `codex` CLI) and in
xAI Grok Build (the `grok` CLI).

## Install the plugin

In Claude Code, run these two commands:

```
/plugin marketplace add rinaldifonseca/bovio-skills
/plugin install bovio@bovio-skills
```

Each skill then shows as `/bovio:<skill>`.

In Codex, run these two commands:

```
codex plugin marketplace add rinaldifonseca/bovio-skills
codex plugin add bovio@bovio-skills
```

Then start Codex, open `/hooks`, and trust the hooks of the plugin. Codex runs no hook you did not
trust, and it asks again after each update of the plugin. In the Codex sandbox, the code-writer
checks need network access, because Mix opens a local socket: set
`sandbox_workspace_write.network_access = true` in the Codex `config.toml`, or turn on network
access in your permissions profile.

In Grok, run these two commands. Without `--trust`, Grok only warns that the plugin turns on
hooks, and stops.

```
grok plugin marketplace add rinaldifonseca/bovio-skills
grok plugin install bovio --trust
```

## Get updates

In Claude Code, run this command:

```
/plugin marketplace update bovio-skills
```

To get updates without the command, open `/plugin`, go to **Marketplaces**, and turn on auto-update for `bovio-skills`.

In Codex, run these two commands, then trust the hooks again in `/hooks`. Codex copies the plugin
when you add it, so add it again after the upgrade.

```
codex plugin marketplace upgrade bovio-skills
codex plugin add bovio@bovio-skills
```

In Grok, run these two commands:

```
grok plugin marketplace update bovio-skills
grok plugin update bovio
```

## Skills

| Skill | What it does |
| --- | --- |
| `code-writer` | Plans, writes and changes Elixir code and its unit tests in BoVio Elixir projects: the BoVio API, its internal dependencies, and the other apps and libraries of the team. It follows the team guidelines and the rules from code review. It comes with the `code-writer` agent (Claude Code and Grok), a hook that checks each edit (needs `jq`), and a hook that points the agent to the skill when a session starts in a BoVio project. Codex checks shell edits in the project without rewriting files and rechecks outstanding changes before the turn ends. Grok cannot see shell edits. |

## Change a skill

See [CLAUDE.md](CLAUDE.md) for the layout, the rules, and how to test a change before you push it.
