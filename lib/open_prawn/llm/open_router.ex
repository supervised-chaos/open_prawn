defmodule OpenPrawn.LLM.OpenRouter do
  @moduledoc """
  OpenRouter provider implementation.
  Proxies to various models via OpenAI-compatible API.
  """

  @behaviour OpenPrawn.LLM.Provider

  alias OpenPrawn.LLM.Message
  alias OpenPrawn.LLM.Message.{Response, StreamEvent}

  @base_url "https://openrouter.ai/api/v1"

  @impl true
  def chat(messages, tools, opts \\ []) do
    model = Keyword.get(opts, :model, "anthropic/claude-sonnet-4-20250514")
    api_key = Keyword.get(opts, :api_key) || api_key()

    body = build_request_body(messages, tools, model, opts)

    case Req.post(req(api_key), json: body) do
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
    model = Keyword.get(opts, :model, "anthropic/claude-sonnet-4-20250514")
    api_key = Keyword.get(opts, :api_key) || api_key()

    body =
      build_request_body(messages, tools, model, opts)
      |> Map.put("stream", true)

    stream =
      Stream.resource(
        fn -> start_stream(api_key, body) end,
        &next_stream_event/1,
        fn _state -> :ok end
      )

    {:ok, stream}
  end

  @impl true
  def models do
    [
      "anthropic/claude-sonnet-4-20250514",
      "openai/gpt-4o",
      "google/gemini-pro",
      "meta-llama/llama-3-70b"
    ]
  end

  # Private — follows OpenAI format, reuses similar patterns

  defp req(api_key) do
    Req.new(
      base_url: @base_url,
      url: "/chat/completions",
      headers: [
        {"authorization", "Bearer #{api_key}"},
        {"x-title", "OpenPrawn"}
      ],
      receive_timeout: 300_000
    )
  end

  defp build_request_body(messages, tools, model, opts) do
    body = %{
      "model" => model,
      "messages" => Enum.map(messages, &format_message/1)
    }

    body =
      case Keyword.get(opts, :max_tokens) do
        nil -> body
        max -> Map.put(body, "max_tokens", max)
      end

    case tools do
      [] -> body
      tools -> Map.put(body, "tools", Enum.map(tools, &format_tool/1))
    end
  end

  defp format_message(%Message{role: role, content: content, tool_calls: nil, tool_call_id: nil}) do
    %{"role" => to_string(role), "content" => content}
  end

  defp format_message(%Message{role: :assistant, content: content, tool_calls: tool_calls})
       when is_list(tool_calls) do
    %{
      "role" => "assistant",
      "content" => content || "",
      "tool_calls" =>
        Enum.map(tool_calls, fn tc ->
          %{
            "id" => tc.id,
            "type" => "function",
            "function" => %{"name" => tc.name, "arguments" => Jason.encode!(tc.arguments)}
          }
        end)
    }
  end

  defp format_message(%Message{role: :tool, content: content, tool_call_id: id}) do
    %{"role" => "tool", "content" => content, "tool_call_id" => id}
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
    choice = List.first(body["choices"] || []) || %{}
    msg = choice["message"] || %{}

    tool_calls =
      case msg["tool_calls"] do
        nil ->
          nil

        tcs ->
          Enum.map(tcs, fn tc ->
            %{
              id: tc["id"],
              name: get_in(tc, ["function", "name"]),
              arguments: Jason.decode!(get_in(tc, ["function", "arguments"]) || "{}")
            }
          end)
      end

    message = %Message{
      role: :assistant,
      content: msg["content"] || "",
      tool_calls: tool_calls
    }

    finish_reason =
      case choice["finish_reason"] do
        "stop" -> :stop
        "tool_calls" -> :tool_use
        "length" -> :length
        _ -> :stop
      end

    %Response{
      message: message,
      model: body["model"],
      usage: %{
        input_tokens: get_in(body, ["usage", "prompt_tokens"]) || 0,
        output_tokens: get_in(body, ["usage", "completion_tokens"]) || 0
      },
      finish_reason: finish_reason,
      raw: body
    }
  end

  defp start_stream(api_key, body) do
    case Req.post(req(api_key), json: body, into: :self) do
      {:ok, resp} -> {:streaming, resp}
      {:error, reason} -> {:error, reason}
    end
  end

  defp next_stream_event({:error, _} = state), do: {:halt, state}

  defp next_stream_event({:streaming, resp} = state) do
    receive do
      {ref, {:data, data}} when ref == resp.body.ref ->
        events = parse_sse_events(data)
        {events, state}

      {ref, :done} when ref == resp.body.ref ->
        {:halt, state}
    after
      30_000 ->
        {[%StreamEvent{type: :error, delta: "Stream timeout"}], state}
    end
  end

  defp parse_sse_events(data) do
    data
    |> String.split("\n\n", trim: true)
    |> Enum.flat_map(fn chunk ->
      chunk = String.trim_leading(chunk, "data: ")

      case chunk do
        "[DONE]" ->
          [%StreamEvent{type: :done, finish_reason: :stop}]

        json ->
          case Jason.decode(json) do
            {:ok, %{"choices" => [%{"delta" => delta} | _]}} ->
              cond do
                delta["content"] ->
                  [%StreamEvent{type: :content_delta, delta: delta["content"]}]

                delta["tool_calls"] ->
                  [
                    %StreamEvent{
                      type: :tool_call_delta,
                      tool_call: List.first(delta["tool_calls"])
                    }
                  ]

                true ->
                  []
              end

            _ ->
              []
          end
      end
    end)
  end

  defp api_key do
    System.get_env("OPENROUTER_API_KEY") ||
      OpenPrawn.Config.get("providers.openrouter.apiKey", "")
  end
end
