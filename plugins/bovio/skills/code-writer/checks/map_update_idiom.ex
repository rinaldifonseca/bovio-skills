defmodule CodeWriter.Check.MapUpdateIdiom do
  @moduledoc """
  Flags a struct update that names the module, `%Module{struct | key: value}`, and a
  `Map.merge/2` call, also piped, whose merged-in argument is a map literal with one key.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Update structs with `%{struct | key: value}`, not `%Module{struct | ...}`, and use
      `Map.put/3` for one key, not `Map.merge/2` with a one-key map (review rule R41).

          # preferred
          %{room | offer: offer}
          Map.put(offer_check, :is_after_timeout, true)

          # not preferred
          %Entity.Room{room | offer: offer}
          Map.merge(offer_check, %{is_after_timeout: true})
      """
    ]

  @merge_message "Use `Map.put/3` to set one key, not `Map.merge/2` with a one-key map."
  @struct_update_message "Update the struct with `%{struct | key: value}`, not " <>
                           "`%Module{struct | key: value}`."

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for {line_no, message} <- Credo.Code.prewalk(source_file, &collect_update/2, []) do
      format_issue(context, line_no: line_no, message: message, trigger: "%")
    end
  end

  @spec collect_update(Macro.t(), [{pos_integer(), String.t()}]) ::
          {Macro.t(), [{pos_integer(), String.t()}]}
  defp collect_update(
         {:%, meta, [_module, {:%{}, _map_meta, [{:|, _update_meta, _update}]}]} = ast,
         updates
       ),
       do: {ast, [{meta[:line], @struct_update_message} | updates]}

  defp collect_update(
         {{:., _dot_meta, [{:__aliases__, _alias_meta, ~w(Map)a}, :merge]}, meta, arguments} = ast,
         updates
       ) do
    if one_key_map?(List.last(arguments)),
      do: {ast, [{meta[:line], @merge_message} | updates]},
      else: {ast, updates}
  end

  defp collect_update(ast, updates), do: {ast, updates}

  @spec one_key_map?(Macro.t()) :: boolean()
  defp one_key_map?(argument), do: match?({:%{}, _meta, [{_key, _value}]}, argument)
end
