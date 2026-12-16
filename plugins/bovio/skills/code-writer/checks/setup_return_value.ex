defmodule CodeWriter.Check.SetupReturnValue do
  @moduledoc """
  Flags a setup function, named in `setup` or `setup_all` or written inline, that returns the
  context map it received, changed or not, or `{:ok, []}`. A setup that returns a new map or a
  keyword list is left alone.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      A setup function returns `{:ok, key: value}` with the keys it adds, or `:ok` when it adds
      nothing to the context, never a changed context map (review rule R02).

          # preferred
          defp build_booking(_context), do: {:ok, booking: Factory.Entity.Booking.build(:booking)}

          # not preferred
          defp build_booking(context),
            do: Map.put(context, :booking, Factory.Entity.Booking.build(:booking))
      """
    ]

  alias CodeWriter.Check.TestCode

  @context_message "Return `{:ok, key: value}` with only the keys the setup adds, not the " <>
                     "changed context map."
  @empty_message "Return `:ok` when the setup adds nothing to the context, not `{:ok, []}`."
  @map_updates ~w(delete drop merge put put_new put_new_lazy replace update update!)a
  @setup_calls ~w(setup setup_all)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)
      ast = SourceFile.ast(source_file)
      setup_names = setup_names(ast)

      for {parameter, body, meta} <- setup_bodies(ast, setup_names),
          last_expression = body |> statements() |> List.last(),
          message = message(last_expression, context_variable(parameter)),
          message != nil do
        format_issue(context,
          line_no: expression_line(last_expression) || last_body_line(meta),
          message: message,
          trigger: "setup"
        )
      end
    else
      []
    end
  end

  @spec setup_names(Macro.t()) :: [String.t()]
  defp setup_names(ast) do
    ast
    |> Macro.prewalk([], fn
      {setup, _meta, [names]} = setup_call, setup_names when setup in @setup_calls ->
        {setup_call, function_names(names) ++ setup_names}

      other, setup_names ->
        {other, setup_names}
    end)
    |> elem(1)
  end

  @spec function_names(Macro.t()) :: [String.t()]
  defp function_names(name) when is_atom(name), do: [Atom.to_string(name)]

  defp function_names(names) when is_list(names),
    do: for(name <- names, is_atom(name), do: Atom.to_string(name))

  defp function_names({:sigil_w, _meta, [{:<<>>, _parts_meta, [words]}, ~c"a"]}),
    do: String.split(words)

  defp function_names(_names), do: []

  # Returns `{parameter, body, meta}` for each named setup function clause and inline setup.
  @spec setup_bodies(Macro.t(), [String.t()]) :: [{Macro.t(), Macro.t(), keyword()}]
  defp setup_bodies(ast, setup_names) do
    ast
    |> Macro.prewalk([], fn
      {kind, meta, [{name, _head_meta, [parameter]}, [do: body]]} = definition, bodies
      when kind in ~w(def defp)a ->
        if is_atom(name) and Atom.to_string(name) in setup_names,
          do: {definition, [{parameter, body, meta} | bodies]},
          else: {definition, bodies}

      {setup, meta, [[do: body]]} = setup_call, bodies when setup in @setup_calls ->
        {setup_call, [{nil, body, meta} | bodies]}

      {setup, meta, [parameter, [do: body]]} = setup_call, bodies when setup in @setup_calls ->
        {setup_call, [{parameter, body, meta} | bodies]}

      other, bodies ->
        {other, bodies}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec context_variable(Macro.t()) :: atom() | nil
  defp context_variable({name, _meta, var_context}) when is_atom(name) and is_atom(var_context),
    do: name

  defp context_variable({:=, _meta, [left, right]}),
    do: context_variable(left) || context_variable(right)

  defp context_variable(_parameter), do: nil

  @spec message(Macro.t(), atom() | nil) :: String.t() | nil
  defp message({:ok, []}, _context_variable), do: @empty_message
  defp message({:ok, value}, context_variable), do: message(value, context_variable)
  defp message(_last_expression, context_variable) when is_nil(context_variable), do: nil

  defp message(last_expression, context_variable) do
    if context_map?(last_expression, context_variable), do: @context_message
  end

  @spec context_map?(Macro.t(), atom()) :: boolean()
  defp context_map?({name, _meta, var_context}, name) when is_atom(var_context), do: true

  defp context_map?({:%{}, _meta, [{:|, _update_meta, [map, _changes]}]}, name),
    do: context_map?(map, name)

  defp context_map?(
         {{:., _dot_meta, [{:__aliases__, _meta, ~w(Map)a}, function]}, _, [map | _]},
         name
       )
       when function in @map_updates,
       do: context_map?(map, name)

  defp context_map?({:|>, _meta, [map, {call, call_meta, arguments}]}, name),
    do: context_map?({call, call_meta, [map | arguments]}, name)

  defp context_map?(_last_expression, _name), do: false

  # A one-line `do:` body has no `end`, so its line is the head line.
  @spec last_body_line(keyword()) :: pos_integer()
  defp last_body_line(meta) do
    case meta[:end] do
      nil -> meta[:line]
      end_meta -> end_meta[:line] - 1
    end
  end

  @spec expression_line(Macro.t()) :: pos_integer() | nil
  defp expression_line({:ok, value}), do: expression_line(value)
  defp expression_line({_name, meta, _arguments}) when is_list(meta), do: meta[:line]
  defp expression_line(_literal), do: nil
end
