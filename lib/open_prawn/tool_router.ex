defmodule OpenPrawn.ToolRouter do
  @moduledoc """
  Routes tool calls from sessions to the appropriate handler.
  Matches tool names to skills or built-in tools, executes via Task.Supervisor
  for isolation, and routes `node.invoke` calls to device node processes.
  """

  use GenServer

  require Logger

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Execute a tool call by name with given arguments. Runs under Task.Supervisor."
  def execute(tool_name, arguments) do
    GenServer.call(__MODULE__, {:execute, tool_name, arguments}, 30_000)
  end

  @impl true
  def init(_opts) do
    {:ok, %{}}
  end

  @impl true
  def handle_call({:execute, tool_name, arguments}, _from, state) do
    result = run_tool(tool_name, arguments)
    {:reply, result, state}
  end

  defp run_tool(tool_name, arguments) do
    task =
      Task.Supervisor.async_nolink(OpenPrawn.TaskSupervisor, fn ->
        dispatch(tool_name, arguments)
      end)

    case Task.yield(task, 25_000) || Task.shutdown(task) do
      {:ok, result} -> result
      {:exit, reason} -> {:error, {:tool_crashed, reason}}
      nil -> {:error, :tool_timeout}
    end
  end

  defp dispatch("node.invoke", %{"node" => node_id, "action" => action} = args) do
    case Registry.lookup(OpenPrawn.Registry, {:node, node_id}) do
      [{pid, _}] ->
        GenServer.call(pid, {:invoke, action, Map.delete(args, "node")})

      [] ->
        {:error, "Node #{node_id} not connected"}
    end
  end

  defp dispatch(tool_name, arguments) do
    case OpenPrawn.SkillRegistry.get(tool_name) do
      nil ->
        {:error, "Unknown tool: #{tool_name}"}

      _skill ->
        Logger.info("Executing skill tool: #{tool_name}")
        {:ok, "Skill #{tool_name} executed with args: #{inspect(arguments)}"}
    end
  end
end
