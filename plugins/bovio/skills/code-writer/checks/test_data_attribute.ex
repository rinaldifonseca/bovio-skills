defmodule CodeWriter.Check.TestDataAttribute do
  @moduledoc """
  Flags a module attribute that holds test data in a test module: an attribute defined in the
  module body, a `describe` block or a top-level `for`, other than the attributes ExUnit,
  Phoenix and Elixir read and the Plug options built with `@opts Subject.init(...)`, as the Plug
  docs show. An attribute read where only a compile-time value works, a `for`
  generator, a test or `describe` name or another attribute, is left alone, and so are the
  attributes of modules defined inside the test module.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Do not use module attributes for test data; assign the values in `setup`
      (test-guidelines).

          # preferred
          setup do
            {:ok, provider_code: "AAA"}
          end

          # not preferred
          @provider_code "AAA"
      """
    ]

  alias CodeWriter.Check.TestCode

  @framework_attributes ~w(
    after_compile before_compile behaviour callback compile deprecated derive describetag
    dialyzer doc endpoint enforce_keys external_resource impl macrocallback moduledoc moduletag
    on_definition opaque optional_callbacks since spec tag type typedoc typep
  )a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    if TestCode.test_file?(source_file) do
      context = Context.build(source_file, params, __MODULE__)
      ast = SourceFile.ast(source_file)
      compile_time_attributes = compile_time_attributes(ast)

      for {name, meta} <- ast |> test_module_bodies() |> Enum.flat_map(&definitions/1),
          name not in @framework_attributes,
          name not in compile_time_attributes do
        format_issue(context,
          line_no: meta[:line],
          message: "Assign the test data in `setup` instead of the module attribute `@#{name}`.",
          trigger: "@#{name}"
        )
      end
    else
      []
    end
  end

  @spec test_module_bodies(Macro.t()) :: [Macro.t()]
  defp test_module_bodies(ast) do
    ast
    |> Macro.prewalk([], fn
      {:defmodule, _meta, [{:__aliases__, _alias_meta, module_name}, [do: body]]} = module,
      bodies ->
        if test_module?(List.last(module_name)),
          do: {module, [body | bodies]},
          else: {module, bodies}

      other, bodies ->
        {other, bodies}
    end)
    |> elem(1)
  end

  @spec test_module?(Macro.t()) :: boolean()
  defp test_module?(name) when is_atom(name), do: String.ends_with?(Atom.to_string(name), "Test")
  defp test_module?(_name), do: false

  @spec definitions(Macro.t()) :: [{atom(), keyword()}]
  defp definitions(body) do
    body
    |> statements()
    |> Enum.flat_map(fn
      {:@, meta, [{name, _name_meta, [value]}]} when is_atom(name) ->
        if plug_options?(value), do: [], else: [{name, meta}]

      {:describe, _meta, [_name, [do: describe_body]]} ->
        definitions(describe_body)

      {:for, _meta, [_ | _] = arguments} ->
        arguments |> List.last() |> for_body_definitions()

      _statement ->
        []
    end)
  end

  @spec plug_options?(Macro.t()) :: boolean()
  defp plug_options?(
         {{:., _dot_meta, [{:__aliases__, _alias_meta, ~w(Subject)a}, :init]}, _meta, _arguments}
       ),
       do: true

  defp plug_options?(_value), do: false

  @spec for_body_definitions(Macro.t()) :: [{atom(), keyword()}]
  defp for_body_definitions(do: body), do: definitions(body)
  defp for_body_definitions(_arguments), do: []

  @spec statements(Macro.t()) :: [Macro.t()]
  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(statement), do: [statement]

  @spec compile_time_attributes(Macro.t()) :: [atom()]
  defp compile_time_attributes(ast) do
    ast
    |> Macro.prewalk([], fn
      {:<-, _meta, [_pattern, enumerable]} = generator, names ->
        {generator, attribute_reads(enumerable) ++ names}

      {call, _meta, [name | _arguments]} = named_call, names when call in ~w(describe test)a ->
        {named_call, attribute_reads(name) ++ names}

      {:@, _meta, [{_name, _name_meta, [value]}]} = definition, names ->
        {definition, attribute_reads(value) ++ names}

      other, names ->
        {other, names}
    end)
    |> elem(1)
  end

  @spec attribute_reads(Macro.t()) :: [atom()]
  defp attribute_reads(ast) do
    ast
    |> Macro.prewalk([], fn
      {:@, _meta, [{name, _name_meta, nil}]} = read, names when is_atom(name) ->
        {read, [name | names]}

      other, names ->
        {other, names}
    end)
    |> elem(1)
  end
end
