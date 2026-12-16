defmodule CodeWriter.Check.BlankLineAfterDocExample do
  @moduledoc """
  Flags an `iex>` example in a `@moduledoc`, `@doc` or `@typedoc` text that is not followed by an
  empty line: the output of one example runs into the next `iex>` prompt, or the last example
  runs into the closing `\"\"\"`. A prompt that uses a variable bound by an earlier prompt
  continues the same example, so it is skipped.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Add an empty line after each doc example, including the last one (documentation
      guidelines).

          # preferred
          @doc \"\"\"
              iex> \#{inspect(__MODULE__)}.build_log_message(:debug, Enum, "hi")
              "[debug] [Enum] hi"

              iex> \#{inspect(__MODULE__)}.build_log_message(:warning, Map, "hey")
              "[warning] [Map] hey"

          \"\"\"

          # not preferred
          @doc \"\"\"
              iex> \#{inspect(__MODULE__)}.build_log_message(:debug, Enum, "hi")
              "[debug] [Enum] hi"
              iex> \#{inspect(__MODULE__)}.build_log_message(:warning, Map, "hey")
              "[warning] [Map] hey"
          \"\"\"
      """
    ]

  alias CodeWriter.Check.DocBlocks

  @identifier ~r/(?<![\w.:@])[a-z_][a-zA-Z0-9_]*/
  @last_example_message "Add an empty line after the last example, before the closing `\"\"\"`."
  @match_operator ~r/(?<![=!<>])=(?![=>~])/
  @next_example_message "Add an empty line before this example: it follows the last output."

  @typep entry ::
           {:prompt, non_neg_integer(), non_neg_integer(), String.t()}
           | {:blank | :fence | :text, non_neg_integer()}
  @typep issue :: {non_neg_integer(), String.t()}
  @typep state :: %{
           optional(:line) => non_neg_integer(),
           bound: MapSet.t(),
           kind: :blank | :fence | :output | :prompt | :text
         }

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for %{first_line: first_line, lines: lines} <- DocBlocks.find(source_file),
        {offset, message} <- find_missing_lines(lines) do
      format_issue(context,
        line_no: first_line + offset,
        message: message,
        trigger: "iex>"
      )
    end
  end

  @spec find_missing_lines([String.t()]) :: [{non_neg_integer(), String.t()}]
  defp find_missing_lines(lines) do
    {content, closing} = Enum.split(lines, -1)

    {issues, state} =
      content
      |> Enum.map(&String.trim/1)
      |> to_entries(0)
      |> Enum.reduce({[], %{bound: MapSet.new(), kind: :text}}, &check_entry/2)

    if closing == [""] and state.kind in ~w(output prompt)a,
      do: Enum.reverse([{state.line, @last_example_message} | issues]),
      else: Enum.reverse(issues)
  end

  @spec to_entries([String.t()], non_neg_integer()) :: [entry()]
  defp to_entries([], _index), do: []

  defp to_entries(["iex>" <> expression | lines], index) do
    {continuations, rest} = Enum.split_while(lines, &String.starts_with?(&1, "...>"))
    expression = Enum.join([expression | Enum.map(continuations, &prompt_text/1)], " ")
    last_index = index + length(continuations)

    [{:prompt, last_index, index, expression} | to_entries(rest, last_index + 1)]
  end

  defp to_entries([line | lines], index),
    do: [{line_kind(line), index} | to_entries(lines, index + 1)]

  @spec prompt_text(String.t()) :: String.t()
  defp prompt_text("...>" <> expression), do: expression

  @spec line_kind(String.t()) :: :blank | :fence | :text
  defp line_kind(""), do: :blank
  defp line_kind("```" <> _language), do: :fence
  defp line_kind(_line), do: :text

  @spec check_entry(entry(), {[issue()], state()}) :: {[issue()], state()}
  defp check_entry({:prompt, last_index, index, expression}, {issues, state}) do
    issues =
      if state.kind == :output and not uses_bound_name?(expression, state.bound),
        do: [{index, @next_example_message} | issues],
        else: issues

    bound = MapSet.union(state.bound, bound_names(expression))
    {issues, %{bound: bound, kind: :prompt, line: last_index}}
  end

  defp check_entry({:text, index}, {issues, %{kind: kind} = state})
       when kind in ~w(output prompt)a,
       do: {issues, %{state | kind: :output, line: index}}

  defp check_entry({kind, index}, {issues, _state}),
    do: {issues, %{bound: MapSet.new(), kind: kind, line: index}}

  @spec bound_names(String.t()) :: MapSet.t()
  defp bound_names(expression) do
    case Regex.split(@match_operator, expression, parts: 2) do
      [pattern, _value] -> identifiers(pattern)
      [_expression] -> MapSet.new()
    end
  end

  @spec uses_bound_name?(String.t(), MapSet.t()) :: boolean()
  defp uses_bound_name?(expression, bound),
    do: not MapSet.disjoint?(identifiers(expression), bound)

  @spec identifiers(String.t()) :: MapSet.t()
  defp identifiers(text), do: @identifier |> Regex.scan(text) |> List.flatten() |> MapSet.new()
end
