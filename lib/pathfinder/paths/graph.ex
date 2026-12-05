defmodule Pathfinder.Paths.Graph do
  @moduledoc """
  The learning path as nodes and links for the skill map.

  Nodes come in reveal order: "you", the known skills the path builds on, then
  the steps. Each link is listed with whichever of its two ends appears later,
  so revealing batch by batch never draws a link to a missing node.
  """

  alias Pathfinder.{Gaps, SkillGraph}
  alias Pathfinder.Paths.{Path, Step}

  @you "you"

  @type batch :: %{node: map(), edges: [map()]}

  @spec build(Gaps.levels(), Path.t()) :: [batch()]
  def build(levels, %Path{steps: steps}) do
    known = for {id, level} <- levels, level >= Gaps.known_level(), into: MapSet.new(), do: id
    next = Enum.find(steps, &(&1.status == :todo))
    known_nodes = steps |> Enum.flat_map(&known_context(&1.skill_id, known)) |> Enum.uniq()

    nodes =
      [%{id: @you, label: "You", kind: "you"}] ++
        Enum.map(known_nodes, &known_node/1) ++
        Enum.map(steps, &step_node(&1, next))

    edges =
      Enum.map(known_nodes, &edge(@you, node_id(&1), "start", false)) ++
        Enum.flat_map(steps, &step_edges(&1, steps, known_nodes, next))

    batch(nodes, edges)
  end

  @doc "Known skills that share a parent with this one, so learning it builds on them."
  @spec known_siblings(pos_integer(), Gaps.levels()) :: [SkillGraph.Skill.t()]
  def known_siblings(skill_id, levels) do
    Enum.filter(siblings(skill_id), &(Map.get(levels, &1.id, 0) >= Gaps.known_level()))
  end

  @spec node_id(pos_integer()) :: String.t()
  def node_id(skill_id), do: "s#{skill_id}"

  defp known_context(skill_id, known) do
    %{parent_id: parent_id} = SkillGraph.get(skill_id)
    parent = if parent_id in known, do: [parent_id], else: []
    parent ++ for sibling <- siblings(skill_id), sibling.id in known, do: sibling.id
  end

  defp siblings(skill_id) do
    case SkillGraph.get(skill_id) do
      %{parent_id: nil} -> []
      %{parent_id: parent_id} -> Enum.reject(SkillGraph.children(parent_id), &(&1.id == skill_id))
    end
  end

  defp known_node(skill_id) do
    %{
      id: node_id(skill_id),
      label: SkillGraph.get(skill_id).name,
      kind: "known",
      skill_id: skill_id
    }
  end

  defp step_node(%Step{} = step, next) do
    %{
      id: node_id(step.skill_id),
      label: step_label(step),
      name: SkillGraph.get(step.skill_id).name,
      kind: "step",
      skill_id: step.skill_id,
      step_id: step.id,
      position: step.position,
      status: Atom.to_string(step.status),
      goal: step.reason == :target,
      next: next != nil and next.id == step.id
    }
  end

  defp step_label(%Step{status: :done, skill_id: id}), do: "✓ " <> SkillGraph.get(id).name
  defp step_label(%Step{position: n, skill_id: id}), do: "#{n}. " <> SkillGraph.get(id).name

  defp step_edges(%Step{skill_id: skill_id} = step, steps, known_nodes, next) do
    %{parent_id: parent_id} = SkillGraph.get(skill_id)
    lit = next != nil and next.id == step.id
    on_map = MapSet.new(known_nodes ++ Enum.map(steps, & &1.skill_id))

    from =
      if parent_id in on_map,
        do: edge(node_id(parent_id), node_id(skill_id), "prereq", lit),
        else: edge(@you, node_id(skill_id), "start", lit)

    transfers =
      for sibling <- siblings(skill_id), sibling.id in known_nodes do
        edge(node_id(sibling.id), node_id(skill_id), "transfer", false)
      end

    [from | transfers]
  end

  defp edge(source, target, kind, next) do
    %{id: "#{source}->#{target}", source: source, target: target, kind: kind, next: next}
  end

  defp batch(nodes, edges) do
    order = nodes |> Enum.with_index() |> Map.new(fn {node, index} -> {node.id, index} end)

    edges_by_node =
      Enum.group_by(edges, fn edge -> Enum.max_by([edge.source, edge.target], &order[&1]) end)

    Enum.map(nodes, &%{node: &1, edges: Map.get(edges_by_node, &1.id, [])})
  end
end
