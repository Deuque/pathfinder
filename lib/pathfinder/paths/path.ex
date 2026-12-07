defmodule Pathfinder.Paths.Path do
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "paths" do
    field :version, :integer
    field :reason, :string
    field :added_ids, {:array, :integer}, default: []
    field :removed_ids, {:array, :integer}, default: []
    field :kept_ids, {:array, :integer}, default: []

    belongs_to :profile, Pathfinder.Profiles.Profile
    has_many :steps, Pathfinder.Paths.Step, preload_order: [asc: :position]

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
