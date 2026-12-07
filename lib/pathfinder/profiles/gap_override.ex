defmodule Pathfinder.Profiles.GapOverride do
  use Ecto.Schema
  import Ecto.Changeset
  import Pathfinder.SkillGraph.Changeset

  @type t :: %__MODULE__{}

  schema "gap_overrides" do
    field :skill_id, :integer
    field :action, Ecto.Enum, values: [:add, :remove]

    belongs_to :profile, Pathfinder.Profiles.Profile

    timestamps(type: :utc_datetime)
  end

  def changeset(override, attrs) do
    override
    |> cast(attrs, [:skill_id, :action])
    |> validate_required([:skill_id, :action])
    |> validate_skill_ids(:skill_id)
    |> unique_constraint([:profile_id, :skill_id])
  end
end
