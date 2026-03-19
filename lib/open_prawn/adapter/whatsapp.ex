defmodule OpenPrawn.Adapter.WhatsApp do
  @moduledoc """
  WhatsApp Business Cloud API adapter.
  Receives webhook events and sends messages via the official Cloud API.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @api_base "https://graph.facebook.com/v18.0"

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, phone_number, message) do
    GenServer.call(__MODULE__, {:send, phone_number, message})
  end

  @impl true
  def handle_incoming(%{"entry" => [%{"changes" => [%{"value" => value} | _]} | _]}) do
    messages = value["messages"] || []
    contacts = value["contacts"] || []

    case messages do
      [%{"type" => "text", "text" => %{"body" => text}} = msg | _] ->
        contact = List.first(contacts) || %{}

        {:ok,
         %OpenPrawn.Message{
           id: msg["id"],
           from: msg["from"],
           channel: msg["from"],
           adapter: :whatsapp,
           text: text,
           timestamp: parse_timestamp(msg["timestamp"]),
           metadata: %{"profile_name" => get_in(contact, ["profile", "name"])}
         }}

      _ ->
        :ignore
    end
  end

  def handle_incoming(_), do: :ignore

  @impl true
  def init(config) do
    state = %{
      access_token: config["accessToken"] || System.get_env("WHATSAPP_ACCESS_TOKEN"),
      phone_number_id: config["phoneNumberId"] || System.get_env("WHATSAPP_PHONE_NUMBER_ID")
    }

    Logger.info("WhatsApp adapter started")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, to, message}, _from, state) do
    body = %{
      "messaging_product" => "whatsapp",
      "to" => to,
      "type" => "text",
      "text" => %{"body" => message.text}
    }

    result =
      Req.post(
        Req.new(
          url: "#{@api_base}/#{state.phone_number_id}/messages",
          headers: [{"authorization", "Bearer #{state.access_token}"}]
        ),
        json: body
      )

    case result do
      {:ok, %Req.Response{status: 200}} -> {:reply, :ok, state}
      {:ok, %Req.Response{status: s, body: b}} -> {:reply, {:error, {s, b}}, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  defp parse_timestamp(nil), do: DateTime.utc_now()

  defp parse_timestamp(ts) when is_binary(ts) do
    case Integer.parse(ts) do
      {unix, _} -> DateTime.from_unix!(unix)
      :error -> DateTime.utc_now()
    end
  end
end
