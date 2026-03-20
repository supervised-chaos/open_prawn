defmodule OpenPrawn.Security.Pairing do
  @moduledoc """
  Pairing flow for unknown senders.
  Generates a pairing code, stores it, and validates code exchange
  to establish trust with new DM senders.
  """

  use GenServer

  require Logger

  @code_ttl_ms :timer.minutes(5)

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Generate a pairing code for a given adapter + sender."
  def generate_code(adapter, sender_id) do
    GenServer.call(__MODULE__, {:generate, adapter, sender_id})
  end

  @doc "Validate a pairing code. Returns :ok if valid, :error otherwise."
  def validate_code(adapter, sender_id, code) do
    GenServer.call(__MODULE__, {:validate, adapter, sender_id, code})
  end

  @doc "Check if a sender is paired (trusted)."
  def paired?(adapter, sender_id) do
    GenServer.call(__MODULE__, {:paired?, adapter, sender_id})
  end

  @doc "List all paired senders."
  def list_paired do
    GenServer.call(__MODULE__, :list_paired)
  end

  @doc "Revoke pairing for a sender."
  def revoke(adapter, sender_id) do
    GenServer.call(__MODULE__, {:revoke, adapter, sender_id})
  end

  # Server

  @impl true
  def init(_opts) do
    state = %{
      pending_codes: %{},
      paired: load_paired()
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:generate, adapter, sender_id}, _from, state) do
    code = generate_random_code()
    key = {adapter, sender_id}
    expires_at = System.monotonic_time(:millisecond) + @code_ttl_ms

    pending = Map.put(state.pending_codes, key, {code, expires_at})
    Logger.info("Pairing code generated for #{adapter}:#{sender_id}")

    {:reply, {:ok, code}, %{state | pending_codes: pending}}
  end

  def handle_call({:validate, adapter, sender_id, code}, _from, state) do
    key = {adapter, sender_id}
    now = System.monotonic_time(:millisecond)

    case Map.get(state.pending_codes, key) do
      {^code, expires_at} when now < expires_at ->
        paired = MapSet.put(state.paired, key)
        pending = Map.delete(state.pending_codes, key)
        save_paired(paired)
        Logger.info("Pairing successful for #{adapter}:#{sender_id}")
        {:reply, :ok, %{state | pending_codes: pending, paired: paired}}

      {^code, _expired} ->
        pending = Map.delete(state.pending_codes, key)
        {:reply, {:error, :expired}, %{state | pending_codes: pending}}

      _ ->
        {:reply, {:error, :invalid_code}, state}
    end
  end

  def handle_call({:paired?, adapter, sender_id}, _from, state) do
    {:reply, MapSet.member?(state.paired, {adapter, sender_id}), state}
  end

  def handle_call(:list_paired, _from, state) do
    {:reply, MapSet.to_list(state.paired), state}
  end

  def handle_call({:revoke, adapter, sender_id}, _from, state) do
    paired = MapSet.delete(state.paired, {adapter, sender_id})
    save_paired(paired)
    {:reply, :ok, %{state | paired: paired}}
  end

  # Private

  defp generate_random_code do
    :crypto.strong_rand_bytes(3)
    |> Base.encode16()
    |> String.slice(0, 6)
  end

  @paired_file Path.expand("~/.open_prawn/paired.json")

  defp load_paired do
    case File.read(@paired_file) do
      {:ok, content} ->
        case Jason.decode(content) do
          {:ok, list} ->
            list
            |> Enum.map(fn %{"adapter" => a, "sender_id" => s} -> {a, s} end)
            |> MapSet.new()

          _ ->
            MapSet.new()
        end

      _ ->
        MapSet.new()
    end
  end

  defp save_paired(paired) do
    dir = Path.dirname(@paired_file)
    File.mkdir_p!(dir)

    data =
      paired
      |> MapSet.to_list()
      |> Enum.map(fn {a, s} -> %{adapter: a, sender_id: s} end)
      |> Jason.encode!(pretty: true)

    File.write!(@paired_file, data)
  end
end
