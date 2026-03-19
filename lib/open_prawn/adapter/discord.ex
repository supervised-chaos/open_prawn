defmodule OpenPrawn.Adapter.Discord do
  @moduledoc """
  Discord adapter using Gateway WebSocket for receiving events
  and REST API for sending messages.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @api_base "https://discord.com/api/v10"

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
  def handle_incoming(%{"t" => "MESSAGE_CREATE", "d" => data}) do
    # Ignore bot's own messages
    if data["author"]["bot"] do
      :ignore
    else
      {:ok,
       %OpenPrawn.Message{
         id: data["id"],
         from: data["author"]["id"],
         channel: data["channel_id"],
         adapter: :discord,
         text: data["content"],
         timestamp: parse_discord_timestamp(data["timestamp"]),
         metadata: %{
           "guild_id" => data["guild_id"],
           "username" => data["author"]["username"]
         }
       }}
    end
  end

  def handle_incoming(_), do: :ignore

  # Server callbacks

  @impl true
  def init(config) do
    state = %{
      bot_token: config["botToken"] || System.get_env("DISCORD_BOT_TOKEN"),
      application_id: config["applicationId"] || System.get_env("DISCORD_APPLICATION_ID")
    }

    Logger.info("Discord adapter started")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, channel_id, message}, _from, state) do
    result = create_message(channel_id, message.text, state.bot_token)
    {:reply, result, state}
  end

  # Private

  defp create_message(channel_id, content, token) do
    body = %{"content" => content}

    case Req.post(
           Req.new(
             url: "#{@api_base}/channels/#{channel_id}/messages",
             headers: [{"authorization", "Bot #{token}"}]
           ),
           json: body
         ) do
      {:ok, %Req.Response{status: 200}} -> :ok
      {:ok, %Req.Response{status: s, body: b}} -> {:error, {s, b}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_discord_timestamp(nil), do: DateTime.utc_now()

  defp parse_discord_timestamp(ts) when is_binary(ts) do
    case DateTime.from_iso8601(ts) do
      {:ok, dt, _} -> dt
      _ -> DateTime.utc_now()
    end
  end
end
