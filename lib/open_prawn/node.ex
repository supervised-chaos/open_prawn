defmodule OpenPrawn.Node do
  @moduledoc """
  GenServer representing a connected device node (macOS, iOS, Android).
  Receives `node.invoke` tool calls and dispatches them to the device
  via the Phoenix Channel connection.
  """

  use GenServer

  require Logger

  defstruct [:node_id, :device_type, :channel_pid, capabilities: []]

  def start_link(opts) do
    node_id = Keyword.fetch!(opts, :node_id)
    name = via(node_id)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def invoke(node_id, action, params) do
    GenServer.call(via(node_id), {:invoke, action, params}, 30_000)
  end

  defp via(node_id) do
    {:via, Registry, {OpenPrawn.Registry, {:node, node_id}}}
  end

  @impl true
  def init(opts) do
    node_id = Keyword.fetch!(opts, :node_id)
    channel_pid = Keyword.fetch!(opts, :channel_pid)
    Process.monitor(channel_pid)

    state = %__MODULE__{
      node_id: node_id,
      device_type: Keyword.get(opts, :device_type, "unknown"),
      channel_pid: channel_pid,
      capabilities: Keyword.get(opts, :capabilities, [])
    }

    Logger.info("Node #{node_id} (#{state.device_type}) connected")
    {:ok, state}
  end

  @impl true
  def handle_call({:invoke, action, params}, from, state) do
    ref = make_ref()

    send(state.channel_pid, {:node_invoke, ref, action, params, from})

    {:noreply, state}
  end

  @impl true
  def handle_info({:node_result, _ref, _result}, state) do
    {:noreply, state}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state) do
    Logger.info("Node #{state.node_id} disconnected (channel down)")
    {:stop, :normal, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end
