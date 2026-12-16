defmodule CodeWriter.Check.DocTableAlignment do
  @moduledoc """
  Flags a Markdown table in a `@moduledoc`, `@doc` or `@typedoc` whose columns are not aligned:
  a row whose `|` signs are not at the same columns as in the row above it, or a separator row
  whose `-` signs do not fill a column. `mix format` does not change doc text, so it does not
  align these tables.

  A table is a run of lines that start with `|`, whose second line is the separator row. The
  check reads the source lines, so an interpolation counts with its source width. It reports one
  issue per table, on the first row that breaks the alignment, so a row added to an aligned table
  gets the issue.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Align the columns of a Markdown table in docs (review rule R39): pad each cell with
      spaces to the width of its column, so every `|` of a column is on the same column, and
      fill each cell of the separator row with `-`.

          # preferred
          | RAA `reason`    | Price accuracy result |
          | --------------- | --------------------- |
          | `price_matched` | `:price_accurate`     |

          # not preferred
          | RAA `reason` | Price accuracy result |
          | --- | --- |
          | `price_matched` | `:price_accurate` |
      """
    ]

  alias CodeWriter.Check.DocBlocks

  @separator_row ~r/^\|[\s:|-]*-[\s:|-]*$/

  @typep row :: {pos_integer(), String.t()}
  @typep layout :: {[non_neg_integer()], non_neg_integer()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    source_lines = SourceFile.lines(source_file)

    for %{first_line: first_line, lines: lines} <- DocBlocks.find(source_file),
        table <- tables(Enum.slice(source_lines, first_line - 1, length(lines))),
        {line_no, source_line} <- first_misaligned_row(table) do
      format_issue(context,
        line_no: line_no,
        message:
          "Align the columns of this doc table: pad each cell to the width of its column, so " <>
            "every `|` of a column is on the same column, and fill the separator row with `-`.",
        trigger: String.trim(source_line)
      )
    end
  end

  @spec tables([row()]) :: [[row()]]
  defp tables(rows) do
    for [_header, {_line_no, separator} | _body] = table <- Enum.chunk_by(rows, &table_row?/1),
        Regex.match?(@separator_row, String.trim(separator)),
        do: table
  end

  @spec table_row?(row()) :: boolean()
  defp table_row?({_line_no, line}), do: String.starts_with?(String.trim_leading(line), "|")

  @spec first_misaligned_row([row()]) :: [row()]
  defp first_misaligned_row([_header, separator | _body] = table) do
    broken_rows =
      for [{_above_line_no, above}, {_line_no, line} = row] <-
            Enum.chunk_every(table, 2, 1, :discard),
          layout(above) != layout(line),
          do: row

    Enum.take(broken_rows ++ narrow_separator(separator), 1)
  end

  # The columns of the `|` signs that split cells, and the width of the row. An escaped `\|`
  # is cell text.
  @spec layout(String.t()) :: layout()
  defp layout(line) do
    graphemes = String.graphemes(String.trim_trailing(line))

    columns =
      for {[previous, "|"], column} <-
            Enum.with_index(Enum.chunk_every(["" | graphemes], 2, 1, :discard)),
          previous != "\\",
          do: column

    {columns, length(graphemes)}
  end

  # A separator cell keeps at most one space on each side of its `-` signs.
  @spec narrow_separator(row()) :: [row()]
  defp narrow_separator({_line_no, line} = row) do
    cells = line |> String.trim() |> String.trim("|") |> String.split("|")

    if Enum.any?(cells, &(String.length(String.trim(&1)) < String.length(&1) - 2)),
      do: [row],
      else: []
  end
end
