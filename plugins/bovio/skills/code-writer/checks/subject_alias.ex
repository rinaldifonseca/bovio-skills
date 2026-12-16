defmodule CodeWriter.Check.SubjectAlias do
  @moduledoc """
  Flags a reference to the module under test that does not go through `Subject` in a unit test
  module. The module under test is the test module name without its `Test` suffix, so a test
  module named after a scenario is left alone. A `require` is not a call, so it may name the
  module.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Alias the module under test as `Subject` and always call it through `Subject`
      (test-guidelines).

          # preferred
          alias MyApp.Booking.Builder, as: Subject

          assert Subject.build(params) == expected_booking

          # not preferred
          alias MyApp.Booking.Builder

          assert Builder.build(params) == expected_booking
      """
    ]

  alias CodeWriter.Check.TestCode

  @type aliases :: %{atom() => [atom()]}
  @type subject_reference :: {pos_integer(), String.t()}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.unit_test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)

      for {subject, body} <- test_modules(source_file),
          {line_number, written_name} <- subject_references(body, subject) do
        format_issue(context,
          line_no: line_number,
          message:
            "Call the module under test through `Subject` " <>
              "(`alias #{subject}, as: Subject`), not `#{written_name}`.",
          trigger: written_name
        )
      end
    else
      []
    end
  end

  @spec test_modules(SourceFile.t()) :: [{String.t(), Macro.t()}]
  defp test_modules(source_file) do
    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_test_module/2)
    |> elem(1)
  end

  @spec collect_test_module(Macro.t(), [{String.t(), Macro.t()}]) ::
          {Macro.t(), [{String.t(), Macro.t()}]}
  defp collect_test_module(
         {:defmodule, _meta, [{:__aliases__, _alias_meta, module_name}, [do: body]]} = ast,
         test_modules
       ) do
    with true <- Enum.all?(module_name, &is_atom/1),
         test_module = Enum.join(module_name, "."),
         subject when subject not in [test_module, ""] <-
           String.replace_suffix(test_module, "Test", "") do
      {ast, [{subject, body} | test_modules]}
    else
      _not_a_test_module -> {ast, test_modules}
    end
  end

  defp collect_test_module(ast, test_modules), do: {ast, test_modules}

  # Walks in source order, so an alias applies only to the references after it, as in Elixir.
  @spec subject_references(Macro.t(), String.t()) :: [subject_reference()]
  defp subject_references(body, subject) do
    {_body, {_aliases, references}} =
      Macro.prewalk(body, {%{}, []}, fn ast, {aliases, references} ->
        collect_reference(ast, aliases, references, subject)
      end)

    references
    |> Enum.reverse()
    |> Enum.uniq_by(fn {line_number, _written_name} -> line_number end)
  end

  @spec collect_reference(Macro.t(), aliases(), [subject_reference()], String.t()) ::
          {Macro.t(), {aliases(), [subject_reference()]}}
  defp collect_reference({:alias, _meta, [target | options]}, aliases, references, _subject) do
    {nil, {Map.merge(aliases, alias_names(target, options, aliases)), references}}
  end

  defp collect_reference({:require, _meta, _arguments}, aliases, references, _subject),
    do: {nil, {aliases, references}}

  defp collect_reference({:__aliases__, meta, written} = ast, aliases, references, subject) do
    with false <- written == ~w(Subject)a,
         [_ | _] = module_name <- expand(written, aliases),
         ^subject <- Enum.join(module_name, ".") do
      {ast, {aliases, [{meta[:line], Enum.join(written, ".")} | references]}}
    else
      _other_module -> {ast, {aliases, references}}
    end
  end

  defp collect_reference(ast, aliases, references, _subject), do: {ast, {aliases, references}}

  @spec alias_names(Macro.t(), [Macro.t()], aliases()) :: aliases()
  defp alias_names({:__aliases__, _meta, target}, [options], aliases) when is_list(options) do
    case {Keyword.get(options, :as), expand(target, aliases)} do
      {{:__aliases__, _as_meta, [name]}, [_ | _] = module_name} -> %{name => module_name}
      {nil, [_ | _] = module_name} -> %{List.last(module_name) => module_name}
      _unknown -> %{}
    end
  end

  defp alias_names({:__aliases__, _meta, target}, [], aliases) do
    case expand(target, aliases) do
      [_ | _] = module_name -> %{List.last(module_name) => module_name}
      nil -> %{}
    end
  end

  defp alias_names(
         {{:., _meta, [{:__aliases__, _base_meta, base}, :{}]}, _call_meta, leaves},
         _options,
         aliases
       ) do
    for {:__aliases__, _leaf_meta, leaf} <- leaves,
        [_ | _] = module_name <- [expand(base ++ leaf, aliases)],
        into: %{},
        do: {List.last(module_name), module_name}
  end

  defp alias_names(_target, _options, _aliases), do: %{}

  @spec expand([Macro.t()], aliases()) :: [atom()] | nil
  defp expand([first | rest], aliases) when is_atom(first) do
    if Enum.all?(rest, &is_atom/1), do: Map.get(aliases, first, [first]) ++ rest
  end

  defp expand(_written, _aliases), do: nil
end
