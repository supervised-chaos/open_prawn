defmodule OpenPrawn.SkillRegistry do
  @moduledoc """
  Runtime registry of loaded skills.
  Loads all SKILL.md bundles on boot, applies gating, and watches
  skill directories for hot reload.
  """

  use GenServer

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "List all active (gated-in) skills."
  def list_active do
    GenServer.call(__MODULE__, :list_active)
  end

  @doc "Get a skill by name."
  def get(name) do
    GenServer.call(__MODULE__, {:get, name})
  end

  @impl true
  def init(_opts) do
    {:ok, %{skills: %{}}}
  end

  @impl true
  def handle_call(:list_active, _from, state) do
    {:reply, Map.values(state.skills), state}
  end

  def handle_call({:get, name}, _from, state) do
    {:reply, Map.get(state.skills, name), state}
  end
end
