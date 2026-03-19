defmodule OpenPrawn.Security.Secrets do
  @moduledoc """
  Scoped secret management for skills.
  Secrets are stored per-skill in the config and only exposed
  to the skill that owns them.
  """

  @doc """
  Get a secret for a given skill.
  Looks up `skills.entries.<skill_name>.secrets.<key>` in config.
  """
  def get(skill_name, key) do
    OpenPrawn.Config.get("skills.entries.#{skill_name}.secrets.#{key}")
  end

  @doc """
  Get all secrets for a given skill.
  Returns a map of key => value.
  """
  def all(skill_name) do
    case OpenPrawn.Config.get("skills.entries.#{skill_name}.secrets") do
      nil -> %{}
      secrets when is_map(secrets) -> secrets
      _ -> %{}
    end
  end

  @doc """
  Build an environment map for a skill's execution context.
  Merges skill-scoped secrets with any explicitly configured env vars.
  """
  def env_for_skill(skill_name) do
    secrets = all(skill_name)

    env_vars =
      case OpenPrawn.Config.get("skills.entries.#{skill_name}.env") do
        nil -> %{}
        vars when is_map(vars) -> vars
        _ -> %{}
      end

    Map.merge(secrets, env_vars)
  end
end
