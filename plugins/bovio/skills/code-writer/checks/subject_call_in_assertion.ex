defmodule CodeWriter.Check.SubjectCallInAssertion do
  @moduledoc """
  Flags an `assert left == right` that has the expected value on the left, a `Subject` call
  bound to a variable that the next statement only asserts, and an assertion that breaks the
  line after `==` instead of keeping `) == expected` on the closing line of the `Subject` call.
  A result bound to a variable that is read again, or asserted after other statements, is left
  alone: inlining it could change the order of the side effects. A break after `==` is left
  alone when `) == expected` would not fit in 98 columns, or when the call has fewer than two
  arguments: the formatter joins such a call back and breaks after `==` again.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Call the subject inside the assertion, put its result on the left and the expected value
      on the right, and keep `) == expected` on the closing line (test-guidelines,
      review rule R28).

          # preferred
          assert Subject.build(
                   offer_check_response,
                   booking_params,
                   payment_method_params
                 ) == expected_booking

          # not preferred
          booking = Subject.build(offer_check_response, booking_params, payment_method_params)
          assert expected_booking == booking
      """
    ]

  alias CodeWriter.Check.TestCode

  @closing_line_message "Keep `) == expected` on the closing line of the `Subject` call: " <>
                          "break its arguments, not the line after `==`."
  @inline_message "Call `Subject` inside the assertion, as in " <>
                    "`assert Subject.fun(...) == expected`, instead of binding its result " <>
                    "to a variable that is read once."
  @max_length 98
  @order_message "Put the function result on the left of `==` and the expected value on the " <>
                   "right."

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)

      source_file
      |> SourceFile.ast()
      |> Macro.prewalk([], &collect_message/2)
      |> elem(1)
      |> Enum.reverse()
      |> Enum.map(fn {line_number, message} ->
        format_issue(context, line_no: line_number, message: message, trigger: "assert")
      end)
    else
      []
    end
  end

  @spec collect_message(Macro.t(), [{pos_integer(), String.t()}]) ::
          {Macro.t(), [{pos_integer(), String.t()}]}
  defp collect_message({:assert, meta, [{:==, operator_meta, [left, right]}]} = ast, messages) do
    cond do
      expected_on_left?(left, right) ->
        {ast, [{meta[:line], @order_message} | messages]}

      operator_meta[:newlines] && breakable_subject_call?(left) &&
          fits_closing_line?(right, meta) ->
        {ast, [{meta[:line], @closing_line_message} | messages]}

      true ->
        {ast, messages}
    end
  end

  defp collect_message({:__block__, _meta, statements} = ast, messages),
    do: {ast, inline_messages(statements) ++ messages}

  defp collect_message(ast, messages), do: {ast, messages}

  @spec expected_on_left?(Macro.t(), Macro.t()) :: boolean()
  defp expected_on_left?(left, right) do
    (subject_call?(right) and not subject_call?(left)) or
      (expected_variable?(left) and not expected_variable?(right)) or
      (literal?(left) and not literal?(right))
  end

  @spec inline_messages([Macro.t()]) :: [{pos_integer(), String.t()}]
  defp inline_messages(statements) do
    for [{:=, meta, [{name, _var_meta, var_context}, value]}, assertion] <-
          Enum.chunk_every(statements, 2, 1, :discard),
        is_atom(name) and is_atom(var_context),
        subject_result?(value),
        match?(
          {:assert, _meta, [{:==, _operator_meta, [{^name, _, ^var_context}, _expected]}]},
          assertion
        ),
        count_reads(statements, name, var_context) == 2 do
      {meta[:line], @inline_message}
    end
  end

  # The formatter keeps the arguments of a call broken only when it has two or more of them, and
  # then puts the closing `)` under `Subject`.
  @spec breakable_subject_call?(Macro.t()) :: boolean()
  defp breakable_subject_call?({_call, _meta, [_first, _second | _arguments]} = left),
    do: subject_call_node?(left)

  defp breakable_subject_call?(_left), do: false

  @spec fits_closing_line?(Macro.t(), keyword()) :: boolean()
  defp fits_closing_line?(expected, meta) do
    expected_text = Macro.to_string(expected)

    not String.contains?(expected_text, "\n") and
      meta[:column] - 1 + String.length("assert ) == #{expected_text}") <= @max_length
  end

  @spec subject_result?(Macro.t()) :: boolean()
  defp subject_result?({:|>, _meta, [_value, call]}), do: subject_result?(call)
  defp subject_result?(value), do: subject_call_node?(value)

  @spec count_reads([Macro.t()], atom(), atom()) :: non_neg_integer()
  defp count_reads(statements, name, var_context) do
    statements
    |> Macro.prewalk(0, fn
      {^name, _meta, ^var_context} = ast, count -> {ast, count + 1}
      ast, count -> {ast, count}
    end)
    |> elem(1)
  end

  @spec subject_call?(Macro.t()) :: boolean()
  defp subject_call?(ast) do
    ast
    |> Macro.prewalk(false, fn node, found -> {node, found or subject_call_node?(node)} end)
    |> elem(1)
  end

  @spec subject_call_node?(Macro.t()) :: boolean()
  defp subject_call_node?({{:., _dot_meta, [subject, _function]}, _call_meta, _arguments}),
    do: match?({:__aliases__, _meta, ~w(Subject)a}, subject)

  defp subject_call_node?(_ast), do: false

  @spec expected_variable?(Macro.t()) :: boolean()
  defp expected_variable?({name, _meta, var_context}) when is_atom(name) and is_atom(var_context),
    do: name == :expected or String.starts_with?(Atom.to_string(name), "expected_")

  defp expected_variable?(_ast), do: false

  @spec literal?(Macro.t()) :: boolean()
  defp literal?(ast), do: is_atom(ast) or is_number(ast) or is_binary(ast)
end
