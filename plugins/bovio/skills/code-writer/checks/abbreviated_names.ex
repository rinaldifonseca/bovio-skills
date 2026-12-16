defmodule CodeWriter.Check.AbbreviatedNames do
  @moduledoc """
  Flags a variable or function name of one letter, or one that is, or holds as a snake_case
  word, an abbreviation the code-writer skill lists. A name is reported once per definition or
  test, at its first line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      Spell names out (review rule R21): `accumulator`, not `acc`; `merchant_of_record`, not
      `mor`; `country_code`, not `cc`. One-letter names are not welcome either.

          # preferred
          Enum.reduce(prices, 0, fn price, accumulator -> accumulator + price end)

          # not preferred
          Enum.reduce(prices, 0, fn p, acc -> acc + p end)
      """
    ]

  @abbreviations %{
    "acc" => "`accumulator`",
    "cc" => "what it stands for, such as `country_code` or `credit_card`",
    "el" => "a domain name",
    "elem" => "a domain name",
    "err" => "`error`",
    "mor" => "`merchant_of_record`",
    "msg" => "`message`",
    "res" => "`result` or `response`",
    "val" => "`value` or a domain name"
  }
  @definitions ~w(def defmacro defmacrop defp)a
  @scopes ~w(def defmacro defmacrop defp setup setup_all test)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    {rest, scopes} = Macro.prewalk(SourceFile.ast(source_file), [], &take_scope/2)

    for scope <- [rest | scopes], {name, line_no} <- bad_names(scope) do
      format_issue(context, line_no: line_no, message: message(name), trigger: name)
    end
  end

  @spec take_scope(Macro.t(), [Macro.t()]) :: {Macro.t(), [Macro.t()]}
  defp take_scope({kind, _meta, [_ | _]} = ast, scopes) when kind in @scopes,
    do: {nil, [ast | scopes]}

  defp take_scope(ast, scopes), do: {ast, scopes}

  @spec bad_names(Macro.t()) :: [{String.t(), pos_integer()}]
  defp bad_names(scope) do
    scope
    |> Macro.prewalk([], &collect_name/2)
    |> elem(1)
    |> Enum.filter(fn {name, _line_no} -> bad_name?(name) end)
    |> Enum.sort_by(fn {_name, line_no} -> line_no end)
    |> Enum.uniq_by(fn {name, _line_no} -> name end)
  end

  @spec collect_name(Macro.t(), [{String.t(), pos_integer()}]) ::
          {Macro.t(), [{String.t(), pos_integer()}]}
  defp collect_name({:@, _meta, _arguments}, names), do: {nil, names}

  defp collect_name({kind, _meta, [head | _body]} = ast, names) when kind in @definitions,
    do: {ast, function_names(head) ++ names}

  defp collect_name({name, meta, context} = ast, names)
       when is_atom(name) and is_atom(context),
       do: {ast, [{Atom.to_string(name), meta[:line]} | names]}

  defp collect_name(ast, names), do: {ast, names}

  @spec function_names(Macro.t()) :: [{String.t(), pos_integer()}]
  defp function_names({:when, _meta, [head | _guards]}), do: function_names(head)

  defp function_names({name, meta, _arguments}) when is_atom(name),
    do: [{Atom.to_string(name), meta[:line]}]

  defp function_names(_head), do: []

  @spec bad_name?(String.t()) :: boolean()
  defp bad_name?(name) do
    String.length(String.trim_leading(name, "_")) == 1 or abbreviation(name) != nil
  end

  @spec abbreviation(String.t()) :: String.t() | nil
  defp abbreviation(name) do
    name
    |> String.trim_leading("_")
    |> String.split("_")
    |> Enum.find(&Map.has_key?(@abbreviations, &1))
  end

  @spec message(String.t()) :: String.t()
  defp message(name), do: message(abbreviation(name), name)

  @spec message(String.t() | nil, String.t()) :: String.t()
  defp message(abbreviation, name) when is_nil(abbreviation),
    do: "Give `#{name}` a descriptive name: one-letter names are not welcome."

  defp message(abbreviation, name),
    do: "Spell out `#{abbreviation}` in `#{name}`: write #{@abbreviations[abbreviation]}."
end
