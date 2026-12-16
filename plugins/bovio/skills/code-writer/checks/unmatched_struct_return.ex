defmodule CodeWriter.Check.UnmatchedStructReturn do
  @moduledoc """
  Flags a bare `variable = call(...)` in lib code when the call is a function of the same file
  whose `@spec` returns one struct type: the binding does not match the struct that the call
  returns. When the spec adds `| nil`, it flags the binding only when the clause reads a field
  of the variable, which fails on `nil` anyway, and never checks the variable for `nil`: there
  the code expects the `nil`, and a match would break it.

  A call to another module is not read, because its spec is not in the source file. Skips names
  that start with `_`, names that the clause also matches with a struct pattern, and names that
  the clause updates with `%{variable | ...}`, which `UnmatchedStructUpdate` reports.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Match the struct type where a variable takes the struct that a call returns
      (review rule R13). The binding then fails at once when the call returns `nil` or
      another value, and the reader sees the type.

          # preferred
          %Response.RetailOffer.Stay{} = stay = fetch_stay!(retail_offer)

          # not preferred
          stay = fetch_stay!(retail_offer)
      """
    ]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @not_structs ~w(
    Access Agent Atom Calendar Code Collectable Enum Enumerable Exception File Float Function
    GenServer IO Inspect Integer Keyword List Map Module Node Path Port Process Protocol Registry
    Stream String Supervisor System Tuple
  )

  @nil_comparisons ~w(== != === !==)a
  @truthy_checks ~w(! && || case if unless)a

  @typep call_key :: {atom(), arity()}
  @typep struct_return :: {String.t(), boolean()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    ast = SourceFile.ast(source_file)
    struct_returns = struct_returns(ast)

    for clauses <- FunctionClauses.functions(ast),
        %{body: body} <- clauses,
        skipped_variables = skipped_variables(body),
        {variable, line_no, call_key} <- bare_call_bindings(body),
        variable not in skipped_variables,
        {struct, nil?} <- List.wrap(struct_returns[call_key]),
        not nil? or nil_safe_match?(body, variable) do
      format_issue(context,
        line_no: line_no,
        message: message(variable, call_key, struct),
        trigger: Atom.to_string(variable)
      )
    end
  end

  # `variable = call(...)` and `variable = value |> call(...)`, in source order.
  @spec bare_call_bindings(Macro.t()) :: [{atom(), pos_integer(), call_key()}]
  defp bare_call_bindings(body) do
    body
    |> Macro.prewalk([], fn ast, bindings -> {ast, bare_call_binding(ast) ++ bindings} end)
    |> elem(1)
    |> Enum.reverse()
  end

  @spec bare_call_binding(Macro.t()) :: [{atom(), pos_integer(), call_key()}]
  defp bare_call_binding({:=, meta, [{name, _variable_meta, context}, value]})
       when is_atom(name) and is_atom(context),
       do: call_binding(name, meta[:line], maybe_call_key(value))

  defp bare_call_binding(_ast), do: []

  @spec call_binding(atom(), pos_integer(), call_key() | nil) ::
          [{atom(), pos_integer(), call_key()}]
  defp call_binding(_name, _line_no, call_key) when is_nil(call_key), do: []
  defp call_binding(name, line_no, call_key), do: [{name, line_no, call_key}]

  @spec maybe_call_key(Macro.t()) :: call_key() | nil
  defp maybe_call_key({:|>, _meta, [_value, {name, _call_meta, arguments}]})
       when is_atom(name) and is_list(arguments),
       do: {name, length(arguments) + 1}

  defp maybe_call_key({name, _meta, arguments}) when is_atom(name) and is_list(arguments),
    do: {name, length(arguments)}

  defp maybe_call_key(_value), do: nil

  # Names the clause matches with a struct, names it updates with `%{variable | ...}`, and
  # names that start with `_`.
  @spec skipped_variables(Macro.t()) :: MapSet.t(atom())
  defp skipped_variables(body) do
    body
    |> Macro.prewalk([], fn ast, variables -> {ast, skipped_variable(ast) ++ variables} end)
    |> elem(1)
    |> MapSet.new()
  end

  @spec skipped_variable(Macro.t()) :: [atom()]
  defp skipped_variable({:=, _meta, [{:%, _struct_meta, _struct}, right]}),
    do: variable_names(right)

  defp skipped_variable({:=, _meta, [left, {:%, _struct_meta, _struct}]}),
    do: variable_names(left)

  defp skipped_variable({:%{}, _meta, [{:|, _update_meta, [variable, _fields]}]}),
    do: variable_names(variable)

  defp skipped_variable({name, _meta, context}) when is_atom(name) and is_atom(context) do
    if underscored?(name), do: [name], else: []
  end

  defp skipped_variable(_ast), do: []

  @spec underscored?(atom()) :: boolean()
  defp underscored?(name), do: name |> Atom.to_string() |> String.starts_with?("_")

  @spec variable_names(Macro.t()) :: [atom()]
  defp variable_names({:=, _meta, [left, _right]}), do: variable_names(left)

  defp variable_names({name, _meta, context}) when is_atom(name) and is_atom(context),
    do: [name]

  defp variable_names(_ast), do: []

  # The functions of the file whose specs all return the same struct, with its name as written
  # and whether a spec adds `| nil`.
  @spec struct_returns(Macro.t()) :: %{call_key() => struct_return()}
  defp struct_returns(ast) do
    ast
    |> Macro.prewalk([], fn node, specs -> {node, spec_return(node) ++ specs} end)
    |> elem(1)
    |> Enum.group_by(fn {call_key, _struct} -> call_key end, fn {_call_key, struct} -> struct end)
    |> Enum.flat_map(&single_struct/1)
    |> Map.new()
  end

  @spec spec_return(Macro.t()) :: [{call_key(), struct_return() | nil}]
  defp spec_return(
         {:@, _meta, [{:spec, _spec_meta, [{:when, _when_meta, [spec, _constraints]}]}]}
       ),
       do: spec_return({:@, [], [{:spec, [], [spec]}]})

  defp spec_return({:@, _meta, [{:spec, _spec_meta, [{:"::", _type_meta, [head, return]}]}]}),
    do: head_return(head, maybe_struct_type(return))

  defp spec_return(_ast), do: []

  @spec head_return(Macro.t(), struct_return() | nil) :: [{call_key(), struct_return() | nil}]
  defp head_return({name, _meta, arguments}, struct) when is_atom(name),
    do: [{{name, length(List.wrap(arguments))}, struct}]

  defp head_return(_head, _struct), do: []

  @spec single_struct({call_key(), [struct_return() | nil]}) :: [{call_key(), struct_return()}]
  defp single_struct({call_key, [{struct, _nil?} | _other_returns] = struct_returns}) do
    if Enum.all?(struct_returns, &match?({^struct, _nil?}, &1)),
      do: [{call_key, {struct, Enum.any?(struct_returns, &elem(&1, 1))}}],
      else: []
  end

  defp single_struct({_call_key, _struct_returns}), do: []

  @spec maybe_struct_type(Macro.t()) :: struct_return() | nil
  defp maybe_struct_type({:|, _meta, [type, nil]}),
    do: type |> maybe_struct_type() |> maybe_add_nil()

  defp maybe_struct_type({:|, _meta, [nil, type]}),
    do: type |> maybe_struct_type() |> maybe_add_nil()

  defp maybe_struct_type({:t, _meta, []}), do: {"__MODULE__", false}

  defp maybe_struct_type({:%, _meta, [{:__MODULE__, _module_meta, _context}, _fields]}),
    do: {"__MODULE__", false}

  defp maybe_struct_type({:%, _meta, [{:__aliases__, _alias_meta, segments}, _fields]}),
    do: struct_name(segments)

  defp maybe_struct_type(
         {{:., _dot_meta, [{:__aliases__, _alias_meta, segments}, :t]}, _meta, []}
       ),
       do: struct_name(segments)

  defp maybe_struct_type(_type), do: nil

  @spec maybe_add_nil(struct_return() | nil) :: struct_return() | nil
  defp maybe_add_nil({struct, _nil?}), do: {struct, true}
  defp maybe_add_nil(nil), do: nil

  @spec struct_name([atom()]) :: struct_return() | nil
  defp struct_name(segments) do
    name = Enum.join(segments, ".")
    if name in @not_structs, do: nil, else: {name, false}
  end

  # A clause can take the `nil` of a `| nil` spec only when it reads a field of the variable,
  # which fails on `nil` anyway, and never checks the variable for `nil`.
  @spec nil_safe_match?(Macro.t(), atom()) :: boolean()
  defp nil_safe_match?(body, variable) do
    any_node?(body, &field_read?(&1, variable)) and
      not any_node?(body, &nil_check?(&1, variable))
  end

  @spec any_node?(Macro.t(), (Macro.t() -> boolean())) :: boolean()
  defp any_node?(ast, predicate) do
    ast
    |> Macro.prewalk(false, fn node, found? -> {node, found? or predicate.(node)} end)
    |> elem(1)
  end

  @spec field_read?(Macro.t(), atom()) :: boolean()
  defp field_read?({{:., _dot_meta, [{name, _meta, context}, field]}, call_meta, []}, variable)
       when name == variable and is_atom(context) and is_atom(field),
       do: Keyword.get(call_meta, :no_parens, false)

  defp field_read?(_ast, _variable), do: false

  # `is_nil(variable)`, a comparison with `nil`, and the variable as the condition of `if`,
  # `unless`, `case`, `!`, `&&` or `||`.
  @spec nil_check?(Macro.t(), atom()) :: boolean()
  defp nil_check?({:is_nil, _meta, [{name, _variable_meta, context}]}, variable)
       when name == variable and is_atom(context),
       do: true

  defp nil_check?({operator, _meta, [{name, _variable_meta, context}, nil]}, variable)
       when operator in @nil_comparisons and name == variable and is_atom(context),
       do: true

  defp nil_check?({operator, _meta, [nil, {name, _variable_meta, context}]}, variable)
       when operator in @nil_comparisons and name == variable and is_atom(context),
       do: true

  defp nil_check?({operator, _meta, [{name, _variable_meta, context} | _rest]}, variable)
       when operator in @truthy_checks and name == variable and is_atom(context),
       do: true

  defp nil_check?(_ast, _variable), do: false

  @spec message(atom(), call_key(), String.t()) :: String.t()
  defp message(variable, {name, arity}, struct) do
    "`#{variable}` takes the `#{struct}` that `#{name}/#{arity}` returns but does not match " <>
      "it: `%#{struct}{} = #{variable} = #{name}(...)`."
  end
end
