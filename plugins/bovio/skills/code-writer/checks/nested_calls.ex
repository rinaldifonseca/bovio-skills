defmodule CodeWriter.Check.NestedCalls do
  @moduledoc """
  Flags a call whose arguments hold a call whose arguments hold another call, once per chain,
  at its outermost call. Operators, field access and bracket access pass the depth through;
  Kernel guards, `inspect/1` and the ExUnit asserts are not counted as calls. Data structures
  (lists, keyword lists, maps, structs, tuples), anonymous functions, captures, string
  interpolations and `do` blocks start a new chain, so nested factory builds in keyword
  arguments are not flagged. Module attributes and schema `field` definitions are skipped. A
  function head is not a call: only its arguments are walked, so a default value such as
  `now \\\\ DateTime.utc_now()` counts as one call.

  Also flags two nested calls when the inner call is the first argument of the outer one,
  `f(g(x), y)`, because they read as a pipe. The inner call must start at a value the code
  reads: a variable, a field or a call. So these stay: an inner call with no argument, or one
  that starts at a literal, a module, a module attribute, an operator or a capture argument; an
  outer call on the right of a pipe or at the top of a capture; an outer call with another call
  among its other arguments, such as `Decimal.add(Decimal.new(a), Decimal.new(b))`; `raise`,
  `throw`, `exit` and `flunk`; and an assertion helper whose name starts with `assert_` or
  `refute_`.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Use a pipe when a call is the first argument of another call, and do not nest three or
      more calls: use a pipe, a variable or a helper (review rule R42). A call with no
      argument, such as `DateTime.to_iso8601(DateTime.utc_now())`, can stay nested.

          # preferred
          cause
          |> message()
          |> Common.Logger.error(metadata)

          prices
          |> Enum.reduce(&Decimal.add/2)
          |> Decimal.round(2)
          |> Decimal.to_string()

          # not preferred
          Common.Logger.error(message(cause), metadata)

          Decimal.to_string(Decimal.round(Enum.reduce(prices, &Decimal.add/2), 2))
      """
    ]

  @barrier_forms ~w(% %{} & <<>> {} fn)a
  @call_name ~r/^[a-z][a-zA-Z0-9_]*[?!]?$/
  @deep_message "Three or more calls are nested here: use a pipe, a variable or a helper " <>
                  "instead."
  @definitions ~w(def defdelegate defguard defguardp defmacro defmacrop defp)a
  @ending_calls ~w(exit flunk raise reraise throw)a
  @first_argument_message "A call is the first argument of another call here: use a pipe instead."
  @not_calls ~w(
    abs assert assert_in_delta assert_raise assert_receive assert_received binary_part bit_size
    byte_size ceil div elem floor hd inspect is_atom is_binary is_bitstring is_boolean
    is_exception is_float is_function is_integer is_list is_map is_map_key is_nil is_number
    is_pid is_port is_reference is_struct is_tuple length map_size node refute refute_receive
    refute_received rem round self tl trunc tuple_size unquote unquote_splicing
  )a
  @skipped_calls ~w(@ field)a
  @special_forms ~w(__CALLER__ __DIR__ __ENV__ __MODULE__ __STACKTRACE__)a

  @typep classification :: :barrier | :skip | {:call | :transparent, [Macro.t()]}
  @typep finding :: {pos_integer(), String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)

    for {line_no, message} <- Credo.Code.prewalk(source_file, &collect_nested_call/2, []) do
      format_issue(context, line_no: line_no, message: message, trigger: "")
    end
  end

  # The call on the right of a pipe gets its first argument from the pipe, and a pipe at the top
  # of a capture reads worse than the nested calls, so the walk marks these calls.
  @spec collect_nested_call(Macro.t(), [finding()]) :: {Macro.t(), [finding()]}
  defp collect_nested_call({:|>, meta, [left, right]}, findings),
    do: {{:|>, meta, [left, maybe_mark_no_pipe(right)]}, findings}

  defp collect_nested_call({:&, meta, [body]}, findings),
    do: {{:&, meta, [maybe_mark_no_pipe(body)]}, findings}

  defp collect_nested_call({definition, meta, [head | body]}, findings)
       when definition in @definitions,
       do: {{definition, meta, [maybe_drop_head_call(head) | body]}, findings}

  defp collect_nested_call(ast, findings) do
    ast
    |> classify()
    |> visit(ast, findings)
  end

  @spec maybe_mark_no_pipe(Macro.t()) :: Macro.t()
  defp maybe_mark_no_pipe({call, meta, arguments}) when is_list(meta) and is_list(arguments),
    do: {call, [{:no_pipe, true} | meta], arguments}

  defp maybe_mark_no_pipe(ast), do: ast

  # A head `name(arguments)` becomes its argument list, which the walk reads as data. A head made
  # with `unquote` has no atom name and stays as it is.
  @spec maybe_drop_head_call(Macro.t()) :: Macro.t()
  defp maybe_drop_head_call({:when, meta, [head, guard]}),
    do: {:when, meta, [maybe_drop_head_call(head), guard]}

  defp maybe_drop_head_call({name, _meta, arguments}) when is_atom(name) and is_list(arguments),
    do: arguments

  defp maybe_drop_head_call(head), do: head

  @spec visit(classification(), Macro.t(), [finding()]) :: {Macro.t(), [finding()]}
  defp visit(classification, _ast, findings) when classification == :skip, do: {nil, findings}

  defp visit({:call, arguments}, {call, meta, _arguments} = ast, findings) do
    case message(call, meta, arguments) do
      nil -> {ast, findings}
      message -> {Enum.flat_map(arguments, &barriers/1), [{meta[:line], message} | findings]}
    end
  end

  defp visit(_classification, ast, findings), do: {ast, findings}

  @spec message(Macro.t(), keyword(), [Macro.t()]) :: String.t() | nil
  defp message(call, meta, arguments) do
    cond do
      max_depth(arguments) >= 2 -> @deep_message
      pipe?(call, meta, arguments) -> @first_argument_message
      true -> nil
    end
  end

  @spec pipe?(Macro.t(), keyword(), [Macro.t()]) :: boolean()
  defp pipe?(call, meta, [first_argument | other_arguments]) do
    case classify(first_argument) do
      {:call, [inner_first_argument | _inner_arguments]} ->
        not Keyword.get(meta, :no_pipe, false) and call not in @ending_calls and
          not assertion?(call) and not Enum.any?(other_arguments, &call?/1) and
          pipe_start?(inner_first_argument)

      _not_a_call ->
        false
    end
  end

  defp pipe?(_call, _meta, []), do: false

  @spec call?(Macro.t()) :: boolean()
  defp call?(ast), do: match?({:call, _arguments}, classify(ast))

  @spec assertion?(Macro.t()) :: boolean()
  defp assertion?({:., _meta, [_receiver, name]}) when is_atom(name), do: assertion_name?(name)
  defp assertion?(name) when is_atom(name), do: assertion_name?(name)
  defp assertion?(_function), do: false

  @spec assertion_name?(atom()) :: boolean()
  defp assertion_name?(name) do
    text = Atom.to_string(name)

    text in ~w(assert refute) or String.starts_with?(text, ~w(assert_ refute_))
  end

  # A pipe starts at a value the code reads: a variable, a field or a call. A literal, a module,
  # a module attribute, an operator or a capture argument does not start one.
  @spec pipe_start?(Macro.t()) :: boolean()
  defp pipe_start?({name, _meta, context}) when is_atom(name) and is_atom(context),
    do: name not in @special_forms

  defp pipe_start?({{:., _dot_meta, _function}, _meta, arguments}) when is_list(arguments),
    do: true

  defp pipe_start?({name, _meta, arguments})
       when is_atom(name) and is_list(arguments) and name not in @barrier_forms,
       do: function_name?(name, length(arguments))

  defp pipe_start?(_literal), do: false

  @spec max_depth([Macro.t()]) :: non_neg_integer()
  defp max_depth(asts) do
    asts
    |> Enum.map(&depth/1)
    |> Enum.max(fn -> 0 end)
  end

  @spec depth(Macro.t()) :: non_neg_integer()
  defp depth(ast) do
    ast
    |> classify()
    |> classified_depth()
  end

  @spec classified_depth(classification()) :: non_neg_integer()
  defp classified_depth({:call, arguments}), do: 1 + max_depth(arguments)
  defp classified_depth({:transparent, children}), do: max_depth(children)
  defp classified_depth(_barrier_or_skip), do: 0

  @spec barriers(Macro.t()) :: [Macro.t()]
  defp barriers(ast) do
    ast
    |> classify()
    |> classified_barriers(ast)
  end

  @spec classified_barriers(classification(), Macro.t()) :: [Macro.t()]
  defp classified_barriers({_kind, children}, _ast), do: Enum.flat_map(children, &barriers/1)
  defp classified_barriers(_barrier_or_skip, ast), do: [ast]

  @spec classify(Macro.t()) :: classification()
  defp classify({name, _meta, _arguments}) when name in @skipped_calls, do: :skip
  defp classify({name, _meta, _arguments}) when name in @barrier_forms, do: :barrier

  defp classify({{:., _dot_meta, [Access, :get]}, _meta, arguments}),
    do: {:transparent, arguments}

  defp classify({{:., _dot_meta, [receiver, _name]}, meta, arguments}) when is_list(arguments),
    do: remote_call(receiver, meta, arguments)

  defp classify({{:., _dot_meta, [_function]}, _meta, arguments}) when is_list(arguments),
    do: {:call, arguments}

  defp classify({name, _meta, arguments}) when is_atom(name) and is_list(arguments),
    do: local_call(name, arguments)

  defp classify({call, _meta, arguments}) when is_list(arguments),
    do: {:transparent, [call | arguments]}

  defp classify({_left, _right}), do: :barrier
  defp classify(list) when is_list(list), do: :barrier
  defp classify(_leaf), do: {:transparent, []}

  @spec remote_call(Macro.t(), keyword(), [Macro.t()]) :: classification()
  defp remote_call(receiver, meta, arguments) do
    cond do
      meta[:no_parens] -> {:transparent, [receiver]}
      meta[:from_interpolation] -> {:transparent, arguments}
      do_block?(arguments) -> :barrier
      true -> {:call, arguments}
    end
  end

  @spec local_call(atom(), [Macro.t()]) :: classification()
  defp local_call(name, arguments) do
    cond do
      do_block?(arguments) -> :barrier
      call_name?(name, length(arguments)) -> {:call, arguments}
      true -> {:transparent, arguments}
    end
  end

  @spec do_block?([Macro.t()]) :: boolean()
  defp do_block?(arguments), do: match?([{:do, _body} | _blocks], List.last(arguments))

  @spec call_name?(atom(), arity()) :: boolean()
  defp call_name?(name, arity), do: name not in @not_calls and function_name?(name, arity)

  @spec function_name?(atom(), arity()) :: boolean()
  defp function_name?(name, arity) do
    text = Atom.to_string(name)

    not Macro.operator?(name, arity) and Regex.match?(@call_name, text) and
      not String.starts_with?(text, "sigil_")
  end
end
