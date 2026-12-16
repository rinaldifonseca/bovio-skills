defmodule CodeWriter.Check.NamedCallbackParameters do
  @moduledoc """
  Flags a `@callback` or `@macrocallback` parameter without a name (`params :: Params.t()`).
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Name each parameter of a callback; the names show in the behaviour docs (coding
      guidelines).

          # preferred
          @callback search(params :: Params.t(), config :: config()) :: search_response()

          # not preferred
          @callback search(Params.t(), config()) :: search_response()
      """
    ]

  @callbacks ~w(callback macrocallback)a

  @typep unnamed :: {atom(), Macro.t(), pos_integer()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for {callback, argument, line} <- Credo.Code.prewalk(source_file, &collect/2, []) do
      format_issue(context,
        line_no: line(argument, line),
        message: "Name this parameter of `#{callback}`: `name :: #{Macro.to_string(argument)}`.",
        trigger: Macro.to_string(argument)
      )
    end
  end

  @spec collect(Macro.t(), [unnamed()]) :: {Macro.t(), [unnamed()]}
  defp collect({:@, meta, [{kind, _kind_meta, [definition]}]} = ast, found)
       when kind in @callbacks do
    unnamed =
      for {callback, argument} <- unnamed_arguments(definition),
          do: {callback, argument, meta[:line]}

    {ast, unnamed ++ found}
  end

  defp collect(ast, found), do: {ast, found}

  @spec unnamed_arguments(Macro.t()) :: [{atom(), Macro.t()}]
  defp unnamed_arguments({:when, _meta, [definition, _constraints]}),
    do: unnamed_arguments(definition)

  defp unnamed_arguments({:"::", _meta, [{callback, _head_meta, arguments}, _return]})
       when is_list(arguments) do
    for argument <- arguments, not named?(argument), do: {callback, argument}
  end

  defp unnamed_arguments(_definition), do: []

  @spec named?(Macro.t()) :: boolean()
  defp named?({:"::", _meta, [{_name, _name_meta, context}, _type]}) when is_atom(context),
    do: true

  defp named?(_argument), do: false

  @spec line(Macro.t(), pos_integer()) :: pos_integer()
  defp line({_name, meta, _arguments}, callback_line), do: meta[:line] || callback_line
  defp line(_literal, callback_line), do: callback_line
end
