#!/usr/bin/env bash
# Compiles the code-writer checks and prints `ENV EBIN`: the Mix environment whose build has Credo,
# and the folder of the check .beam files. Exits 2 when no environment has Credo compiled.
# Run the checks as
#   MIX_ENV=ENV elixir -pa EBIN -S mix do loadpaths --no-deps-check + credo --config-file credo.exs
# Without --no-deps-check, Mix compiles a stale dependency and then removes EBIN from the code
# path, so Credo runs no check. Credo `requires` would compile every check again on each hook
# call, which cost about 1.4 s per edit.
# The folder name is a hash of the check sources and of the project's Credo build, so a changed
# check or another Credo version gets its own folder. Usage: build.sh PROJECT
checks=$(cd "$(dirname "$0")" && pwd)
project=$1

# A new worktree often has only the test build, from a first `mix test`.
env=
for candidate in dev test; do
  [ -f "$project/_build/$candidate/lib/credo/ebin/credo.app" ] && { env=$candidate; break; }
done
[ -n "$env" ] || exit 2

version=$(cat "$checks"/*.ex "$project/_build/$env/lib/credo/ebin/credo.app" | shasum | cut -c1-16)
ebin="${XDG_CACHE_HOME:-$HOME/.cache}/code-writer-checks/$version"

if [ ! -d "$ebin" ]; then
  mkdir -p "$(dirname "$ebin")"
  tmp=$(mktemp -d "$ebin.XXXXXX")

  # `use Credo.Check` reads the Mix project at compile time, so Mix must run.
  (
    cd "$project" &&
      MIX_ENV=$env elixir $(printf -- '-pa %s ' _build/$env/lib/*/ebin) -e '
        [checks, out] = System.argv()
        Mix.start()
        files = Path.wildcard(Path.join(checks, "*.ex"))
        {:ok, _modules, _warnings} =
          Kernel.ParallelCompiler.compile_to_path(files, out, return_diagnostics: true)
      ' "$checks" "$tmp"
  ) >&2 || { rm -rf "$tmp"; exit 1; }

  # Two hooks can build at once. Creating the link is atomic, so the slower one drops its copy.
  ln -sn "$(basename "$tmp")" "$ebin" 2>/dev/null || rm -rf "$tmp"

  # Each change of a check or of Credo leaves a folder behind. Remove the folders no check used
  # in the last 30 days: the touch below marks the link of a folder each time it is used.
  cache=$(dirname "$ebin")
  find "$cache" -maxdepth 1 -type l -name '????????????????' -mtime +30 | while IFS= read -r old; do
    target=$(readlink "$old") && [ -n "$target" ] && rm -rf "${cache:?}/$target"
    rm -f "$old"
  done
fi

touch -h "$ebin" 2>/dev/null
echo "$env $ebin"
