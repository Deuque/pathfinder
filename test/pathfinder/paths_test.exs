defmodule Pathfinder.PathsTest do
  use Pathfinder.DataCase

  alias Pathfinder.{Gaps, Paths, Profiles, SkillGraph}
  alias Pathfinder.Paths.Step

  @javascript 7
  @nodejs 33
  @nextjs 113
  @java 56
  @spring_boot 80
  @docker 13
  @sql 92
  @postgresql 14

  defp names(items), do: Enum.map(items, & &1.skill.name)
  defp step_names(path), do: Enum.map(path.steps, &SkillGraph.get(&1.skill_id).name)

  describe "order/2" do
    test "puts prerequisites first and keeps each chain together" do
      gaps = Gaps.analyze(%{}, [@nextjs, @postgresql, @spring_boot], %{})

      assert gaps.missing |> Paths.order(%{}) |> names() ==
               ["Java", "Spring Boot", "JavaScript", "Node.js", "Next.js", "SQL", "PostgreSQL"]
    end

    test "starts with chains whose root the user already knows" do
      gaps = Gaps.analyze(%{@sql => 4}, [@spring_boot, @postgresql], %{})

      assert gaps.missing |> Paths.order(%{@sql => 4}) |> names() ==
               ["PostgreSQL", "Java", "Spring Boot"]
    end
  end

  describe "plan/2" do
    setup do
      {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
      {:ok, profile} = Profiles.put_skill(profile, %{skill_id: @javascript, level: 4})

      {:ok, profile} =
        Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nextjs]})

      %{profile: profile}
    end

    test "the first plan is version 1 with every step added", %{profile: profile} do
      {:ok, path} = Paths.plan(profile, "first plan")

      assert path.version == 1
      assert step_names(path) == ["Node.js", "Next.js"]
      assert path.added_ids == [@nodejs, @nextjs]
      assert Enum.all?(path.steps, &(&1.status == :todo))
    end

    test "re-planning without changes keeps the current version", %{profile: profile} do
      {:ok, first} = Paths.plan(profile, "first plan")
      {:ok, again} = Paths.plan(profile, "nothing changed")

      assert again.id == first.id
    end

    test "a goal change creates a new version with a diff and keeps finished work",
         %{profile: profile} do
      {:ok, first} = Paths.plan(profile, "first plan")
      node_step = Enum.find(first.steps, &(&1.skill_id == @nodejs))
      done_at = ~U[2026-12-05 10:00:00Z]

      Repo.update_all(from(s in Step, where: s.id == ^node_step.id),
        set: [status: :done, completed_at: done_at]
      )

      {:ok, profile} =
        Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nodejs, @docker]})

      {:ok, second} = Paths.plan(profile, "goal changed")

      assert second.version == 2
      assert second.added_ids == [@docker]
      assert second.removed_ids == [@nextjs]
      assert second.kept_ids == [@nodejs]

      assert [%{skill_id: @nodejs, status: :done, completed_at: ^done_at}, %{status: :todo}] =
               second.steps

      assert Paths.current(profile).id == second.id
    end

    test "a finished step comes back as done if a later version drops and re-adds it",
         %{profile: profile} do
      {:ok, first} = Paths.plan(profile, "first plan")

      Repo.update_all(from(s in Step, where: s.path_id == ^first.id),
        set: [status: :done, completed_at: DateTime.utc_now(:second)]
      )

      {:ok, profile} = Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@java]})
      {:ok, _} = Paths.plan(profile, "switched to java")

      {:ok, profile} =
        Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nextjs]})

      {:ok, back} = Paths.plan(profile, "back to next.js")

      assert back.version == 3
      assert Enum.all?(back.steps, &(&1.status == :done))
    end
  end

  describe "reordering" do
    setup do
      {:ok, profile} = Profiles.create_profile(%{name: "Ada"})

      {:ok, profile} =
        Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nextjs, @docker]})

      {:ok, path} = Paths.plan(profile, "first plan")
      %{profile: profile, path: path}
    end

    defp step(path, skill_id), do: Enum.find(path.steps, &(&1.skill_id == skill_id))

    test "moving a step ahead of its prerequisite is a conflict", %{path: path} do
      proposed = Paths.move(path, step(path, @nextjs).id, 1)

      assert [{%{name: "Next.js"}, %{name: "Node.js"}}] = Paths.conflicts(proposed)
    end

    test "a finished prerequisite never conflicts", %{path: path} do
      path = %{path | steps: Enum.map(path.steps, &%{&1 | status: :done})}
      assert path |> Paths.move(step(path, @nextjs).id, 1) |> Paths.conflicts() == []
    end

    test "an accepted order becomes a new version and survives a no-op re-plan",
         %{profile: profile, path: path} do
      proposed = Paths.move(path, step(path, @docker).id, 1)
      assert Paths.conflicts(proposed) == []

      {:ok, moved} = Paths.apply_order(path, proposed, "You moved Docker to step 1")
      assert moved.version == 2
      assert hd(moved.steps).skill_id == @docker

      assert {:ok, %{id: same}} = Paths.plan(profile, "nothing changed")
      assert same == moved.id
    end
  end
end
