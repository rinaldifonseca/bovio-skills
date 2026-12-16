defmodule CodeWriter.Check.VariantVariableName do
  @moduledoc """
  Flags a variable that a function body binds to a struct of a nested module but names after
  the parent module, not after the struct: `decision` for the `Confirmed` struct of a
  `Decision` module. The variable takes the name of the struct, such as `confirmed_decision`.

  Reads every `=` of a function body in lib code with a struct on one side and a variable on the
  other: matches, `case` and `with` clauses and built structs. Skips function heads, where the
  function name often gives the struct (`put_rejected_decision/2`), names that start with `_`,
  and a name that the clauses of one `case` or `with ... else` bind to different structs, which
  `SameNameDifferentStructs` reports.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Name a variable after the struct it holds, not after its parent module (review rule
      R19). A variant of a family of structs keeps the variant in the name.

          # preferred
          retail_offer_decision: %Response.RetailOffer.Decision.Confirmed{} = confirmed_decision

          # not preferred
          retail_offer_decision: %Response.RetailOffer.Decision.Confirmed{} = decision
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @kind_segments ~w(Data Request Response Result)a

  @typep binding :: {String.t(), pos_integer(), [atom()]}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for clauses <- source_file |> SourceFile.ast() |> FunctionClauses.functions(),
        %{body: body} <- clauses,
        clause_conflicts = clause_conflicts(body),
        {name, line_no, segments} <- bindings(body),
        parent_name?(name, segments),
        {name, line_no} not in clause_conflicts do
      format_issue(context, line_no: line_no, message: message(name, segments), trigger: name)
    end
  end

  @spec bindings(Macro.t()) :: [binding()]
  defp bindings(ast) do
    ast
    |> Macro.prewalk([], fn node, bindings -> {node, struct_bindings(node) ++ bindings} end)
    |> elem(1)
    |> Enum.reverse()
  end

  @spec struct_bindings(Macro.t()) :: [binding()]
  defp struct_bindings({:=, _meta, [left, right]}),
    do: struct_binding(left, right) ++ struct_binding(right, left)

  defp struct_bindings(_ast), do: []

  # `%Struct{} = variable = call()` holds the variable inside the right side.
  @spec struct_binding(Macro.t(), Macro.t()) :: [binding()]
  defp struct_binding(
         {:%, _meta, [{:__aliases__, _alias_meta, segments}, _fields]},
         {:=, _inner_meta, [variable, _value]}
       ),
       do: variable_binding(variable, segments)

  defp struct_binding({:%, _meta, [{:__aliases__, _alias_meta, segments}, _fields]}, variable),
    do: variable_binding(variable, segments)

  defp struct_binding(_struct, _variable), do: []

  @spec variable_binding(Macro.t(), [atom()]) :: [binding()]
  defp variable_binding({name, meta, context}, segments)
       when is_atom(name) and is_atom(context) and length(segments) > 1,
       do: [{Atom.to_string(name), meta[:line], segments}]

  defp variable_binding(_variable, _segments), do: []

  # The bindings of each name that the clauses of one `case` or `with ... else` bind to two or
  # more structs.
  @spec clause_conflicts(Macro.t()) :: MapSet.t({String.t(), pos_integer()})
  defp clause_conflicts(ast) do
    ast
    |> Macro.prewalk(MapSet.new(), fn node, conflicts ->
      {node, node |> clauses() |> conflicts() |> Enum.into(conflicts)}
    end)
    |> elem(1)
  end

  @spec clauses(Macro.t()) :: [Macro.t()]
  defp clauses({:case, _meta, [_subject, [{:do, clauses}]]}) when is_list(clauses), do: clauses

  defp clauses({:with, _meta, [_ | _] = arguments}) do
    case List.last(arguments) do
      [{:do, _body} | _blocks] = blocks -> Keyword.get(blocks, :else, [])
      _last_argument -> []
    end
  end

  defp clauses(_ast), do: []

  @spec conflicts([Macro.t()]) :: [{String.t(), pos_integer()}]
  defp conflicts(clauses) do
    clauses
    |> Enum.flat_map(&clause_bindings/1)
    |> Enum.group_by(fn {name, _line_no, _segments} -> name end)
    |> Enum.flat_map(&conflict_lines/1)
  end

  @spec clause_bindings(Macro.t()) :: [binding()]
  defp clause_bindings({:->, _meta, [[pattern], _body]}), do: bindings(pattern)
  defp clause_bindings(_clause), do: []

  @spec conflict_lines({String.t(), [binding()]}) :: [{String.t(), pos_integer()}]
  defp conflict_lines({name, bindings}) do
    structs = bindings |> Enum.map(fn {_name, _line_no, segments} -> segments end) |> Enum.uniq()
    if length(structs) > 1, do: Enum.map(bindings, &{name, elem(&1, 1)}), else: []
  end

  # A struct whose last segment names a kind of value, such as `HotelContent.Response`, is not a
  # variant: its parent names the domain value, so `hotel_content` is the right name.
  @spec parent_name?(String.t(), [atom()]) :: boolean()
  defp parent_name?(name, segments) do
    not String.starts_with?(name, "_") and List.last(segments) not in @kind_segments and
      name == segments |> parent() |> underscore()
  end

  @spec message(String.t(), [atom()]) :: String.t()
  defp message(name, segments) do
    struct_name = segments |> List.last() |> underscore()

    "`#{name}` holds a `#{Enum.join(segments, ".")}` but is named after `#{parent(segments)}`. " <>
      "Name it after the struct, such as `#{struct_name}_#{name}`."
  end

  @spec parent([atom()]) :: atom()
  defp parent(segments), do: Enum.at(segments, -2)

  @spec underscore(atom()) :: String.t()
  defp underscore(segment), do: segment |> Atom.to_string() |> Macro.underscore()
end
