defmodule CodeWriter.Check.MultiClauseHeadExtraction do
  @moduledoc """
  Flags a variable that a clause of a multi-clause function extracts from a struct or map
  pattern in its head when neither the clause's guard nor a repeated head variable reads it.

  Skips test files, selector clauses whose body is an extracted variable, and two-clause
  functions with one extracted name, unless another clause reads that name in its guard.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      check: """
      In a function with more than one clause, the head holds only what selects the clause:
      the patterns that decide which clause runs and the variables its guard reads. Bind the
      whole argument and extract the rest in the body (anti-patterns #6, review rule R14).

          # preferred
          defp maybe_convert(%Pipeline{} = pipeline, pre_book_currency) do
            %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline
            ...

          # not preferred
          defp maybe_convert(
                 %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline,
                 pre_book_currency
               ) do
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @typep extraction :: {atom(), pos_integer()}
  @typep clause_extractions :: %{
           body_only: [extraction()],
           guard_names: [atom()],
           selector?: boolean()
         }

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    for [_first, _second | _rest] = clauses <-
          FunctionClauses.functions(SourceFile.ast(source_file)),
        {line_no, variable, message} <- function_issues(Enum.map(clauses, &to_extractions/1)) do
      format_issue(issue_meta,
        line_no: line_no,
        message: message,
        trigger: Atom.to_string(variable)
      )
    end
  end

  @spec to_extractions(FunctionClauses.clause()) :: clause_extractions()
  defp to_extractions(%{arguments: arguments, body: body, guard: guard}) do
    guard_names = variable_names(guard)
    head_counts = Enum.frequencies(variable_names(arguments))
    extracted = extractions(arguments, false)

    body_only =
      Enum.filter(extracted, fn {variable, _line_no} ->
        variable not in guard_names and head_counts[variable] == 1 and not underscored?(variable)
      end)

    %{body_only: body_only, guard_names: guard_names, selector?: selector?(body, extracted)}
  end

  @spec variable_names(Macro.t()) :: [atom()]
  defp variable_names(ast) do
    ast
    |> Macro.prewalk([], &collect_variable_name/2)
    |> elem(1)
  end

  @spec collect_variable_name(Macro.t(), [atom()]) :: {Macro.t(), [atom()]}
  defp collect_variable_name({name, _meta, context} = ast, names)
       when is_atom(name) and is_atom(context),
       do: {ast, [name | names]}

  defp collect_variable_name(ast, names), do: {ast, names}

  @spec extractions(Macro.t(), boolean()) :: [extraction()]
  defp extractions({:^, _meta, _pinned}, _inside?), do: []
  defp extractions({:%, _meta, [_module, map]}, _inside?), do: extractions(map, true)
  defp extractions({:%{}, _meta, pairs}, _inside?), do: extractions(pairs, true)

  defp extractions({name, meta, context}, inside?)
       when is_atom(name) and is_atom(context) and inside?,
       do: [{name, meta[:line]}]

  defp extractions({name, _meta, context}, _inside?) when is_atom(name) and is_atom(context),
    do: []

  defp extractions({_call, _meta, arguments}, inside?) when is_list(arguments),
    do: extractions(arguments, inside?)

  defp extractions({left, right}, inside?), do: extractions([left, right], inside?)

  defp extractions(list, inside?) when is_list(list),
    do: Enum.flat_map(list, &extractions(&1, inside?))

  defp extractions(_literal, _inside?), do: []

  @spec underscored?(atom()) :: boolean()
  defp underscored?(variable), do: String.starts_with?(Atom.to_string(variable), "_")

  @spec selector?(Macro.t(), [extraction()]) :: boolean()
  defp selector?({name, _meta, context}, extracted) when is_atom(name) and is_atom(context),
    do: List.keymember?(extracted, name, 0)

  defp selector?(_body, _extracted), do: false

  @spec function_issues([clause_extractions()]) :: [{pos_integer(), atom(), String.t()}]
  defp function_issues(clauses) do
    guard_names = Enum.flat_map(clauses, & &1.guard_names)
    small_function? = small_function?(clauses)

    for %{body_only: body_only, selector?: false} <- clauses,
        {variable, line_no} <- body_only,
        variable in guard_names or not small_function? do
      {line_no, variable, message(variable, variable in guard_names)}
    end
  end

  @spec small_function?([clause_extractions()]) :: boolean()
  defp small_function?(clauses) do
    body_only_names =
      for %{body_only: body_only, selector?: false} <- clauses,
          {variable, _line_no} <- body_only,
          uniq: true,
          do: variable

    length(clauses) == 2 and length(body_only_names) <= 1
  end

  @spec message(atom(), boolean()) :: String.t()
  defp message(variable, other_guard?) when other_guard? do
    "Another clause reads `#{variable}` in its guard, but this clause extracts it in the " <>
      "head only for the body: bind the whole argument (`%Struct{} = name`) and extract " <>
      "`#{variable}` in the body."
  end

  defp message(variable, _other_guard?) do
    "No pattern or guard of this clause needs `#{variable}`: in a multi-clause function, " <>
      "bind the whole argument (`%Struct{} = name`) and extract `#{variable}` in the body."
  end
end
