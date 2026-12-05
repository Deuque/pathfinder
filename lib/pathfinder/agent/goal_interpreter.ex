defmodule Pathfinder.Agent.GoalInterpreter do
  @moduledoc """
  Free-text goal ("backend role at a fintech") to a goal kind and target
  skills from the graph. Falls back to matching skill names in the text.
  """

  alias Pathfinder.{Agent, SkillGraph}

  @kinds ~w(role project stack)
  @max_targets 8

  @role_skills [
    {~r/\b(back[- ]?end|server[- ]side|api developer)\b/,
     ["Node.js", "REST API", "PostgreSQL", "Docker"]},
    {~r/\b(front[- ]?end|web developer|ui developer)\b/,
     ["React.js", "TypeScript", "CSS", "Tailwind"]},
    {~r/\bfull[- ]?stack\b/, ["React.js", "Node.js", "TypeScript", "PostgreSQL"]},
    {~r/\b(mobile|ios|android|app developer)\b/, ["React Native", "Flutter"]},
    {~r/\b(devops|cloud|sre|platform engineer|infrastructure)\b/,
     ["Docker", "Kubernetes", "Terraform", "GitHub Actions"]},
    {~r/\b(data engineer|data pipelines?)\b/, ["Python", "SQL", "Data Engineering"]},
    {~r/\b(data analy|data scien|analyst)/, ["Python", "Pandas", "SQL", "Data Analytics"]},
    {~r/\b(machine learning|ml engineer|ai engineer|llm|ai apps?)\b/,
     ["Python", "Machine Learning", "AI Engineering", "RAG"]},
    {~r/\b(qa|tester|testing|test automation)\b/, ["Automation Testing", "Playwright", "Cypress"]}
  ]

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
    named = for skill <- SkillGraph.all(), mentions?(text, skill.name), do: skill.id
    by_role = role_skill_ids(text)
    ids = Enum.uniq(named ++ by_role)

    %{
      kind: guess_kind(text),
      target_ids: Enum.take(ids, @max_targets),
      rationale: rules_rationale(named, by_role)
    }
  end

  defp role_skill_ids(text) do
    for {pattern, names} <- @role_skills, text =~ pattern, name <- names do
      Enum.find(SkillGraph.all(), &(&1.name == name)).id
    end
  end

  defp rules_rationale([], []),
    do:
      "I couldn't spot a role or a technology in your goal. Try naming one (for example \"backend developer\" or \"React\"), or add skills yourself below."

  defp rules_rationale(_named, []), do: "These are the technologies your goal mentions."

  defp rules_rationale(_named, _by_role),
    do:
      "A typical starting set for the kind of role your goal describes. Remove any you don't want."

  defp mentions?(text, name) do
    name = String.downcase(name)

    [name, String.replace_suffix(name, ".js", "")]
    |> Enum.uniq()
    |> Enum.any?(&Regex.match?(~r/(?<![a-z0-9])#{Regex.escape(&1)}(?![a-z0-9])/, text))
  end

  defp guess_kind(text) do
    cond do
      text =~ ~r/\b(role|job|position|hire|hired|career|become|developer|engineer)\b/ -> :role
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
