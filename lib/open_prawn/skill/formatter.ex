defmodule OpenPrawn.Skill.Formatter do
  @moduledoc """
  Generates the compact XML skill list injected into the system prompt.
  Matches the upstream format so skills behave identically.
  """

  alias OpenPrawn.Skill

  @doc "Format a list of skills for injection into the system prompt."
  def format_for_prompt(skills) do
    skill_entries = Enum.map_join(skills, "\n", &format_skill/1)

    """
    <system-reminder>
    The following skills are available for use:

    #{skill_entries}
    </system-reminder>\
    """
  end

  defp format_skill(%Skill{name: name, description: desc, user_invocable: user_invocable}) do
    invocable_tag = if user_invocable, do: " (user-invocable)", else: ""

    case desc do
      nil -> "- #{name}#{invocable_tag}"
      desc -> "- #{name}: #{desc}#{invocable_tag}"
    end
  end
end
