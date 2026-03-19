defmodule OpenPrawnWeb.WebhookController do
  use OpenPrawnWeb, :controller

  require Logger

  @doc "LINE webhook endpoint."
  def line(conn, params) do
    case OpenPrawn.Adapter.Line.handle_incoming(params) do
      {:ok, msg} ->
        spawn(fn -> process_message(:line, msg) end)
        json(conn, %{status: "ok"})

      :ignore ->
        json(conn, %{status: "ignored"})
    end
  end

  @doc "Telegram webhook endpoint."
  def telegram(conn, params) do
    case OpenPrawn.Adapter.Telegram.handle_incoming(params) do
      {:ok, msg} ->
        spawn(fn -> process_message(:telegram, msg) end)
        json(conn, %{status: "ok"})

      :ignore ->
        json(conn, %{status: "ignored"})
    end
  end

  @doc "Slack Events API endpoint."
  def slack(conn, %{"type" => "url_verification", "challenge" => challenge}) do
    json(conn, %{challenge: challenge})
  end

  def slack(conn, params) do
    case OpenPrawn.Adapter.Slack.handle_incoming(params) do
      {:ok, msg} ->
        spawn(fn -> process_message(:slack, msg) end)
        json(conn, %{status: "ok"})

      :ignore ->
        json(conn, %{status: "ignored"})
    end
  end

  @doc "Discord interactions endpoint."
  def discord(conn, %{"type" => 1}) do
    # Discord PING verification
    json(conn, %{type: 1})
  end

  def discord(conn, params) do
    case OpenPrawn.Adapter.Discord.handle_incoming(params) do
      {:ok, msg} ->
        spawn(fn -> process_message(:discord, msg) end)
        json(conn, %{status: "ok"})

      :ignore ->
        json(conn, %{status: "ignored"})
    end
  end

  defp process_message(adapter, msg) do
    user_id = "#{adapter}_#{msg.from}"

    {:ok, _} =
      OpenPrawn.SessionSupervisor.start_session(
        user_id: user_id,
        channel: to_string(adapter)
      )

    case OpenPrawn.Session.send_message(user_id, msg.text) do
      {:ok, response} ->
        reply_msg = %OpenPrawn.Message{text: response.content}

        case adapter do
          :line ->
            reply_token = msg.metadata["reply_token"]
            if reply_token, do: OpenPrawn.Adapter.Line.reply(reply_token, response.content)

          :telegram ->
            OpenPrawn.Adapter.Telegram.send_message(nil, msg.channel, reply_msg)

          :slack ->
            OpenPrawn.Adapter.Slack.send_message(nil, msg.channel, reply_msg)

          :discord ->
            OpenPrawn.Adapter.Discord.send_message(nil, msg.channel, reply_msg)
        end

      {:error, reason} ->
        Logger.error("Failed to process #{adapter} message: #{inspect(reason)}")
    end
  end
end
