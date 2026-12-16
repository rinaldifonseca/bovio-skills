defmodule CodeWriter.Check.SpecPerDefaultArity do
  @moduledoc """
  Flags a function with default arguments that has no `@spec` for one of the shorter arities the
  defaults expose. The full arity is left to the `Specs` check of Credo.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Write a `@spec` for each arity that a function with default arguments exposes (coding
      guidelines).

          # preferred
          @spec log_event() :: :ok
          @spec log_event(atom()) :: :ok
          @spec log_event(atom(), String.t()) :: :ok
          def log_event(level \\\\ :debug, message \\\\ "event triggered"), do: ...

          # not preferred
          @spec log_event(atom(), String.t()) :: :ok
          def log_event(level \\\\ :debug, message \\\\ "event triggered"), do: ...
      """
    ]

  @definitions ~w(def defp)a
  @modules ~w(defimpl defmodule defprotocol)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for statements <- Credo.Code.prewalk(source_file, &collect_module_bodies/2, []),
        specs = spec_arities(statements),
        {name, arity, line} <- default_arities(statements),
        {name, arity} not in specs do
      format_issue(context,
        line_no: line,
        message: "Add a `@spec` for `#{name}/#{arity}`, an arity the default arguments expose.",
        trigger: to_string(name)
      )
    end
  end

  @spec collect_module_bodies(Macro.t(), [[Macro.t()]]) :: {Macro.t(), [[Macro.t()]]}
  defp collect_module_bodies({module, _meta, [_name, [do: body]]} = ast, bodies)
       when module in @modules,
       do: {ast, [statements(body) | bodies]}

  defp collect_module_bodies({:quote, _meta, _arguments}, bodies), do: {nil, bodies}
  defp collect_module_bodies(ast, bodies), do: {ast, bodies}

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec spec_arities([Macro.t()]) :: MapSet.t()
  defp spec_arities(statements) do
    for {:@, _meta, [{:spec, _spec_meta, [spec]}]} <- statements,
        {name, _head_meta, arguments} <- [spec_head(spec)],
        into: MapSet.new(),
        do: {name, length(List.wrap(arguments))}
  end

  @spec spec_head(Macro.t()) :: Macro.t()
  defp spec_head({:when, _meta, [spec, _constraints]}), do: spec_head(spec)
  defp spec_head({:"::", _meta, [head, _return]}), do: head
  defp spec_head(spec), do: spec

  @spec default_arities([Macro.t()]) :: [{atom(), non_neg_integer(), pos_integer()}]
  defp default_arities(statements) do
    for {definition, meta, [head | _body]} <- statements,
        definition in @definitions,
        {name, _head_meta, arguments} when is_atom(name) and is_list(arguments) <-
          [function_head(head)],
        defaults = Enum.count(arguments, &match?({:\\, _meta, _default}, &1)),
        defaults > 0,
        arity <- (length(arguments) - defaults)..(length(arguments) - 1)//1,
        do: {name, arity, meta[:line]}
  end

  @spec function_head(Macro.t()) :: Macro.t()
  defp function_head({:when, _meta, [head | _guards]}), do: head
  defp function_head(head), do: head
end
