defmodule Pathfinder.Paths.Step do
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "path_steps" do
    field :skill_id, :integer
    field :position, :integer
    field :reason, Ecto.Enum, values: [:target, :added, :prerequisite]
    field :status, Ecto.Enum, values: [:todo, :done], default: :todo
    field :completed_at, :utc_datetime

    belongs_to :path, Pathfinder.Paths.Path
  end
end
