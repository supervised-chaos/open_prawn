defmodule OpenPrawn.Adapter do
  @moduledoc """
  Behaviour for chat channel adapters.
  All adapters normalize incoming messages to `OpenPrawn.Message` and
  implement outbound message sending.
  """

  @callback start_link(config :: map()) :: GenServer.on_start()

  @callback send_message(
              adapter :: pid(),
              channel_id :: String.t(),
              message :: OpenPrawn.Message.t()
            ) ::
              :ok | {:error, term()}

  @callback handle_incoming(raw :: term()) :: {:ok, OpenPrawn.Message.t()} | :ignore
end
