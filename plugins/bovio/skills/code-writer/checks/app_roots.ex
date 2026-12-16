defmodule CodeWriter.Check.AppRoots do
  @moduledoc """
  Tells the umbrella app of a source file by the module roots under `BoFH` that the app owns.
  """

  @app_path ~r{(?:^|/)apps/([a-z_]+)/}
  @app_roots %{
    "api" => ~w(API APIWeb)a,
    "common" => ~w(Common)a,
    "core" => ~w(Core)a,
    "data" => ~w(Data)a,
    "entity" => ~w(Entity)a,
    "hotel_content" => ~w(HotelContent)a,
    "notifier" => ~w(Notifier)a,
    "tracking" => ~w(Tracking)a
  }
  @roots ~w(API APIWeb Common Core Data Entity HotelContent Notifier Providers Tracking)a

  @doc """
  Returns the module roots of every umbrella app and of the providers library.
  """
  @spec all() :: [atom()]
  def all, do: @roots

  @doc """
  Returns the roots that the file's app owns, from its `apps/<app>/` path, or from its module
  names when the path has none. A file of an unknown app owns none.
  """
  @spec own(String.t(), Macro.t()) :: [atom()]
  def own(filename, ast) do
    case Regex.run(@app_path, filename, capture: :all_but_first) do
      [app] -> Map.get(@app_roots, app, [])
      nil -> Credo.Code.prewalk(ast, &collect_module_root/2, [])
    end
  end

  @spec collect_module_root(Macro.t(), [atom()]) :: {Macro.t(), [atom()]}
  defp collect_module_root(
         {:defmodule, _meta, [{:__aliases__, _alias_meta, [:BoFH, root | _rest]} | _body]} = ast,
         roots
       ),
       do: {ast, [root | roots]}

  defp collect_module_root(ast, roots), do: {ast, roots}
end
