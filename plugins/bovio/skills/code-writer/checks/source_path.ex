defmodule CodeWriter.Check.SourcePath do
  @moduledoc """
  Tells test code from lib code by the path of a source file.
  """

  @test_folder ~r{(^|/)(integration|test)/}

  @doc """
  Returns whether the file is a test, a test support or an integration file, in an umbrella app
  (`apps/<app>/test/`) or in a project with one app (`test/`).
  """
  @spec test?(String.t()) :: boolean()
  def test?(filename),
    do: String.ends_with?(filename, "_test.exs") or Regex.match?(@test_folder, filename)
end
