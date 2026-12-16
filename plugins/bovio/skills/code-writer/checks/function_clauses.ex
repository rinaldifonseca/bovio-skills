defmodule CodeWriter.Check.FunctionClauses do
  @moduledoc """
  Groups the `def` and `defp` clauses of each module of a source AST into functions, in source
  order. Clauses without a body, such as headers for default arguments, are left out.
  """

  @definitions ~w(def defp)a

  @type clause :: %{
          arguments: [Macro.t()],
          body: Macro.t(),
          guard: Macro.t() | nil,
          head_meta: keyword(),
          key: {Macro.t(), arity()}
        }

  @doc """
  Returns one list of clauses per function.
  """
  @spec functions(Macro.t()) :: [[clause()]]
  def functions(ast) do
    ast
    |> Macro.prewalk([], &collect_module_clauses/2)
    |> elem(1)
    |> Enum.flat_map(&Enum.chunk_by(&1, fn clause -> clause.key end))
  end

  @spec collect_module_clauses(Macro.t(), [[clause()]]) :: {Macro.t(), [[clause()]]}
  defp collect_module_clauses(
         {:defmodule, _meta, [_name, [{:do, body} | _blocks]]} = ast,
         modules
       ),
       do: {ast, [Enum.flat_map(body_expressions(body), &to_clause/1) | modules]}

  defp collect_module_clauses(ast, modules), do: {ast, modules}

  @spec body_expressions(Macro.t()) :: [Macro.t()]
  defp body_expressions({:__block__, _meta, expressions}), do: expressions
  defp body_expressions(expression), do: [expression]

  @spec to_clause(Macro.t()) :: [clause()]
  defp to_clause({kind, _meta, [head, [{:do, body} | _blocks]]}) when kind in @definitions do
    {{name, head_meta, arguments}, guard} = split_guard(head)
    arguments = List.wrap(arguments)

    [
      %{
        arguments: arguments,
        body: body,
        guard: guard,
        head_meta: head_meta,
        key: {name, length(arguments)}
      }
    ]
  end

  defp to_clause(_expression), do: []

  @spec split_guard(Macro.t()) :: {Macro.t(), Macro.t() | nil}
  defp split_guard({:when, _meta, [call, guard]}), do: {call, guard}
  defp split_guard(call), do: {call, nil}
end
