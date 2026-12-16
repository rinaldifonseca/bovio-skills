defmodule CodeWriter.Check.DocBlocks do
  @moduledoc """
  Finds the `@moduledoc`, `@doc` and `@typedoc` texts of a source file, with the source line of
  each text line. Interpolations are blanked, so `\#{inspect(Module)}` leaves no module name in
  the text. `false` docs and keyword docs are skipped.
  """

  alias Credo.SourceFile

  @doc_attributes ~w(doc moduledoc typedoc)a
  @raw_interpolation ~r/#\{[^}]*\}/

  @type t :: %{first_line: pos_integer(), lines: [String.t()]}

  @doc """
  Returns one entry per documentation text in the source file.
  """
  @spec find(SourceFile.t()) :: [t()]
  def find(%SourceFile{} = source_file) do
    source_file
    |> SourceFile.source()
    |> Code.string_to_quoted(
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true
    )
    |> collect_blocks()
  end

  @spec collect_blocks({:ok, Macro.t()} | {:error, term()}) :: [t()]
  defp collect_blocks({:ok, ast}) do
    ast
    |> Macro.prewalk([], &collect_block/2)
    |> elem(1)
    |> Enum.reverse()
  end

  defp collect_blocks({:error, _reason}), do: []

  @spec collect_block(Macro.t(), [t()]) :: {Macro.t(), [t()]}
  defp collect_block({:@, _meta, [{attribute, _attribute_meta, [value]}]} = ast, blocks)
       when attribute in @doc_attributes do
    case to_block(value) do
      nil -> {ast, blocks}
      block -> {ast, [block | blocks]}
    end
  end

  defp collect_block(ast, blocks), do: {ast, blocks}

  @spec to_block(Macro.t()) :: t() | nil
  defp to_block({:__block__, meta, [text]}) when is_binary(text), do: build(meta, text)
  defp to_block({:<<>>, meta, parts}), do: build(meta, Enum.map_join(parts, &to_text/1))

  defp to_block({sigil, meta, [{:<<>>, _parts_meta, parts}, _modifiers]})
       when sigil in ~w(sigil_S sigil_s)a do
    text = Enum.map_join(parts, &to_text/1)
    build(meta, Regex.replace(@raw_interpolation, text, ""))
  end

  defp to_block(_value), do: nil

  @spec to_text(Macro.t()) :: String.t()
  defp to_text(part) when is_binary(part), do: part
  defp to_text({:__block__, _meta, [part]}) when is_binary(part), do: part
  defp to_text(_interpolation), do: ""

  @spec build(keyword(), String.t()) :: t()
  defp build(meta, text) do
    first_line = if meta[:delimiter] == ~s("""), do: meta[:line] + 1, else: meta[:line]

    %{first_line: first_line, lines: String.split(text, "\n")}
  end
end
