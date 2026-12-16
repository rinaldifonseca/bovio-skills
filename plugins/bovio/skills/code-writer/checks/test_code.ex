defmodule CodeWriter.Check.TestCode do
  @moduledoc """
  Tells the test checks which files they act on, and finds the `test` calls of a test file.
  Credo's per-check `files` filter takes only globs relative to the current folder, so it misses
  the absolute paths the hook passes.
  """

  alias Credo.SourceFile

  @typedoc """
  A `test` call and the `describe` call around it, `nil` for a test outside a `describe`.
  """
  @type test :: %{describe: Macro.t() | nil, test: Macro.t()}

  @doc """
  Returns the `test` calls of the source file in source order.
  """
  @spec tests(SourceFile.t()) :: [test()]
  def tests(%SourceFile{} = source_file) do
    source_file
    |> SourceFile.ast()
    |> collect_tests(nil)
  end

  @spec collect_tests(Macro.t(), Macro.t() | nil) :: [test()]
  defp collect_tests(ast, describe) do
    ast
    |> Macro.prewalk([], &collect_test(&1, &2, describe))
    |> elem(1)
    |> Enum.reverse()
  end

  # A `describe` returns `nil` to the walk, so its tests are collected once, with the describe.
  @spec collect_test(Macro.t(), [test()], Macro.t() | nil) :: {Macro.t(), [test()]}
  defp collect_test({:describe, _meta, [_name, [do: body]]} = describe, tests, _describe),
    do: {nil, Enum.reverse(collect_tests(body, describe)) ++ tests}

  defp collect_test({:test, _meta, [_description | _arguments]} = test, tests, describe),
    do: {test, [%{describe: describe, test: test} | tests]}

  defp collect_test(ast, tests, _describe), do: {ast, tests}

  @doc """
  Returns whether the file is an ExUnit test file.
  """
  @spec test_file?(SourceFile.t()) :: boolean()
  def test_file?(%SourceFile{filename: filename}), do: String.ends_with?(filename, "_test.exs")

  @doc """
  Returns whether the file is a unit test file: a test file outside an `integration` folder.
  Integration and E2E tests group tests by scenario, not by function.
  """
  @spec unit_test_file?(SourceFile.t()) :: boolean()
  def unit_test_file?(%SourceFile{filename: filename} = source_file) do
    test_file?(source_file) and not String.contains?(filename, "/integration/")
  end
end
