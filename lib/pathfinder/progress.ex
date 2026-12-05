defmodule Pathfinder.Progress do
  @moduledoc """
  Completing steps, finding the next one, and explaining what a re-plan changed.
  """

  import Ecto.Query

  alias Pathfinder.{Agent, Paths, Repo, SkillGraph}
  alias Pathfinder.Paths.{Path, Step}
  alias Pathfinder.Progress.{Schedule, StudySession}

  @spec complete_step(Path.t(), pos_integer()) :: {:ok, Path.t()} | {:error, :not_found}
  def complete_step(%Path{} = path, step_id) do
    case Enum.find(path.steps, &(&1.id == step_id)) do
      nil ->
        {:error, :not_found}

      %Step{status: :done} ->
        {:ok, path}

      %Step{} = step ->
        step
        |> Ecto.Changeset.change(status: :done, completed_at: DateTime.utc_now(:second))
        |> Repo.update!()

        {:ok, Repo.preload(path, :steps, force: true)}
    end
  end

  @spec next_step(Path.t()) :: Step.t() | nil
  def next_step(%Path{steps: steps}), do: Enum.find(steps, &(&1.status == :todo))

  @spec summary(Path.t()) :: %{
          done: non_neg_integer(),
          total: non_neg_integer(),
          next: Step.t() | nil
        }
  def summary(%Path{steps: steps} = path) do
    %{done: Enum.count(steps, &(&1.status == :done)), total: length(steps), next: next_step(path)}
  end

  @spec list_sessions(pos_integer(), pos_integer()) :: [StudySession.t()]
  def list_sessions(profile_id, skill_id) do
    Repo.all(
      from s in StudySession,
        where: s.profile_id == ^profile_id and s.skill_id == ^skill_id,
        order_by: s.position
    )
  end

  @doc "Stores a step's coached sessions once; later calls keep the first set."
  @spec save_sessions(pos_integer(), pos_integer(), Agent.Result.t()) :: [StudySession.t()]
  def save_sessions(profile_id, skill_id, %Agent.Result{value: sessions, source: source}) do
    now = DateTime.utc_now(:second)

    rows =
      for {session, position} <- Enum.with_index(sessions, 1) do
        session
        |> Map.take([:title, :minutes, :task, :self_check])
        |> Map.merge(%{
          profile_id: profile_id,
          skill_id: skill_id,
          position: position,
          source: source,
          inserted_at: now,
          updated_at: now
        })
      end

    Repo.insert_all(StudySession, rows,
      on_conflict: :nothing,
      conflict_target: [:profile_id, :skill_id, :position]
    )

    list_sessions(profile_id, skill_id)
  end

  @spec complete_session(pos_integer(), pos_integer(), DateTime.t()) :: :ok
  def complete_session(profile_id, session_id, now) do
    Repo.update_all(
      from(s in StudySession,
        where: s.id == ^session_id and s.profile_id == ^profile_id and is_nil(s.completed_at)
      ),
      set: [completed_at: DateTime.truncate(now, :second)]
    )

    :ok
  end

  @doc "The day-by-day plan for the sessions of every step on the path."
  @spec schedule(Path.t(), Date.t()) :: Schedule.t()
  def schedule(%Path{profile_id: profile_id, steps: steps}, today) do
    positions = Map.new(steps, &{&1.skill_id, &1.position})
    skill_ids = Map.keys(positions)
    learned = for %Step{status: :done, skill_id: id} <- steps, into: MapSet.new(), do: id

    from(s in StudySession, where: s.profile_id == ^profile_id and s.skill_id in ^skill_ids)
    |> Repo.all()
    |> Enum.reject(&(&1.skill_id in learned and is_nil(&1.completed_at)))
    |> Enum.sort_by(&{positions[&1.skill_id], &1.position})
    |> Schedule.build(today)
  end

  @doc "Plain-language lines describing how this version differs from the one before."
  @spec explain_change(Path.t()) :: [String.t()]
  def explain_change(%Path{version: 1, steps: steps} = path) do
    ["Your first path has #{plural(length(steps), "step")}." | next_line(path)]
  end

  def explain_change(%Path{} = path) do
    previous = Paths.get_version(path.profile_id, path.version - 1)
    done_before = for %Step{status: :done, skill_id: id} <- previous.steps, do: id
    done_now = Enum.count(path.steps, &(&1.status == :done))

    [
      (path.added_ids == [] and path.removed_ids == []) && "#{path.reason}.",
      list_line("Added", path.added_ids),
      list_line("Dropped", path.removed_ids),
      kept_finished_line(Enum.filter(path.removed_ids, &(&1 in done_before))),
      path.kept_ids != [] &&
        "Kept #{plural(length(path.kept_ids), "step")}, #{done_now} already done.",
      next_changed_line(next_step(previous), next_step(path))
    ]
    |> Enum.filter(&is_binary/1)
    |> Kernel.++(next_line(path))
  end

  defp list_line(_label, []), do: nil
  defp list_line(label, ids), do: "#{label}: #{skill_names(ids)}."

  defp kept_finished_line([]), do: nil

  defp kept_finished_line(ids),
    do: "Your finished work on #{skill_names(ids)} stays in your history."

  defp next_changed_line(%Step{skill_id: same}, %Step{skill_id: same}), do: nil

  defp next_changed_line(%Step{skill_id: before}, %Step{skill_id: now}),
    do: "Your next step changed from #{skill_name(before)} to #{skill_name(now)}."

  defp next_changed_line(_before, _now), do: nil

  defp next_line(path) do
    case next_step(path) do
      nil -> ["Nothing left to learn for this goal."]
      %Step{skill_id: id} -> ["Next up: #{skill_name(id)}."]
    end
  end

  defp skill_names(ids), do: Enum.map_join(ids, ", ", &skill_name/1)
  defp skill_name(id), do: SkillGraph.get(id).name

  defp plural(1, word), do: "1 #{word}"
  defp plural(n, word), do: "#{n} #{word}s"
end
