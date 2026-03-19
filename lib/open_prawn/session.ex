defmodule OpenPrawn.Session do
  @moduledoc """
  Per-user agent session GenServer.
  Manages conversation state, builds system prompts with skill context,
  dispatches LLM requests and tool calls, and streams responses back
  to the originating adapter.
  """

  use GenServer

  require Logger

  alias OpenPrawn.LLM.{Message, Router}

  defstruct [
    :user_id,
    :channel,
    :model,
    :provider,
    :thinking_level,
    :verbosity,
    :reply_fn,
    messages: [],
    permissions: %{},
    skills: []
  ]

  # Client API

  def start_link(opts) do
    user_id = Keyword.fetch!(opts, :user_id)
    name = via(user_id)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def send_message(user_id, text) do
    GenServer.call(via(user_id), {:message, text}, :infinity)
  end

  def stream_message(user_id, text) do
    GenServer.cast(via(user_id), {:stream_message, text})
  end

  def get_history(user_id) do
    GenServer.call(via(user_id), :get_history)
  end

  def clear_history(user_id) do
    GenServer.cast(via(user_id), :clear_history)
  end

  defp via(user_id) do
    {:via, Registry, {OpenPrawn.Registry, {:session, user_id}}}
  end

  # Server callbacks

  @impl true
  def init(opts) do
    user_id = Keyword.fetch!(opts, :user_id)
    active_skills = OpenPrawn.SkillRegistry.list_active()

    state = %__MODULE__{
      user_id: user_id,
      channel: Keyword.get(opts, :channel),
      model: Keyword.get(opts, :model),
      provider: Keyword.get(opts, :provider),
      reply_fn: Keyword.get(opts, :reply_fn),
      skills: active_skills
    }

    Logger.info("Session started for user #{user_id}")
    {:ok, state}
  end

  @impl true
  def handle_call({:message, text}, _from, state) do
    user_msg = %Message{role: :user, content: text}
    messages = state.messages ++ [user_msg]

    llm_messages = build_llm_messages(messages, state)
    opts = llm_opts(state)

    case Router.chat(llm_messages, [], opts) do
      {:ok, response} ->
        assistant_msg = response.message
        messages = messages ++ [assistant_msg]

        {messages, assistant_msg} = maybe_handle_tool_calls(messages, assistant_msg, state)

        {:reply, {:ok, assistant_msg}, %{state | messages: messages}}

      {:error, reason} ->
        {:reply, {:error, reason}, %{state | messages: messages}}
    end
  end

  def handle_call(:get_history, _from, state) do
    {:reply, state.messages, state}
  end

  @impl true
  def handle_cast({:stream_message, text}, state) do
    user_msg = %Message{role: :user, content: text}
    messages = state.messages ++ [user_msg]

    llm_messages = build_llm_messages(messages, state)
    opts = llm_opts(state)

    case Router.stream(llm_messages, [], opts) do
      {:ok, stream} ->
        full_content =
          stream
          |> Enum.reduce("", fn event, acc ->
            case event.type do
              :content_delta ->
                if state.reply_fn, do: state.reply_fn.({:delta, event.delta})
                acc <> (event.delta || "")

              :done ->
                if state.reply_fn, do: state.reply_fn.(:done)
                acc

              _ ->
                acc
            end
          end)

        assistant_msg = %Message{role: :assistant, content: full_content}
        messages = messages ++ [assistant_msg]
        {:noreply, %{state | messages: messages}}

      {:error, reason} ->
        Logger.error("Stream failed: #{inspect(reason)}")
        {:noreply, %{state | messages: messages}}
    end
  end

  def handle_cast(:clear_history, state) do
    {:noreply, %{state | messages: []}}
  end

  # Private

  defp build_llm_messages(messages, state) do
    system_prompt = build_system_prompt(state)
    system_msg = %Message{role: :system, content: system_prompt}
    [system_msg | messages]
  end

  defp build_system_prompt(state) do
    base = "You are OpenPrawn, a personal AI assistant."

    skill_prompt =
      case state.skills do
        [] -> ""
        skills -> "\n\n" <> OpenPrawn.Skill.Formatter.format_for_prompt(skills)
      end

    base <> skill_prompt
  end

  defp llm_opts(state) do
    opts = []
    opts = if state.model, do: [{:model, state.model} | opts], else: opts
    opts = if state.provider, do: [{:provider, state.provider} | opts], else: opts
    opts
  end

  defp maybe_handle_tool_calls(messages, %Message{tool_calls: nil} = msg, _state) do
    {messages, msg}
  end

  defp maybe_handle_tool_calls(messages, %Message{tool_calls: tool_calls} = _msg, state)
       when is_list(tool_calls) do
    # Execute each tool call and collect results
    tool_results =
      Enum.map(tool_calls, fn tc ->
        result = OpenPrawn.ToolRouter.execute(tc.name, tc.arguments)

        %Message{
          role: :tool,
          content: format_tool_result(result),
          tool_call_id: tc.id
        }
      end)

    messages = messages ++ tool_results

    # Send tool results back to LLM for final response
    llm_messages = build_llm_messages(messages, state)
    opts = llm_opts(state)

    case Router.chat(llm_messages, [], opts) do
      {:ok, response} ->
        messages = messages ++ [response.message]
        {messages, response.message}

      {:error, _} ->
        error_msg = %Message{
          role: :assistant,
          content: "I encountered an error processing the tool results."
        }

        messages = messages ++ [error_msg]
        {messages, error_msg}
    end
  end

  defp format_tool_result({:ok, result}) when is_binary(result), do: result
  defp format_tool_result({:ok, result}), do: Jason.encode!(result)
  defp format_tool_result({:error, reason}), do: "Error: #{inspect(reason)}"
  defp format_tool_result(other), do: inspect(other)
end
