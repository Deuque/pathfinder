defmodule Pathfinder.Agent.TransferAdvisor do
  @moduledoc """
  Explains how skills the developer already knows shorten a step: what
  carries over (skim it) and what is genuinely new (focus there). Falls back
  to a plain note naming the related skills.
  """

  alias Pathfinder.{Agent, SkillGraph}
  alias Pathfinder.SkillGraph.Skill

  @max_items 4

  @spec advise(pos_integer(), [Skill.t()]) :: Agent.Result.t()
  def advise(skill_id, [_ | _] = known_related) do
    skill = SkillGraph.get(skill_id)

    Agent.run(
      %{
        feature: :transfer_advice,
        system: system_prompt(),
        prompt: """
        Step to learn: #{skill.name}
        Related skills the developer already knows: #{Enum.map_join(known_related, ", ", & &1.name)}
        """,
        schema: schema(),
        input: %{skill: skill, known: known_related}
      },
      &validate/1,
      fn -> rules(skill, known_related) end
    )
  end

  @spec validate(map()) :: {:ok, map()} | :error
  def validate(%{"summary" => summary, "carries_over" => carries, "new_here" => new})
      when is_binary(summary) and summary != "" and is_list(carries) and is_list(new) do
    if Enum.all?(carries ++ new, &(is_binary(&1) and &1 != "")) do
      {:ok,
       %{
         summary: summary,
         carries_over: Enum.take(carries, @max_items),
         new_here: Enum.take(new, @max_items)
       }}
    else
      :error
    end
  end

  def validate(_answer), do: :error

  @spec rules(Skill.t(), [Skill.t()]) :: map()
  def rules(%Skill{name: name}, known_related) do
    known = Enum.map_join(known_related, " and ", & &1.name)

    %{
      summary:
        "You know #{known}, a close relative of #{name}. Skim the parts that work the same and spend your time on what's different.",
      carries_over: [],
      new_here: []
    }
  end

  defp system_prompt do
    """
    You help a developer learn a new skill faster by building on a closely related skill they already know. Reply with a one or two sentence summary of how much of their existing knowledge transfers, then up to #{@max_items} short concrete items that carry over (they can skim these) and up to #{@max_items} short items that are genuinely new or different (they should focus here). Each item is a few words, not a sentence. Be specific to the two technologies.
    """
  end

  defp schema do
    list = %{type: "array", items: %{type: "string"}}

    %{
      type: "object",
      additionalProperties: false,
      required: ["summary", "carries_over", "new_here"],
      properties: %{summary: %{type: "string"}, carries_over: list, new_here: list}
    }
  end
end
