defmodule CodeWriter.Check.OtherAppPrefix do
  @moduledoc """
  Flags a `to_*` or `maybe_to_*` function whose `@spec` returns a struct of another umbrella app
  or of the providers library, when its name does not name that app and another function of the
  file that returns a struct of that app does (`to_providers_price/1` next to
  `to_providers_cancellation_penalties/1`). Without such a sibling, the module name can be the
  qualifier, as in a parser of `BoFH.Entity` structs.

  Skips test files and files of an unknown app. A struct counts by the root of its module, as
  R18 asks to alias another app: `Providers.Response.Price` or `BoFH.Providers.Response.Price`.
  """

  use Credo.Check,
    base_priority: :normal,
    category: :readability,
    explanations: [
      check: """
      Name a conversion that builds a struct of another app with that app, like its siblings
      (review rule R20).

          # preferred
          @spec to_providers_price(Response.RetailOffer.RetailPrice.t()) ::
                  Providers.Response.Price.t()

          # not preferred
          @spec to_retail_currency_price(Response.RetailOffer.RetailPrice.t()) ::
                  Providers.Response.Price.t()
      """
    ]

  alias CodeWriter.Check.AppRoots
  alias CodeWriter.Check.FunctionClauses
  alias CodeWriter.Check.SourcePath

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    ast = SourceFile.ast(source_file)
    own_roots = AppRoots.own(source_file.filename, ast)

    if own_roots == [] or SourcePath.test?(source_file.filename),
      do: [],
      else: issues(source_file, ast, own_roots, params)
  end

  @spec issues(SourceFile.t(), Macro.t(), [atom()], keyword()) :: [Credo.Issue.t()]
  defp issues(source_file, ast, own_roots, params) do
    context = Context.build(source_file, params, __MODULE__)
    specs = Credo.Code.prewalk(ast, &collect_spec/2, %{})

    for [%{head_meta: head_meta, key: {name, _arity} = key} | _rest] <-
          FunctionClauses.functions(ast),
        is_atom(name),
        String.starts_with?(Atom.to_string(name), ["to_", "maybe_to_"]),
        root <- Map.get(specs, key, []) -- own_roots,
        prefix = prefix(root),
        not String.contains?(Atom.to_string(name), prefix),
        prefixed_sibling?(specs, root) do
      format_issue(context,
        line_no: head_meta[:line],
        message:
          "The function `#{name}` returns a `BoFH.#{root}` struct: name it after that app, " <>
            "as in `to_#{prefix}_...`, like its siblings.",
        trigger: Atom.to_string(name)
      )
    end
  end

  @spec prefixed_sibling?(map(), atom()) :: boolean()
  defp prefixed_sibling?(specs, root) do
    Enum.any?(specs, fn {{name, _arity}, roots} ->
      root in roots and String.contains?(Atom.to_string(name), prefix(root))
    end)
  end

  @spec prefix(atom()) :: String.t()
  defp prefix(root), do: Macro.underscore(Atom.to_string(root))

  @spec collect_spec(Macro.t(), map()) :: {Macro.t(), map()}
  defp collect_spec({:@, _meta, [{:spec, _spec_meta, [spec]}]} = ast, specs) do
    case strip_when(spec) do
      {:"::", _meta, [{name, _call_meta, arguments}, return]} when is_atom(name) ->
        key = {name, length(List.wrap(arguments))}
        {ast, Map.update(specs, key, roots(return), &Enum.uniq(&1 ++ roots(return)))}

      _spec ->
        {ast, specs}
    end
  end

  defp collect_spec(ast, specs), do: {ast, specs}

  @spec strip_when(Macro.t()) :: Macro.t()
  defp strip_when({:when, _meta, [spec, _constraints]}), do: spec
  defp strip_when(spec), do: spec

  @spec roots(Macro.t()) :: [atom()]
  defp roots(type) do
    {_type, roots} =
      Macro.prewalk(type, [], fn
        {{:., _meta, [{:__aliases__, _alias_meta, parts}, _type]}, _call_meta, _arguments} = ast,
        roots ->
          {ast, root(parts) ++ roots}

        ast, roots ->
          {ast, roots}
      end)

    Enum.uniq(roots)
  end

  @spec root([atom()]) :: [atom()]
  defp root([:BoFH, root | _rest]), do: root([root])
  defp root([root | _rest]), do: if(root in AppRoots.all(), do: [root], else: [])
end
