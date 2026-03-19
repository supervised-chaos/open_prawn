defmodule OpenPrawnWeb.NodeSocket do
  use Phoenix.Socket

  channel "node:*", OpenPrawnWeb.NodeChannel

  @impl true
  def connect(params, socket, _connect_info) do
    # TODO: Phase 8 will add authentication/pairing here
    {:ok, assign(socket, :device_token, params["token"])}
  end

  @impl true
  def id(socket), do: "node_socket:#{socket.assigns[:device_token]}"
end
