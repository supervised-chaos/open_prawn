defmodule OpenPrawn.LLM.PoolSupervisor do
  @moduledoc """
  DynamicSupervisor for LLM provider connections.
  Each active provider gets a GenServer managing connection state,
  rate limits, and API key rotation.
  """

  use DynamicSupervisor

  def start_link(init_arg) do
    DynamicSupervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @impl true
  def init(_init_arg) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end
end
