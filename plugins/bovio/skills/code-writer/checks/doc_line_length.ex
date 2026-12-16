defmodule CodeWriter.Check.DocLineLength do
  @moduledoc """
  Flags a `@moduledoc`, `@doc` or `@typedoc` source line longer than 98 characters. The repo's
  `MaxLineLength` check skips heredocs, so it does not see these lines.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: "Keep documentation lines within 98 characters, like the code.",
      params: [max_length: "The longest line allowed."]
    ],
    param_defaults: [max_length: 98]

  alias CodeWriter.Check.DocBlocks

  @url ~r{https?://}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    max_length = Params.get(params, :max_length, __MODULE__)
    source_lines = SourceFile.lines(source_file)

    for %{first_line: first_line, lines: lines} <- DocBlocks.find(source_file),
        {line_number, source_line} <- Enum.slice(source_lines, first_line - 1, length(lines)),
        String.length(source_line) > max_length,
        not Regex.match?(@url, source_line) do
      format_issue(context,
        line_no: line_number,
        message: "Doc line is #{String.length(source_line)} characters, limit #{max_length}.",
        trigger: String.trim(source_line)
      )
    end
  end
end
