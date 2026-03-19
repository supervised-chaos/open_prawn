defmodule OpenPrawn.LLM.Provider do
  @moduledoc """
  Behaviour for LLM provider backends.
  All providers must implement chat, stream, and models callbacks.
  """

  @type message :: OpenPrawn.LLM.Message.t()
  @type tool :: map()
  @type response :: OpenPrawn.LLM.Message.Response.t()

  @callback chat(messages :: [message()], tools :: [tool()], opts :: keyword()) ::
              {:ok, response()} | {:error, term()}

  @callback stream(messages :: [message()], tools :: [tool()], opts :: keyword()) ::
              {:ok, Enumerable.t()} | {:error, term()}

  @callback models() :: [String.t()]
end
