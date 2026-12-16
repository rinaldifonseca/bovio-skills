defmodule CodeWriter.Check.WordListSigil do
  @moduledoc """
  Flags a list literal of plain atoms that is not written as `~w()a`, and a list literal of
  strings without spaces that is not written as `~w()`. Typespecs are skipped.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Write lists of atoms with `~w()a` and lists of strings with `~w()`, also one-item lists
      (review rule R43).

          # preferred
          @required_params ~w(author description title)a
          @allowed_values ~w(a b c)

          # not preferred
          @required_params [:author, :description, :title]
          @allowed_values ["a", "b", "c"]
      """
    ]

  @not_words ~w(false nil true)a
  @not_word_characters ~r/[\s()\\]|#\{/
  @typespecs ~w(callback macrocallback opaque spec type typep)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    source_file
    |> SourceFile.source()
    |> Code.string_to_quoted(
      columns: true,
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true
    )
    |> find_word_lists()
    |> Enum.map(fn {meta, sigil} ->
      format_issue(context,
        column: meta[:column],
        line_no: meta[:line],
        message: "Write this list with `#{sigil}`.",
        trigger: "["
      )
    end)
  end

  @spec find_word_lists({:ok, Macro.t()} | {:error, term()}) :: [{keyword(), String.t()}]
  defp find_word_lists({:ok, ast}) do
    ast
    |> Macro.prewalk([], &collect_word_list/2)
    |> elem(1)
    |> Enum.reverse()
  end

  defp find_word_lists({:error, _reason}), do: []

  @spec collect_word_list(Macro.t(), [{keyword(), String.t()}]) ::
          {Macro.t(), [{keyword(), String.t()}]}
  defp collect_word_list({:@, _meta, [{attribute, _attribute_meta, _value}]}, word_lists)
       when attribute in @typespecs,
       do: {nil, word_lists}

  defp collect_word_list(
         {:__block__, meta, [[_element | _elements] = elements]} = ast,
         word_lists
       ) do
    cond do
      Enum.all?(elements, &plain_atom?/1) -> {ast, [{meta, "~w()a"} | word_lists]}
      Enum.all?(elements, &word_string?/1) -> {ast, [{meta, "~w()"} | word_lists]}
      true -> {ast, word_lists}
    end
  end

  defp collect_word_list(ast, word_lists), do: {ast, word_lists}

  @spec plain_atom?(Macro.t()) :: boolean()
  defp plain_atom?({:__block__, meta, [atom]}) when is_atom(atom),
    do: atom not in @not_words and is_nil(meta[:delimiter])

  defp plain_atom?(_element), do: false

  @spec word_string?(Macro.t()) :: boolean()
  defp word_string?({:__block__, _meta, [string]}) when is_binary(string),
    do: string != "" and not Regex.match?(@not_word_characters, string)

  defp word_string?(_element), do: false
end
