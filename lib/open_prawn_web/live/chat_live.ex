defmodule OpenPrawnWeb.ChatLive do
  use OpenPrawnWeb, :live_view

  alias OpenPrawn.SessionSupervisor

  @impl true
  def mount(_params, _session, socket) do
    user_id = "webchat_#{System.unique_integer([:positive])}"

    if connected?(socket) do
      {:ok, _pid} = SessionSupervisor.start_session(user_id: user_id, channel: "webchat")
    end

    socket =
      socket
      |> assign(:user_id, user_id)
      |> assign(:input_value, "")
      |> assign(:loading, false)
      |> stream(:messages, [])

    {:ok, socket}
  end

  @impl true
  def handle_event("send", %{"message" => message}, socket) when message != "" do
    user_id = socket.assigns.user_id
    msg_id = System.unique_integer([:positive])

    socket =
      socket
      |> stream_insert(:messages, %{id: "user-#{msg_id}", role: :user, content: message})
      |> assign(:input_value, "")
      |> assign(:loading, true)

    send(self(), {:get_response, user_id, message})

    {:noreply, socket}
  end

  def handle_event("send", _params, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info({:get_response, user_id, text}, socket) do
    case OpenPrawn.Session.send_message(user_id, text) do
      {:ok, response} ->
        msg_id = System.unique_integer([:positive])

        socket =
          socket
          |> stream_insert(:messages, %{
            id: "assistant-#{msg_id}",
            role: :assistant,
            content: response.content
          })
          |> assign(:loading, false)

        {:noreply, socket}

      {:error, reason} ->
        msg_id = System.unique_integer([:positive])

        socket =
          socket
          |> stream_insert(:messages, %{
            id: "error-#{msg_id}",
            role: :error,
            content: "Error: #{inspect(reason)}"
          })
          |> assign(:loading, false)

        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div id="chat-container" class="flex flex-col h-[calc(100vh-12rem)]">
        <div class="text-center mb-4">
          <h1 class="text-2xl font-bold">OpenPrawn Chat</h1>
          <p class="text-sm opacity-60">Personal AI Assistant Gateway</p>
        </div>

        <div
          id="messages"
          phx-update="stream"
          class="flex-1 overflow-y-auto space-y-3 p-4 rounded-lg border border-base-300 bg-base-200/50"
        >
          <div class="hidden only:block text-center opacity-50 py-8">
            Send a message to get started
          </div>
          <div
            :for={{id, msg} <- @streams.messages}
            id={id}
            class={[
              "flex",
              if(msg.role == :user, do: "justify-end", else: "justify-start")
            ]}
          >
            <div class={[
              "max-w-[80%] rounded-2xl px-4 py-2 text-sm",
              cond do
                msg.role == :user -> "bg-primary text-primary-content"
                msg.role == :error -> "bg-error text-error-content"
                true -> "bg-base-300 text-base-content"
              end
            ]}>
              <div class="whitespace-pre-wrap">{msg.content}</div>
            </div>
          </div>
        </div>

        <div :if={@loading} class="flex items-center gap-2 px-4 py-2 text-sm opacity-60">
          <span class="loading loading-dots loading-sm"></span> Thinking...
        </div>

        <form id="chat-form" phx-submit="send" class="mt-3 flex gap-2">
          <input
            type="text"
            name="message"
            value={@input_value}
            placeholder="Type a message..."
            autocomplete="off"
            class="flex-1 input input-bordered"
            id="chat-input"
          />
          <button type="submit" class="btn btn-primary" id="send-button">
            <.icon name="hero-paper-airplane" class="size-5" />
          </button>
        </form>
      </div>
    </Layouts.app>
    """
  end
end
