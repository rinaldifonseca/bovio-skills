defmodule CodeWriter.Check.MixedExtraction do
  @moduledoc """
  Flags a single-clause function that destructures fields of a value in its head and reads
  fields of the same value in its body, with `value.field` or `%Struct{...} = value`.

  Skips test files, multi-clause functions, whose heads keep the fields that select the clause,
  values that the body binds again, and the paths of `put_in/2` and the other nested updates.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      check: """
      Inside one function, extract values one way: all in the head or all in the body
      (review rule R14).

          # preferred
          def offer_summary(%Pipeline{offer_metadata: offer_metadata, request_id: request_id}),
            do: {offer_metadata, request_id}

          # not preferred
          def offer_summary(%Pipeline{offer_metadata: offer_metadata} = pipeline),
            do: {offer_metadata, pipeline.request_id}
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @nested_updates ~w(get_and_update_in pop_in put_in update_in)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for [clause] <- FunctionClauses.functions(SourceFile.ast(source_file)),
        variable <- destructured_variables(clause.arguments),
        variable not in bound_names(binding_patterns(clause.body)),
        [line_no | _later_line_nos] <- [field_reads(clause.body, variable)] do
      format_issue(context,
        line_no: line_no,
        message:
          "`#{variable}` is destructured in the head and read again in the body: extract its " <>
            "values one way, all in the head or all in the body.",
        trigger: Atom.to_string(variable)
      )
    end
  end

  @spec destructured_variables([Macro.t()]) :: [atom()]
  defp destructured_variables(arguments) do
    arguments
    |> Macro.prewalk([], &collect_destructured_variables/2)
    |> elem(1)
  end

  @spec collect_destructured_variables(Macro.t(), [atom()]) :: {Macro.t(), [atom()]}
  defp collect_destructured_variables({:=, _meta, [left, right]} = ast, variables),
    do: {ast, destructured(left, right) ++ destructured(right, left) ++ variables}

  defp collect_destructured_variables(ast, variables), do: {ast, variables}

  @spec destructured(Macro.t(), Macro.t()) :: [atom()]
  defp destructured({name, _meta, context}, pattern) when is_atom(name) and is_atom(context) do
    if map_pattern?(pattern) and bound_names(pattern) != [], do: [name], else: []
  end

  defp destructured(_variable, _pattern), do: []

  @spec map_pattern?(Macro.t()) :: boolean()
  defp map_pattern?(pattern),
    do: match?({:%, _meta, _struct}, pattern) or match?({:%{}, _meta, _pairs}, pattern)

  @spec bound_names(Macro.t()) :: [atom()]
  defp bound_names(pattern) do
    pattern
    |> Macro.prewalk([], &collect_bound_name/2)
    |> elem(1)
  end

  @spec collect_bound_name(Macro.t(), [atom()]) :: {Macro.t(), [atom()]}
  defp collect_bound_name({:^, _meta, _pinned}, names), do: {nil, names}

  defp collect_bound_name({name, _meta, context} = ast, names)
       when is_atom(name) and is_atom(context) do
    if String.starts_with?(Atom.to_string(name), "_"),
      do: {ast, names},
      else: {ast, [name | names]}
  end

  defp collect_bound_name(ast, names), do: {ast, names}

  @spec binding_patterns(Macro.t()) :: [Macro.t()]
  defp binding_patterns(body) do
    body
    |> Macro.prewalk([], &collect_binding_pattern/2)
    |> elem(1)
  end

  @spec collect_binding_pattern(Macro.t(), [Macro.t()]) :: {Macro.t(), [Macro.t()]}
  defp collect_binding_pattern({operator, _meta, [pattern, _value]} = ast, patterns)
       when operator in ~w(= <- ->)a,
       do: {ast, [pattern | patterns]}

  defp collect_binding_pattern(ast, patterns), do: {ast, patterns}

  @spec field_reads(Macro.t(), atom()) :: [pos_integer()]
  defp field_reads(body, variable) do
    body
    |> Macro.prewalk([], &collect_field_read(&1, &2, variable))
    |> elem(1)
    |> Enum.sort()
  end

  @spec collect_field_read(Macro.t(), [pos_integer()], atom()) :: {Macro.t(), [pos_integer()]}
  defp collect_field_read({macro, meta, [_path | arguments]}, line_nos, _variable)
       when macro in @nested_updates,
       do: {{macro, meta, arguments}, line_nos}

  defp collect_field_read(ast, line_nos, variable),
    do: {ast, field_read(ast, variable) ++ line_nos}

  @spec field_read(Macro.t(), atom()) :: [pos_integer()]
  defp field_read({{:., _dot_meta, [{name, _meta, context}, field]}, meta, []}, variable)
       when name == variable and is_atom(context) and is_atom(field) do
    if meta[:no_parens], do: [meta[:line]], else: []
  end

  defp field_read({:=, meta, [pattern, {name, _variable_meta, context}]}, variable)
       when name == variable and is_atom(context) do
    if map_pattern?(pattern), do: [meta[:line]], else: []
  end

  defp field_read(_ast, _variable), do: []
end
