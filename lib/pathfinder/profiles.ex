defmodule Pathfinder.Profiles do
  @moduledoc "A developer's skills, levels, experience and goal, plus manual gap overrides."

  import Ecto.Query

  alias Pathfinder.Repo
  alias Pathfinder.Profiles.{GapOverride, Profile, ProfileSkill}

  def list_profiles, do: Repo.all(from p in Profile, order_by: p.name)

  def get_profile!(id), do: Profile |> Repo.get!(id) |> preload()

  def create_profile(attrs) do
    %Profile{}
    |> Profile.changeset(attrs)
    |> Repo.insert()
    |> preload_ok()
  end

  def change_profile(%Profile{} = profile, attrs \\ %{}), do: Profile.changeset(profile, attrs)

  def set_goal(%Profile{} = profile, attrs) do
    profile
    |> Profile.goal_changeset(attrs)
    |> Repo.update()
    |> preload_ok()
  end

  def change_goal(%Profile{} = profile, attrs \\ %{}), do: Profile.goal_changeset(profile, attrs)

  def put_skill(%Profile{} = profile, attrs) do
    %ProfileSkill{profile_id: profile.id}
    |> ProfileSkill.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:level, :years, :updated_at]},
      conflict_target: [:profile_id, :skill_id]
    )
    |> reload_profile(profile)
  end

  def remove_skill(%Profile{} = profile, skill_id) do
    Repo.delete_all(
      from s in ProfileSkill, where: s.profile_id == ^profile.id and s.skill_id == ^skill_id
    )

    get_profile!(profile.id)
  end

  def put_override(%Profile{} = profile, skill_id, action) do
    %GapOverride{profile_id: profile.id}
    |> GapOverride.changeset(%{skill_id: skill_id, action: action})
    |> Repo.insert(
      on_conflict: {:replace, [:action, :updated_at]},
      conflict_target: [:profile_id, :skill_id]
    )
    |> reload_profile(profile)
  end

  def clear_override(%Profile{} = profile, skill_id) do
    Repo.delete_all(
      from o in GapOverride, where: o.profile_id == ^profile.id and o.skill_id == ^skill_id
    )

    get_profile!(profile.id)
  end

  defp preload(profile) do
    Repo.preload(
      profile,
      [skills: from(s in ProfileSkill, order_by: s.skill_id), gap_overrides: []],
      force: true
    )
  end

  defp preload_ok({:ok, profile}), do: {:ok, preload(profile)}
  defp preload_ok(error), do: error

  defp reload_profile({:ok, _}, profile), do: {:ok, get_profile!(profile.id)}
  defp reload_profile(error, _profile), do: error
end
