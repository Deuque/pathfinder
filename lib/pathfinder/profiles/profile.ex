defmodule Pathfinder.Profiles.Profile do
  use Ecto.Schema
  import Ecto.Changeset
  import Pathfinder.SkillGraph.Changeset

  alias Pathfinder.Profiles.{GapOverride, ProfileSkill}

  @type t :: %__MODULE__{}

  schema "profiles" do
    field :name, :string
    field :goal_kind, Ecto.Enum, values: [:role, :project, :stack]
    field :goal_text, :string
    field :goal_target_ids, {:array, :integer}, default: []

    has_many :skills, ProfileSkill
    has_many :gap_overrides, GapOverride

    timestamps(type: :utc_datetime)
  end

  def changeset(profile, attrs) do
    profile
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> validate_length(:name, max: 80)
  end

  def goal_changeset(profile, attrs) do
    profile
    |> cast(attrs, [:goal_kind, :goal_text, :goal_target_ids])
    |> validate_required([:goal_kind])
    |> validate_length(:goal_text, max: 500)
    |> validate_has_targets()
    |> validate_skill_ids(:goal_target_ids)
  end

  defp validate_has_targets(changeset) do
    case get_field(changeset, :goal_target_ids) do
      [] -> add_error(changeset, :goal_target_ids, "pick at least one target skill")
      _ -> changeset
    end
  end
end
