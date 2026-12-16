defmodule CodeWriter.Check.AssertCompleteResult do
  @moduledoc """
  Flags assertions that check a value field by field, two or more `assert` or `refute`
  statements of one test that read fields of the same variable, and an `assert_raise/2` that
  checks only the exception type. Only the statements at the top of the test body count.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Assert the complete result against a full expected value, and assert the exception
      message, not only its type (review rule R28).

          # preferred
          assert Subject.check(params) == {:error, expected_error}

          assert_raise ArgumentError, "invalid offer token", fn -> Subject.check(nil) end

          # not preferred
          {:error, error} = Subject.check(params)
          assert error.type == :offer_expired
          assert error.provider_code == provider_code

          assert_raise ArgumentError, fn -> Subject.check(nil) end
      """
    ]

  alias CodeWriter.Check.TestCode

  @comparisons ~w(== === != =~ > < >= <=)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)

      (field_messages(source_file) ++ raise_messages(source_file))
      |> Enum.sort()
      |> Enum.map(fn {line_number, message} ->
        format_issue(context, line_no: line_number, message: message, trigger: "assert")
      end)
    else
      []
    end
  end

  @spec field_messages(SourceFile.t()) :: [{pos_integer(), String.t()}]
  defp field_messages(source_file) do
    for %{test: {:test, _meta, arguments}} <- TestCode.tests(source_file),
        [do: body] <- [List.last(arguments)],
        {_variable, [_first, _second | _rest] = fields} <- field_assertions(body),
        {_path, line_number} <- fields do
      {line_number, "Assert the whole `#{container(fields)}` with one `==`, not field by field."}
    end
  end

  @spec field_assertions(Macro.t()) :: [{String.t(), [{[String.t()], pos_integer()}]}]
  defp field_assertions(body) do
    body
    |> statements()
    |> Enum.flat_map(fn
      {assertion, meta, [condition | _message]} when assertion in ~w(assert refute)a ->
        for path <- condition |> asserted_value() |> field_paths(), do: {path, meta[:line]}

      _statement ->
        []
    end)
    |> Enum.group_by(fn {[variable | _segments], _line_number} -> variable end)
    |> Enum.to_list()
  end

  # `conn.params["device"]` and `conn.params["country"]` share `conn.params`.
  @spec container([{[String.t()], pos_integer()}]) :: String.t()
  defp container(fields) do
    fields
    |> Enum.map(fn {path, _line_number} -> Enum.drop(path, -1) end)
    |> Enum.reduce(&common_prefix/2)
    |> Enum.join()
  end

  @spec common_prefix([String.t()], [String.t()]) :: [String.t()]
  defp common_prefix(path, prefix) do
    prefix
    |> Enum.zip(path)
    |> Enum.take_while(fn {segment, other_segment} -> segment == other_segment end)
    |> Enum.map(&elem(&1, 0))
  end

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec asserted_value(Macro.t()) :: Macro.t()
  defp asserted_value({comparison, _meta, [left, _right]}) when comparison in @comparisons,
    do: left

  defp asserted_value(condition), do: condition

  # `booking[:room].id` is ["booking", "[:room]", ".id"].
  @spec field_paths(Macro.t()) :: [[String.t()]]
  defp field_paths({{:., _dot_meta, [value, field]}, meta, []}) when is_atom(field) do
    if meta[:no_parens], do: value_paths(value, ".#{field}"), else: []
  end

  defp field_paths({{:., _dot_meta, [Access, :get]}, _meta, [value, key]}),
    do: value_paths(value, "[#{Macro.to_string(key)}]")

  defp field_paths(_value), do: []

  @spec value_paths(Macro.t(), String.t()) :: [[String.t()]]
  defp value_paths({name, _meta, var_context}, segment)
       when is_atom(name) and is_atom(var_context),
       do: [[Atom.to_string(name), segment]]

  defp value_paths(value, segment), do: for(path <- field_paths(value), do: path ++ [segment])

  @spec raise_messages(SourceFile.t()) :: [{pos_integer(), String.t()}]
  defp raise_messages(source_file) do
    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], fn
      {:assert_raise, meta, [_exception, _function]} = ast, messages ->
        {ast, [{meta[:line], "Assert the exception message too, not only its type."} | messages]}

      ast, messages ->
        {ast, messages}
    end)
    |> elem(1)
  end
end
