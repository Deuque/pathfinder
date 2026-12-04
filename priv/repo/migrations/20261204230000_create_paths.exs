defmodule Pathfinder.Repo.Migrations.CreatePaths do
  use Ecto.Migration

  def change do
    create table(:paths) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :version, :integer, null: false
      add :reason, :string, null: false
      add :added_ids, {:array, :integer}, null: false, default: []
      add :removed_ids, {:array, :integer}, null: false, default: []
      add :kept_ids, {:array, :integer}, null: false, default: []
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:paths, [:profile_id, :version])

    create table(:path_steps) do
      add :path_id, references(:paths, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :position, :integer, null: false
      add :reason, :string, null: false
      add :status, :string, null: false, default: "todo"
      add :completed_at, :utc_datetime
    end

    create unique_index(:path_steps, [:path_id, :skill_id])
    create index(:path_steps, [:path_id, :position])
  end
end
