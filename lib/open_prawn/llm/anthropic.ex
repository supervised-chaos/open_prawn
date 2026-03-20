defmodule OpenPrawn.LLM.Anthropic do
  @moduledoc """
  Anthropic Claude provider implementation.
  """

  @behaviour OpenPrawn.LLM.Provider

  alias OpenPrawn.LLM.Message
  alias OpenPrawn.LLM.Message.{Response, StreamEvent}

  @base_url "https://api.anthropic.com/v1"
  @api_version "2023-06-01"

  @impl true
  def chat(messages, tools, opts \\ []) do
    model = Keyword.get(opts, :model, "claude-sonnet-4-20250514")
    api_key = Keyword.get(opts, :api_key) || api_key()

    body =
      build_request_body(messages, tools, model, opts)
      |> Map.put("stream", false)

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
    model = Keyword.get(opts, :model, "claude-sonnet-4-20250514")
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
    [
      "claude-opus-4-20250514",
      "claude-sonnet-4-20250514",
      "claude-haiku-4-20250514"
    ]
  end

  # Private

  defp req(api_key) do
    Req.new(
      base_url: @base_url,
      url: "/messages",
      headers: [
        {"x-api-key", api_key},
        {"anthropic-version", @api_version}
      ],
      receive_timeout: 300_000
    )
  end

  defp build_request_body(messages, tools, model, opts) do
    {system_msgs, conversation} = Enum.split_with(messages, &(&1.role == :system))

    body = %{
      "model" => model,
      "max_tokens" => Keyword.get(opts, :max_tokens, 4096),
      "messages" => Enum.map(conversation, &format_message/1)
    }

    body =
      case system_msgs do
        [] -> body
        msgs -> Map.put(body, "system", Enum.map_join(msgs, "\n\n", & &1.content))
      end

    case tools do
      [] -> body
      tools -> Map.put(body, "tools", Enum.map(tools, &format_tool/1))
    end
  end

  defp format_message(%Message{role: role, content: content, tool_call_id: nil}) do
    %{"role" => to_string(role), "content" => content}
  end

  defp format_message(%Message{role: :tool, content: content, tool_call_id: id}) do
    %{
      "role" => "user",
      "content" => [%{"type" => "tool_result", "tool_use_id" => id, "content" => content}]
    }
  end

  defp format_tool(tool) do
    %{
      "name" => tool["name"] || tool[:name],
      "description" => tool["description"] || tool[:description],
      "input_schema" => tool["input_schema"] || tool[:input_schema] || %{"type" => "object"}
    }
  end

  defp parse_response(body) do
    content = body["content"] || []
    text_parts = for %{"type" => "text", "text" => t} <- content, do: t
    tool_calls = for %{"type" => "tool_use"} = tc <- content, do: parse_tool_call(tc)

    message = %Message{
      role: :assistant,
      content: Enum.join(text_parts, ""),
      tool_calls: if(tool_calls == [], do: nil, else: tool_calls)
    }

    finish_reason =
      case body["stop_reason"] do
        "end_turn" -> :stop
        "tool_use" -> :tool_use
        "max_tokens" -> :length
        _ -> :stop
      end

    %Response{
      message: message,
      model: body["model"],
      usage: %{
        input_tokens: get_in(body, ["usage", "input_tokens"]) || 0,
        output_tokens: get_in(body, ["usage", "output_tokens"]) || 0
      },
      finish_reason: finish_reason,
      raw: body
    }
  end

  defp parse_tool_call(%{"id" => id, "name" => name, "input" => input}) do
    %{id: id, name: name, arguments: input}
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

  defp parse_sse_chunk(chunk) do
    lines = String.split(chunk, "\n", trim: true)
    data_line = Enum.find(lines, &String.starts_with?(&1, "data: "))

    case data_line do
      nil ->
        nil

      "data: " <> json ->
        case Jason.decode(json) do
          {:ok,
           %{
             "type" => "content_block_delta",
             "delta" => %{"type" => "text_delta", "text" => text}
           }} ->
            %StreamEvent{type: :content_delta, delta: text}

          {:ok, %{"type" => "message_stop"}} ->
            %StreamEvent{type: :done, finish_reason: :stop}

          {:ok,
           %{"type" => "content_block_delta", "delta" => %{"type" => "input_json_delta"} = delta}} ->
            %StreamEvent{type: :tool_call_delta, delta: delta["partial_json"]}

          _ ->
            nil
        end
    end
  end

  defp api_key do
    System.get_env("ANTHROPIC_API_KEY") ||
      OpenPrawn.Config.get("providers.anthropic.apiKey", "")
  end
end
