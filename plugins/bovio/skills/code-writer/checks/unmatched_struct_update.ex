defmodule CodeWriter.Check.UnmatchedStructUpdate do
  @moduledoc """
  Flags a variable that a function clause updates with `%{variable | key: value}` but binds
  without its struct type: a bare argument of the head, or a bare `variable = expression` in the
  body. A name that the clause also matches with a struct pattern, or binds to a struct literal,
  is skipped, and so are names that start with `_`.

  Skips test files.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Match the struct type where a variable that the code updates with `%{variable | ...}` is
      bound (review rule R13). The binding then fails when the value is not that struct, `nil`
      included, and the reader sees which keys the update can set.

          # preferred
          %Params.Payment{} = payment_params = build_payment_params(params)
          %{payment_params | fulfillment_date: fulfillment_date}

          # not preferred
          payment_params = build_payment_params(params)
          %{payment_params | fulfillment_date: fulfillment_date}
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @typep binding :: {atom(), pos_integer() | nil}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for clauses <- source_file |> SourceFile.ast() |> FunctionClauses.functions(),
        %{arguments: arguments, body: body, head_meta: head_meta} <- clauses,
        updated_variables = collect(body, &updated_variables/1),
        matched_variables = collect([arguments, body], &matched_variables/1),
        {variable, line_no} <- bare_bindings(arguments, body, head_meta),
        variable in updated_variables,
        variable not in matched_variables do
      format_issue(context,
        line_no: line_no,
        message:
          "`#{variable}` is updated with `%{#{variable} | ...}` but bound without its struct " <>
            "type: match it where it is bound, `%Struct{} = #{variable}`.",
        trigger: Atom.to_string(variable)
      )
    end
  end

  # The first bare binding of each name: head arguments first, then the body in source order.
  @spec bare_bindings([Macro.t()], Macro.t(), keyword()) :: [binding()]
  defp bare_bindings(arguments, body, head_meta) do
    head_bindings =
      for argument <- arguments,
          {variable, line_no} <- bare_argument_bindings(argument),
          do: {variable, line_no || head_meta[:line]}

    (head_bindings ++ bare_body_bindings(body))
    |> Enum.reject(fn {variable, _line_no} -> underscored?(variable) end)
    |> Enum.uniq_by(fn {variable, _line_no} -> variable end)
  end

  @spec bare_argument_bindings(Macro.t()) :: [binding()]
  defp bare_argument_bindings({:\\, _meta, [argument, _default]}),
    do: bare_argument_bindings(argument)

  defp bare_argument_bindings({name, meta, context}) when is_atom(name) and is_atom(context),
    do: [{name, meta[:line]}]

  defp bare_argument_bindings(_argument), do: []

  @spec bare_body_bindings(Macro.t()) :: [binding()]
  defp bare_body_bindings(body) do
    body
    |> Macro.prewalk([], fn ast, bindings -> {ast, bare_match(ast) ++ bindings} end)
    |> elem(1)
    |> Enum.reverse()
  end

  # `variable = expression`, where the expression is not a struct, a map update or another match.
  @spec bare_match(Macro.t()) :: [binding()]
  defp bare_match({:=, _meta, [_variable, {:%, _struct_meta, _struct}]}), do: []
  defp bare_match({:=, _meta, [_variable, {:=, _match_meta, _match}]}), do: []

  defp bare_match({:=, _meta, [_variable, {:%{}, _map_meta, [{:|, _update_meta, _update}]}]}),
    do: []

  defp bare_match({:=, meta, [{name, _variable_meta, context}, _expression]})
       when is_atom(name) and is_atom(context),
       do: [{name, meta[:line]}]

  defp bare_match(_ast), do: []

  @spec collect(Macro.t(), (Macro.t() -> [atom()])) :: MapSet.t(atom())
  defp collect(ast, collect_variables) do
    ast
    |> Macro.prewalk(MapSet.new(), fn node, variables ->
      {node, node |> collect_variables.() |> Enum.into(variables)}
    end)
    |> elem(1)
  end

  @spec updated_variables(Macro.t()) :: [atom()]
  defp updated_variables(
         {:%{}, _meta, [{:|, _update_meta, [{name, _variable_meta, context}, _]}]}
       )
       when is_atom(name) and is_atom(context),
       do: [name]

  defp updated_variables(_ast), do: []

  # `%Struct{} = variable`, `variable = %Struct{}` and `%Struct{} = variable = expression`.
  @spec matched_variables(Macro.t()) :: [atom()]
  defp matched_variables({:=, _meta, [{:%, _struct_meta, _struct}, right]}),
    do: variable_names(right)

  defp matched_variables({:=, _meta, [left, {:%, _struct_meta, _struct}]}),
    do: variable_names(left)

  defp matched_variables(_ast), do: []

  @spec variable_names(Macro.t()) :: [atom()]
  defp variable_names({:=, _meta, [left, _right]}), do: variable_names(left)

  defp variable_names({name, _meta, context}) when is_atom(name) and is_atom(context),
    do: [name]

  defp variable_names(_ast), do: []

  @spec underscored?(atom()) :: boolean()
  defp underscored?(variable), do: variable |> Atom.to_string() |> String.starts_with?("_")
end
