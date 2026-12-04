defmodule Pathfinder.Paths do
  @moduledoc """
  Turns a gap analysis into an ordered, versioned learning path.

  Every re-plan that changes the steps creates a new version with a diff
  against the previous one. Completed steps carry over to every later version.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Pathfinder.{Gaps, Repo, SkillGraph}
  alias Pathfinder.Gaps.Item
  alias Pathfinder.Paths.{Path, Step}
  alias Pathfinder.Profiles.Profile

  @doc """
  Orders missing skills so every prerequisite comes before the skills that
  need it and each chain stays together. Chains whose root the user already
  knows come first, so the path starts from familiar ground.
  """
  @spec order([Item.t()], Gaps.levels()) :: [Item.t()]
  def order(items, levels) do
    familiar_roots =
      for {id, level} <- levels, level >= Gaps.known_level(), into: MapSet.new() do
        root_id(id)
      end

    Enum.sort_by(items, fn %Item{skill: skill} ->
      chain = SkillGraph.ancestors(skill.id) ++ [skill]
      familiarity = if root_id(skill.id) in familiar_roots, do: 0, else: 1
      {familiarity, Enum.map(chain, & &1.name)}
    end)
  end

  @spec current(Profile.t()) :: Path.t() | nil
  def current(%Profile{id: profile_id}) do
    Repo.one(
      from p in Path,
        where: p.profile_id == ^profile_id,
        order_by: [desc: p.version],
        limit: 1,
        preload: :steps
    )
  end

  @spec get_version(pos_integer(), pos_integer()) :: Path.t() | nil
  def get_version(profile_id, version) do
    Path
    |> Repo.get_by(profile_id: profile_id, version: version)
    |> Repo.preload(:steps)
  end

  @spec plan(Profile.t(), String.t()) :: {:ok, Path.t()} | {:error, term()}
  def plan(%Profile{} = profile, reason) do
    levels = Map.new(profile.skills, &{&1.skill_id, &1.level})
    items = profile |> Gaps.analyze() |> Map.fetch!(:missing) |> order(levels)
    previous = current(profile)
    new_ids = Enum.map(items, & &1.skill.id)

    if previous && Enum.map(previous.steps, & &1.skill_id) == new_ids do
      {:ok, previous}
    else
      insert_version(profile, previous, items, reason)
    end
  end

  defp insert_version(profile, previous, items, reason) do
    previous_ids = if previous, do: Enum.map(previous.steps, & &1.skill_id), else: []
    new_ids = Enum.map(items, & &1.skill.id)
    completed = completed_at_by_skill(profile.id)

    path = %Path{
      profile_id: profile.id,
      version: if(previous, do: previous.version + 1, else: 1),
      reason: reason,
      added_ids: new_ids -- previous_ids,
      removed_ids: previous_ids -- new_ids,
      kept_ids: Enum.filter(new_ids, &(&1 in previous_ids))
    }

    Multi.new()
    |> Multi.insert(:path, path)
    |> Multi.insert_all(:steps, Step, fn %{path: path} ->
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {%Item{skill: skill, reason: reason}, position} ->
        completed_at = completed[skill.id]

        %{
          path_id: path.id,
          skill_id: skill.id,
          position: position,
          reason: reason,
          status: if(completed_at, do: :done, else: :todo),
          completed_at: completed_at
        }
      end)
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{path: path}} -> {:ok, Repo.preload(path, :steps)}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  defp completed_at_by_skill(profile_id) do
    Repo.all(
      from s in Step,
        join: p in assoc(s, :path),
        where: p.profile_id == ^profile_id and s.status == :done,
        group_by: s.skill_id,
        select: {s.skill_id, min(s.completed_at)}
    )
    |> Map.new()
  end

  defp root_id(id) do
    case SkillGraph.ancestors(id) do
      [root | _] -> root.id
      [] -> id
    end
  end
end
