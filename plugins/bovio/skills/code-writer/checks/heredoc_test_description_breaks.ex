defmodule CodeWriter.Check.HeredocTestDescriptionBreaks do
  @moduledoc """
  Flags a line of a heredoc test description that starts a condition with `and` or `or` when it
  fits on the line above within 98 columns. The conditions are the lines up to the first line
  that ends with a comma; a description without such a line is left alone. The lines are
  measured at their real indent, and the line above takes as many conditions as fit, so a third
  condition that does not fit with the first two is not flagged. A description that fits on one
  line is left to `SingleLineTestDescription`.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      In a heredoc test description, put the conditions on the first line while they fit in 98
      columns, and break the line only before the result (review rule R01).

          # preferred
          test \"\"\"
               when the provider offer is assisted and the pre-book has no chargeable price, \\
               raises an ArgumentError\\
               \"\"\",
               %{provider_offer: provider_offer} do

          # not preferred
          test \"\"\"
               when the provider offer is assisted \\
               and the pre-book has no chargeable price, \\
               raises an ArgumentError\\
               \"\"\",
               %{provider_offer: provider_offer} do
      """,
      params: [max_length: "The longest line allowed."]
    ],
    param_defaults: [max_length: 98]

  alias CodeWriter.Check.TestCode

  @condition_start ~r/^(and|or) /

  @typep move :: {pos_integer(), String.t()}
  @typep source_line :: {pos_integer(), String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)
      max_length = Params.get(params, :max_length, __MODULE__)
      lines = SourceFile.lines(source_file)

      for %{test: {:test, meta, [description | arguments]}} <- TestCode.tests(source_file),
          heredoc?(lines, meta),
          not fits_on_one_line?(description, arguments, meta, max_length),
          {line_number, connector} <- movable_conditions(lines, meta[:line], max_length) do
        format_issue(context,
          line_no: line_number,
          message:
            "Move this condition up to the line above: both fit in #{max_length} columns. " <>
              "Break a heredoc test description only before the result.",
          trigger: connector
        )
      end
    else
      []
    end
  end

  @spec heredoc?([source_line()], keyword()) :: boolean()
  defp heredoc?(lines, meta) do
    {_line_number, line} = Enum.at(lines, meta[:line] - 1)

    line
    |> String.slice((meta[:column] - 1)..-1//1)
    |> String.starts_with?(~s(test """))
  end

  # The case of SingleLineTestDescription, which asks for one line instead.
  @spec fits_on_one_line?(Macro.t(), [Macro.t()], keyword(), pos_integer()) :: boolean()
  defp fits_on_one_line?(description, arguments, meta, max_length),
    do: is_binary(description) and one_line_length(description, arguments, meta) <= max_length

  @spec one_line_length(String.t(), [Macro.t()], keyword()) :: non_neg_integer()
  defp one_line_length(description, arguments, meta) do
    text = description |> String.trim_trailing("\n") |> String.replace("\n", " ")
    line_end = line_end(arguments)

    meta[:column] - 1 + String.length(~s(test #{inspect(text)}#{line_end}))
  end

  @spec line_end([Macro.t()]) :: String.t()
  defp line_end([[do: _body]]), do: " do"
  defp line_end([_context, [do: _body]]), do: ","
  defp line_end(_arguments), do: ""

  # Walks the condition lines and keeps the line above as the fix would leave it, so a line is
  # measured against the conditions already moved up.
  @spec movable_conditions([source_line()], pos_integer(), pos_integer()) :: [move()]
  defp movable_conditions(lines, test_line, max_length) do
    case condition_lines(lines, test_line) do
      [{_line_number, first_line} | other_lines] ->
        other_lines
        |> Enum.reduce({first_line, []}, &move_up(&1, &2, max_length))
        |> elem(1)
        |> Enum.reverse()

      [] ->
        []
    end
  end

  @spec move_up(source_line(), {String.t(), [move()]}, pos_integer()) :: {String.t(), [move()]}
  defp move_up({line_number, line}, {line_above, moves}, max_length) do
    connector = connector(line)
    joined = join(line_above, line)

    if is_binary(connector) and continued?(line_above) and String.length(joined) <= max_length,
      do: {joined, [{line_number, connector} | moves]},
      else: {line, moves}
  end

  @spec connector(String.t()) :: String.t() | nil
  defp connector(line) do
    case Regex.run(@condition_start, String.trim_leading(line), capture: :all_but_first) do
      [connector] -> connector
      nil -> nil
    end
  end

  # The lines of the heredoc up to the first one that ends with a comma. Without such a line the
  # description has no result to break before.
  @spec condition_lines([source_line()], pos_integer()) :: [source_line()]
  defp condition_lines(lines, test_line) do
    {conditions, rest} =
      lines
      |> Enum.drop(test_line)
      |> Enum.take_while(fn {_line_number, line} -> not closing_line?(line) end)
      |> Enum.split_while(fn {_line_number, line} -> not last_condition?(line) end)

    case rest do
      [last_condition | _result] -> conditions ++ [last_condition]
      [] -> []
    end
  end

  @spec last_condition?(String.t()) :: boolean()
  defp last_condition?(line) do
    line
    |> without_continuation()
    |> String.ends_with?(",")
  end

  @spec closing_line?(String.t()) :: boolean()
  defp closing_line?(line), do: line |> String.trim_leading() |> String.starts_with?(~s("""))

  @spec continued?(String.t()) :: boolean()
  defp continued?(line), do: line |> String.trim_trailing() |> String.ends_with?("\\")

  @spec join(String.t(), String.t()) :: String.t()
  defp join(line_above, line),
    do: "#{without_continuation(line_above)} #{String.trim_leading(line)}"

  # The line with its indent, without the `\` at its end and the spaces before it.
  @spec without_continuation(String.t()) :: String.t()
  defp without_continuation(line) do
    line
    |> String.trim_trailing()
    |> String.replace_suffix("\\", "")
    |> String.trim_trailing()
  end
end
