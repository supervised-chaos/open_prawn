defmodule OpenPrawn.Adapter.Signal do
  @moduledoc """
  Signal adapter using signal-cli JSON-RPC via Port.
  Requires signal-cli to be installed and registered.
  """

  use GenServer

  @behaviour OpenPrawn.Adapter

  require Logger

  @impl true
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @impl true
  def send_message(_adapter, recipient, message) do
    GenServer.call(__MODULE__, {:send, recipient, message})
  end

  @impl true
  def handle_incoming(%{
        "envelope" => %{"dataMessage" => %{"message" => text} = _data} = envelope
      }) do
    {:ok,
     %OpenPrawn.Message{
       id: "signal_#{System.unique_integer([:positive])}",
       from: envelope["source"],
       channel: envelope["source"],
       adapter: :signal,
       text: text,
       timestamp: parse_timestamp(envelope["timestamp"]),
       metadata: %{"source_device" => envelope["sourceDevice"]}
     }}
  end

  def handle_incoming(_), do: :ignore

  @impl true
  def init(config) do
    account = config["account"] || System.get_env("SIGNAL_ACCOUNT")
    signal_cli = System.find_executable("signal-cli")

    state = %{
      account: account,
      signal_cli: signal_cli,
      port: nil
    }

    state =
      if signal_cli && account do
        start_jsonrpc(state)
      else
        Logger.warning("Signal adapter: signal-cli not found or no account configured")
        state
      end

    Logger.info("Signal adapter started")
    {:ok, state}
  end

  @impl true
  def handle_call({:send, recipient, message}, _from, state) do
    result = send_via_cli(recipient, message.text, state)
    {:reply, result, state}
  end

  @impl true
  def handle_info({port, {:data, data}}, %{port: port} = state) do
    case Jason.decode(data) do
      {:ok, payload} ->
        case handle_incoming(payload) do
          {:ok, msg} ->
            spawn(fn -> route_to_session(:signal, msg) end)

          :ignore ->
            :ok
        end

      {:error, _} ->
        Logger.debug("Signal: unparseable data from port")
    end

    {:noreply, state}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    Logger.warning("Signal CLI exited with status #{status}, restarting in 5s")
    Process.send_after(self(), :restart_port, 5_000)
    {:noreply, %{state | port: nil}}
  end

  def handle_info(:restart_port, state) do
    {:noreply, start_jsonrpc(state)}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # Private

  defp start_jsonrpc(%{signal_cli: cli, account: account} = state) when not is_nil(cli) do
    port =
      Port.open(
        {:spawn_executable, cli},
        [
          :binary,
          :exit_status,
          {:args, ["--account", account, "jsonRpc"]},
          {:line, 16_384}
        ]
      )

    %{state | port: port}
  end

  defp start_jsonrpc(state), do: state

  defp send_via_cli(recipient, text, %{signal_cli: cli, account: account})
       when not is_nil(cli) do
    case System.cmd(cli, [
           "--account",
           account,
           "send",
           "--message",
           text,
           recipient
         ]) do
      {_output, 0} -> :ok
      {output, code} -> {:error, {code, output}}
    end
  end

  defp send_via_cli(_, _, _), do: {:error, :signal_cli_not_available}

  defp route_to_session(adapter, msg) do
    user_id = "#{adapter}_#{msg.from}"
    {:ok, _} = OpenPrawn.SessionSupervisor.start_session(user_id: user_id, channel: "signal")

    case OpenPrawn.Session.send_message(user_id, msg.text) do
      {:ok, response} ->
        send_message(nil, msg.channel, %OpenPrawn.Message{text: response.content})

      {:error, reason} ->
        Logger.error("Signal session error: #{inspect(reason)}")
    end
  end

  defp parse_timestamp(nil), do: DateTime.utc_now()

  defp parse_timestamp(ts) when is_integer(ts) do
    DateTime.from_unix!(ts, :millisecond)
  end

  defp parse_timestamp(_), do: DateTime.utc_now()
end
