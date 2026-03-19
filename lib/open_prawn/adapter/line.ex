defmodule OpenPrawn.Adapter.Line do
  @moduledoc """
  LINE Messaging API adapter.
  Receives webhook events and sends replies via the LINE REST API.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @api_base "https://api.line.me/v2/bot"

  # Client API

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, channel_id, message) do
    GenServer.call(__MODULE__, {:send, channel_id, message})
  end

  @impl true
  def handle_incoming(%{"events" => events}) do
    messages =
      events
      |> Enum.filter(&(&1["type"] == "message" && &1["message"]["type"] == "text"))
      |> Enum.map(fn event ->
        %OpenPrawn.Message{
          id: event["message"]["id"],
          from: event["source"]["userId"],
          channel: event["source"]["userId"],
          adapter: :line,
          text: event["message"]["text"],
          timestamp: DateTime.from_unix!(event["timestamp"], :millisecond),
          metadata: %{"reply_token" => event["replyToken"]}
        }
      end)

    case messages do
      [msg | _] -> {:ok, msg}
      [] -> :ignore
    end
  end

  def handle_incoming(_), do: :ignore

  # Server callbacks

  @impl true
  def init(config) do
    state = %{
      channel_token: config["channelAccessToken"] || System.get_env("LINE_CHANNEL_ACCESS_TOKEN"),
      channel_secret: config["channelSecret"] || System.get_env("LINE_CHANNEL_SECRET")
    }

    Logger.info("LINE adapter started")
    {:ok, state}
  end

  @doc "Reply using a reply token (for webhook responses)."
  def reply(reply_token, text) do
    GenServer.call(__MODULE__, {:reply, reply_token, text})
  end

  @impl true
  def handle_call({:send, channel_id, message}, _from, state) do
    result = push_message(channel_id, message.text, state.channel_token)
    {:reply, result, state}
  end

  def handle_call({:reply, reply_token, text}, _from, state) do
    body = %{
      "replyToken" => reply_token,
      "messages" => [%{"type" => "text", "text" => text}]
    }

    result =
      Req.post(
        Req.new(
          base_url: @api_base,
          url: "/message/reply",
          headers: [{"authorization", "Bearer #{state.channel_token}"}]
        ),
        json: body
      )

    case result do
      {:ok, %Req.Response{status: 200}} -> {:reply, :ok, state}
      {:ok, %Req.Response{status: s, body: b}} -> {:reply, {:error, {s, b}}, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  defp push_message(to, text, token) do
    body = %{
      "to" => to,
      "messages" => [%{"type" => "text", "text" => text}]
    }

    case Req.post(
           Req.new(
             base_url: @api_base,
             url: "/message/push",
             headers: [{"authorization", "Bearer #{token}"}]
           ),
           json: body
         ) do
      {:ok, %Req.Response{status: 200}} -> :ok
      {:ok, %Req.Response{status: s, body: b}} -> {:error, {s, b}}
      {:error, reason} -> {:error, reason}
    end
  end
end
