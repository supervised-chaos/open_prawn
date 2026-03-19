defmodule OpenPrawn.Adapter.WebChat do
  @moduledoc """
  WebChat adapter — bridges Phoenix LiveView with the Session system.
  No external deps needed; messages are passed directly via process messaging.
  """

  @behaviour OpenPrawn.Adapter

  @impl true
  def start_link(_config) do
    # WebChat doesn't need a persistent GenServer — it's driven by LiveView processes.
    # Return :ignore since the adapter is effectively the LiveView itself.
    :ignore
  end

  @impl true
  def send_message(_adapter, _channel_id, _message) do
    # WebChat sends messages directly via LiveView process, not through adapter
    :ok
  end

  @impl true
  def handle_incoming(%{"text" => text, "user_id" => user_id}) do
    {:ok,
     %OpenPrawn.Message{
       id: "webchat_#{System.unique_integer([:positive])}",
       from: user_id,
       channel: "webchat",
       adapter: :web_chat,
       text: text,
       timestamp: DateTime.utc_now()
     }}
  end

  def handle_incoming(_), do: :ignore
end
