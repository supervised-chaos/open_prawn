defmodule OpenPrawn.ClawHub do
  @moduledoc """
  Client for the ClawHub skill marketplace.
  Downloads, installs, and updates SKILL.md bundles.
  """

  require Logger

  @base_url "https://clawhub.ai/api"
  @managed_dir Path.expand("~/.open_prawn/skills")

  @doc "Search for skills by query (vector search)."
  def search(query) do
    case Req.get(req(), url: "/skills/search", params: [q: query]) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, body["results"] || []}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Install a skill by slug."
  def install(slug) do
    with {:ok, bundle} <- fetch_bundle(slug),
         :ok <- extract_bundle(slug, bundle) do
      Logger.info("Installed skill: #{slug}")
      {:ok, skill_path(slug)}
    end
  end

  @doc "Update a skill to its latest version."
  def update(slug) do
    install(slug)
  end

  @doc "Update all managed skills."
  def update_all do
    list_installed()
    |> Enum.map(fn slug ->
      case update(slug) do
        {:ok, _} -> {:ok, slug}
        error -> {slug, error}
      end
    end)
  end

  @doc "List installed skill slugs."
  def list_installed do
    case File.ls(@managed_dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(fn entry ->
          File.dir?(Path.join(@managed_dir, entry)) and
            File.exists?(Path.join([@managed_dir, entry, "SKILL.md"]))
        end)

      {:error, _} ->
        []
    end
  end

  # Private

  defp req do
    Req.new(base_url: @base_url)
  end

  defp fetch_bundle(slug) do
    case Req.get(req(), url: "/skills/#{slug}/download") do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp extract_bundle(slug, bundle) when is_binary(bundle) do
    dest = skill_path(slug)
    File.mkdir_p!(dest)

    case :erl_tar.extract({:binary, bundle}, [:compressed, {:cwd, String.to_charlist(dest)}]) do
      :ok -> :ok
      {:error, reason} -> {:error, {:extract_failed, reason}}
    end
  end

  defp extract_bundle(slug, %{"files" => files}) when is_map(files) do
    dest = skill_path(slug)
    File.mkdir_p!(dest)

    Enum.each(files, fn {filename, content} ->
      File.write!(Path.join(dest, filename), content)
    end)

    :ok
  end

  defp extract_bundle(_slug, _bundle), do: {:error, :unknown_bundle_format}

  defp skill_path(slug) do
    Path.join(@managed_dir, slug)
  end
end
