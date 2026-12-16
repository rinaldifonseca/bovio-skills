defmodule CodeWriter.Check.TypeParentheses do
  @moduledoc """
  Flags a type written without parentheses (`map`) in a `@spec`, `@type`, `@typep`, `@opaque`,
  `@callback` or `@macrocallback`. Type parameters, `when` type variables, `var`, names
  (`params :: Params.t()`, also inside tuples), module attributes and `unquote` are skipped.
  `mix format` already adds the parentheses to remote types such as `String.t`.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Write types with parentheses (coding guidelines).

          # preferred
          @type age :: pos_integer()
          @spec fetch_age(map()) :: age()

          # not preferred
          @type age :: pos_integer
          @spec fetch_age(map) :: age
      """
    ]

  @not_types ~w(_ ... __MODULE__ var)a
  @quoted ~w(@ unquote)a
  @specs ~w(callback macrocallback spec)a
  @types ~w(opaque type typep)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for {name, meta} <- Credo.Code.prewalk(source_file, &collect/2, []) do
      format_issue(context,
        column: meta[:column],
        line_no: meta[:line],
        message: "Write the type `#{name}` with parentheses: `#{name}()`.",
        trigger: name
      )
    end
  end

  @spec collect(Macro.t(), [{String.t(), keyword()}]) :: {Macro.t(), [{String.t(), keyword()}]}
  defp collect({:@, _meta, [{kind, _kind_meta, [definition]}]} = ast, found)
       when kind in @specs,
       do: {ast, spec_types(definition) ++ found}

  defp collect(
         {:@, _meta, [{kind, _kind_meta, [{:"::", _type_meta, [head, body]}]}]} = ast,
         found
       )
       when kind in @types,
       do: {ast, bare_types(body, variable_names(head)) ++ found}

  defp collect(ast, found), do: {ast, found}

  @spec spec_types(Macro.t()) :: [{String.t(), keyword()}]
  defp spec_types({:when, _meta, [spec, constraints]}) when is_list(constraints) do
    variables = constraints |> Keyword.keys() |> MapSet.new()

    constraint_types =
      Enum.flat_map(constraints, fn {_name, type} -> bare_types(type, variables) end)

    spec_types(spec, variables) ++ constraint_types
  end

  defp spec_types(spec), do: spec_types(spec, MapSet.new())

  @spec spec_types(Macro.t(), MapSet.t()) :: [{String.t(), keyword()}]
  defp spec_types({:"::", _meta, [{_name, _head_meta, arguments}, return]}, variables) do
    arguments
    |> List.wrap()
    |> Enum.concat([return])
    |> Enum.flat_map(&bare_types(&1, variables))
  end

  defp spec_types(_spec, _variables), do: []

  @spec variable_names(Macro.t()) :: MapSet.t()
  defp variable_names({_name, _meta, arguments}) when is_list(arguments) do
    for {name, _meta, context} <- arguments, is_atom(context), into: MapSet.new(), do: name
  end

  defp variable_names(_head), do: MapSet.new()

  @spec bare_types(Macro.t(), MapSet.t()) :: [{String.t(), keyword()}]
  defp bare_types(type, variables) do
    type
    |> Macro.prewalk([], fn
      {quoted, _meta, _arguments}, found when quoted in @quoted ->
        {nil, found}

      {:"::", _meta, [{_name, _name_meta, context}, annotated]}, found when is_atom(context) ->
        {nil, bare_types(annotated, variables) ++ found}

      {name, meta, context} = ast, found when is_atom(name) and is_atom(context) ->
        if name in @not_types or name in variables,
          do: {ast, found},
          else: {ast, [{Atom.to_string(name), meta} | found]}

      ast, found ->
        {ast, found}
    end)
    |> elem(1)
  end
end
