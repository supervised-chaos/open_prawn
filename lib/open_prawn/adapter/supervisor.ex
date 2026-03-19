defmodule OpenPrawn.AdapterSupervisor do
  @moduledoc """
  Supervisor for chat channel adapters (LINE, Telegram, Slack, Discord, etc.).
  Uses one_for_one strategy — each adapter restarts independently.
  """

  use Supervisor

  def start_link(init_arg) do
    Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @impl true
  def init(_init_arg) do
    # Adapters will be added as children in later phases
    children = []

    Supervisor.init(children, strategy: :one_for_one)
  end
end
