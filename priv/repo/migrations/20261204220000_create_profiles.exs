defmodule Pathfinder.Repo.Migrations.CreateProfiles do
  use Ecto.Migration

  def change do
    create table(:profiles) do
      add :name, :string, null: false
      add :goal_kind, :string
      add :goal_text, :string
      add :goal_target_ids, {:array, :integer}, null: false, default: []
      timestamps(type: :utc_datetime)
    end

    create table(:profile_skills) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :level, :integer, null: false
      add :years, :integer, null: false, default: 0
      timestamps(type: :utc_datetime)
    end

    create unique_index(:profile_skills, [:profile_id, :skill_id])

    create table(:gap_overrides) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :action, :string, null: false
      timestamps(type: :utc_datetime)
    end

    create unique_index(:gap_overrides, [:profile_id, :skill_id])
  end
end
