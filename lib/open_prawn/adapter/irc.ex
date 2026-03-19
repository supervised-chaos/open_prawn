defmodule OpenPrawn.Adapter.Irc do
  @moduledoc """
  IRC adapter using raw TCP socket.
  Connects to an IRC server, joins channels, and relays messages.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, target, message) do
    GenServer.call(__MODULE__, {:send, target, message})
  end

  @impl true
  def handle_incoming({:privmsg, nick, target, text}) do
    {:ok,
     %OpenPrawn.Message{
       id: "irc_#{System.unique_integer([:positive])}",
       from: nick,
       channel: target,
       adapter: :irc,
       text: text,
       timestamp: DateTime.utc_now(),
       metadata: %{}
     }}
  end

  def handle_incoming(_), do: :ignore

  @impl true
  def init(config) do
    state = %{
      server: config["server"] || "irc.libera.chat",
      port: config["port"] || 6667,
      nick: config["nick"] || "open_prawn",
      channels: config["channels"] || [],
      socket: nil,
      buffer: ""
    }

    send(self(), :connect)

    Logger.info("IRC adapter starting")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, target, message}, _from, state) do
    result = irc_send(state.socket, "PRIVMSG #{target} :#{message.text}")
    {:reply, result, state}
  end

  @impl true
  def handle_info(:connect, state) do
    case :gen_tcp.connect(
           String.to_charlist(state.server),
           state.port,
           [:binary, active: true, packet: :line],
           10_000
         ) do
      {:ok, socket} ->
        irc_send(socket, "NICK #{state.nick}")
        irc_send(socket, "USER #{state.nick} 0 * :OpenPrawn Bot")

        Enum.each(state.channels, fn channel ->
          irc_send(socket, "JOIN #{channel}")
        end)

        Logger.info("IRC connected to #{state.server}:#{state.port}")
        {:noreply, %{state | socket: socket}}

      {:error, reason} ->
        Logger.error("IRC connection failed: #{inspect(reason)}, retrying in 10s")
        Process.send_after(self(), :connect, 10_000)
        {:noreply, state}
    end
  end

  def handle_info({:tcp, _socket, data}, state) do
    line = String.trim(data)

    cond do
      String.starts_with?(line, "PING") ->
        pong = String.replace(line, "PING", "PONG")
        irc_send(state.socket, pong)

      String.contains?(line, "PRIVMSG") ->
        case parse_privmsg(line) do
          {:ok, nick, target, text} ->
            case handle_incoming({:privmsg, nick, target, text}) do
              {:ok, msg} -> spawn(fn -> route_to_session(msg) end)
              :ignore -> :ok
            end

          :error ->
            :ok
        end

      true ->
        :ok
    end

    {:noreply, state}
  end

  def handle_info({:tcp_closed, _}, state) do
    Logger.warning("IRC connection closed, reconnecting in 5s")
    Process.send_after(self(), :connect, 5_000)
    {:noreply, %{state | socket: nil}}
  end

  def handle_info({:tcp_error, _, reason}, state) do
    Logger.error("IRC error: #{inspect(reason)}, reconnecting in 5s")
    Process.send_after(self(), :connect, 5_000)
    {:noreply, %{state | socket: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # Private

  defp irc_send(nil, _msg), do: {:error, :not_connected}

  defp irc_send(socket, msg) do
    :gen_tcp.send(socket, "#{msg}\r\n")
  end

  defp parse_privmsg(line) do
    case Regex.run(~r/^:([^!]+)![^ ]+ PRIVMSG ([^ ]+) :(.+)$/, line) do
      [_, nick, target, text] -> {:ok, nick, target, text}
      _ -> :error
    end
  end

  defp route_to_session(msg) do
    user_id = "irc_#{msg.from}"
    {:ok, _} = OpenPrawn.SessionSupervisor.start_session(user_id: user_id, channel: "irc")

    case OpenPrawn.Session.send_message(user_id, msg.text) do
      {:ok, response} ->
        send_message(nil, msg.channel, %OpenPrawn.Message{text: response.content})

      {:error, reason} ->
        Logger.error("IRC session error: #{inspect(reason)}")
    end
  end
end
