defmodule OpenPrawn.Adapter.Matrix do
  @moduledoc """
  Matrix adapter using the Client-Server API (HTTP).
  Supports syncing and sending messages via the well-documented spec.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, room_id, message) do
    GenServer.call(__MODULE__, {:send, room_id, message})
  end

  @impl true
  def handle_incoming(%{
        "type" => "m.room.message",
        "content" => content,
        "sender" => sender,
        "room_id" => room_id,
        "event_id" => event_id
      }) do
    {:ok,
     %OpenPrawn.Message{
       id: event_id,
       from: sender,
       channel: room_id,
       adapter: :matrix,
       text: content["body"] || "",
       timestamp: DateTime.utc_now(),
       metadata: %{"msgtype" => content["msgtype"]}
     }}
  end

  def handle_incoming(_), do: :ignore

  @impl true
  def init(config) do
    state = %{
      homeserver: config["homeserver"] || System.get_env("MATRIX_HOMESERVER"),
      access_token: config["accessToken"] || System.get_env("MATRIX_ACCESS_TOKEN"),
      user_id: config["userId"] || System.get_env("MATRIX_USER_ID"),
      since: nil
    }

    if state.homeserver && state.access_token do
      send(self(), :sync)
    end

    Logger.info("Matrix adapter started")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, room_id, message}, _from, state) do
    txn_id = "m#{System.unique_integer([:positive])}"

    result =
      Req.put(
        Req.new(
          url:
            "#{state.homeserver}/_matrix/client/v3/rooms/#{URI.encode(room_id)}/send/m.room.message/#{txn_id}",
          headers: [{"authorization", "Bearer #{state.access_token}"}]
        ),
        json: %{"msgtype" => "m.text", "body" => message.text}
      )

    case result do
      {:ok, %Req.Response{status: 200}} -> {:reply, :ok, state}
      {:ok, %Req.Response{status: s, body: b}} -> {:reply, {:error, {s, b}}, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_info(:sync, state) do
    params =
      [timeout: 30_000, filter: Jason.encode!(%{room: %{timeline: %{limit: 10}}})]
      |> maybe_add_since(state.since)

    case Req.get(
           Req.new(
             url: "#{state.homeserver}/_matrix/client/v3/sync",
             headers: [{"authorization", "Bearer #{state.access_token}"}]
           ),
           params: params
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        process_sync_response(body, state)
        send(self(), :sync)
        {:noreply, %{state | since: body["next_batch"]}}

      {:ok, %Req.Response{status: s}} ->
        Logger.error("Matrix sync error: #{s}")
        Process.send_after(self(), :sync, 5_000)
        {:noreply, state}

      {:error, reason} ->
        Logger.error("Matrix sync error: #{inspect(reason)}")
        Process.send_after(self(), :sync, 5_000)
        {:noreply, state}
    end
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # Private

  defp maybe_add_since(params, nil), do: params
  defp maybe_add_since(params, since), do: [{:since, since} | params]

  defp process_sync_response(body, state) do
    rooms = get_in(body, ["rooms", "join"]) || %{}

    Enum.each(rooms, fn {room_id, room_data} ->
      events = get_in(room_data, ["timeline", "events"]) || []

      Enum.each(events, fn event ->
        event = Map.put(event, "room_id", room_id)

        # Skip own messages
        if event["sender"] != state.user_id do
          case handle_incoming(event) do
            {:ok, msg} -> spawn(fn -> route_to_session(msg) end)
            :ignore -> :ok
          end
        end
      end)
    end)
  end

  defp route_to_session(msg) do
    user_id = "matrix_#{msg.from}"
    {:ok, _} = OpenPrawn.SessionSupervisor.start_session(user_id: user_id, channel: "matrix")

    case OpenPrawn.Session.send_message(user_id, msg.text) do
      {:ok, response} ->
        send_message(nil, msg.channel, %OpenPrawn.Message{text: response.content})

      {:error, reason} ->
        Logger.error("Matrix session error: #{inspect(reason)}")
    end
  end
end
