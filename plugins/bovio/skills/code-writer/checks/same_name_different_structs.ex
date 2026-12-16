defmodule CodeWriter.Check.SameNameDifferentStructs do
  @moduledoc """
  Flags a variable that the clauses of one `case`, or of the `else` of one `with`, bind to
  structs of different modules, such as one `decision` name for an accepted and a refused
  decision struct. Names that start with `_` are skipped.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Name each variable after the struct it holds (review rule R19). When the clauses of
      one `case` or `with ... else` bind different structs, give each clause its own name, with
      the variant before the family word.

          # preferred
          case Decision.resolve(offer) do
            {:ok, %Decision.Accepted{} = accepted_decision} -> accept(accepted_decision)
            {:ok, %Decision.Refused{} = refused_decision} -> refuse(refused_decision)
          end

          # not preferred
          case Decision.resolve(offer) do
            {:ok, %Decision.Accepted{} = decision} -> accept(decision)
            {:ok, %Decision.Refused{} = decision} -> refuse(decision)
          end
      """
    ]

  @typep struct_binding :: {atom(), String.t(), pos_integer() | nil}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for {variable, line_no, struct_names} <-
          Credo.Code.prewalk(source_file, &collect_conflicts/2, []) do
      format_issue(context,
        line_no: line_no,
        message: message(variable, struct_names),
        trigger: Atom.to_string(variable)
      )
    end
  end

  @spec collect_conflicts(Macro.t(), [{atom(), pos_integer() | nil, [String.t()]}]) ::
          {Macro.t(), [{atom(), pos_integer() | nil, [String.t()]}]}
  defp collect_conflicts({:case, _meta, [_subject, [{:do, clauses}]]} = ast, conflicts)
       when is_list(clauses),
       do: {ast, conflicts(clauses) ++ conflicts}

  defp collect_conflicts({:with, _meta, arguments} = ast, conflicts) when is_list(arguments) do
    case List.last(arguments) do
      [{:do, _body} | _blocks] = blocks ->
        else_clauses = Keyword.get(blocks, :else, [])
        {ast, conflicts(else_clauses) ++ conflicts}

      _last_argument ->
        {ast, conflicts}
    end
  end

  defp collect_conflicts(ast, conflicts), do: {ast, conflicts}

  # One entry per name bound to two or more struct modules, at the first binding whose module
  # differs from the module of the first one.
  @spec conflicts([Macro.t()]) :: [{atom(), pos_integer() | nil, [String.t()]}]
  defp conflicts(clauses) do
    groups =
      clauses
      |> Enum.flat_map(&clause_bindings/1)
      |> Enum.reject(fn {variable, _struct_name, _line_no} -> underscored?(variable) end)
      |> Enum.group_by(&elem(&1, 0))

    for {variable, [{_variable, first_struct_name, _line_no} | _rest] = bindings} <- groups,
        struct_names = bindings |> Enum.map(&elem(&1, 1)) |> Enum.uniq(),
        length(struct_names) > 1 do
      {_variable, _struct_name, line_no} =
        Enum.find(bindings, fn {_variable, struct_name, _line_no} ->
          struct_name != first_struct_name
        end)

      {variable, line_no, struct_names}
    end
  end

  @spec clause_bindings(Macro.t()) :: [struct_binding()]
  defp clause_bindings({:->, _meta, [[{:when, _when_meta, [pattern, _guard]}], _body]}),
    do: struct_bindings(pattern)

  defp clause_bindings({:->, _meta, [[pattern], _body]}), do: struct_bindings(pattern)
  defp clause_bindings(_clause), do: []

  @spec struct_bindings(Macro.t()) :: [struct_binding()]
  defp struct_bindings(pattern) do
    pattern
    |> Macro.prewalk([], fn ast, bindings -> {ast, struct_match(ast) ++ bindings} end)
    |> elem(1)
    |> Enum.reverse()
  end

  # `%Struct{} = variable` and `variable = %Struct{}`.
  @spec struct_match(Macro.t()) :: [struct_binding()]
  defp struct_match({:=, meta, [{:%, _struct_meta, [struct_name, _fields]}, variable]}),
    do: struct_variable_bindings(variable, struct_name, meta)

  defp struct_match({:=, meta, [variable, {:%, _struct_meta, [struct_name, _fields]}]}),
    do: struct_variable_bindings(variable, struct_name, meta)

  defp struct_match(_ast), do: []

  @spec struct_variable_bindings(Macro.t(), Macro.t(), keyword()) :: [struct_binding()]
  defp struct_variable_bindings({name, _variable_meta, context}, struct_name, meta)
       when is_atom(name) and is_atom(context),
       do: [{name, Macro.to_string(struct_name), meta[:line]}]

  defp struct_variable_bindings(_variable, _struct_name, _meta), do: []

  @spec message(atom(), [String.t()]) :: String.t()
  defp message(variable, struct_names) do
    structs = Enum.map_join(struct_names, " and ", &"`#{&1}`")
    suggested_names = Enum.map(struct_names, &suggested_name(variable, &1))

    suggestion =
      if Enum.uniq(suggested_names) == suggested_names,
        do: ", such as #{Enum.map_join(suggested_names, " and ", &"`#{&1}`")}",
        else: ""

    "`#{variable}` holds #{structs} in the clauses of one `case` or `with ... else`: give " <>
      "each clause a name after its own struct#{suggestion}."
  end

  # The variable name with the last part of the struct name before it, when it does not have it.
  @spec suggested_name(atom(), String.t()) :: String.t()
  defp suggested_name(variable, struct_name) do
    variable_name = Atom.to_string(variable)

    variant =
      struct_name
      |> String.split(".")
      |> List.last()
      |> Macro.underscore()

    if String.contains?("_#{variable_name}_", "_#{variant}_"),
      do: variable_name,
      else: "#{variant}_#{variable_name}"
  end

  @spec underscored?(atom()) :: boolean()
  defp underscored?(variable), do: variable |> Atom.to_string() |> String.starts_with?("_")
end
