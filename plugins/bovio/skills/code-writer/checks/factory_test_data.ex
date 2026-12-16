defmodule CodeWriter.Check.FactoryTestData do
  @moduledoc """
  Flags test data that does not come from the app's factories: a call to `Faker`, to the Ecto
  UUID generator or to `DateTime.utc_now/0`, a `*_legacy` factory, and a list of identical
  `build` calls instead of `build_list`. Only `build` calls with a factory name and at most the
  attributes count, since `build_list/3` has no form for other arguments.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Generate values with the app's `Factory` helpers, do not use `*_legacy` factories, and
      use `build_list/3` instead of `[build(...)]` (review rules R05, R06, R07).

          # preferred
          booking_id = Factory.booking_id()
          rooms = Factory.Entity.Room.build_list(1, :room)

          # not preferred
          booking_id = Ecto.UUID.generate()
          rooms = [Factory.Entity.Room.build(:room)]
      """
    ]

  alias CodeWriter.Check.TestCode

  @build_list_message "Use `build_list/3` instead of a list of identical `build` calls."
  @factory_functions ~w(
    build build_list build_pair insert insert_list insert_pair params_for string_params_for
  )a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      issue_meta = IssueMeta.for(source_file, params)

      source_file
      |> SourceFile.ast()
      |> Macro.prewalk([], &collect_message/2)
      |> elem(1)
      |> Enum.reverse()
      |> Enum.map(fn {line_number, message} ->
        format_issue(issue_meta, line_no: line_number, message: message, trigger: "Factory")
      end)
    else
      []
    end
  end

  @spec collect_message(Macro.t(), [{pos_integer(), String.t()}]) ::
          {Macro.t(), [{pos_integer(), String.t()}]}
  defp collect_message(ast, messages) do
    case message(ast) do
      nil -> {ast, messages}
      line_message -> {ast, [line_message | messages]}
    end
  end

  @spec message(Macro.t()) :: {pos_integer(), String.t()} | nil
  defp message({{:., _dot_meta, [{:__aliases__, _meta, module}, function]}, meta, arguments}) do
    case generator_message(module, function, arguments) || legacy_message(function, arguments) do
      nil -> nil
      message -> {meta[:line], message}
    end
  end

  defp message({function, meta, arguments}) when is_list(arguments) do
    case legacy_message(function, arguments) do
      nil -> nil
      message -> {meta[:line], message}
    end
  end

  defp message([{_function, meta, _arguments} = first | _elements] = list) do
    if build_call?(first) and Enum.all?(list, &(without_meta(&1) == without_meta(first))),
      do: {meta[:line], @build_list_message}
  end

  defp message(_ast), do: nil

  @spec generator_message([atom()], atom(), [Macro.t()]) :: String.t() | nil
  defp generator_message([:Faker | _submodules], _function, _arguments),
    do: "Generate the value with the app's `Factory` helper, or add one, instead of `Faker`."

  defp generator_message(~w(Ecto UUID)a, function, []) when function == :generate,
    do:
      "Use the app's `Factory` ID helper (`Factory.uuid/0` or a domain one), or add one, " <>
        "instead of `Ecto.UUID.generate/0`."

  defp generator_message(~w(DateTime)a, function, []) when function == :utc_now,
    do:
      "Use the app's `Factory` time helper (`Factory.utc_now/0`), or add one, instead of " <>
        "`DateTime.utc_now/0`."

  defp generator_message(_module, _function, _arguments), do: nil

  @spec legacy_message(atom(), [Macro.t()]) :: String.t() | nil
  defp legacy_message(function, arguments) when function in @factory_functions do
    factory = arguments |> Enum.take(2) |> Enum.find(&legacy_factory?/1)

    if factory, do: "Use the current factory instead of the legacy `#{inspect(factory)}`."
  end

  defp legacy_message(_function, _arguments), do: nil

  @spec legacy_factory?(Macro.t()) :: boolean()
  defp legacy_factory?(factory),
    do: is_atom(factory) and String.ends_with?(Atom.to_string(factory), "_legacy")

  @spec build_call?(Macro.t()) :: boolean()
  defp build_call?({:build, _meta, [factory | attributes]}),
    do: is_atom(factory) and length(attributes) <= 1

  defp build_call?({{:., _dot_meta, [_module, :build]}, _meta, [factory | attributes]}),
    do: is_atom(factory) and length(attributes) <= 1

  defp build_call?(_element), do: false

  @spec without_meta(Macro.t()) :: Macro.t()
  defp without_meta(ast), do: Macro.prewalk(ast, &Macro.update_meta(&1, fn _meta -> [] end))
end
