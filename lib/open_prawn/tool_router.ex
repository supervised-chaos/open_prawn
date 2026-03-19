defmodule OpenPrawn.ToolRouter do
  @moduledoc """
  Routes tool calls from sessions to the appropriate handler.
  Matches tool names to skills or built-in tools, executes via Task.Supervisor
  for isolation, and routes `node.invoke` calls to device node processes.
  """

  use GenServer

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    {:ok, %{}}
  end
end
