defmodule Pathfinder.SkillGraph.Changeset do
  @moduledoc "Changeset validation for fields that hold skill ids."

  import Ecto.Changeset

  alias Pathfinder.SkillGraph

  @spec validate_skill_ids(Ecto.Changeset.t(), atom()) :: Ecto.Changeset.t()
  def validate_skill_ids(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      case value |> List.wrap() |> Enum.reject(&SkillGraph.get/1) do
        [] -> []
        unknown -> [{field, "contains unknown skills: #{Enum.join(unknown, ", ")}"}]
      end
    end)
  end
end
