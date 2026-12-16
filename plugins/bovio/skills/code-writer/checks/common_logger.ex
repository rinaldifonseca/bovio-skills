defmodule CodeWriter.Check.CommonLogger do
  @moduledoc """
  Flags a call of a `MetaLogger` or Elixir `Logger` log function, also as a capture, outside the
  file that defines the common logger. `Logger` stands for the common logger when the file
  aliases it.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Log through `BoFH.Common.Logger` with structured metadata; never call `MetaLogger` or the
      Elixir `Logger` log functions directly (review rule R57).

          # preferred
          require BoFH.Common.Logger

          alias BoFH.Common

          Common.Logger.info("Refund skipped for booking", booking_id: booking.id)

          # not preferred
          MetaLogger.info("Refund skipped for booking \#{booking.id}")
      """
    ]

  @common_logger ~w(BoFH Common Logger)a
  @log_functions ~w(alert critical debug emergency error info log notice warn warning)a

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    context = Context.build(source_file, params, __MODULE__)
    ast = SourceFile.ast(source_file)
    loggers = direct_loggers(Credo.Code.prewalk(ast, &collect_marker/2, []))

    for {line_no, logger, function} <-
          Credo.Code.prewalk(ast, &collect_log_call(&1, &2, loggers), []) do
      format_issue(context,
        line_no: line_no,
        message:
          "Log through `BoFH.Common.Logger`, not `#{Enum.join(logger, ".")}.#{function}`: " <>
            "`require BoFH.Common.Logger` and call `Common.Logger.#{function}` with the values " <>
            "as metadata.",
        trigger: Enum.join(logger, ".")
      )
    end
  end

  @spec collect_marker(Macro.t(), [atom()]) :: {Macro.t(), [atom()]}
  defp collect_marker(
         {:defmodule, _meta, [{:__aliases__, _alias_meta, @common_logger} | _body]} = ast,
         markers
       ),
       do: {ast, [:definition | markers]}

  defp collect_marker(
         {:alias, _meta, [{:__aliases__, _alias_meta, @common_logger}]} = ast,
         markers
       ),
       do: {ast, [:alias | markers]}

  defp collect_marker(ast, markers), do: {ast, markers}

  @spec direct_loggers([atom()]) :: [[atom()]]
  defp direct_loggers(markers) do
    cond do
      :definition in markers -> []
      :alias in markers -> [~w(Elixir Logger)a, ~w(MetaLogger)a]
      true -> [~w(Elixir Logger)a, ~w(Logger)a, ~w(MetaLogger)a]
    end
  end

  @spec collect_log_call(Macro.t(), [{pos_integer(), [atom()], atom()}], [[atom()]]) ::
          {Macro.t(), [{pos_integer(), [atom()], atom()}]}
  defp collect_log_call(
         {{:., _dot_meta, [{:__aliases__, _alias_meta, logger}, function]}, meta, _arguments} =
           ast,
         calls,
         loggers
       )
       when function in @log_functions do
    if logger in loggers,
      do: {ast, [{meta[:line], logger, function} | calls]},
      else: {ast, calls}
  end

  defp collect_log_call(ast, calls, _loggers), do: {ast, calls}
end
