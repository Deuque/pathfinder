defmodule Pathfinder.ProgressTest do
  use Pathfinder.DataCase

  alias Pathfinder.{Paths, Profiles, Progress}

  @javascript 7
  @nodejs 33
  @nextjs 113
  @docker 13

  setup do
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, profile} = Profiles.put_skill(profile, %{skill_id: @javascript, level: 4})
    {:ok, profile} = Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nextjs]})
    {:ok, path} = Paths.plan(profile, "first plan")
    %{profile: profile, path: path}
  end

  defp step_for(path, skill_id), do: Enum.find(path.steps, &(&1.skill_id == skill_id))

  test "completing steps moves the next step along until the path is finished", %{path: path} do
    assert Progress.next_step(path).skill_id == @nodejs

    {:ok, path} = Progress.complete_step(path, step_for(path, @nodejs).id)
    assert Progress.next_step(path).skill_id == @nextjs
    assert %{done: 1, total: 2} = Progress.summary(path)

    {:ok, path} = Progress.complete_step(path, step_for(path, @nextjs).id)
    assert %{done: 2, total: 2, next: nil} = Progress.summary(path)
  end

  test "completing a step twice keeps the first completion time", %{path: path} do
    id = step_for(path, @nodejs).id
    {:ok, path} = Progress.complete_step(path, id)
    first_time = step_for(path, @nodejs).completed_at

    assert {:ok, path} = Progress.complete_step(path, id)
    assert step_for(path, @nodejs).completed_at == first_time
  end

  test "a step from another path is not found", %{path: path} do
    assert Progress.complete_step(path, -1) == {:error, :not_found}
  end

  test "the first version explains its size and the next step", %{path: path} do
    assert Progress.explain_change(path) == ["Your first path has 2 steps.", "Next up: Node.js."]
  end

  test "a re-plan explains what was added, dropped, kept and what comes next",
       %{profile: profile, path: path} do
    {:ok, _} = Progress.complete_step(path, step_for(path, @nodejs).id)

    {:ok, profile} =
      Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@docker]})

    {:ok, new_path} = Paths.plan(profile, "goal changed")

    assert Progress.explain_change(new_path) == [
             "Added: Docker.",
             "Dropped: Node.js, Next.js.",
             "Your finished work on Node.js stays in your history.",
             "Your next step changed from Next.js to Docker.",
             "Next up: Docker."
           ]
  end

  test "removing a skill also drops the prerequisites only it needed", %{profile: profile} do
    {:ok, profile} = Profiles.put_override(profile, @nextjs, :remove)
    {:ok, new_path} = Paths.plan(profile, "skill removed")

    assert "Dropped: Node.js, Next.js." in Progress.explain_change(new_path)
  end

  describe "sessions" do
    alias Pathfinder.Agent.Result

    defp coached(titles, source \\ :ai) do
      %Result{
        source: source,
        value: for(t <- titles, do: %{title: t, minutes: 20, task: "Do #{t}", self_check: "?"})
      }
    end

    test "are stored once per step, so a second coaching run does not duplicate them",
         %{profile: profile} do
      Progress.save_sessions(profile.id, @nodejs, coached(["Event loop", "Modules"]))
      stored = Progress.save_sessions(profile.id, @nodejs, coached(["Other"], :rules))

      assert Enum.map(stored, &{&1.title, &1.source}) == [
               {"Event loop", :ai},
               {"Modules", :ai}
             ]
    end

    test "the schedule follows path order and skips finished sessions",
         %{profile: profile, path: path} do
      Progress.save_sessions(profile.id, @nextjs, coached(["Routing"]))

      [first | _] =
        Progress.save_sessions(profile.id, @nodejs, coached(["Event loop", "Modules"]))

      Progress.complete_session(profile.id, first.id, ~U[2026-12-09 18:00:00Z])

      schedule = Progress.schedule(path, ~D[2026-12-10])

      assert Enum.map(schedule.upcoming, &{&1.date, &1.session.title}) == [
               {~D[2026-12-10], "Modules"},
               {~D[2026-12-11], "Routing"}
             ]
    end

    test "learning a step drops its remaining sessions from the schedule",
         %{profile: profile, path: path} do
      Progress.save_sessions(profile.id, @nodejs, coached(["Event loop", "Modules"]))
      Progress.save_sessions(profile.id, @nextjs, coached(["Routing"]))

      {:ok, path} = Progress.complete_step(path, step_for(path, @nodejs).id)

      assert [%{session: %{title: "Routing"}}] =
               Progress.schedule(path, ~D[2026-12-10]).upcoming
    end
  end
end
