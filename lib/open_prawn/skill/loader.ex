defmodule OpenPrawn.Skill.Loader do
  @moduledoc """
  Parses SKILL.md files — YAML frontmatter + markdown body.

  Loading precedence (matches upstream):
  1. Workspace skills: `<workspace>/skills/`
  2. Managed skills: `~/.open_prawn/skills/`
  3. Bundled skills: `priv/skills/`
  4. Extra dirs from `skills.load.extraDirs` config
  """

  alias OpenPrawn.Skill

  @managed_dir Path.expand("~/.open_prawn/skills")
  @bundled_dir Path.join(:code.priv_dir(:open_prawn) |> to_string(), "skills")

  @doc "Load all skills from all directories in precedence order."
  def load_all(workspace_dir \\ nil) do
    dirs = skill_dirs(workspace_dir)

    dirs
    |> Enum.flat_map(&scan_dir/1)
    |> Enum.map(&load_skill/1)
    |> Enum.reject(&is_nil/1)
    |> deduplicate()
  end

  @doc "Load a single SKILL.md file."
  def load_skill(path) do
    case File.read(path) do
      {:ok, content} ->
        parse_skill_md(content, path)

      {:error, _} ->
        nil
    end
  end

  # Private

  defp skill_dirs(workspace_dir) do
    extra_dirs =
      case OpenPrawn.Config.get("skills.load.extraDirs") do
        nil -> []
        dirs when is_list(dirs) -> dirs
        _ -> []
      end

    workspace =
      case workspace_dir do
        nil -> []
        dir -> [Path.join(dir, "skills")]
      end

    (workspace ++ [@managed_dir, @bundled_dir] ++ extra_dirs)
    |> Enum.filter(&File.dir?/1)
  end

  defp scan_dir(dir) do
    dir
    |> File.ls!()
    |> Enum.map(&Path.join(dir, &1))
    |> Enum.flat_map(fn path ->
      cond do
        File.dir?(path) ->
          skill_md = Path.join(path, "SKILL.md")
          if File.exists?(skill_md), do: [skill_md], else: []

        String.ends_with?(path, "SKILL.md") ->
          [path]

        true ->
          []
      end
    end)
  end

  defp parse_skill_md(content, path) do
    case split_frontmatter(content) do
      {:ok, frontmatter_str, body} ->
        case YamlElixir.read_from_string(frontmatter_str) do
          {:ok, metadata} ->
            %Skill{
              name: metadata["name"] || Path.basename(Path.dirname(path)),
              description: metadata["description"],
              metadata: metadata,
              instructions: String.trim(body),
              user_invocable: get_in(metadata, ["open_prawn", "userInvocable"]) || false,
              disable_model_invocation:
                get_in(metadata, ["open_prawn", "disableModelInvocation"]) || false,
              command_dispatch: get_in(metadata, ["open_prawn", "commandDispatch"]),
              command_tool: get_in(metadata, ["open_prawn", "commandTool"]),
              command_arg_mode: get_in(metadata, ["open_prawn", "commandArgMode"]),
              source_path: path
            }

          {:error, _} ->
            nil
        end

      :no_frontmatter ->
        %Skill{
          name: Path.basename(Path.dirname(path)),
          description: nil,
          metadata: %{},
          instructions: String.trim(content),
          user_invocable: false,
          disable_model_invocation: false,
          source_path: path
        }
    end
  end

  defp split_frontmatter(content) do
    case String.split(content, ~r/^---\s*$/m, parts: 3) do
      ["", frontmatter, body] -> {:ok, frontmatter, body}
      _ -> :no_frontmatter
    end
  end

  defp deduplicate(skills) do
    skills
    |> Enum.reduce(%{}, fn skill, acc ->
      # First loaded wins (workspace > managed > bundled)
      Map.put_new(acc, skill.name, skill)
    end)
    |> Map.values()
  end
end
