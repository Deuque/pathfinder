defmodule Pathfinder.Profiles.ProfileSkill do
  use Ecto.Schema
  import Ecto.Changeset
  import Pathfinder.SkillGraph.Changeset

  @type t :: %__MODULE__{}

  schema "profile_skills" do
    field :skill_id, :integer
    field :level, :integer
    field :years, :integer, default: 0

    belongs_to :profile, Pathfinder.Profiles.Profile

    timestamps(type: :utc_datetime)
  end

  def changeset(profile_skill, attrs) do
    profile_skill
    |> cast(attrs, [:skill_id, :level, :years])
    |> validate_required([:skill_id, :level])
    |> validate_number(:level, greater_than_or_equal_to: 1, less_than_or_equal_to: 5)
    |> validate_number(:years, greater_than_or_equal_to: 0, less_than_or_equal_to: 50)
    |> validate_skill_ids(:skill_id)
    |> unique_constraint([:profile_id, :skill_id])
  end
end
