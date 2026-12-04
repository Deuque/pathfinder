defmodule Pathfinder.Repo.Migrations.CreateStudySessions do
  use Ecto.Migration

  def change do
    create table(:study_sessions) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :position, :integer, null: false
      add :title, :string, null: false
      add :minutes, :integer, null: false
      add :task, :text, null: false
      add :self_check, :text, null: false
      add :source, :string, null: false
      add :completed_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create unique_index(:study_sessions, [:profile_id, :skill_id, :position])
  end
end
