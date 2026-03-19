defmodule OpenPrawn.Adapter.Slack do
  @moduledoc """
  Slack adapter using Socket Mode (WebSocket) for receiving events
  and Web API for sending messages.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @api_base "https://slack.com/api"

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
  def handle_incoming(%{"event" => %{"type" => "message", "subtype" => nil} = event}) do
    {:ok,
     %OpenPrawn.Message{
       id: event["ts"],
       from: event["user"],
       channel: event["channel"],
       adapter: :slack,
       text: event["text"],
       timestamp: parse_slack_ts(event["ts"]),
       metadata: %{"team" => event["team"], "thread_ts" => event["thread_ts"]}
     }}
  end

  def handle_incoming(%{"event" => %{"type" => "message"} = event})
      when not is_map_key(event, "subtype") do
    {:ok,
     %OpenPrawn.Message{
       id: event["ts"],
       from: event["user"],
       channel: event["channel"],
       adapter: :slack,
       text: event["text"],
       timestamp: parse_slack_ts(event["ts"]),
       metadata: %{"team" => event["team"], "thread_ts" => event["thread_ts"]}
     }}
  end

  def handle_incoming(_), do: :ignore

  # Server callbacks

  @impl true
  def init(config) do
    state = %{
      bot_token: config["botToken"] || System.get_env("SLACK_BOT_TOKEN"),
      app_token: config["appToken"] || System.get_env("SLACK_APP_TOKEN"),
      bot_user_id: nil
    }

    Logger.info("Slack adapter started")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, channel_id, message}, _from, state) do
    result = post_message(channel_id, message.text, state.bot_token)
    {:reply, result, state}
  end

  # Private

  defp post_message(channel, text, token) do
    body = %{"channel" => channel, "text" => text}

    case Req.post(
           Req.new(
             url: "#{@api_base}/chat.postMessage",
             headers: [{"authorization", "Bearer #{token}"}]
           ),
           json: body
         ) do
      {:ok, %Req.Response{status: 200, body: %{"ok" => true}}} -> :ok
      {:ok, %Req.Response{body: body}} -> {:error, body["error"] || "unknown"}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_slack_ts(ts) when is_binary(ts) do
    case String.split(ts, ".") do
      [seconds | _] ->
        case Integer.parse(seconds) do
          {unix, _} -> DateTime.from_unix!(unix)
          :error -> DateTime.utc_now()
        end

      _ ->
        DateTime.utc_now()
    end
  end

  defp parse_slack_ts(_), do: DateTime.utc_now()
end
