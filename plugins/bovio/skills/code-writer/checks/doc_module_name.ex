defmodule CodeWriter.Check.DocModuleName do
  @moduledoc """
  Flags a module name written out in a `@moduledoc`, `@doc` or `@typedoc` text or doctest.

  Also flags a module named through an alias of the module inside the interpolations of its
  `@moduledoc`. The `@moduledoc` comes before the aliases, so the alias does not apply there and
  the docs show the name of a module that does not exist. The message gives the full name.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Reference modules in docs and doctests with `inspect`, never with a written-out name
      (review rule R12).

          # preferred
          Creates a `\#{inspect(Bundle)}` struct.

          iex> \#{inspect(__MODULE__)}.new()

          # not preferred
          Creates a `MyApp.Booking.Bundle` struct.
      """
    ]

  alias CodeWriter.Check.DocBlocks

  @lowercase_letter ~r/[a-z]/
  @module_name ~r/(?<![\w.])[A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)+/

  @typep alias_target :: %{line: pos_integer(), module: [atom()]}
  @typep doc_reference :: %{full_name: String.t(), line: pos_integer(), name: String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    written_names(source_file, issue_meta) ++ moduledoc_alias_issues(source_file, issue_meta)
  end

  @spec written_names(SourceFile.t(), IssueMeta.t()) :: [Issue.t()]
  defp written_names(source_file, issue_meta) do
    for %{first_line: first_line, lines: lines} <- DocBlocks.find(source_file),
        {line, offset} <- Enum.with_index(lines),
        [module_name] <- Regex.scan(@module_name, line),
        Regex.match?(@lowercase_letter, module_name) do
      format_issue(issue_meta,
        line_no: first_line + offset,
        message: "Write `\#{inspect(#{module_name})}` instead of `#{module_name}` in the doc.",
        trigger: module_name
      )
    end
  end

  @spec moduledoc_alias_issues(SourceFile.t(), IssueMeta.t()) :: [Issue.t()]
  defp moduledoc_alias_issues(source_file, issue_meta) do
    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_module_references/2)
    |> elem(1)
    |> Enum.map(fn %{} = reference ->
      format_issue(issue_meta,
        line_no: reference.line,
        message:
          "Write `\#{inspect(#{reference.full_name})}`: the `@moduledoc` comes before the " <>
            "aliases, so `#{reference.name}` there is not the aliased module.",
        trigger: reference.name
      )
    end)
  end

  # Only the aliases of the module itself, written below its `@moduledoc`, are out of scope there:
  # an alias of an outer module, written before a nested module, still applies.
  @spec collect_module_references(Macro.t(), [doc_reference()]) :: {Macro.t(), [doc_reference()]}
  defp collect_module_references({:defmodule, _meta, [_name, [do: body]]} = ast, references) do
    statements = statements(body)

    alias_targets =
      statements
      |> Enum.flat_map(&alias_targets/1)
      |> Map.new()

    module_references =
      for {:@, meta, [{:moduledoc, _moduledoc_meta, [doc]}]} <- statements,
          {:__aliases__, alias_meta, [first | rest]} <- doc_aliases(doc),
          %{} = alias_target <- [alias_targets[first]],
          alias_target.line > meta[:line],
          alias_target.module != [first] do
        %{
          full_name: Enum.map_join(alias_target.module ++ rest, ".", &Atom.to_string/1),
          line: alias_meta[:line],
          name: Enum.map_join([first | rest], ".", &Atom.to_string/1)
        }
      end

    {ast, references ++ module_references}
  end

  defp collect_module_references(ast, references), do: {ast, references}

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec alias_targets(Macro.t()) :: [{atom(), alias_target()}]
  defp alias_targets({:alias, meta, [{:__aliases__, _alias_meta, [first | _rest] = module}]})
       when is_atom(first),
       do: [{List.last(module), %{line: meta[:line], module: module}}]

  defp alias_targets(
         {:alias, meta,
          [
            {:__aliases__, _alias_meta, [first | _rest] = module},
            [as: {:__aliases__, _as_meta, [name]}]
          ]}
       )
       when is_atom(first),
       do: [{name, %{line: meta[:line], module: module}}]

  defp alias_targets(_statement), do: []

  @spec doc_aliases(Macro.t()) :: [Macro.t()]
  defp doc_aliases(doc) do
    doc
    |> Macro.prewalk([], &collect_doc_alias/2)
    |> elem(1)
  end

  @spec collect_doc_alias(Macro.t(), [Macro.t()]) :: {Macro.t(), [Macro.t()]}
  defp collect_doc_alias({:__aliases__, _meta, [first | _rest]} = ast, doc_aliases)
       when is_atom(first),
       do: {ast, [ast | doc_aliases]}

  defp collect_doc_alias(ast, doc_aliases), do: {ast, doc_aliases}
end
