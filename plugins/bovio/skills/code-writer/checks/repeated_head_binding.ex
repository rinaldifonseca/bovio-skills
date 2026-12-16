defmodule CodeWriter.Check.RepeatedHeadBinding do
  @moduledoc """
  Flags a variable that one function head binds in two or more arguments, bare or inside a
  struct, map, list or tuple pattern. The repeated name hides an equality condition between the
  arguments in the pattern. Each clause counts on its own, and names that start with `_` are
  skipped.

  Skips test files. Each message names the function, so `check_file.sh` can skip a function whose
  heads already had a repeated variable or a literal before the change. That function keeps its
  style.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      check: """
      Put an equality between arguments in a `when` guard, not in a variable bound twice in the
      head (review rule R14). Bind each value once and compare them in the guard.

          # preferred
          def check_absolute_margin(
                %Providers.Response.Price{} = retail_price,
                %Providers.Response.Price{} = net_rates_price
              )
              when retail_price.currency_code == net_rates_price.currency_code do

          # not preferred
          def check_absolute_margin(
                %Providers.Response.Price{currency_code: currency_code} = retail_price,
                %Providers.Response.Price{currency_code: currency_code} = net_rates_price
              ) do
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @typep binding :: {atom(), pos_integer() | nil}
  @typep repeated_binding :: {atom(), pos_integer() | nil, pos_integer()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for clauses <- FunctionClauses.functions(SourceFile.ast(source_file)),
        %{arguments: arguments, head_meta: head_meta, key: {name, _arity}} <- clauses,
        is_atom(name),
        {variable, line_no, count} <- repeated_bindings(arguments) do
      format_issue(context,
        line_no: line_no || head_meta[:line],
        message:
          "`#{variable}` is bound in #{count} arguments in the head of `#{name}`: bind each " <>
            "value once and compare them in a `when` guard.",
        trigger: Atom.to_string(variable)
      )
    end
  end

  # One entry per name bound in two or more arguments, with the line of its binding in the
  # second argument.
  @spec repeated_bindings([Macro.t()]) :: [repeated_binding()]
  defp repeated_bindings(arguments) do
    groups =
      arguments
      |> Enum.flat_map(&Enum.uniq_by(bindings(&1), fn {variable, _line_no} -> variable end))
      |> Enum.reject(fn {variable, _line_no} -> underscored?(variable) end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for {variable, [_first_line_no, line_no | _rest] = line_nos} <- groups,
        do: {variable, line_no, length(line_nos)}
  end

  @spec bindings(Macro.t()) :: [binding()]
  defp bindings({:^, _meta, _pinned}), do: []
  defp bindings({:@, _meta, _attribute}), do: []
  defp bindings({:"::", _meta, [value, _type]}), do: bindings(value)
  defp bindings({:\\, _meta, [argument, _default]}), do: bindings(argument)

  defp bindings({name, meta, context}) when is_atom(name) and is_atom(context),
    do: [{name, meta[:line]}]

  defp bindings({_call, _meta, arguments}) when is_list(arguments), do: bindings(arguments)
  defp bindings({left, right}), do: bindings([left, right])
  defp bindings(list) when is_list(list), do: Enum.flat_map(list, &bindings/1)
  defp bindings(_literal), do: []

  @spec underscored?(atom()) :: boolean()
  defp underscored?(variable), do: String.starts_with?(Atom.to_string(variable), "_")
end
