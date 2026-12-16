defmodule CodeWriter.Check.TestDescription do
  @moduledoc """
  Flags a test description joined with `<>`, one that starts with an uppercase letter, a
  Shortcut story ID in a test description or a `describe` name, and a full test name
  (`"test "`, the describe name, a space and the description) over 255 characters, the atom
  limit. A description that starts with an acronym such as `ID` or `URL` is left alone.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Write the test description as one string that starts with a lowercase letter, keep
      Shortcut story IDs in a comment, and keep the full test name within 255 characters
      (review rules R01, R03, test-guidelines).

          # preferred
          # SC-12345
          test "when the offer is not found, returns an error" do

          # not preferred
          test "SC-12345: When the offer is not found, " <>
                 "returns an error" do
      """
    ]

  alias CodeWriter.Check.TestCode

  @acronym ~r/^[A-Z]{2,}/
  @max_name_length 255
  @joined_message "Write the test description as one string, not joined with `<>`. Use a " <>
                    "heredoc with `\\` line ends only when it does not fit in 98 columns."
  @story_id ~r/\bsc-\d+/i
  @uppercase_letter ~r/^[A-Z]/

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)

      source_file
      |> TestCode.tests()
      |> Enum.flat_map(&messages/1)
      |> Enum.uniq()
      |> Enum.map(fn {line_number, message} ->
        format_issue(context, line_no: line_number, message: message, trigger: "test")
      end)
    else
      []
    end
  end

  @spec messages(TestCode.test()) :: [{pos_integer(), String.t()}]
  defp messages(%{describe: describe, test: {:test, meta, [description | _arguments]}}) do
    test_messages =
      for {broken?, message} <- [
            {match?({:<>, _meta, _parts}, description), @joined_message},
            {uppercase_start?(leading_text(description)),
             "Start the test description with a lowercase letter."},
            {story_id?(description),
             "Move the Shortcut story ID out of the test description into a comment."}
          ],
          broken?,
          do: {meta[:line], message}

    test_messages ++ describe_messages(describe) ++ name_messages(describe, description, meta)
  end

  @spec name_messages(Macro.t() | nil, Macro.t(), keyword()) :: [{pos_integer(), String.t()}]
  defp name_messages(describe, description, meta) do
    with name when is_binary(name) <- test_name(describe, description),
         length when length > @max_name_length <- String.length(name) do
      [
        {meta[:line],
         "The full test name is #{length} characters, over #{@max_name_length}: move the " <>
           "details to a comment and reword the description."}
      ]
    else
      _short_or_unknown -> []
    end
  end

  @spec test_name(Macro.t() | nil, Macro.t()) :: String.t() | nil
  defp test_name(describe, description) when is_nil(describe) and is_binary(description),
    do: "test #{description}"

  defp test_name({:describe, _meta, [name | _body]}, description)
       when is_binary(name) and is_binary(description),
       do: "test #{name} #{description}"

  defp test_name(_describe, _description), do: nil

  @spec describe_messages(Macro.t() | nil) :: [{pos_integer(), String.t()}]
  defp describe_messages({:describe, meta, [name | _body]}) do
    if story_id?(name),
      do: [{meta[:line], "Move the Shortcut story ID out of the describe name into a comment."}],
      else: []
  end

  defp describe_messages(describe) when is_nil(describe), do: []

  @spec uppercase_start?(String.t()) :: boolean()
  defp uppercase_start?(text),
    do: Regex.match?(@uppercase_letter, text) and not Regex.match?(@acronym, text)

  @spec story_id?(Macro.t()) :: boolean()
  defp story_id?(description), do: Regex.match?(@story_id, text(description))

  @spec leading_text(Macro.t()) :: String.t()
  defp leading_text(text) when is_binary(text), do: text
  defp leading_text({:<<>>, _meta, [text | _parts]}) when is_binary(text), do: text
  defp leading_text({:<>, _meta, [left, _right]}), do: leading_text(left)
  defp leading_text(_description), do: ""

  @spec text(Macro.t()) :: String.t()
  defp text(text) when is_binary(text), do: text
  defp text({:<<>>, _meta, parts}), do: Enum.map_join(parts, &text/1)
  defp text({:<>, _meta, [left, right]}), do: text(left) <> text(right)
  defp text(_interpolation), do: ""
end
