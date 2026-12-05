defmodule Pathfinder.SkillGraph do
  @moduledoc """
  The read-only skill graph from `priv/skills.json`.

  A skill's `parent_id` is its prerequisite. The graph is loaded once at boot
  into `:persistent_term`; every other function is a pure read.
  """

  defmodule Skill do
    @moduledoc false
    @enforce_keys [:id, :name, :parent_id]
    defstruct @enforce_keys

    @type t :: %__MODULE__{id: pos_integer(), name: String.t(), parent_id: pos_integer() | nil}
  end

  @key {__MODULE__, :graph}

  @spec load!(Path.t()) :: :ok
  def load!(path \\ Application.app_dir(:pathfinder, "priv/skills.json")) do
    skills = path |> File.read!() |> JSON.decode!() |> Enum.map(&to_skill/1)
    by_id = Map.new(skills, &{&1.id, &1})

    for %Skill{parent_id: parent_id} = skill <- skills,
        parent_id != nil and not Map.has_key?(by_id, parent_id) do
      raise ArgumentError, "skill #{skill.id} (#{skill.name}) has unknown parent #{parent_id}"
    end

    children =
      skills
      |> Enum.group_by(& &1.parent_id)
      |> Map.new(fn {parent_id, kids} -> {parent_id, Enum.sort_by(kids, & &1.name)} end)

    :persistent_term.put(@key, %{by_id: by_id, children: children})
  end

  @spec all() :: [Skill.t()]
  def all, do: graph().by_id |> Map.values() |> Enum.sort_by(& &1.id)

  @spec get(pos_integer()) :: Skill.t() | nil
  def get(id), do: Map.get(graph().by_id, id)

  @spec ancestors(pos_integer()) :: [Skill.t()]
  def ancestors(id) do
    case get(id) do
      nil -> []
      %Skill{parent_id: parent_id} -> collect_ancestors(parent_id, [])
    end
  end

  @spec children(pos_integer()) :: [Skill.t()]
  def children(id), do: Map.get(graph().children, id, [])

  @spec search(String.t()) :: [Skill.t()]
  def search(query) do
    case query |> String.trim() |> String.downcase() do
      "" ->
        []

      term ->
        graph().by_id
        |> Map.values()
        |> Enum.filter(&String.contains?(String.downcase(&1.name), term))
        |> Enum.sort_by(&{match_rank(String.downcase(&1.name), term), &1.name})
    end
  end

  @doc "Skills named in the text as whole words. \"Vue\" also finds Vue.js."
  @spec mentioned_in(String.t()) :: [Skill.t()]
  def mentioned_in(text) do
    text = String.downcase(text)
    Enum.filter(all(), &mentions?(text, &1.name))
  end

  @spec get_by_name(String.t()) :: Skill.t() | nil
  def get_by_name(name), do: Enum.find(all(), &(&1.name == name))

  defp mentions?(text, name) do
    name = String.downcase(name)

    [name, String.replace_suffix(name, ".js", "")]
    |> Enum.uniq()
    |> Enum.any?(&Regex.match?(~r/(?<![a-z0-9])#{Regex.escape(&1)}(?![a-z0-9])/, text))
  end

  defp to_skill(%{"id" => id, "name" => name, "parent_id" => parent_id}),
    do: %Skill{id: id, name: name, parent_id: parent_id}

  defp collect_ancestors(nil, acc), do: acc

  defp collect_ancestors(id, acc) do
    %Skill{} = skill = Map.fetch!(graph().by_id, id)
    collect_ancestors(skill.parent_id, [skill | acc])
  end

  defp match_rank(term, term), do: 0
  defp match_rank(name, term), do: if(String.starts_with?(name, term), do: 1, else: 2)

  defp graph, do: :persistent_term.get(@key)
end
