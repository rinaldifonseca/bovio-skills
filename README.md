# bovio-skills

Skills for work on the BoVio API and the other Elixir projects of the BoVio team at Vio.com, in
one plugin named `bovio`. The plugin currently supports two clients: **Claude Code** and the **OpenAI Codex CLI**.

## Install the plugin

### Claude Code

Run these slash commands in Claude Code.

```
/plugin marketplace add rinaldifonseca/bovio-skills
/plugin install bovio@bovio-skills
```

Each skill then shows as `/bovio:<skill>`.

### Codex CLI

Run these commands in your terminal.

```
codex plugin marketplace add rinaldifonseca/bovio-skills
codex plugin add bovio@bovio-skills
```

Run `codex plugin list` to confirm that `bovio@bovio-skills` is installed and enabled. Start a new
Codex session in the BoVio project, open `/hooks`, and review and trust the hooks from `bovio`.

The Elixir checks use `jq`, Python 3, and the project's compiled Credo dependency. If Mix reports
that it cannot open a local TCP socket (`:eperm`), allow network access in the active Codex
permissions profile. For the `workspace-write` sandbox, the corresponding setting in
`config.toml` is `sandbox_workspace_write.network_access = true`.

## Get updates

In Claude Code, run this command:

```
/plugin marketplace update bovio-skills
```

To get updates without the command, open `/plugin`, go to **Marketplaces**, and turn on auto-update for `bovio-skills`.

In the terminal, refresh the Codex marketplace and reinstall the plugin to update the local copy.

```
codex plugin marketplace upgrade bovio-skills
codex plugin add bovio@bovio-skills
```

Start a new Codex session and open `/hooks` to review any new or changed hooks that need trust.

## Skills

| Skill | What it does |
| --- | --- |
| `code-writer` | Plans, writes and changes Elixir code and its unit tests in BoVio Elixir projects: the BoVio API, its internal dependencies, and the other apps and libraries of the team. It follows the team guidelines and the rules from code review. In Claude Code it also provides the `code-writer` agent. Both clients include a hook that checks each edit (needs `jq`), and a hook that points the agent to the skill when a session starts in a BoVio project. Codex checks shell edits in the project without rewriting files and rechecks outstanding changes before the turn ends. |

## Change a skill

See [CLAUDE.md](CLAUDE.md) for the layout, the rules, and how to test a change before you push it.
