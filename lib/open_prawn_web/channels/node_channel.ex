defmodule OpenPrawnWeb.NodeChannel do
  @moduledoc """
  Phoenix Channel for device node connections.
  Devices connect on the "node:*" topic and register as nodes
  in the NodeSupervisor.
  """

  use OpenPrawnWeb, :channel

  require Logger

  @impl true
  def join("node:" <> node_id, payload, socket) do
    device_type = payload["device_type"] || "unknown"
    capabilities = payload["capabilities"] || []

    case DynamicSupervisor.start_child(
           OpenPrawn.NodeSupervisor,
           {OpenPrawn.Node,
            node_id: node_id,
            channel_pid: self(),
            device_type: device_type,
            capabilities: capabilities}
         ) do
      {:ok, _pid} ->
        socket =
          socket
          |> assign(:node_id, node_id)
          |> assign(:pending_invocations, %{})

        Logger.info("Device node #{node_id} joined (#{device_type})")
        {:ok, socket}

      {:error, {:already_started, _pid}} ->
        {:error, %{reason: "node_already_connected"}}

      {:error, reason} ->
        {:error, %{reason: inspect(reason)}}
    end
  end

  @impl true
  def handle_in("invoke_result", %{"ref" => ref, "result" => result}, socket) do
    case Map.pop(socket.assigns.pending_invocations, ref) do
      {nil, _} ->
        Logger.warning("Received result for unknown invocation ref: #{ref}")
        {:noreply, socket}

      {from, pending} ->
        GenServer.reply(from, {:ok, result})
        {:noreply, assign(socket, :pending_invocations, pending)}
    end
  end

  def handle_in("invoke_error", %{"ref" => ref, "error" => error}, socket) do
    case Map.pop(socket.assigns.pending_invocations, ref) do
      {nil, _} ->
        {:noreply, socket}

      {from, pending} ->
        GenServer.reply(from, {:error, error})
        {:noreply, assign(socket, :pending_invocations, pending)}
    end
  end

  @impl true
  def handle_info({:node_invoke, ref, action, params, from}, socket) do
    ref_str = inspect(ref)
    pending = Map.put(socket.assigns.pending_invocations, ref_str, from)

    push(socket, "invoke", %{ref: ref_str, action: action, params: params})

    {:noreply, assign(socket, :pending_invocations, pending)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl true
  def terminate(_reason, socket) do
    Logger.info("Device node #{socket.assigns[:node_id]} channel terminated")
    :ok
  end
end
