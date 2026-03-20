defmodule OpenPrawn.LLM.Ollama do
  @moduledoc """
  Ollama (local) provider implementation.
  Uses OpenAI-compatible API format.
  """

  @behaviour OpenPrawn.LLM.Provider

  alias OpenPrawn.LLM.Message
  alias OpenPrawn.LLM.Message.{Response, StreamEvent}

  @impl true
  def chat(messages, tools, opts \\ []) do
    model = Keyword.get(opts, :model, "llama3")

    body = build_request_body(messages, tools, model, opts) |> Map.put("stream", false)

    case Req.post(req(), json: body) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, parse_response(body)}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  def stream(messages, tools, opts \\ []) do
    model = Keyword.get(opts, :model, "llama3")

    body = build_request_body(messages, tools, model, opts) |> Map.put("stream", true)

    stream =
      Stream.resource(
        fn -> start_stream(body) end,
        &next_stream_event/1,
        fn _state -> :ok end
      )

    {:ok, stream}
  end

  @impl true
  def models do
    case Req.get(Req.new(base_url: base_url(), url: "/api/tags")) do
      {:ok, %Req.Response{status: 200, body: %{"models" => models}}} ->
        Enum.map(models, & &1["name"])

      _ ->
        []
    end
  end

  # Private

  defp req do
    Req.new(
      base_url: base_url(),
      url: "/api/chat",
      connect_options: [timeout: 30_000],
      receive_timeout: 300_000
    )
  end

  defp base_url do
    System.get_env("OLLAMA_HOST") ||
      OpenPrawn.Config.get("providers.ollama.baseUrl", "http://localhost:11434")
  end

  defp build_request_body(messages, tools, model, _opts) do
    body = %{
      "model" => model,
      "messages" => Enum.map(messages, &format_message/1)
    }

    case tools do
      [] -> body
      tools -> Map.put(body, "tools", Enum.map(tools, &format_tool/1))
    end
  end

  defp format_message(%Message{role: role, content: content}) do
    %{"role" => to_string(role), "content" => content}
  end

  defp format_tool(tool) do
    %{
      "type" => "function",
      "function" => %{
        "name" => tool["name"] || tool[:name],
        "description" => tool["description"] || tool[:description],
        "parameters" => tool["input_schema"] || tool[:input_schema] || %{"type" => "object"}
      }
    }
  end

  defp parse_response(body) do
    msg = body["message"] || %{}

    tool_calls =
      case msg["tool_calls"] do
        nil ->
          nil

        tcs ->
          Enum.map(tcs, fn tc ->
            func = tc["function"] || %{}

            %{
              id: "ollama_#{System.unique_integer([:positive])}",
              name: func["name"],
              arguments: func["arguments"] || %{}
            }
          end)
      end

    message = %Message{
      role: :assistant,
      content: msg["content"] || "",
      tool_calls: tool_calls
    }

    %Response{
      message: message,
      model: body["model"],
      usage: %{
        input_tokens: get_in(body, ["prompt_eval_count"]) || 0,
        output_tokens: get_in(body, ["eval_count"]) || 0
      },
      finish_reason: if(tool_calls, do: :tool_use, else: :stop),
      raw: body
    }
  end

  defp start_stream(body) do
    case Req.post(req(), json: body, into: :self) do
      {:ok, resp} -> {:streaming, resp}
      {:error, reason} -> {:error, reason}
    end
  end

  defp next_stream_event({:error, _} = state), do: {:halt, state}

  defp next_stream_event({:streaming, resp} = state) do
    receive do
      {ref, {:data, data}} when ref == resp.body.ref ->
        case Jason.decode(data) do
          {:ok, %{"done" => true}} ->
            {[%StreamEvent{type: :done, finish_reason: :stop}], state}

          {:ok, %{"message" => %{"content" => content}}} ->
            {[%StreamEvent{type: :content_delta, delta: content}], state}

          _ ->
            {[], state}
        end

      {ref, :done} when ref == resp.body.ref ->
        {:halt, state}
    after
      300_000 ->
        {[%StreamEvent{type: :error, delta: "Stream timeout"}], state}
    end
  end
end
