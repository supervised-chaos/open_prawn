defmodule OpenPrawn.Skill.Gate do
  @moduledoc """
  Evaluates `metadata.open_prawn.requires` at load time to gate skills.

  Supported requirements:
  - `bins` — all binaries must be found via `System.find_executable/1`
  - `anyBins` — at least one binary found
  - `env` — all environment variables must be set
  - `config` — all config keys must be present
  - `os` — must match current OS type
  """

  alias OpenPrawn.Skill

  @doc "Returns true if the skill's requirements are met."
  def allowed?(%Skill{metadata: metadata}) do
    requires = get_in(metadata, ["open_prawn", "requires"]) || %{}

    check_bins(requires) and
      check_any_bins(requires) and
      check_env(requires) and
      check_config(requires) and
      check_os(requires)
  end

  defp check_bins(%{"bins" => bins}) when is_list(bins) do
    Enum.all?(bins, &(System.find_executable(&1) != nil))
  end

  defp check_bins(_), do: true

  defp check_any_bins(%{"anyBins" => bins}) when is_list(bins) do
    Enum.any?(bins, &(System.find_executable(&1) != nil))
  end

  defp check_any_bins(_), do: true

  defp check_env(%{"env" => vars}) when is_list(vars) do
    Enum.all?(vars, &(System.get_env(&1) != nil))
  end

  defp check_env(_), do: true

  defp check_config(%{"config" => keys}) when is_list(keys) do
    Enum.all?(keys, &(OpenPrawn.Config.get(&1) != nil))
  end

  defp check_config(_), do: true

  defp check_os(%{"os" => expected_os}) when is_binary(expected_os) do
    {_family, os_name} = :os.type()

    case expected_os do
      "macos" -> os_name == :darwin
      "darwin" -> os_name == :darwin
      "linux" -> os_name == :linux
      "windows" -> os_name == :nt
      _ -> false
    end
  end

  defp check_os(_), do: true
end
