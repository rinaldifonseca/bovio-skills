defmodule CodeWriter.Check.PublicFunctionDoc do
  @moduledoc """
  Flags a public function without a `@doc`. A function with `@doc false` or `@impl`, a module
  with `@moduledoc false`, a `defimpl` and code inside `quote` are skipped. The config excludes
  `.exs` files and files under `/test/`.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Document every public function with `@doc` (documentation guidelines). Hide a function on
      purpose with `@doc false`; a callback with `@impl` needs no `@doc`.

          # preferred
          @doc \"\"\"
          Builds the booking params from the request params.
          \"\"\"
          @spec build(map()) :: Params.t()
          def build(params), do: ...

          # not preferred
          @spec build(map()) :: Params.t()
          def build(params), do: ...
      """
    ]

  @modules ~w(defmodule defprotocol)a
  @skipped ~w(defimpl quote)a

  @typep state :: %{documented?: boolean(), issues: [Issue.t()], seen: MapSet.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> Credo.Code.prewalk(&collect_module_bodies/2, [])
    |> Enum.flat_map(&issues_for(&1, issue_meta))
  end

  @spec collect_module_bodies(Macro.t(), [[Macro.t()]]) :: {Macro.t(), [[Macro.t()]]}
  defp collect_module_bodies({skipped, _meta, _arguments}, bodies) when skipped in @skipped,
    do: {nil, bodies}

  defp collect_module_bodies({module, _meta, [_name, [do: body]]} = ast, bodies)
       when module in @modules,
       do: {ast, [statements(body) | bodies]}

  defp collect_module_bodies(ast, bodies), do: {ast, bodies}

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec issues_for([Macro.t()], IssueMeta.t()) :: [Issue.t()]
  defp issues_for(statements, issue_meta) do
    if Enum.any?(statements, &match?({:@, _meta, [{:moduledoc, _doc_meta, [false]}]}, &1)) do
      []
    else
      initial_state = %{documented?: false, issues: [], seen: MapSet.new()}

      statements
      |> Enum.reduce(initial_state, &check_statement(&1, &2, issue_meta))
      |> Map.fetch!(:issues)
      |> Enum.reverse()
    end
  end

  @spec check_statement(Macro.t(), state(), IssueMeta.t()) :: state()
  defp check_statement({:@, _meta, [{attribute, _attribute_meta, _value}]}, state, _issue_meta)
       when attribute in ~w(doc impl)a,
       do: %{state | documented?: true}

  defp check_statement({:def, meta, [head | _body]}, state, issue_meta) do
    function = function_key(head)

    issues =
      if state.documented? or function in state.seen or match?({nil, _arity}, function),
        do: state.issues,
        else: [issue(issue_meta, meta, function) | state.issues]

    %{state | documented?: false, issues: issues, seen: MapSet.put(state.seen, function)}
  end

  defp check_statement({definition, _meta, _arguments}, state, _issue_meta)
       when definition in ~w(defdelegate defmacro defmacrop defp)a,
       do: %{state | documented?: false}

  defp check_statement(_statement, state, _issue_meta), do: state

  @spec function_key(Macro.t()) :: {atom() | nil, non_neg_integer()}
  defp function_key({:when, _meta, [head | _guards]}), do: function_key(head)

  defp function_key({name, _meta, arguments}) when is_atom(name),
    do: {name, length(List.wrap(arguments))}

  defp function_key(_head), do: {nil, 0}

  @spec issue(IssueMeta.t(), keyword(), {atom(), non_neg_integer()}) :: Issue.t()
  defp issue(issue_meta, meta, {name, arity}) do
    format_issue(issue_meta,
      line_no: meta[:line],
      message: "Add a `@doc` to the public function `#{name}/#{arity}`, or `@doc false`.",
      trigger: to_string(name)
    )
  end
end
