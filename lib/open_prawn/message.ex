defmodule OpenPrawn.Message do
  @moduledoc """
  Normalized message struct for cross-adapter communication.
  """

  @type t :: %__MODULE__{
          id: String.t() | nil,
          from: String.t() | nil,
          channel: String.t() | nil,
          adapter: atom() | nil,
          text: String.t(),
          attachments: [map()],
          reply_to: String.t() | nil,
          timestamp: DateTime.t() | nil,
          metadata: map()
        }

  defstruct [
    :id,
    :from,
    :channel,
    :adapter,
    :text,
    :reply_to,
    :timestamp,
    attachments: [],
    metadata: %{}
  ]
end
