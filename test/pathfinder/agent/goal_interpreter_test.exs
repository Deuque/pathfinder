defmodule Pathfinder.Agent.GoalInterpreterTest do
  use ExUnit.Case, async: true

  alias Pathfinder.Agent.GoalInterpreter

  defp names(ids), do: ids |> Enum.map(&Pathfinder.SkillGraph.get(&1).name) |> Enum.sort()

  describe "rules/1" do
    test "finds skill names written in the goal, with or without .js" do
      guess = GoalInterpreter.rules("Ship an app with React and Node, data in PostgreSQL")

      assert guess.kind == :project
      assert names(guess.target_ids) == ["Node.js", "PostgreSQL", "React.js"]
    end

    test "does not match a skill name inside another word" do
      assert names(GoalInterpreter.rules("I know MySQL").target_ids) == ["MySQL"]
    end

    test "maps a role description to a typical skill set" do
      guess = GoalInterpreter.rules("I want to become a backend developer")
      names = Enum.map(guess.target_ids, &Pathfinder.SkillGraph.get(&1).name)

      assert guess.kind == :role
      assert "PostgreSQL" in names
      assert "Docker" in names
    end

    test "says so when nothing matches, so the user picks targets" do
      guess = GoalInterpreter.rules("a job at a fintech")

      assert guess.kind == :role
      assert guess.target_ids == []
      assert guess.rationale =~ "add skills yourself"
    end
  end
end
