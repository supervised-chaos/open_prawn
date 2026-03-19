defmodule OpenPrawn.Adapter.IMessage do
  @moduledoc """
  iMessage adapter for macOS.
  Uses AppleScript for sending and SQLite polling for receiving.
  macOS only.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @poll_interval 5_000
  @chat_db Path.expand("~/Library/Messages/chat.db")

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, recipient, message) do
    GenServer.call(__MODULE__, {:send, recipient, message})
  end

  @impl true
  def handle_incoming(%{"sender" => sender, "text" => text, "date" => date}) do
    {:ok,
     %OpenPrawn.Message{
       id: "imsg_#{System.unique_integer([:positive])}",
       from: sender,
       channel: sender,
       adapter: :imessage,
       text: text,
       timestamp: date,
       metadata: %{}
     }}
  end

  def handle_incoming(_), do: :ignore

  @impl true
  def init(config) do
    state = %{
      enabled: macos?() && File.exists?(@chat_db),
      last_rowid: 0,
      poll_interval: config["pollInterval"] || @poll_interval
    }

    state =
      if state.enabled do
        send(self(), :poll)
        Logger.info("iMessage adapter started (polling chat.db)")
        %{state | last_rowid: get_latest_rowid()}
      else
        Logger.warning("iMessage adapter: not on macOS or chat.db not accessible")
        state
      end

    {:ok, state}
  end

  @impl true
  def handle_call({:send, recipient, message}, _from, state) do
    result = send_applescript(recipient, message.text)
    {:reply, result, state}
  end

  @impl true
  def handle_info(:poll, %{enabled: true} = state) do
    {messages, new_rowid} = poll_new_messages(state.last_rowid)

    Enum.each(messages, fn msg ->
      spawn(fn -> route_to_session(msg) end)
    end)

    Process.send_after(self(), :poll, state.poll_interval)
    {:noreply, %{state | last_rowid: new_rowid}}
  end

  def handle_info(:poll, state), do: {:noreply, state}
  def handle_info(_msg, state), do: {:noreply, state}

  # Private

  defp macos? do
    match?({_, :darwin}, :os.type())
  end

  defp send_applescript(recipient, text) do
    escaped_text = String.replace(text, "\"", "\\\"")

    script = """
    tell application "Messages"
      set targetService to 1st account whose service type = iMessage
      set targetBuddy to participant "#{recipient}" of targetService
      send "#{escaped_text}" to targetBuddy
    end tell
    """

    case System.cmd("osascript", ["-e", script], stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, code} -> {:error, {code, output}}
    end
  end

  defp get_latest_rowid do
    case query_chat_db("SELECT MAX(ROWID) as max_id FROM message") do
      [[rowid]] when is_integer(rowid) -> rowid
      _ -> 0
    end
  end

  defp poll_new_messages(last_rowid) do
    sql = """
    SELECT m.ROWID, m.text, h.id as sender, m.date
    FROM message m
    LEFT JOIN handle h ON m.handle_id = h.ROWID
    WHERE m.ROWID > #{last_rowid}
      AND m.is_from_me = 0
      AND m.text IS NOT NULL
    ORDER BY m.ROWID ASC
    """

    case query_chat_db(sql) do
      rows when is_list(rows) ->
        messages =
          Enum.map(rows, fn [rowid, text, sender, date] ->
            %OpenPrawn.Message{
              id: "imsg_#{rowid}",
              from: sender,
              channel: sender,
              adapter: :imessage,
              text: text,
              timestamp: cocoa_to_datetime(date)
            }
          end)

        max_rowid =
          case rows do
            [] -> last_rowid
            _ -> rows |> List.last() |> List.first()
          end

        {messages, max_rowid}

      _ ->
        {[], last_rowid}
    end
  end

  defp query_chat_db(sql) do
    case System.cmd("sqlite3", ["-json", @chat_db, sql], stderr_to_stdout: true) do
      {output, 0} ->
        case Jason.decode(output) do
          {:ok, rows} -> Enum.map(rows, &Map.values/1)
          _ -> []
        end

      _ ->
        []
    end
  end

  defp cocoa_to_datetime(nil), do: DateTime.utc_now()

  defp cocoa_to_datetime(cocoa_ns) when is_integer(cocoa_ns) do
    # macOS Messages dates are nanoseconds since 2001-01-01
    epoch_offset = 978_307_200
    seconds = div(cocoa_ns, 1_000_000_000) + epoch_offset
    DateTime.from_unix!(seconds)
  end

  defp cocoa_to_datetime(_), do: DateTime.utc_now()

  defp route_to_session(msg) do
    user_id = "imessage_#{msg.from}"
    {:ok, _} = OpenPrawn.SessionSupervisor.start_session(user_id: user_id, channel: "imessage")

    case OpenPrawn.Session.send_message(user_id, msg.text) do
      {:ok, response} ->
        send_message(nil, msg.from, %OpenPrawn.Message{text: response.content})

      {:error, reason} ->
        Logger.error("iMessage session error: #{inspect(reason)}")
    end
  end
end
