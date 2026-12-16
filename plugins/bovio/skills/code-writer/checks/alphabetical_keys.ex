defmodule CodeWriter.Check.AlphabeticalKeys do
  @moduledoc """
  Flags a map, struct or keyword list (literal, pattern, update or call options, logger metadata
  included) whose atom or string keys are not in alphabetical order. A comment above or inside
  it marks an order that matters, so it is skipped, and so is a keyword list compared with `==`
  or matched as a pattern. `do`/`else` blocks, `defdelegate` options, the leading `values:` of
  an `#{inspect(Ecto.Enum)}` field and Ecto `from` are skipped, as the repo writes them. A pair
  of keys counts as sorted when it is sorted by bytes, by `_`-separated words or without case.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Keep the keys of maps, structs and keyword lists in alphabetical order, unless the order
      matters; then say why in a comment (review rule R16).

          # preferred
          %Date{day: 1, month: 1, year: year}
          Logger.info("Booking created.", booking_id: booking.id, provider_code: provider_code)

          # not preferred
          %Date{year: year, month: 1, day: 1}
          Logger.info("Booking created.", provider_code: provider_code, booking_id: booking.id)
      """
    ]

  @block_keywords ~w(after catch do else rescue)a
  @comparisons ~w(!= !== == ===)a
  @ordered_calls ~w(defdelegate from)a

  @typep key :: %{line: pos_integer(), name: String.t()}
  @typep keyed :: %{first_line: pos_integer(), last_line: pos_integer() | nil, pairs: list()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    lines = source_file |> SourceFile.source() |> String.split("\n")

    for keyed <- find_keyed(source_file),
        keys = to_keys(keyed.pairs),
        not commented?(lines, keyed, keys),
        [key, next_key] <- Enum.chunk_every(keys, 2, 1, :discard),
        after?(key.name, next_key.name) do
      format_issue(context,
        line_no: key.line,
        message: "Sort the keys alphabetically: `#{key.name}` comes after `#{next_key.name}`.",
        trigger: key.name
      )
    end
  end

  @spec find_keyed(SourceFile.t()) :: [keyed()]
  defp find_keyed(source_file) do
    source_file
    |> SourceFile.source()
    |> Code.string_to_quoted(
      columns: true,
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true
    )
    |> case do
      {:ok, ast} -> ast |> Macro.prewalk([], &collect/2) |> elem(1)
      {:error, _reason} -> []
    end
  end

  @spec collect(Macro.t(), [keyed()]) :: {Macro.t(), [keyed()]}
  defp collect({:%{}, meta, [{:|, _update_meta, [_map, pairs]}]} = ast, keyed)
       when is_list(pairs),
       do: {ast, [build_keyed(meta, pairs) | keyed]}

  defp collect({:%{}, meta, pairs} = ast, keyed), do: {ast, [build_keyed(meta, pairs) | keyed]}

  defp collect({:__block__, meta, [[_pair | _pairs] = pairs]} = ast, keyed),
    do: {ast, add_keyword(keyed, meta, pairs)}

  defp collect({name, _meta, _arguments}, keyed) when name in @ordered_calls,
    do: {nil, keyed}

  # A keyword list compared with another value, or matched as a pattern, must keep its order.
  defp collect({operator, meta, [left, right]}, keyed) when operator in @comparisons,
    do: {{operator, meta, [skip_keyword(left), skip_keyword(right)]}, keyed}

  defp collect({:=, meta, [pattern, value]}, keyed),
    do: {{:=, meta, [skip_keyword(pattern), value]}, keyed}

  defp collect(
         {:field, meta, [_name, {:__aliases__, _alias_meta, ~w(Ecto Enum)a}, options]} = ast,
         keyed
       )
       when is_list(options),
       do: {ast, add_keyword(keyed, meta, drop_leading_values(options))}

  defp collect({name, meta, [_argument | _arguments] = arguments} = ast, keyed)
       when name not in ~w(%{} __block__ |)a and is_list(meta) do
    case List.last(arguments) do
      [_pair | _pairs] = pairs -> {ast, add_keyword(keyed, meta, pairs)}
      _argument -> {ast, keyed}
    end
  end

  defp collect(ast, keyed), do: {ast, keyed}

  @spec add_keyword([keyed()], keyword(), list()) :: [keyed()]
  defp add_keyword(keyed, meta, pairs) do
    if Enum.all?(pairs, &option?/1), do: [build_keyed(meta, pairs) | keyed], else: keyed
  end

  @spec skip_keyword(Macro.t()) :: Macro.t()
  defp skip_keyword({:__block__, _meta, [[_pair | _pairs] = pairs]} = operand) do
    if Enum.all?(pairs, &option?/1), do: nil, else: operand
  end

  defp skip_keyword(operand), do: operand

  @spec drop_leading_values(list()) :: list()
  defp drop_leading_values([{{:__block__, _meta, ~w(values)a}, _values} | options]), do: options
  defp drop_leading_values(options), do: options

  @spec option?(term()) :: boolean()
  defp option?({{:__block__, meta, [key]}, _value}) when is_atom(key),
    do: meta[:format] == :keyword and key not in @block_keywords

  defp option?(_pair), do: false

  @spec build_keyed(keyword(), list()) :: keyed()
  defp build_keyed(meta, pairs),
    do: %{first_line: meta[:line], last_line: meta[:closing][:line], pairs: pairs}

  @spec to_keys(list()) :: [key()]
  defp to_keys(pairs) do
    keys =
      Enum.map(pairs, fn
        {{:__block__, meta, [key]}, _value} when is_atom(key) or is_binary(key) ->
          %{kind: is_atom(key), line: meta[:line], name: to_string(key)}

        _pair ->
          nil
      end)

    if Enum.all?(keys, &is_map/1) and keys |> Enum.uniq_by(& &1.kind) |> length() == 1,
      do: Enum.map(keys, &Map.delete(&1, :kind)),
      else: []
  end

  @spec commented?([String.t()], keyed(), [key()]) :: boolean()
  defp commented?(_lines, _keyed, []), do: false

  defp commented?(lines, keyed, keys) do
    last_line = keyed.last_line || List.last(keys).line

    lines
    |> Enum.slice(max(keyed.first_line - 2, 0)..(last_line - 1)//1)
    |> Enum.any?(&String.starts_with?(String.trim_leading(&1), "#"))
  end

  @spec after?(String.t(), String.t()) :: boolean()
  defp after?(name, next_name) do
    name > next_name and String.split(name, "_") > String.split(next_name, "_") and
      String.downcase(name) > String.downcase(next_name)
  end
end
