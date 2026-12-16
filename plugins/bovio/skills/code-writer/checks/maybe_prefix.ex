defmodule CodeWriter.Check.MaybePrefix do
  @moduledoc """
  Flags a function that may do nothing, because one of its clauses returns `nil` or one of its
  arguments unchanged, when its name has no `maybe_` prefix.

  Skips test files, predicates, functions that raise (`!`), functions with one clause, callbacks
  after `@impl`, and recursive functions, whose clause that returns an argument is their end.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Start the name of a function that may do nothing with `maybe_` (review rule R20).

          # preferred
          defp maybe_to_master_room_id(""), do: nil
          defp maybe_to_master_room_id(master_room_id), do: master_room_id

          # not preferred
          defp to_master_room_id(""), do: nil
          defp to_master_room_id(master_room_id), do: master_room_id
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @definitions ~w(def defp)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    ast = SourceFile.ast(source_file)
    callbacks = Credo.Code.prewalk(ast, &collect_callbacks/2, MapSet.new())

    for [%{key: {name, arity} = key} | _rest] = clauses <- FunctionClauses.functions(ast),
        is_atom(name),
        length(clauses) > 1,
        not MapSet.member?(callbacks, key),
        not String.starts_with?(Atom.to_string(name), "maybe_"),
        not String.ends_with?(Atom.to_string(name), ["?", "!"]),
        not recursive?(clauses, name, arity),
        %{head_meta: head_meta} <- Enum.take(Enum.filter(clauses, &does_nothing?/1), 1) do
      format_issue(context,
        line_no: head_meta[:line],
        message:
          "The function `#{name}/#{arity}` may do nothing: this clause returns `nil` or its " <>
            "argument unchanged. Start its name with `maybe_`.",
        trigger: Atom.to_string(name)
      )
    end
  end

  @spec collect_callbacks(Macro.t(), MapSet.t()) :: {Macro.t(), MapSet.t()}
  defp collect_callbacks(
         {:defmodule, _meta, [_name, [{:do, body} | _blocks]]} = ast,
         callbacks
       ) do
    {_after_impl?, callbacks} =
      Enum.reduce(body_expressions(body), {false, callbacks}, &mark_callback/2)

    {ast, callbacks}
  end

  defp collect_callbacks(ast, callbacks), do: {ast, callbacks}

  @spec mark_callback(Macro.t(), {boolean(), MapSet.t()}) :: {boolean(), MapSet.t()}
  defp mark_callback({:@, _meta, [{:impl, _impl_meta, _value}]}, {_after_impl?, callbacks}),
    do: {true, callbacks}

  defp mark_callback({kind, _meta, [head | _rest]}, {true, callbacks}) when kind in @definitions,
    do: {false, MapSet.put(callbacks, key(head))}

  defp mark_callback(_expression, state), do: state

  @spec key(Macro.t()) :: {atom(), arity()}
  defp key({:when, _meta, [call, _guard]}), do: key(call)
  defp key({name, _meta, arguments}), do: {name, length(List.wrap(arguments))}

  @spec body_expressions(Macro.t()) :: [Macro.t()]
  defp body_expressions({:__block__, _meta, expressions}), do: expressions
  defp body_expressions(expression), do: [expression]

  @spec does_nothing?(FunctionClauses.clause()) :: boolean()
  defp does_nothing?(%{arguments: arguments, body: body}) do
    case List.last(body_expressions(body)) do
      nil -> true
      {name, _meta, context} when is_atom(name) and is_atom(context) -> name in names(arguments)
      _expression -> false
    end
  end

  # Only a variable bound to a whole argument counts. A value taken from inside a pattern
  # (`%Pipeline{offer_metadata: offer_metadata}`) is a new value, not the argument unchanged.
  @spec names([Macro.t()]) :: [atom()]
  defp names(arguments) do
    arguments
    |> Enum.flat_map(&argument_names/1)
    |> Enum.reject(&String.starts_with?(Atom.to_string(&1), "_"))
  end

  @spec argument_names(Macro.t()) :: [atom()]
  defp argument_names({:=, _meta, [left, right]}),
    do: argument_names(left) ++ argument_names(right)

  defp argument_names({name, _meta, context}) when is_atom(name) and is_atom(context), do: [name]
  defp argument_names(_argument), do: []

  @spec recursive?([FunctionClauses.clause()], atom(), arity()) :: boolean()
  defp recursive?(clauses, name, arity) do
    Enum.any?(clauses, fn %{body: body} ->
      {_body, found?} =
        Macro.prewalk(body, false, fn
          {^name, _meta, arguments} = ast, _found? when length(arguments) == arity -> {ast, true}
          ast, found? -> {ast, found?}
        end)

      found?
    end)
  end
end
