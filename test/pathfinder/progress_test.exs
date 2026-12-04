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
end
