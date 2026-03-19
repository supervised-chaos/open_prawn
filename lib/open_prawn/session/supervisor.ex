defmodule OpenPrawn.SessionSupervisor do
  @moduledoc """
  DynamicSupervisor for per-user agent sessions.
  Each session is a GenServer managing conversation state, tool execution, and skill context.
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
