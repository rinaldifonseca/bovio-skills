---
name: code-writer
description: |
  MANDATORY skill for ALL planning, writing and changing of Elixir code in BoVio projects: the
  BoVio API (bofh-api), its internal dependencies, and every other Elixir app or library of the
  BoVio team (the FindHotel and viodotcom GitHub organizations), unit tests included. Use it
  whenever you plan, implement, write, add, create, build, generate, modify, refactor, update or
  extend Elixir code or tests there, and in every subagent that writes that code. It holds the
  team coding, documentation, type spec and test guidelines, the rules from code review, and the
  checks that run after each edit. On how the code is written, it wins over any other skill or
  workflow.
---

# Code Writer Skill

How to plan, write and change Elixir code in BoVio projects. The rules live in the references
below. This file says when to read each one, what to check before you finish, and how to run the
checks.

## Code Writing Process

### Step 1: Load and Review Guidelines

Read each reference below with the `Read` tool, one file per call, and not with `cat` in Bash:
Bash cuts the output of the long ones. If you have no `Read` tool, read those files in parts.

Before writing ANY code, read these references in this order:

1. `references/coding-guidelines.md`: code style, module layout and ordering, naming, pattern
   matching, type specs, structs, dependencies and mocks.
2. `references/documentation-guidelines.md`: `@moduledoc` and `@doc`, examples, module
   references with `inspect`, line length.
3. `references/test-guidelines.md`: unit test structure, descriptions, mocks, doctests and
   factories.
4. `references/type-specification-guidelines.md`: precise `@spec` and `@type`.
5. `references/anti-patterns.md`: patterns that must not appear in the code you write.
6. `references/review-rules.md`: rules from real code review comments, each with an ID (`R16`).
   When it disagrees with another reference, follow `review-rules.md`.
7. Only in a BoVio API checkout (it has `apps/core/`): `references/bovio-api.md`, its apps,
   mocks, factories and logger, and `references/core-data-guidelines.md` when a Core module reads
   or writes the database.

The rules come from reviews of the BoVio API, so their examples name its modules (`BoFH.Mock`,
`Factory.Entity.*`, `BoFH.Common.Logger`, `Entity.Error`, `Test.Assert`). In another project,
apply each rule with the module of that project that does the same job. When the project has
none, do what its sibling modules do.

### Step 2: Understand the Context

Before implementing, gather context by:

1. **Learn the project**: its layout (an umbrella with `apps/*`, or one app), its `CLAUDE.md` or
   `AGENTS.md`, its `.formatter.exs` and `.credo.exs`, and in `test/support/` its mocks,
   factories and assert helpers. Find its logger and its error type. In an umbrella, identify
   the app where the code goes. In the BoVio API, `references/bovio-api.md` has these facts.

2. **Search for similar implementations** in the codebase to maintain consistency

3. **Search for existing named helpers** before writing inline operations. If the codebase already
   has a function like `PriceConverter.find_net_rates_price!/1`, call it rather than writing an
   inline `Enum.find` with pattern match destructuring. If the helper is private in another module,
   move it to a shared module and call it from both (R51). Never copy it. Named helpers provide
   domain-specific error messages and are reusable across modules.

4. **Identify dependencies** and required modules

### Step 3: Plan the Implementation

Create a plan with the rules of the Step 1 references:

1. **Module structure**: module name, `use`, `import` and `alias` directives, module attributes
   and types
2. **Function signatures**: names, type specs and pattern matching in the parameters
3. **Documentation**: `@moduledoc`, `@doc` with examples, and doctests where they run
4. **Tests**: test file, scenarios to cover, and the mocks and factories they need

A plan can mark a public name as a `contract`, a name the story or a consumer already uses, or
as a `proposal`, a name the plan author picked:

- When the plan marks a public name as a proposal, the naming rules of the references win over
  the name written in the plan. Rename it and report the rename
- When the plan marks a public name as a contract, keep that name and report the conflict. Do not
  rename a contract on your own

### Step 4: Write Code Following Guidelines

Write the code with every rule of the Step 1 references. `references/coding-guidelines.md` has
the module layout ("Order of Module Attributes and Directives"), behaviours and mocks
("Dependency Injection"), and Ecto embedded schemas and TypedStruct structs ("Structs").

