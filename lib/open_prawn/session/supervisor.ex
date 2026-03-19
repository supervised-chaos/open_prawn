defmodule OpenPrawn.SessionSupervisor do
  @moduledoc """
  DynamicSupervisor for per-user agent sessions.
  Each session is a GenServer managing conversation state, tool execution, and skill context.
  """

  use DynamicSupervisor

  def start_link(init_arg) do
    DynamicSupervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @doc "Start a new session for a user. Returns existing session if already running."
  def start_session(opts) do
    child_spec = {OpenPrawn.Session, opts}

    case DynamicSupervisor.start_child(__MODULE__, child_spec) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      error -> error
    end
  end

  @impl true
  def init(_init_arg) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end
end
