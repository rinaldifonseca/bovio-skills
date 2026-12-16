defmodule CodeWriter.Check.NoBlankLineBetweenClauses do
  @moduledoc """
  Flags a blank line between two consecutive one-line clauses of one function. `mix format` puts
  a blank line before and after a clause that spans several lines, so those are skipped.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Write the one-line clauses of one function without blank lines between them
      (review rule R39). `mix format` keeps these blank lines, so it does not fix them.

          # preferred
          defp to_status(:ok), do: :confirmed
          defp to_status(:error), do: :failed

          # not preferred
          defp to_status(:ok), do: :confirmed

          defp to_status(:error), do: :failed
      """
    ]

  @definitions ~w(def defmacro defmacrop defp)a

  @typep clause :: %{function: {atom(), arity()}, line: pos_integer()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    lines = source_file |> SourceFile.source() |> String.split("\n")

    for %{function: {name, arity}, line: line} <- Credo.Code.prewalk(source_file, &collect/2, []),
        blank_line_above?(lines, line) do
      format_issue(context,
        line_no: line,
        message: "Remove the blank line between the clauses of `#{name}/#{arity}`.",
        trigger: to_string(name)
      )
    end
  end

  @spec collect(Macro.t(), [clause()]) :: {Macro.t(), [clause()]}
  defp collect({:__block__, _meta, expressions} = ast, clauses) do
    later_clauses =
      expressions
      |> Enum.map(&to_clause/1)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.flat_map(fn
        [%{function: function}, %{function: function} = clause] -> [clause]
        _pair -> []
      end)

    {ast, later_clauses ++ clauses}
  end

  defp collect(ast, clauses), do: {ast, clauses}

  @spec to_clause(Macro.t()) :: clause() | nil
  defp to_clause({definition, meta, [head, [_body | _other_blocks]]})
       when definition in @definitions do
    one_line? = is_nil(meta[:end]) and meta[:end_of_expression][:line] == meta[:line]

    case function_name(head) do
      {name, arguments} when is_atom(name) and one_line? ->
        %{function: {name, length(List.wrap(arguments))}, line: meta[:line]}

      _head ->
        nil
    end
  end

  defp to_clause(_expression), do: nil

  @spec function_name(Macro.t()) :: {term(), list() | nil} | nil
  defp function_name({:when, _meta, [head | _guards]}), do: function_name(head)
  defp function_name({name, _meta, arguments}), do: {name, arguments}
  defp function_name(_head), do: nil

  @spec blank_line_above?([String.t()], pos_integer()) :: boolean()
  defp blank_line_above?(lines, line) do
    lines
    |> Enum.take(line - 1)
    |> Enum.reverse()
    |> Enum.map(&String.trim/1)
    |> Enum.take_while(&(&1 == "" or String.starts_with?(&1, "#")))
    |> Enum.member?("")
  end
end
