defmodule CodeWriter.Check.NegatedCondition do
  @moduledoc """
  Flags a negated comparison that has a positive form: `not (a > b)`, `not Decimal.gt?(a, b)`,
  `not Decimal.negative?(a)`, also with `!`. An `and` or `or` of two of them, the negated range
  check, gets one message for both. A line is reported once.

  A negation without a positive form, such as `not is_nil(value)`, is not flagged.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Write a comparison in its positive form, without a negation (review rule R41).

          # preferred
          Decimal.gte?(kickback, 0) and Decimal.lte?(kickback, Decimal.new("0.05"))

          # not preferred
          not Decimal.negative?(kickback) and not Decimal.gt?(kickback, Decimal.new("0.05"))
      """
    ]

  @connectives ~w(and or && ||)a
  @decimal_functions %{
    {:gt?, 2} => "`Decimal.lte?/2`",
    {:lt?, 2} => "`Decimal.gte?/2`",
    {:negative?, 1} => "`Decimal.gte?(value, 0)`",
    {:positive?, 1} => "`Decimal.lte?(value, 0)`"
  }
  @negations ~w(not !)a
  @operators %{
    !=: "`==`",
    <: "`>=`",
    <=: "`>`",
    ==: "`!=`",
    >: "`<=`",
    >=: "`<`"
  }

  @typep negation :: {pos_integer(), String.t(), String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    source_file
    |> Credo.Code.prewalk(&collect_negation/2, [])
    |> Enum.reverse()
    |> Enum.uniq_by(fn {line_no, _message, _trigger} -> line_no end)
    |> Enum.map(fn {line_no, message, trigger} ->
      format_issue(context, line_no: line_no, message: message, trigger: trigger)
    end)
  end

  # The walk meets an `and` before its sides, so its message comes first on its line.
  @spec collect_negation(Macro.t(), [negation()]) :: {Macro.t(), [negation()]}
  defp collect_negation({connective, meta, [left, right]} = ast, negations)
       when connective in @connectives do
    left_form = maybe_positive_form(left)
    right_form = maybe_positive_form(right)

    {ast, range_negation(connective, meta[:line], left_form, right_form) ++ negations}
  end

  defp collect_negation({negation, meta, [_condition]} = ast, negations)
       when negation in @negations,
       do:
         {ast, comparison_negation(negation, meta[:line], maybe_positive_form(ast)) ++ negations}

  defp collect_negation(ast, negations), do: {ast, negations}

  @spec range_negation(atom(), pos_integer(), String.t() | nil, String.t() | nil) :: [negation()]
  defp range_negation(_connective, _line_no, left_form, right_form)
       when is_nil(left_form) or is_nil(right_form),
       do: []

  defp range_negation(connective, line_no, left_form, right_form) do
    message =
      "Both sides of this `#{connective}` are negated comparisons. Write them in their " <>
        "positive form: #{left_form} #{connective} #{right_form}."

    [{line_no, message, Atom.to_string(connective)}]
  end

  @spec comparison_negation(atom(), pos_integer(), String.t() | nil) :: [negation()]
  defp comparison_negation(_negation, _line_no, positive_form) when is_nil(positive_form),
    do: []

  defp comparison_negation(negation, line_no, positive_form) do
    message = "Write this negated comparison in its positive form: use #{positive_form}."
    [{line_no, message, Atom.to_string(negation)}]
  end

  # The positive form of a negated comparison, `nil` for any other expression.
  @spec maybe_positive_form(Macro.t()) :: String.t() | nil
  defp maybe_positive_form({negation, _meta, [comparison]}) when negation in @negations,
    do: maybe_comparison_positive_form(comparison)

  defp maybe_positive_form(_condition), do: nil

  @spec maybe_comparison_positive_form(Macro.t()) :: String.t() | nil
  defp maybe_comparison_positive_form({operator, _meta, [_left, _right]})
       when is_map_key(@operators, operator),
       do: @operators[operator]

  defp maybe_comparison_positive_form(
         {{:., _dot_meta, [{:__aliases__, _alias_meta, ~w(Decimal)a}, name]}, _meta, arguments}
       )
       when is_list(arguments),
       do: @decimal_functions[{name, length(arguments)}]

  defp maybe_comparison_positive_form(_comparison), do: nil
end

