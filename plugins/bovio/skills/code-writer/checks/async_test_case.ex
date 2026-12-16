defmodule CodeWriter.Check.AsyncTestCase do
  @moduledoc """
  Flags a unit test module whose case runs without `async: true` and has no comment that says
  why. Credo's `PassAsyncInTestCases` cannot be used: its glob filter misses absolute paths.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Unit tests run with `async: true`. When a module cannot be async, a comment above the
      `use` says why (test-guidelines, review rule R02).

          # preferred
          use ExUnit.Case, async: true

          # Using `async: false` because the tests change the application env.
          use ExUnit.Case, async: false

          # not preferred
          use ExUnit.Case
      """
    ]

  alias CodeWriter.Check.TestCode

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.unit_test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)
      lines = SourceFile.lines(source_file)

      for {:use, meta, [case_alias | options]} <- case_uses(source_file),
          async_option(options) == false,
          not commented?(lines, meta[:line]) do
        format_issue(context,
          line_no: meta[:line],
          message:
            "Use `#{Macro.to_string(case_alias)}` with `async: true`, or add a comment above " <>
              "that says why the tests cannot be async.",
          trigger: "use"
        )
      end
    else
      []
    end
  end

  # A module that uses `ExUnit.Case` may also use helpers named `*Case` that take no `async`
  # option, so only `ExUnit.Case` counts there. Otherwise the first `*Case` is the case template.
  @spec case_uses(SourceFile.t()) :: [Macro.t()]
  defp case_uses(source_file) do
    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_module_case_uses/2)
    |> elem(1)
  end

  @spec collect_module_case_uses(Macro.t(), [Macro.t()]) :: {Macro.t(), [Macro.t()]}
  defp collect_module_case_uses({:defmodule, _meta, [_name, [do: body]]} = ast, case_uses) do
    uses = body |> statements() |> Enum.filter(&case_use?/1)

    case Enum.filter(uses, &exunit_case_use?/1) do
      [] -> {ast, Enum.take(uses, 1) ++ case_uses}
      exunit_case_uses -> {ast, exunit_case_uses ++ case_uses}
    end
  end

  defp collect_module_case_uses(ast, case_uses), do: {ast, case_uses}

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec case_use?(Macro.t()) :: boolean()
  defp case_use?({:use, _meta, [{:__aliases__, _alias_meta, case_name} | _options]}),
    do: case_name |> List.last() |> Atom.to_string() |> String.ends_with?("Case")

  defp case_use?(_statement), do: false

  @spec exunit_case_use?(Macro.t()) :: boolean()
  defp exunit_case_use?({:use, _meta, [{:__aliases__, _alias_meta, case_name} | _options]}),
    do: case_name == ~w(ExUnit Case)a

  @spec async_option([Macro.t()]) :: Macro.t()
  defp async_option([options]) when is_list(options), do: Keyword.get(options, :async, false)
  defp async_option(_options), do: false

  @spec commented?([{pos_integer(), String.t()}], pos_integer()) :: boolean()
  defp commented?(lines, line_number) do
    {lines_above, [{^line_number, use_line} | _lines_below]} = Enum.split(lines, line_number - 1)

    previous_line =
      lines_above
      |> Enum.map(fn {_number, line} -> String.trim(line) end)
      |> Enum.reject(&(&1 == ""))
      |> List.last("")

    String.contains?(use_line, "#") or String.starts_with?(previous_line, "#")
  end
end
