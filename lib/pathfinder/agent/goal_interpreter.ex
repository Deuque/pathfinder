defmodule Pathfinder.Agent.GoalInterpreter do
  @moduledoc """
  Free-text goal ("backend role at a fintech") to a goal kind and target
  skills from the graph. Falls back to matching skill names in the text.
  """

  alias Pathfinder.{Agent, SkillGraph}

  @kinds ~w(role project stack)
  @max_targets 8

  @spec interpret(String.t()) :: Agent.Result.t()
  def interpret(text) do
    Agent.run(
      %{
        feature: :interpret_goal,
        system: system_prompt(),
        prompt: "Goal: #{text}",
        schema: schema(),
        input: %{text: text}
      },
      &validate/1,
      fn -> rules(text) end
    )
  end

  @spec validate(map()) :: {:ok, map()} | :error
  def validate(%{"kind" => kind, "target_ids" => ids, "rationale" => rationale})
      when kind in @kinds and is_list(ids) and is_binary(rationale) do
    case ids |> Enum.filter(&(is_integer(&1) and SkillGraph.get(&1) != nil)) |> Enum.uniq() do
      [] ->
        :error

      known ->
        {:ok,
         %{
           kind: String.to_existing_atom(kind),
           target_ids: Enum.take(known, @max_targets),
           rationale: rationale
         }}
    end
  end

  def validate(_answer), do: :error

  @spec rules(String.t()) :: map()
  def rules(text) do
    text = String.downcase(text)
    ids = for skill <- SkillGraph.all(), mentions?(text, skill.name), do: skill.id

    %{
      kind: guess_kind(text),
      target_ids: Enum.take(ids, @max_targets),
      rationale:
        if(ids == [],
          do: "No skill names found in your goal. Pick target skills yourself.",
          else: "Matched skill names mentioned in your goal."
        )
    }
  end

  defp mentions?(text, name) do
    name = String.downcase(name)

    [name, String.replace_suffix(name, ".js", "")]
    |> Enum.uniq()
    |> Enum.any?(&Regex.match?(~r/(?<![a-z0-9])#{Regex.escape(&1)}(?![a-z0-9])/, text))
  end

  defp guess_kind(text) do
    cond do
      text =~ ~r/\b(role|job|position|hire|hired|career)\b/ -> :role
      text =~ ~r/\b(build|ship|app|project|launch|make)\b/ -> :project
      true -> :stack
    end
  end

  defp system_prompt do
    catalog =
      Enum.map_join(SkillGraph.all(), "\n", fn skill ->
        case skill.parent_id do
          nil -> "#{skill.id}: #{skill.name}"
          parent_id -> "#{skill.id}: #{skill.name} (needs #{SkillGraph.get(parent_id).name})"
        end
      end)

    """
    You turn a developer's career or learning goal into target skills from a fixed catalog.

    Pick the 2 to #{@max_targets} most specific skills that the goal clearly calls for. Prerequisites are added automatically, so don't list a skill only because another one needs it. Choose kind "role" for a job or career goal, "project" for something to build, and "stack" for learning a technology. In the rationale, explain the choice to the developer in one or two plain sentences.

    Catalog (id: name):
    #{catalog}
    """
  end

  defp schema do
    %{
      type: "object",
      additionalProperties: false,
      required: ["kind", "target_ids", "rationale"],
      properties: %{
        kind: %{type: "string", enum: @kinds},
        target_ids: %{
          type: "array",
          items: %{type: "integer", enum: Enum.map(SkillGraph.all(), & &1.id)}
        },
        rationale: %{type: "string"}
      }
    }
  end
end
