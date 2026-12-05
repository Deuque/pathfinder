defmodule Pathfinder.Gaps do
  @moduledoc """
  Which skills a profile is missing for its goal.

  Required skills are the goal targets and manually added skills, plus all of
  their prerequisites. A skill at `known_level/0` or above is known. A manual
  add wins over a known level; a manual remove wins over everything. A removed
  skill no longer pulls in its own prerequisites, so none are left orphaned.
  """

  alias Pathfinder.Profiles.Profile
  alias Pathfinder.SkillGraph
  alias Pathfinder.SkillGraph.Skill

  @known_level 3

  defmodule Item do
    @moduledoc false
    @enforce_keys [:skill, :reason]
    defstruct @enforce_keys

    @type reason :: :target | :added | :prerequisite
    @type t :: %__MODULE__{skill: Skill.t(), reason: reason()}
  end

  defmodule Analysis do
    @moduledoc false
    defstruct missing: [], covered: [], removed: []

    @type t :: %__MODULE__{
            missing: [Pathfinder.Gaps.Item.t()],
            covered: [Pathfinder.Gaps.Item.t()],
            removed: [Pathfinder.Gaps.Item.t()]
          }
  end

  @type levels :: %{pos_integer() => 1..5}
  @type overrides :: %{pos_integer() => :add | :remove}

  def known_level, do: @known_level

  @spec analyze(Profile.t()) :: Analysis.t()
  def analyze(%Profile{} = profile) do
    analyze(
      Map.new(profile.skills, &{&1.skill_id, &1.level}),
      profile.goal_target_ids,
      Map.new(profile.gap_overrides, &{&1.skill_id, &1.action})
    )
  end

  @spec analyze(levels(), [pos_integer()], overrides()) :: Analysis.t()
  def analyze(levels, target_ids, overrides) do
    added = for {id, :add} <- overrides, do: id
    kept = Enum.reject(target_ids ++ added, &(overrides[&1] == :remove))
    needed = MapSet.new(kept ++ Enum.flat_map(kept, &ancestor_ids/1))

    items =
      %{}
      |> put_reasons(target_ids, :target)
      |> put_reasons(added, :added)
      |> put_reasons(Enum.flat_map(target_ids ++ added, &ancestor_ids/1), :prerequisite)
      |> Enum.filter(fn {id, _} -> id in needed or overrides[id] == :remove end)
      |> Enum.flat_map(fn {id, reason} ->
        case SkillGraph.get(id) do
          nil -> []
          skill -> [%Item{skill: skill, reason: reason}]
        end
      end)
      |> Enum.sort_by(& &1.skill.name)

    groups =
      Enum.group_by(items, fn %Item{skill: %Skill{id: id}, reason: reason} ->
        cond do
          overrides[id] == :remove -> :removed
          reason == :added -> :missing
          Map.get(levels, id, 0) >= @known_level -> :covered
          true -> :missing
        end
      end)

    struct(Analysis, groups)
  end

  defp put_reasons(reasons, ids, reason),
    do: Enum.reduce(ids, reasons, &Map.put_new(&2, &1, reason))

  defp ancestor_ids(id), do: id |> SkillGraph.ancestors() |> Enum.map(& &1.id)
end
