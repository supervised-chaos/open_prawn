defmodule OpenPrawn.LLM.Router do
  @moduledoc """
  Routes LLM requests to the appropriate provider based on model name or session config.
  """

  alias OpenPrawn.LLM.{Anthropic, OpenAI, Ollama, OpenRouter}

  @provider_map %{
    "anthropic" => Anthropic,
    "openai" => OpenAI,
    "ollama" => Ollama,
    "openrouter" => OpenRouter
  }

  @doc """
  Send a chat request, routing to the correct provider.

  Options:
    - `:provider` - explicit provider name ("anthropic", "openai", "ollama", "openrouter")
    - `:model` - model name; provider is inferred from prefix if not given
    - All other opts are forwarded to the provider
  """
  def chat(messages, tools \\ [], opts \\ []) do
    {provider_mod, opts} = resolve_provider(opts)
    provider_mod.chat(messages, tools, opts)
  end

  @doc "Stream a chat request, routing to the correct provider."
  def stream(messages, tools \\ [], opts \\ []) do
    {provider_mod, opts} = resolve_provider(opts)
    provider_mod.stream(messages, tools, opts)
  end

  @doc "List available models across all or a specific provider."
  def models(provider_name \\ nil) do
    case provider_name do
      nil ->
        Enum.flat_map(@provider_map, fn {name, mod} ->
          Enum.map(mod.models(), &{name, &1})
        end)

      name ->
        case Map.get(@provider_map, name) do
          nil -> []
          mod -> Enum.map(mod.models(), &{name, &1})
        end
    end
  end

  # Private

  defp resolve_provider(opts) do
    {provider_name, opts} = Keyword.pop(opts, :provider)

    # Inject default model from config when none specified
    opts =
      if Keyword.has_key?(opts, :model) do
        opts
      else
        case OpenPrawn.Config.get("llm.defaultModel") do
          nil -> opts
          "" -> opts
          model -> Keyword.put(opts, :model, model)
        end
      end

    model = Keyword.get(opts, :model, "")

    provider_mod =
      cond do
        provider_name && Map.has_key?(@provider_map, provider_name) ->
          Map.get(@provider_map, provider_name)

        String.starts_with?(model, "claude") ->
          Anthropic

        String.starts_with?(model, "gpt") || String.starts_with?(model, "o1") ->
          OpenAI

        String.contains?(model, "/") ->
          OpenRouter

        true ->
          default_provider()
      end

    {provider_mod, opts}
  end

  defp default_provider do
    case OpenPrawn.Config.get("llm.defaultProvider", "anthropic") do
      name -> Map.get(@provider_map, name, Anthropic)
    end
  end
end
