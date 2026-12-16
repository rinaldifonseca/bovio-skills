defmodule CodeWriter.Check.SourcePath do
  @moduledoc """
  Tells test code from lib code by the path of a source file.
  """

  @test_folder ~r{(^|/)apps/[^/]+/(integration|test)/}

  @doc """
  Returns whether the file is a test, a test support or an integration file of an umbrella app.
  """
  @spec test?(String.t()) :: boolean()
  def test?(filename),
    do: String.ends_with?(filename, "_test.exs") or Regex.match?(@test_folder, filename)
end
