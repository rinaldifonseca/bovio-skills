defmodule CodeWriter.Check.SingleLineTestDescription do
  @moduledoc """
  Flags a heredoc test description that fits on one line. It fits when `test "<description>"`
  and what the formatter keeps on its line, ` do` or the `,` before the context argument, stay
  within 98 columns at the test's indent. The context map does not count: the formatter moves
  it to the next line. A heredoc with interpolation is left alone.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Write the test description on one line when it fits in 98 columns. Use a heredoc only
      when it does not fit (review rule R01).

          # preferred
          test "returns the decorated booking",
               %{confirmed_booking: confirmed_booking} do

          # not preferred
          test \"\"\"
               returns the decorated booking\\
               \"\"\",
               %{confirmed_booking: confirmed_booking} do
      """,
      params: [max_length: "The longest line allowed."]
    ],
    param_defaults: [max_length: 98]

  alias CodeWriter.Check.TestCode

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)
      max_length = Params.get(params, :max_length, __MODULE__)
      lines = SourceFile.lines(source_file)

      for %{test: {:test, meta, [description | arguments]}} <- TestCode.tests(source_file),
          is_binary(description),
          heredoc?(lines, meta),
          one_line_length(description, arguments, meta) <= max_length do
        format_issue(context,
          line_no: meta[:line],
          message: "Write the test description on one line: it fits in #{max_length} columns.",
          trigger: "test"
        )
      end
    else
      []
    end
  end

  @spec heredoc?([{pos_integer(), String.t()}], keyword()) :: boolean()
  defp heredoc?(lines, meta) do
    {_line_number, line} = Enum.at(lines, meta[:line] - 1)

    line
    |> String.slice((meta[:column] - 1)..-1//1)
    |> String.starts_with?(~s(test """))
  end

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
end
