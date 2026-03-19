defmodule OpenPrawn.Skill do
  @moduledoc """
  Struct representing a loaded SKILL.md bundle.
  """

  defstruct [
    :name,
    :description,
    :metadata,
    :instructions,
    :user_invocable,
    :disable_model_invocation,
    :command_dispatch,
    :command_tool,
    :command_arg_mode,
    :source_path
  ]

  @type t :: %__MODULE__{
          name: String.t(),
          description: String.t() | nil,
          metadata: map(),
          instructions: String.t(),
          user_invocable: boolean(),
          disable_model_invocation: boolean(),
          command_dispatch: String.t() | nil,
          command_tool: String.t() | nil,
          command_arg_mode: String.t() | nil,
          source_path: String.t()
        }
end
