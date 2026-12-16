defmodule CodeWriter.Check.AlphabeticalSchemaFields do
  @moduledoc """
  Flags fields of a `schema`, `embedded_schema`, `typedstruct` or migration `create table` block
  that are not in alphabetical order across field kinds, and a `timestamps()` that is not last.
  Key columns (`primary_key`, `hash_key`, `range_key`) are skipped: their order can matter.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Keep the fields of `schema`, `embedded_schema`, `typedstruct` and migration `create table`
      blocks in alphabetical order across field kinds, with `timestamps()` last (review rule
      R16).

          # preferred
          schema "users" do
            field :age, :integer
            belongs_to :company, Company
            field :first_name

            timestamps()
          end

          # not preferred
          schema "users" do
            field :first_name
            field :age, :integer

            belongs_to :company, Company

            timestamps()
          end
      """
    ]

  @embed_macros ~w(embeds_many embeds_one)a
  @field_macros ~w(add belongs_to embeds_many embeds_one field has_many has_one many_to_many)a
  @key_options ~w(hash_key primary_key range_key)a
  @schema_macros ~w(embedded_schema schema typed_embedded_schema typed_schema typedstruct)a
  @table_macros ~w(create create_if_not_exists)a

  @typep field :: %{line: pos_integer(), name: String.t() | nil}

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.source()
    |> Code.string_to_quoted(
      columns: true,
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true
    )
    |> find_field_lists()
    |> Enum.flat_map(&issues_for(&1, issue_meta))
  end

  @spec find_field_lists({:ok, Macro.t()} | {:error, term()}) :: [[field()]]
  defp find_field_lists({:ok, ast}) do
    ast
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
  end

  defp find_field_lists({:error, _reason}), do: []

  @spec collect(Macro.t(), [[field()]]) :: {Macro.t(), [[field()]]}
  defp collect({macro, _meta, [_argument | _arguments] = arguments} = ast, field_lists)
       when macro in @embed_macros or macro in @schema_macros or macro in @table_macros do
    if fields_block?(macro, arguments),
      do: {ast, [arguments |> List.last() |> to_fields() | field_lists]},
      else: {ast, field_lists}
  end

  defp collect(ast, field_lists), do: {ast, field_lists}

  @spec fields_block?(atom(), [Macro.t()]) :: boolean()
  defp fields_block?(macro, arguments) do
    do_block?(List.last(arguments)) and
      (macro not in @table_macros or match?({:table, _meta, _table_arguments}, hd(arguments)))
  end

  @spec do_block?(Macro.t()) :: boolean()
  defp do_block?([{{:__block__, _meta, ~w(do)a}, _body}]), do: true
  defp do_block?(_argument), do: false

  @spec to_fields([{Macro.t(), Macro.t()}]) :: [field()]
  defp to_fields([{_do, {:__block__, _meta, statements}}]),
    do: Enum.flat_map(statements, &to_field/1)

  defp to_fields([{_do, statement}]), do: to_field(statement)

  @spec to_field(Macro.t()) :: [field()]
  defp to_field({:"::", _meta, [statement, _type]}), do: to_field(statement)

  defp to_field({macro, meta, [{:__block__, _name_meta, [name]} | arguments]})
       when macro in @field_macros and is_atom(name) do
    if key_column?(List.last(arguments)),
      do: [],
      else: [%{line: meta[:line], name: Atom.to_string(name)}]
  end

  defp to_field({:timestamps, meta, _arguments}), do: [%{line: meta[:line], name: nil}]
  defp to_field(_statement), do: []

  @spec key_column?(Macro.t()) :: boolean()
  defp key_column?(options) when is_list(options) do
    Enum.any?(options, fn
      {{:__block__, _meta, [option]}, _value} -> option in @key_options
      _option -> false
    end)
  end

  defp key_column?(_argument), do: false

  @spec issues_for([field()], IssueMeta.t()) :: [Issue.t()]
  defp issues_for(fields, issue_meta) do
    for [field, next_field] <- Enum.chunk_every(fields, 2, 1, :discard),
        message = message(field, next_field),
        message != nil do
      format_issue(issue_meta,
        line_no: field.line,
        message: message,
        trigger: field.name || "timestamps"
      )
    end
  end

  @spec message(field(), field()) :: String.t() | nil
  defp message(%{name: nil}, _next_field), do: "Move `timestamps()` to the end of the block."
  defp message(_field, %{name: nil}), do: nil

  defp message(field, next_field) do
    if after?(field.name, next_field.name),
      do: "Sort the fields alphabetically: `#{field.name}` comes after `#{next_field.name}`."
  end

  @spec after?(String.t(), String.t()) :: boolean()
  defp after?(name, next_name) do
    name > next_name and String.split(name, "_") > String.split(next_name, "_") and
      String.downcase(name) > String.downcase(next_name)
  end
end
