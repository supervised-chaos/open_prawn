defmodule OpenPrawn.SkillRegistry do
  @moduledoc """
  Runtime registry of loaded skills.
  Loads all SKILL.md bundles on boot, applies gating, and provides
  access to active skills and formatted prompt injection.
  """

  use GenServer

  require Logger

  alias OpenPrawn.Skill
  alias OpenPrawn.Skill.{Loader, Gate, Formatter}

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

  @doc "Get the formatted prompt string for all active skills."
  def format_prompt do
    GenServer.call(__MODULE__, :format_prompt)
  end

  @doc "Trigger a reload of all skills."
  def reload do
    GenServer.call(__MODULE__, :reload)
  end

  @impl true
  def init(_opts) do
    skills = load_and_gate()
    Logger.info("SkillRegistry loaded #{map_size(skills)} active skills")
    {:ok, %{skills: skills}}
  end

  @impl true
  def handle_call(:list_active, _from, state) do
    {:reply, Map.values(state.skills), state}
  end

  def handle_call({:get, name}, _from, state) do
    {:reply, Map.get(state.skills, name), state}
  end

  def handle_call(:format_prompt, _from, state) do
    prompt = Formatter.format_for_prompt(Map.values(state.skills))
    {:reply, prompt, state}
  end

  def handle_call(:reload, _from, _state) do
    skills = load_and_gate()
    Logger.info("SkillRegistry reloaded #{map_size(skills)} active skills")
    {:reply, :ok, %{skills: skills}}
  end

  defp load_and_gate do
    Loader.load_all()
    |> Enum.filter(&Gate.allowed?/1)
    |> Map.new(fn %Skill{name: name} = skill -> {name, skill} end)
  end
end
