defmodule OpenPrawn.Security.Sandbox do
  @moduledoc """
  Skill sandboxing via Task.Supervisor with timeouts.
  Provides isolated execution environment for skill tool calls.
  """

  require Logger

  @default_timeout :timer.seconds(30)

  @doc """
  Execute a function in a sandboxed context with timeout and error isolation.
  Returns `{:ok, result}` or `{:error, reason}`.
  """
  def execute(fun, opts \\ []) when is_function(fun, 0) do
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    task =
      Task.Supervisor.async_nolink(OpenPrawn.TaskSupervisor, fn ->
        try do
          {:ok, fun.()}
        rescue
          e -> {:error, {:exception, Exception.message(e)}}
        catch
          :exit, reason -> {:error, {:exit, reason}}
          kind, value -> {:error, {kind, value}}
        end
      end)

    case Task.yield(task, timeout) || Task.shutdown(task) do
      {:ok, result} ->
        result

      {:exit, reason} ->
        Logger.warning("Sandboxed execution crashed: #{inspect(reason)}")
        {:error, {:crashed, reason}}

      nil ->
        Logger.warning("Sandboxed execution timed out after #{timeout}ms")
        {:error, :timeout}
    end
  end

  @doc """
  Execute a skill tool call in a sandbox with the skill's configured timeout.
  """
  def execute_skill(skill, fun) do
    timeout =
      get_in(skill.metadata, ["open_prawn", "timeout"]) ||
        @default_timeout

    execute(fun, timeout: timeout)
  end
end
