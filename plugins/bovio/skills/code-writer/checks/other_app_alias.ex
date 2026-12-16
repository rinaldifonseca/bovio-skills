defmodule CodeWriter.Check.OtherAppAlias do
  @moduledoc """
  Flags an `alias` of a module below the root of another umbrella app or of the providers
  library. The file's app comes from its `apps/<app>/` path, or from its module names when the
  path has none. A file of an unknown app and an alias with options are skipped.
  """

  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [
      check: """
      For another umbrella app, alias only its root and write the rest at the call site
      (review rule R18).

          # preferred
          alias BoFH.Entity

          Entity.Booking.t()

          # not preferred
          alias BoFH.Entity.Booking

          Booking.t()
      """
    ]

  alias CodeWriter.Check.AppRoots

  @other_roots AppRoots.all()

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    ast = SourceFile.ast(source_file)
    own_roots = AppRoots.own(source_file.filename, ast)

    for {line_no, aliased, root} <- Credo.Code.prewalk(ast, &collect_alias/2, []),
        own_roots != [],
        root not in own_roots do
      format_issue(context, line_no: line_no, message: message(aliased, root), trigger: "alias")
    end
  end

  @spec collect_alias(Macro.t(), [{pos_integer(), Macro.t(), atom()}]) ::
          {Macro.t(), [{pos_integer(), Macro.t(), atom()}]}
  defp collect_alias({:alias, meta, [aliased]} = ast, aliases),
    do: {ast, other_app_alias(aliased, meta[:line]) ++ aliases}

  defp collect_alias(ast, aliases), do: {ast, aliases}

  @spec other_app_alias(Macro.t(), pos_integer()) :: [{pos_integer(), Macro.t(), atom()}]
  defp other_app_alias({:__aliases__, _meta, [:BoFH, root, _child | _rest]} = aliased, line_no)
       when root in @other_roots,
       do: [{line_no, aliased, root}]

  defp other_app_alias(
         {{:., _dot_meta, [{:__aliases__, _meta, [:BoFH, root | _rest]}, :{}]}, _multi_meta,
          _children} = aliased,
         line_no
       )
       when root in @other_roots,
       do: [{line_no, aliased, root}]

  defp other_app_alias(_aliased, _line_no), do: []

  @spec message(Macro.t(), atom()) :: String.t()
  defp message(aliased, root) do
    "Alias only the root of another app: replace `alias #{Macro.to_string(aliased)}` with " <>
      "`alias BoFH.#{root}` and write `#{root}.` before each use."
  end
end
