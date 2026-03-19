defmodule OpenPrawn.Adapter.Telegram do
  @moduledoc """
  Telegram Bot API adapter.
  Supports both webhook and long-polling modes.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @api_base "https://api.telegram.org"

  # Client API

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, chat_id, message) do
    GenServer.call(__MODULE__, {:send, chat_id, message})
  end

  @impl true
  def handle_incoming(%{"message" => msg}) when is_map(msg) do
    text = msg["text"]

    if text do
      {:ok,
       %OpenPrawn.Message{
         id: to_string(msg["message_id"]),
         from: to_string(get_in(msg, ["from", "id"])),
         channel: to_string(msg["chat"]["id"]),
         adapter: :telegram,
         text: text,
         timestamp: DateTime.from_unix!(msg["date"]),
         metadata: %{
           "chat_type" => msg["chat"]["type"],
           "username" => get_in(msg, ["from", "username"])
         }
       }}
    else
      :ignore
    end
  end

  def handle_incoming(_), do: :ignore

  # Server callbacks

  @impl true
  def init(config) do
    token = config["botToken"] || System.get_env("TELEGRAM_BOT_TOKEN")
    mode = config["mode"] || "webhook"

    state = %{
      token: token,
      mode: mode,
      offset: 0
    }

    if mode == "polling" and token do
      send(self(), :poll)
    end

    Logger.info("Telegram adapter started (mode: #{mode})")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, chat_id, message}, _from, state) do
    result = send_text(chat_id, message.text, state.token)
    {:reply, result, state}
  end

  @impl true
  def handle_info(:poll, state) do
    case get_updates(state.token, state.offset) do
      {:ok, updates} ->
        new_offset = process_updates(updates, state.offset)
        Process.send_after(self(), :poll, 1_000)
        {:noreply, %{state | offset: new_offset}}

      {:error, reason} ->
        Logger.error("Telegram polling error: #{inspect(reason)}")
        Process.send_after(self(), :poll, 5_000)
        {:noreply, state}
    end
  end

  # Private

  defp bot_url(token), do: "#{@api_base}/bot#{token}"

  defp send_text(chat_id, text, token) do
    body = %{"chat_id" => chat_id, "text" => text}

    case Req.post(Req.new(url: "#{bot_url(token)}/sendMessage"), json: body) do
      {:ok, %Req.Response{status: 200}} -> :ok
      {:ok, %Req.Response{status: s, body: b}} -> {:error, {s, b}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp get_updates(token, offset) do
    params = [offset: offset, timeout: 30, allowed_updates: Jason.encode!(["message"])]

    case Req.get(Req.new(url: "#{bot_url(token)}/getUpdates"), params: params) do
      {:ok, %Req.Response{status: 200, body: %{"ok" => true, "result" => results}}} ->
        {:ok, results}

      {:ok, %Req.Response{status: s, body: b}} ->
        {:error, {s, b}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp process_updates(updates, current_offset) do
    Enum.reduce(updates, current_offset, fn update, _acc ->
      case handle_incoming(update) do
        {:ok, msg} ->
          # Route to session
          spawn(fn ->
            user_id = "telegram_#{msg.from}"

            {:ok, _} =
              OpenPrawn.SessionSupervisor.start_session(
                user_id: user_id,
                channel: "telegram"
              )

            case OpenPrawn.Session.send_message(user_id, msg.text) do
              {:ok, response} ->
                send_text(msg.channel, response.content, nil)

              {:error, reason} ->
                Logger.error("Session error: #{inspect(reason)}")
            end
          end)

        :ignore ->
          :ok
      end

      update["update_id"] + 1
    end)
  end
end
