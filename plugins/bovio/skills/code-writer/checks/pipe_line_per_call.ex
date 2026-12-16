defmodule CodeWriter.Check.PipeLinePerCall do
  @moduledoc """
  Flags a pipe of two or more calls when one of its `|>` does not start a line: the whole pipe is
  on one line, or a `|>` is on the line of the value before it. It flags each pipe once, at the
  line of its first `|>`. A pipe of one call is left to `Credo.Check.Readability.SinglePipe`.

  The parser puts `newlines` in the metadata of an operator that starts a line, so the check reads
  only that metadata and needs no source text. After `mix format`, the `|>` of one pipe are either
  all on one line or each at the start of its own line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Break a pipe into one line per call, also when it fits on one line, and start it with the
      bare first value (review rule R42). This holds in an assertion too.

          # preferred
          origin_host =
            conn
            |> get_origin()
            |> extract_host()

          assert params
                 |> Subject.check()
                 |> to_summary() == expected_summary

          # not preferred
          origin_host = conn |> get_origin() |> extract_host()

          assert params |> Subject.check() |> to_summary() == expected_summary
      """
    ]

  @message "Break this pipe into one line per call, and start it with the bare first value."

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for meta <- Credo.Code.prewalk(source_file, &collect_pipe_line/2, []) do
      format_issue(context,
        column: meta[:column],
        line_no: meta[:line],
        message: @message,
        trigger: "|>"
      )
    end
  end

  # The walk meets the last `|>` of a pipe first. It checks the whole pipe there, then goes on
  # with the first value and the calls, so it does not check the other `|>` of the pipe again.
  @spec collect_pipe_line(Macro.t(), [keyword()]) :: {Macro.t(), [keyword()]}
  defp collect_pipe_line({:|>, _meta, [_left, _right]} = pipe, first_operator_metas) do
    {operator_metas, values} = flatten(pipe, [], [])

    {values, maybe_add_first_operator_meta(operator_metas, first_operator_metas)}
  end

  defp collect_pipe_line(ast, first_operator_metas), do: {ast, first_operator_metas}

  # Returns the metadata of each `|>` and the first value followed by the calls, in pipe order.
  @spec flatten(Macro.t(), [keyword()], [Macro.t()]) :: {[keyword(), ...], [Macro.t(), ...]}
  defp flatten({:|>, meta, [left, right]}, operator_metas, values),
    do: flatten(left, [meta | operator_metas], [right | values])

  defp flatten(first_value, operator_metas, values), do: {operator_metas, [first_value | values]}

  # A pipe whose `|>` all start a line, or a pipe of one call, adds nothing.
  @spec maybe_add_first_operator_meta([keyword(), ...], [keyword()]) :: [keyword()]
  defp maybe_add_first_operator_meta([_single_operator_meta], first_operator_metas),
    do: first_operator_metas

  defp maybe_add_first_operator_meta(
         [first_operator_meta | _other_operator_metas] = operator_metas,
         first_operator_metas
       ) do
    if Enum.all?(operator_metas, &Keyword.has_key?(&1, :newlines)),
      do: first_operator_metas,
      else: [first_operator_meta | first_operator_metas]
  end
end

