defmodule OpenPrawn.NodeSupervisor do
  @moduledoc """
  DynamicSupervisor for device node connections (macOS, iOS, Android).
  Devices connect via Phoenix Channel and each gets a GenServer process.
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
