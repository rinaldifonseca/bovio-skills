defmodule CodeWriter.Check.FunctionBodyForm do
  @moduledoc """
  Flags a `do ... end` function whose one-line body fits in the `, do:` form within 98 columns,
  and a `, do:` function whose body spans several lines.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Use `, do:` when the body is one short expression and `do ... end` when it spans lines
      (review rule R40).

          # preferred
          def to_text(number), do: to_string(number)

          def build(params) do
            %{
              amount: parse_amount(params),
              status: :ready
            }
          end

          # not preferred
          def to_text(number) do
            to_string(number)
          end

          def build(params),
            do: %{
              amount: parse_amount(params),
              status: :ready
            }
      """,
      params: [max_length: "The longest line the `, do:` form may take."]
    ],
    param_defaults: [max_length: 98]

  @definitions ~w(def defmacro defmacrop defp)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    max_length = Params.get(params, :max_length, __MODULE__)
    source_lines = source_file |> SourceFile.source() |> String.split("\n")

    source_file
    |> SourceFile.source()
    |> Code.string_to_quoted(
      columns: true,
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true
    )
    |> find_definitions()
    |> Enum.flat_map(&issues_for(&1, source_lines, max_length, issue_meta))
  end

  @spec find_definitions({:ok, Macro.t()} | {:error, term()}) :: [Macro.t()]
  defp find_definitions({:ok, ast}) do
    ast
    |> Macro.prewalk([], &collect_definition/2)
    |> elem(1)
  end

  defp find_definitions({:error, _reason}), do: []

  @spec collect_definition(Macro.t(), [Macro.t()]) :: {Macro.t(), [Macro.t()]}
  defp collect_definition({definition, _meta, [_head, [_body]]} = ast, definitions)
       when definition in @definitions,
       do: {ast, [ast | definitions]}

  defp collect_definition(ast, definitions), do: {ast, definitions}

  @spec issues_for(Macro.t(), [String.t()], pos_integer(), IssueMeta.t()) :: [Issue.t()]
  defp issues_for({_definition, meta, [_head, [{_do, body}]]}, lines, max_length, issue_meta) do
    cond do
      meta[:do] && fits_keyword_form?(meta, lines, max_length) ->
        [
          issue(
            issue_meta,
            meta,
            "Write this one-expression body with `, do:`, it fits in one line."
          )
        ]

      is_nil(meta[:do]) and keyword_body_spans_lines?(meta, body) ->
        [issue(issue_meta, meta, "Write this body with `do ... end`, it spans several lines.")]

      true ->
        []
    end
  end

  @spec fits_keyword_form?(keyword(), [String.t()], pos_integer()) :: boolean()
  defp fits_keyword_form?(meta, lines, max_length) do
    do_line = meta[:do][:line]
    body_line = lines |> Enum.at(do_line) |> String.trim()

    meta[:line] == do_line and meta[:end][:line] == do_line + 2 and
      not String.starts_with?(body_line, "#") and
      fits_in_one_line?(lines, meta, body_line, max_length)
  end

  @spec fits_in_one_line?([String.t()], keyword(), String.t(), pos_integer()) :: boolean()
  defp fits_in_one_line?(lines, meta, body_line, max_length) do
    head_line = lines |> Enum.at(meta[:line] - 1) |> String.slice(0, meta[:do][:column] - 1)
    head = String.trim(head_line)
    indentation = String.length(head_line) - String.length(String.trim_leading(head_line))

    "#{head}, do: #{body_line}"
    |> Code.format_string!(line_length: max_length - indentation)
    |> IO.iodata_to_binary()
    |> String.contains?("\n")
    |> Kernel.not()
  end

  @spec keyword_body_spans_lines?(keyword(), Macro.t()) :: boolean()
  defp keyword_body_spans_lines?(meta, body) do
    {_body, body_lines} = Macro.prewalk(body, [], &collect_line/2)

    is_list(meta[:end_of_expression]) and meta[:end_of_expression][:line] > Enum.min(body_lines)
  end

  @spec collect_line(Macro.t(), [pos_integer()]) :: {Macro.t(), [pos_integer()]}
  defp collect_line({_name, meta, _arguments} = ast, lines) when is_list(meta),
    do: {ast, List.wrap(meta[:line]) ++ lines}

  defp collect_line(ast, lines), do: {ast, lines}

  @spec issue(IssueMeta.t(), keyword(), String.t()) :: Issue.t()
  defp issue(issue_meta, meta, message) do
    format_issue(issue_meta, line_no: meta[:line], message: message, trigger: "do")
  end
end