### Step 5: Write Comprehensive Tests

Write the unit tests with `references/test-guidelines.md`. In the BoVio API, for a Core module
that reads or writes the database, also follow the "Testing Guidelines" of
`references/core-data-guidelines.md`.

### Step 6: Validate Against Guidelines

Before finalizing, verify:

- [ ] Ordering, naming, pattern matching, specs and structs follow
      `references/coding-guidelines.md`, and the specs are precise
      (`references/type-specification-guidelines.md`)
- [ ] Every module and public function has docs that follow
      `references/documentation-guidelines.md`
- [ ] Tests follow `references/test-guidelines.md`
- [ ] **No anti-patterns present (verify against `references/anti-patterns.md`)**, multi-clause
      heads included (#6)
- [ ] **Every rule of `references/review-rules.md` that applies to the changed lines is followed**.
  A function whose clauses already match literal values in the head keeps that style: to add an
  argument, add it to every clause, and do not wrap the old function in a new arity to avoid
  touching it (R14, R31). The checker skips those heads too.
- [ ] **Extracted helpers or refactored patterns applied to all occurrences** (grep the codebase
  for the same inline pattern and apply the change consistently, or list remaining occurrences)
- [ ] Code formatted with `mix format`, and no Credo warnings would be introduced
- [ ] The code-writer checks are clean on every line you changed. The hook runs them after each
      edit, but it does not see every Bash edit, and the Credo run of the project does not run
      them. From the repository:

      ```bash
      ${CLAUDE_SKILL_DIR}/checks/check_changes.sh <base-ref>
      ```

      `${CLAUDE_SKILL_DIR}` is the folder of this `SKILL.md`, so use that folder when your agent
      shows the variable as it is. `<base-ref>` is the commit your work started from. Leave it out
      when nothing is committed yet. The script formats each changed file and prints the broken
      rules. Fix every one before you report the work done, and run it again until its last line
      says no rule is broken. A rule left here becomes a review comment later. If it says the
      checks did not run, run the command it gives and run it again

## Integration with Codebase

**Internal dependencies**: a dependency declared in `mix.exs` with `repo: @hex_repo` (the private
hex repository) or with `github: "viodotcom/..."` is internal, like `bofh_providers` or `raa_sdk`.
A change that belongs to one of them goes to its own repository, not to this one, and this skill
applies there too:
- Never edit files under `deps/`. Mix replaces them, and the change never reaches the dependency.
- To use the change here before it is released, point the dependency to your local checkout with
  `path:` in `mix.exs` (`{:raa_sdk, path: "../raa-sdk-elixir"}`). Never commit that `path:`.

**Commands**: `mix test`, `mix format`, and the Credo and Dialyzer runs of the project. Use its
`Makefile` target when it has one, like `make credo` in the BoVio API.

## Requirements of the Checks

The plugin that ships this skill runs `checks/check_file.sh` as a hook after each edit and each
shell command. Claude Code supplies the paths of shell edits. In Codex, Python 3 records the
current BoVio project's tracked and non-ignored Elixir files that differ from HEAD before and
after a shell command. It checks the changed content with the same Credo rules, reports formatting
without rewriting the files, and verifies outstanding edits again at the end of the turn. Concurrent
writes in the same checkout can appear in the same comparison. Grok does not supply shell paths. The hook and `checks/check_changes.sh` work on macOS and Linux, and need:

- `jq`: the hook reads the edit from its JSON. Without `jq` the hook says so and checks nothing.
- `bash`, `git`, `shasum`, and Elixir with Mix.
- Credo 1.6 or later compiled in the project. When it is not compiled, the hook gives the
  command to compile it.
- `python3`, for the warm VM that runs a check in about 0.2s. Without it, each check starts a new
  VM and takes about 3s.

The hook runs only in a BoVio API checkout and in the repositories of the `FindHotel` and
`viodotcom` GitHub organizations. `CODE_WRITER_ORGS` changes that list (`FindHotel|viodotcom`).
The checks that know the apps and the logger of the BoVio API (`CommonLogger`, `OtherAppAlias`,
`OtherAppPrefix`) run only in a BoVio API checkout. To turn the checks off in one project, add
its folder to `${XDG_CACHE_HOME:-$HOME/.cache}/code-writer-checks/off`.
