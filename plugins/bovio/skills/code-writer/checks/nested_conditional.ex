defmodule CodeWriter.Check.NestedConditional do
  @moduledoc """
  Flags an `if`, `unless`, `case`, `cond` or `with` inside a branch of another one in one
  function body. Only the outermost nested conditional is reported, and an anonymous function
  starts a new body. Skips test files.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      check: """
      Do not nest conditionals (`if`, `unless`, `case`, `cond`, `with`) inside other
      conditionals in one function body: extract the inner block into a named private
      function (anti-patterns #3). For a `with` inside a `with`, merge the inner steps into
      the outer `with` instead (review rule R33).

          # preferred
          defp maybe_convert_prices(%Pipeline{} = pipeline, source_currency, target_currency)
               when source_currency == target_currency,
               do: {:ok, pipeline}

          defp maybe_convert_prices(%Pipeline{} = pipeline, source_currency, target_currency),
            do: convert_prices(pipeline, source_currency, target_currency)

          defp convert_prices(%Pipeline{} = pipeline, source_currency, target_currency) do
            case CurrencyRates.fetch_exchange_rate(source_currency, target_currency) do
              ...
            end
          end

          # not preferred
          if source_currency == target_currency do
            {:ok, pipeline}
          else
            case CurrencyRates.fetch_exchange_rate(source_currency, target_currency) do
              ...
            end
          end
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @conditionals ~w(case cond if unless with)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for clauses <- FunctionClauses.functions(SourceFile.ast(source_file)),
        clause <- clauses,
        {kind, line_no, outer_kind} <- nested(clause.body, nil) do
      format_issue(context,
        line_no: line_no,
        message: message(kind, outer_kind),
        trigger: Atom.to_string(kind)
      )
    end
  end

  @spec nested(Macro.t(), atom() | nil) :: [{atom(), pos_integer(), atom()}]
  defp nested({:fn, _meta, clauses}, _outer_kind), do: nested(clauses, nil)

  defp nested({kind, meta, arguments}, outer_kind)
       when kind in @conditionals and is_list(arguments) and not is_nil(outer_kind),
       do: [{kind, meta[:line], outer_kind}]

  defp nested({kind, _meta, arguments}, _outer_kind)
       when kind in @conditionals and is_list(arguments) do
    {heads, branches} = Enum.split(arguments, -1)
    nested(heads, nil) ++ nested(branches, kind)
  end

  defp nested({:->, _meta, [_patterns, body]}, outer_kind), do: nested(body, outer_kind)

  defp nested({call, _meta, arguments}, outer_kind) when is_list(arguments),
    do: nested(call, outer_kind) ++ nested(arguments, outer_kind)

  defp nested({left, right}, outer_kind), do: nested([left, right], outer_kind)

  defp nested(list, outer_kind) when is_list(list),
    do: Enum.flat_map(list, &nested(&1, outer_kind))

  defp nested(_leaf, _outer_kind), do: []

  @spec message(atom(), atom()) :: String.t()
  defp message(kind, outer_kind) when kind == :with and outer_kind == :with do
    "`with` is nested inside `with` in one function body: merge the inner steps into the " <>
      "outer `with` (review rule R33)."
  end

  defp message(kind, outer_kind) do
    "`#{kind}` is nested inside `#{outer_kind}` in one function body: extract the inner block " <>
      "into a named private function."
  end
end
