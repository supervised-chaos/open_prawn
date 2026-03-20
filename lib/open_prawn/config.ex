defmodule OpenPrawn.Config do
  @moduledoc """
  Loads and watches `~/.open_prawn/open_prawn.json` for runtime configuration.
  Falls back to Elixir-native config in `config/runtime.exs`.
  """

  use GenServer

  require Logger

  @config_dir Path.expand("~/.open_prawn")
  @config_file Path.join(@config_dir, "open_prawn.json")

  # Client API

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Get a config value by dot-separated key path, e.g. `get(\"llm.defaultProvider\")`"
  def get(key_path, default \\ nil) do
    GenServer.call(__MODULE__, {:get, key_path, default})
  end

  @doc "Get the entire config map."
  def all do
    GenServer.call(__MODULE__, :all)
  end

  @doc "Reload config from disk."
  def reload do
    GenServer.call(__MODULE__, :reload)
  end

  # Server callbacks

  @impl true
  def init(_opts) do
    config = load_config()
    {:ok, %{config: config}}
  end

  @impl true
  def handle_call({:get, key_path, default}, _from, state) do
    keys = String.split(key_path, ".")
    value = get_in(state.config, keys) || default
    {:reply, value, state}
  end

  def handle_call(:all, _from, state) do
    {:reply, state.config, state}
  end

  def handle_call(:reload, _from, _state) do
    config = load_config()
    {:reply, :ok, %{config: config}}
  end

  # Private

  defp load_config do
    case File.read(@config_file) do
      {:ok, content} ->
        case Jason.decode(content) do
          {:ok, config} ->
            Logger.info("Loaded OpenPrawn config from #{@config_file}")
            config

          {:error, reason} ->
            Logger.warning("Failed to parse #{@config_file}: #{inspect(reason)}")
            %{}
        end

      {:error, :enoent} ->
        Logger.debug("No config file at #{@config_file}, using defaults")
        %{}

      {:error, reason} ->
        Logger.warning("Failed to read #{@config_file}: #{inspect(reason)}")
        %{}
    end
  end
end
