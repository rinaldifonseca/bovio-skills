# bovio-skills

Claude Code skills for work on the BoVio API and the other Elixir projects of the BoVio team at
Vio.com, in one plugin named `bovio`.

## Install the plugin

In Claude Code, run these two commands:

```
/plugin marketplace add rinaldifonseca/bovio-skills
/plugin install bovio@bovio-skills
```

Each skill then shows as `/bovio:<skill>`.

## Get updates

Run this command:

```
/plugin marketplace update bovio-skills
```

To get updates without the command, open `/plugin`, go to **Marketplaces**, and turn on auto-update for `bovio-skills`.

## Skills

| Skill | What it does |
| --- | --- |
| `code-writer` | Plans, writes and changes Elixir code and its unit tests in BoVio Elixir projects: the BoVio API, its internal dependencies, and the other apps and libraries of the team. It follows the team guidelines and the rules from code review. It comes with the `code-writer` agent and a hook that checks each edit (needs `jq`). |

## Change a skill

See [CLAUDE.md](CLAUDE.md) for the layout, the rules, and how to test a change before you push it.
