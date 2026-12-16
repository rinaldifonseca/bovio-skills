defmodule CodeWriter.Check.CaseErrorPassthrough do
  @moduledoc """
  Flags a `case` clause that returns the matched error unchanged: `{:error, reason} ->
  {:error, reason}`, `{:error, _reason} = error -> error`, `:error -> :error`, and a catch-all
  `other -> other` in a `case` with an `{:ok, ...}` clause.

  Skips test files, guarded clauses and a `case` inside an anonymous function, where a `with`
  is not wanted either.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      check: """
      Use `with` instead of `case` clauses that return the matched error unchanged
      (review rule R32).

          # preferred
          with {:ok, discount} <- fetch_discount(discount_code) do
            {:ok, apply_discount(order, discount)}
          end

          # not preferred
          case fetch_discount(discount_code) do
            {:ok, discount} -> {:ok, apply_discount(order, discount)}
            {:error, reason} -> {:error, reason}
          end
      """
    ]

  alias CodeWriter.Check.SourcePath

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for line_no <- Credo.Code.prewalk(source_file, &collect_passthrough/2, []) do
      format_issue(context,
        line_no: line_no,
        message:
          "This `case` clause returns the matched error unchanged: use `with` and let the " <>
            "error fall through.",
        trigger: "->"
      )
    end
  end

  @spec collect_passthrough(Macro.t(), [pos_integer()]) :: {Macro.t(), [pos_integer()]}
  defp collect_passthrough({:fn, _meta, _clauses}, line_nos), do: {nil, line_nos}

  defp collect_passthrough({:case, _meta, [_subject, [{:do, clauses}]]} = ast, line_nos)
       when is_list(clauses),
       do: {ast, passthrough_lines(clauses) ++ line_nos}

  defp collect_passthrough(ast, line_nos), do: {ast, line_nos}

  @spec passthrough_lines([Macro.t()]) :: [pos_integer()]
  defp passthrough_lines(clauses) do
    ok_clause? = Enum.any?(clauses, &(clause_tag(&1) == :ok))

    for {:->, meta, [[pattern], body]} <- clauses,
        normalize(pattern) == normalize(body),
        tag(pattern) == :error or (variable?(pattern) and ok_clause?) do
      meta[:line]
    end
  end

  @spec clause_tag(Macro.t()) :: atom()
  defp clause_tag({:->, _meta, [[pattern], _body]}), do: tag(pattern)
  defp clause_tag(_clause), do: nil

  @spec tag(Macro.t()) :: atom()
  defp tag({:when, _meta, [pattern, _guard]}), do: tag(pattern)
  defp tag({:=, _meta, [left, right]}), do: tag(left) || tag(right)
  defp tag({:{}, _meta, [tag | _values]}) when is_atom(tag), do: tag
  defp tag({tag, _value}) when is_atom(tag), do: tag
  defp tag(tag) when is_atom(tag), do: tag
  defp tag(_pattern), do: nil

  @spec variable?(Macro.t()) :: boolean()
  defp variable?({name, _meta, context}), do: is_atom(name) and is_atom(context)
  defp variable?(_pattern), do: false

  @spec normalize(Macro.t()) :: Macro.t()
  defp normalize(ast), do: Macro.prewalk(ast, &normalize_node/1)

  @spec normalize_node(Macro.t()) :: Macro.t()
  defp normalize_node({:=, _meta, [left, right]}) do
    if variable?(right), do: normalize_node(right), else: normalize_node(left)
  end

  defp normalize_node(ast), do: Macro.update_meta(ast, fn _meta -> [] end)
end
