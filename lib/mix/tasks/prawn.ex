defmodule Mix.Tasks.Prawn do
  @moduledoc """
  OpenPrawn CLI entry point.

  ## Usage

      mix prawn start          # Start the gateway server
      mix prawn stop           # Stop the gateway server
      mix prawn status         # Show gateway status

      mix prawn skill list     # List installed skills
      mix prawn skill install <slug>   # Install a skill from ClawHub
      mix prawn skill update --all     # Update all managed skills
      mix prawn skill search <query>   # Search ClawHub for skills

      mix prawn msg <channel> <text>   # Send a message to a channel
      mix prawn config                 # Show current config
      mix prawn init                   # Create ~/.open_prawn/open_prawn.json
  """

  use Mix.Task

  @shortdoc "OpenPrawn CLI — gateway and skill management"

  @impl true
  def run(args) do
    case args do
      ["start" | _] -> start_server()
      ["stop" | _] -> stop_server()
      ["status" | _] -> show_status()
      ["skill" | rest] -> handle_skill(rest)
      ["msg" | rest] -> handle_msg(rest)
      ["config" | _] -> show_config()
      ["init" | _] -> init_config()
      _ -> print_help()
    end
  end

  defp start_server do
    Mix.shell().info("Starting OpenPrawn gateway...")
    Application.put_env(:open_prawn, OpenPrawnWeb.Endpoint, server: true)
    Mix.Task.run("phx.server")
  end

  defp stop_server do
    ensure_started()

    case :rpc.call(node(), :init, :stop, []) do
      :ok -> Mix.shell().info("Gateway stopped.")
      _ -> Mix.shell().error("Failed to stop gateway.")
    end
  end

  defp show_status do
    ensure_started()

    sessions = DynamicSupervisor.count_children(OpenPrawn.SessionSupervisor)
    nodes = DynamicSupervisor.count_children(OpenPrawn.NodeSupervisor)
    skills = length(OpenPrawn.SkillRegistry.list_active())

    Mix.shell().info("""
    OpenPrawn Gateway Status
    ========================
    Active sessions: #{sessions[:active] || 0}
    Connected nodes: #{nodes[:active] || 0}
    Loaded skills:   #{skills}
    """)
  end

  defp handle_skill(["list"]) do
    ensure_started()
    skills = OpenPrawn.SkillRegistry.list_active()

    if skills == [] do
      Mix.shell().info("No skills loaded.")
    else
      Mix.shell().info("Loaded skills:\n")

      Enum.each(skills, fn skill ->
        desc = if skill.description, do: " — #{skill.description}", else: ""
        Mix.shell().info("  #{skill.name}#{desc}")
      end)
    end
  end

  defp handle_skill(["install", slug]) do
    ensure_started()
    Mix.shell().info("Installing skill: #{slug}...")

    case OpenPrawn.ClawHub.install(slug) do
      {:ok, path} ->
        Mix.shell().info("Installed to #{path}")
        OpenPrawn.SkillRegistry.reload()
        Mix.shell().info("Skills reloaded.")

      {:error, reason} ->
        Mix.shell().error("Failed to install: #{inspect(reason)}")
    end
  end

  defp handle_skill(["update", "--all"]) do
    ensure_started()
    Mix.shell().info("Updating all managed skills...")

    results = OpenPrawn.ClawHub.update_all()

    Enum.each(results, fn
      {:ok, slug} -> Mix.shell().info("  Updated: #{slug}")
      {slug, {:error, reason}} -> Mix.shell().error("  Failed: #{slug} — #{inspect(reason)}")
    end)

    OpenPrawn.SkillRegistry.reload()
  end

  defp handle_skill(["search" | query_parts]) do
    ensure_started()
    query = Enum.join(query_parts, " ")
    Mix.shell().info("Searching ClawHub for: #{query}")

    case OpenPrawn.ClawHub.search(query) do
      {:ok, results} ->
        if results == [] do
          Mix.shell().info("No results found.")
        else
          Enum.each(results, fn r ->
            Mix.shell().info("  #{r["name"]} — #{r["description"]}")
          end)
        end

      {:error, reason} ->
        Mix.shell().error("Search failed: #{inspect(reason)}")
    end
  end

  defp handle_skill(_) do
    Mix.shell().info("""
    Usage:
      mix prawn skill list
      mix prawn skill install <slug>
      mix prawn skill update --all
      mix prawn skill search <query>
    """)
  end

  defp handle_msg([channel, text]) do
    ensure_started()
    user_id = "cli_#{System.unique_integer([:positive])}"

    {:ok, _} =
      OpenPrawn.SessionSupervisor.start_session(
        user_id: user_id,
        channel: channel
      )

    case OpenPrawn.Session.send_message(user_id, text) do
      {:ok, response} ->
        Mix.shell().info(response.content)

      {:error, reason} ->
        Mix.shell().error("Error: #{inspect(reason)}")
    end
  end

  defp handle_msg(_) do
    Mix.shell().info("Usage: mix prawn msg <channel> <text>")
  end

  defp show_config do
    ensure_started()
    config = OpenPrawn.Config.all()

    if config == %{} do
      Mix.shell().info("No config loaded (no ~/.open_prawn/open_prawn.json found)")
    else
      Mix.shell().info(Jason.encode!(config, pretty: true))
    end
  end

  @config_dir Path.expand("~/.open_prawn")
  @config_file Path.join(@config_dir, "open_prawn.json")
  @skills_dir Path.join(@config_dir, "skills")

  defp init_config do
    if File.exists?(@config_file) do
      Mix.shell().info("Config already exists at #{@config_file}")

      if Mix.shell().yes?("Overwrite?") do
        write_default_config()
      else
        Mix.shell().info("Aborted.")
      end
    else
      write_default_config()
    end
  end

  defp write_default_config do
    File.mkdir_p!(@config_dir)
    File.mkdir_p!(@skills_dir)

    default = %{
      llm: %{
        defaultProvider: "anthropic",
        defaultModel: "claude-sonnet-4-20250514"
      },
      providers: %{
        anthropic: %{apiKey: ""},
        openai: %{apiKey: ""},
        ollama: %{baseUrl: "http://localhost:11434"},
        openrouter: %{apiKey: ""}
      },
      skills: %{
        load: %{extraDirs: []},
        entries: %{}
      },
      adapters: %{
        line: %{channelAccessToken: "", channelSecret: ""},
        telegram: %{botToken: "", mode: "webhook"},
        slack: %{botToken: "", appToken: ""},
        discord: %{botToken: "", applicationId: ""},
        whatsapp: %{accessToken: "", phoneNumberId: ""},
        signal: %{account: ""},
        matrix: %{homeserver: "", accessToken: "", userId: ""},
        irc: %{server: "irc.libera.chat", port: 6667, nick: "open_prawn", channels: []}
      }
    }

    json = Jason.encode!(default, pretty: true)
    File.write!(@config_file, json)

    Mix.shell().info("""
    Created #{@config_file}
    Created #{@skills_dir}/

    Edit the config to add your API keys, then run:
      mix prawn start
    """)
  end

  defp print_help do
    Mix.shell().info(@moduledoc)
  end

  defp ensure_started do
    Mix.Task.run("app.start")
  end
end
