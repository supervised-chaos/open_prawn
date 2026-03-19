defmodule OpenPrawn.LLM.Message do
  @moduledoc """
  Common message structs for normalized LLM communication across providers.
  """

  @type role :: :system | :user | :assistant | :tool

  @type t :: %__MODULE__{
          role: role(),
          content: String.t() | [content_block()],
          tool_calls: [tool_call()] | nil,
          tool_call_id: String.t() | nil,
          metadata: map()
        }

  @type content_block ::
          %{type: :text, text: String.t()}
          | %{type: :image, data: String.t(), media_type: String.t()}

  @type tool_call :: %{
          id: String.t(),
          name: String.t(),
          arguments: map()
        }

  defstruct [:role, :content, :tool_calls, :tool_call_id, metadata: %{}]
end

defmodule OpenPrawn.LLM.Message.Response do
  @moduledoc """
  Normalized response from any LLM provider.
  """

  @type t :: %__MODULE__{
          message: OpenPrawn.LLM.Message.t(),
          model: String.t(),
          usage: usage(),
          finish_reason: :stop | :tool_use | :length | :error,
          raw: map()
        }

  @type usage :: %{
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer()
        }

  defstruct [:message, :model, :usage, :finish_reason, raw: %{}]
end

defmodule OpenPrawn.LLM.Message.StreamEvent do
  @moduledoc """
  A single event in an LLM streaming response.
  """

  @type event_type :: :content_delta | :tool_call_delta | :done | :error

  @type t :: %__MODULE__{
          type: event_type(),
          delta: String.t() | nil,
          tool_call: map() | nil,
          finish_reason: atom() | nil
        }

  defstruct [:type, :delta, :tool_call, :finish_reason]
end
