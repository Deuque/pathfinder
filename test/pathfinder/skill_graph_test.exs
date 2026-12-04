defmodule Pathfinder.SkillGraphTest do
  use ExUnit.Case, async: true

  alias Pathfinder.SkillGraph
  alias Pathfinder.SkillGraph.Skill

  @source Application.app_dir(:pathfinder, "priv/skills.json") |> File.read!() |> JSON.decode!()

  defp names(skills), do: Enum.map(skills, & &1.name)

  test "every skill in skills.json is loaded with its name and prerequisite" do
    assert length(@source) == 100

    for %{"id" => id, "name" => name, "parent_id" => parent_id} <- @source do
      assert %Skill{id: ^id, name: ^name, parent_id: ^parent_id} = SkillGraph.get(id)
    end
  end

  test "unknown ids return nothing instead of raising" do
    assert SkillGraph.get(999_999) == nil
    assert SkillGraph.ancestors(999_999) == []
    assert SkillGraph.children(999_999) == []
  end

  describe "ancestors/1" do
    test "lists prerequisites root first" do
      assert SkillGraph.ancestors(113) |> names() == ["JavaScript", "Node.js"]
    end

    test "a root skill has no prerequisites" do
      assert SkillGraph.ancestors(7) == []
    end

    test "every chain ends at a root" do
      for %{"id" => id} <- @source do
        case SkillGraph.ancestors(id) do
          [] -> assert SkillGraph.get(id).parent_id == nil
          [root | _] -> assert root.parent_id == nil
        end
      end
    end
  end

  test "children/1 lists direct dependents sorted by name" do
    assert SkillGraph.children(33) |> names() == ["Express.js", "Nest.js", "Next.js"]
  end

  describe "search/1" do
    test "ranks exact, then prefix, then substring matches" do
      assert SkillGraph.search("sql") |> names() ==
               ["SQL", "SQLite", "MSSQL", "MySQL", "NoSQL", "PostgreSQL"]
    end

    test "ignores case and surrounding whitespace" do
      assert SkillGraph.search("  REACT ") |> names() == ["React Native", "React.js"]
    end

    test "a blank query matches nothing" do
      assert SkillGraph.search("   ") == []
    end
  end

  @tag :tmp_dir
  test "load!/1 refuses a graph with a dangling prerequisite", %{tmp_dir: dir} do
    path = Path.join(dir, "skills.json")
    File.write!(path, JSON.encode!([%{id: 1, name: "Orphan", parent_id: 42}]))

    assert_raise ArgumentError, ~r/unknown parent 42/, fn -> SkillGraph.load!(path) end
  end
end
