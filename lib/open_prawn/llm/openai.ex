defmodule OpenPrawn.LLM.OpenAI do
  @moduledoc """
  OpenAI provider implementation.
  """

  @behaviour OpenPrawn.LLM.Provider

  alias OpenPrawn.LLM.Message
  alias OpenPrawn.LLM.Message.{Response, StreamEvent}

  @base_url "https://api.openai.com/v1"

  @impl true
  def chat(messages, tools, opts \\ []) do
    model = Keyword.get(opts, :model, "gpt-4o")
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
    model = Keyword.get(opts, :model, "gpt-4o")
    api_key = Keyword.get(opts, :api_key) || api_key()

    body =
      build_request_body(messages, tools, model, opts)
      |> Map.put("stream", true)

    stream =
      Stream.resource(
        fn -> start_stream(api_key, body) end,
        &next_stream_event/1,
        &close_stream/1
      )

    {:ok, stream}
  end

  @impl true
  def models do
    ["gpt-4o", "gpt-4o-mini", "gpt-4-turbo", "o1", "o1-mini"]
  end

  # Private

  defp req(api_key) do
    Req.new(
      base_url: @base_url,
      url: "/chat/completions",
      headers: [
        {"authorization", "Bearer #{api_key}"}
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

  defp next_stream_event({:error, _reason} = state) do
    {:halt, state}
  end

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

  defp close_stream(_state), do: :ok

  defp parse_sse_events(data) do
    data
    |> String.split("\n\n", trim: true)
    |> Enum.flat_map(fn chunk ->
      case parse_sse_chunk(chunk) do
        nil -> []
        event -> [event]
      end
    end)
  end

  defp parse_sse_chunk("data: [DONE]"), do: %StreamEvent{type: :done, finish_reason: :stop}

  defp parse_sse_chunk(chunk) do
    case String.trim_leading(chunk, "data: ") do
      "[DONE]" ->
        %StreamEvent{type: :done, finish_reason: :stop}

      json ->
        case Jason.decode(json) do
          {:ok, %{"choices" => [%{"delta" => delta} | _]}} ->
            cond do
              delta["content"] ->
                %StreamEvent{type: :content_delta, delta: delta["content"]}

              delta["tool_calls"] ->
                %StreamEvent{type: :tool_call_delta, tool_call: List.first(delta["tool_calls"])}

              true ->
                nil
            end

          _ ->
            nil
        end
    end
  end

  defp api_key do
    System.get_env("OPENAI_API_KEY") ||
      OpenPrawn.Config.get("providers.openai.apiKey", "")
  end
end
