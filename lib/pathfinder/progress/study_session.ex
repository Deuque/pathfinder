defmodule Pathfinder.Progress.StudySession do
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "study_sessions" do
    field :skill_id, :integer
    field :position, :integer
    field :title, :string
    field :minutes, :integer
    field :task, :string
    field :self_check, :string
    field :source, Ecto.Enum, values: [:ai, :rules]
    field :completed_at, :utc_datetime

    belongs_to :profile, Pathfinder.Profiles.Profile

    timestamps(type: :utc_datetime)
  end
end
