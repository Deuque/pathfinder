defmodule Pathfinder.GapsTest do
  use ExUnit.Case, async: true

  alias Pathfinder.{Gaps, SkillGraph}

  @javascript 7
  @nodejs 33
  @nextjs 113
  @java 56
  @spring_boot 80
  @devops 177
  @kubernetes 88

  defp ids(items), do: items |> Enum.map(& &1.skill.id) |> Enum.sort()
  defp reasons(items), do: Map.new(items, &{&1.skill.id, &1.reason})

  test "a target is missing together with every prerequisite the user doesn't know" do
    gaps = Gaps.analyze(%{@javascript => 4}, [@nextjs], %{})

    assert reasons(gaps.missing) == %{@nodejs => :prerequisite, @nextjs => :target}
    assert ids(gaps.covered) == [@javascript]
  end

  test "a skill below the known level is still missing" do
    gaps = Gaps.analyze(%{@javascript => Gaps.known_level() - 1}, [@nextjs], %{})
    assert ids(gaps.missing) == [@javascript, @nodejs, @nextjs]
  end

  test "a shared prerequisite appears once, with the strongest reason" do
    gaps = Gaps.analyze(%{}, [@spring_boot, @java], %{})
    assert reasons(gaps.missing) == %{@java => :target, @spring_boot => :target}
  end

  test "a manually added skill brings its own prerequisites" do
    gaps = Gaps.analyze(%{}, [@java], %{@kubernetes => :add})

    assert reasons(gaps.missing) == %{
             @java => :target,
             @kubernetes => :added,
             @devops => :prerequisite
           }
  end

  test "a manual add wins over a known level" do
    gaps = Gaps.analyze(%{@java => 5}, [@spring_boot], %{@java => :add})
    assert ids(gaps.missing) == [@java, @spring_boot]
  end

  test "a manual remove wins over everything, even a target" do
    gaps = Gaps.analyze(%{}, [@nextjs], %{@nodejs => :remove, @nextjs => :remove})

    assert ids(gaps.missing) == [@javascript]
    assert ids(gaps.removed) == [@nodejs, @nextjs]
  end

  test "ids that are not in the graph are ignored" do
    assert Gaps.analyze(%{}, [999_999], %{123_456 => :add}).missing == []
  end

  test "with nothing known, any single target needs exactly itself and its ancestors" do
    for %{"id" => id} <-
          Application.app_dir(:pathfinder, "priv/skills.json") |> File.read!() |> JSON.decode!() do
      expected = Enum.sort([id | Enum.map(SkillGraph.ancestors(id), & &1.id)])
      assert ids(Gaps.analyze(%{}, [id], %{}).missing) == expected
    end
  end
end
