defmodule CodeWriter.Check.LiteralHeadPattern do
  @moduledoc """
  Flags a literal value condition in a head of a multi-clause function: a literal atom, `nil`,
  number or string as a whole argument of a function with two or more arguments, and a literal
  field value inside a struct pattern.

  Skips test files and one-argument lookup functions, whose clauses all return a literal, a
  module attribute or a module. With `one_argument: true`, it flags every literal head of a
  one-argument function too.

  Each message names the function, so `check_file.sh` can skip a function whose clauses already
  had literal heads before the change. That function keeps its style.
  """

  use Credo.Check,
    base_priority: :high,
    category: :refactor,
    explanations: [
      params: [one_argument: "Also flag literal heads of one-argument functions."],
      check: """
      Put value conditions (nil, atoms, equality) in a `when` guard, not in literal patterns
      (review rule R14). This includes a literal atom that selects the clause of a function
      with several arguments and a literal field value inside a struct pattern. One-argument
      lookup functions keep their literal patterns.

          # preferred
          defp maybe_put_held_booking_assignment(return_metadata, %Entity.Booking{} = booking)
               when booking.status == :held_assignment_initialized

          # not preferred
          defp maybe_put_held_booking_assignment(
                 return_metadata,
                 %Entity.Booking{status: :held_assignment_initialized}
               )
      """
    ],
    param_defaults: [one_argument: false]

  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @typep line :: {pos_integer(), String.t()}
  @typep condition :: {pos_integer(), String.t(), String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if SourcePath.test?(source_file.filename), do: [], else: issues(source_file, params)
  end

  @spec issues(SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    lines = SourceFile.lines(source_file)
    one_argument? = Params.get(params, :one_argument, __MODULE__)

    for [_first, _second | _rest] = clauses <-
          FunctionClauses.functions(SourceFile.ast(source_file)),
        one_argument? or not lookup?(clauses),
        clause <- clauses,
        {line_no, text, message} <- conditions(clause, lines, one_argument?) do
      format_issue(context, line_no: line_no, message: message, trigger: text)
    end
  end

  @spec lookup?([FunctionClauses.clause()]) :: boolean()
  defp lookup?([%{key: {_name, arity}} | _rest] = clauses) when arity == 1,
    do: Enum.all?(clauses, &constant?(&1.body))

  defp lookup?(_clauses), do: false

  @spec constant?(Macro.t()) :: boolean()
  defp constant?(body) do
    literal?(body) or match?({:@, _meta, [{_name, _attribute_meta, nil}]}, body) or
      match?({:__aliases__, _meta, _segments}, body)
  end

  @spec literal?(Macro.t()) :: boolean()
  defp literal?(ast), do: is_atom(ast) or is_number(ast) or is_binary(ast)

  @spec conditions(FunctionClauses.clause(), [line()], boolean()) :: [condition()]
  defp conditions(
         %{arguments: arguments, head_meta: head_meta, key: {name, _arity}},
         lines,
         one_argument?
       ) do
    argument_conditions(arguments, head_meta, name, lines, one_argument?) ++
      field_conditions(arguments, name, lines)
  end

  @spec argument_conditions([Macro.t()], keyword(), atom(), [line()], boolean()) ::
          [condition()]
  defp argument_conditions([_argument], _head_meta, _name, _lines, one_argument?)
       when not one_argument?,
       do: []

  defp argument_conditions(arguments, head_meta, name, lines, _one_argument?) do
    for argument <- arguments, literal?(argument) do
      text = Macro.to_string(argument)

      {line_of(lines, head_meta[:line], head_meta[:closing][:line], text), text,
       "Move the value condition `#{text}` in the head of `#{name}` to a `when` guard: name " <>
         "the argument and compare it there."}
    end
  end

  @spec field_conditions([Macro.t()], atom(), [line()]) :: [condition()]
  defp field_conditions(arguments, name, lines) do
    arguments
    |> Macro.prewalk([], fn ast, conditions ->
      collect_field_conditions(ast, conditions, name, lines)
    end)
    |> elem(1)
  end

  @spec collect_field_conditions(Macro.t(), [condition()], atom(), [line()]) ::
          {Macro.t(), [condition()]}
  defp collect_field_conditions(
         {:%, meta, [_module, {:%{}, map_meta, pairs}]} = ast,
         conditions,
         name,
         lines
       ) do
    found =
      for {field, value} <- pairs, is_atom(field), literal?(value) do
        text = "#{field}: #{Macro.to_string(value)}"

        {line_of(lines, meta[:line], map_meta[:closing][:line], text), text,
         "Move the value condition `#{text}` in the head of `#{name}` to a `when` guard: bind " <>
           "the struct (`%Struct{} = name`) and compare the field there."}
      end

    {ast, conditions ++ found}
  end

  defp collect_field_conditions(ast, conditions, _name, _lines), do: {ast, conditions}

  @spec line_of([line()], pos_integer(), pos_integer() | nil, String.t()) :: pos_integer()
  defp line_of(lines, first_line_no, last_line_no, text) do
    {line_no, _line} =
      Enum.find(lines, {first_line_no, ""}, fn {line_no, line} ->
        line_no in first_line_no..(last_line_no || first_line_no)//1 and
          String.contains?(line, text)
      end)

    line_no
  end
end
