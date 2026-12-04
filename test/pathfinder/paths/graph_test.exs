defmodule Pathfinder.Paths.GraphTest do
  use ExUnit.Case, async: true

  alias Pathfinder.Paths.{Graph, Path, Step}

  @javascript 7
  @nodejs 33
  @nextjs 113
  @mysql 5
  @postgresql 14

  defp path(steps) do
    %Path{
      steps:
        for {{skill_id, status, reason}, position} <- Enum.with_index(steps, 1) do
          %Step{
            id: position,
            skill_id: skill_id,
            position: position,
            status: status,
            reason: reason
          }
        end
    }
  end

  defp node_ids(batches), do: Enum.map(batches, & &1.node.id)
  defp edges(batches), do: batches |> Enum.flat_map(& &1.edges) |> Map.new(&{&1.id, &1})

  test "reveals you, then known skills the path builds on, then the steps in order" do
    batches =
      Graph.build(
        %{@javascript => 4, @mysql => 3},
        path([
          {@postgresql, :todo, :target},
          {@nodejs, :done, :prerequisite},
          {@nextjs, :todo, :target}
        ])
      )

    assert node_ids(batches) == ["you", "s5", "s7", "s14", "s33", "s113"]
  end

  test "links prerequisites solidly, known siblings as transfers, and roots to you" do
    edges =
      Graph.build(%{@mysql => 3}, path([{@postgresql, :todo, :target}]))
      |> edges()

    assert %{kind: "start"} = edges["you->s5"]
    assert %{kind: "transfer"} = edges["s5->s14"]
    assert %{kind: "start"} = edges["you->s14"]
  end

  test "marks the next step and lights the link into it" do
    batches =
      Graph.build(
        %{@javascript => 4},
        path([{@nodejs, :done, :prerequisite}, {@nextjs, :todo, :target}])
      )

    next_node = Enum.find(batches, &(&1.node.id == "s113")).node
    assert %{next: true, goal: true, status: "todo"} = next_node
    assert %{kind: "prereq", next: true} = edges(batches)["s33->s113"]
    assert %{next: false} = edges(batches)["s7->s33"]
  end

  test "a link arrives with whichever end is revealed later, even after a reorder" do
    batches =
      Graph.build(%{}, path([{@nodejs, :todo, :target}, {@javascript, :todo, :prerequisite}]))

    js_batch = Enum.find(batches, &(&1.node.id == "s7"))
    assert Enum.any?(js_batch.edges, &(&1.id == "s7->s33"))
  end
end
