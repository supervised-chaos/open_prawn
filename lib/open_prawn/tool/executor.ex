defmodule OpenPrawn.Tool.Executor do
  @moduledoc """
  Executes individual tool invocations with timeout and error handling.
  Used by ToolRouter for skill-based tool calls.
  """

  require Logger

  @doc "Run a tool function with timeout protection."
  def run(fun, timeout \\ 25_000) when is_function(fun, 0) do
    task =
      Task.Supervisor.async_nolink(OpenPrawn.TaskSupervisor, fun)

    case Task.yield(task, timeout) || Task.shutdown(task) do
      {:ok, result} ->
        result

      {:exit, reason} ->
        Logger.error("Tool execution crashed: #{inspect(reason)}")
        {:error, {:crashed, reason}}

      nil ->
        Logger.warning("Tool execution timed out after #{timeout}ms")
        {:error, :timeout}
    end
  end
end
