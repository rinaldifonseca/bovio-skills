defmodule CodeWriter.Check.DescribeFunctionArity do
  @moduledoc """
  Flags a unit test `describe` name that names a function but is not exactly `name/arity`, such
  as `"run/1 for assisted booking"` or `"fetch/0 and fetch!/0"`, and one that starts with
  `when`. Names with no `name/arity` part, such as `"struct"`, a protocol name or an HTTP
  route, may test something that is not a function, so they are left alone.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Write one `describe "function_name/arity"` block per tested function, and put the
      scenario in the test descriptions (test-guidelines, review rule R01).

          # preferred
          describe "run/1" do
            test "when the booking is assisted, returns the offer" do

          # not preferred
          describe "run/1 for assisted booking" do
      """
    ]

  alias CodeWriter.Check.TestCode

  @function_arity ~r/^[a-z_][a-zA-Z0-9_]*[?!]?\/\d+$/
  @function_arity_part ~r/\b[a-z_][a-zA-Z0-9_]*[?!]?\/\d+\b/
  @http_route ~r/^[A-Z]+ \//

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.unit_test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)

      for {line_number, name} <- describe_names(source_file), wrong_name?(name) do
        format_issue(context,
          line_no: line_number,
          message:
            "Name the `describe` block after one tested function as `name/arity`, and put " <>
              "the scenario in the test descriptions.",
          trigger: name
        )
      end
    else
      []
    end
  end

  @spec describe_names(SourceFile.t()) :: [{pos_integer(), String.t()}]
  defp describe_names(source_file) do
    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_describe_name/2)
    |> elem(1)
  end

  @spec collect_describe_name(Macro.t(), [{pos_integer(), String.t()}]) ::
          {Macro.t(), [{pos_integer(), String.t()}]}
  defp collect_describe_name({:describe, meta, [name | _body]} = ast, names) when is_binary(name),
    do: {ast, [{meta[:line], name} | names]}

  defp collect_describe_name(ast, names), do: {ast, names}

  @spec wrong_name?(String.t()) :: boolean()
  defp wrong_name?(name) do
    String.starts_with?(name, "when ") or
      (Regex.match?(@function_arity_part, name) and not Regex.match?(@function_arity, name) and
         not Regex.match?(@http_route, name))
  end
end
