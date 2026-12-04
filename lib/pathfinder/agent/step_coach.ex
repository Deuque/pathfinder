defmodule Pathfinder.Agent.StepCoach do
  @moduledoc """
  Splits one learning step into ~20-minute sessions, each with a concrete
  task and a self-check. Falls back to template sessions.
  """

  alias Pathfinder.{Agent, SkillGraph}
  alias Pathfinder.SkillGraph.Skill

  @min_sessions 2
  @max_sessions 5

  @type session :: %{
          title: String.t(),
          minutes: pos_integer(),
          task: String.t(),
          self_check: String.t()
        }

  @doc "`known_ids` are skills the developer already knows; `goal` is their goal text."
  @spec coach(pos_integer(), [pos_integer()], String.t() | nil) :: Agent.Result.t()
  def coach(skill_id, known_ids, goal) do
    skill = SkillGraph.get(skill_id)
    known = known_ids |> Enum.map(&SkillGraph.get/1) |> Enum.reject(&is_nil/1)

    Agent.run(
      %{
        feature: :coach_step,
        system: system_prompt(),
        prompt: prompt(skill, known, goal),
        schema: schema(),
        input: %{skill: skill}
      },
      &validate/1,
      fn -> rules(skill, known) end
    )
  end

  @spec validate(map()) :: {:ok, [session()]} | :error
  def validate(%{"sessions" => sessions})
      when is_list(sessions) and length(sessions) in @min_sessions..@max_sessions do
    sessions
    |> Enum.map(&validate_session/1)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, session}, {:ok, acc} -> {:cont, {:ok, [session | acc]}}
      :error, _acc -> {:halt, :error}
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      :error -> :error
    end
  end

  def validate(_answer), do: :error

  defp validate_session(%{"title" => t, "minutes" => m, "task" => task, "self_check" => check})
       when is_integer(m) and t != "" and task != "" and check != "" and
              is_binary(t) and is_binary(task) and is_binary(check) do
    {:ok, %{title: t, minutes: m |> max(10) |> min(30), task: task, self_check: check}}
  end

  defp validate_session(_session), do: :error

  @spec rules(Skill.t(), [Skill.t()]) :: [session()]
  def rules(%Skill{name: name} = skill, known) do
    [
      %{
        title: "What #{name} is for",
        minutes: 20,
        task:
          "Skim the official getting-started guide for #{name} and write down the three ideas it relies on most." <>
            transfer_hint(skill, known),
        self_check: "Can you say in two sentences when you would pick #{name}?"
      },
      %{
        title: "First hands-on with #{name}",
        minutes: 20,
        task: "Follow a beginner tutorial until a minimal #{name} example runs on your machine.",
        self_check: "Can you change one thing on purpose and predict what happens?"
      },
      %{
        title: "Build something small",
        minutes: 20,
        task: "Build one tiny feature with #{name} that moves you toward your goal.",
        self_check: "Could you rebuild it without the tutorial open?"
      },
      %{
        title: "Teach it back",
        minutes: 20,
        task: "Write a short note explaining #{name} to a teammate, including one pitfall.",
        self_check: "Did you name a pitfall you actually hit?"
      }
    ]
  end

  defp transfer_hint(%Skill{parent_id: nil}, _known), do: ""

  defp transfer_hint(%Skill{id: id, parent_id: parent_id}, known) do
    case Enum.find(known, &(&1.parent_id == parent_id and &1.id != id)) do
      nil -> ""
      sibling -> " Compare each idea with #{sibling.name}, which you already know."
    end
  end

  defp system_prompt do
    """
    You coach a working developer through one learning step. Split the step into #{@min_sessions} to #{@max_sessions} focused sessions of about 20 minutes each (10 to 30). Each session has a short title, a concrete hands-on task, and a self-check question the developer can answer honestly. Build on what they already know and skip what it makes redundant. Keep every field to one or two sentences.
    """
  end

  defp prompt(%Skill{} = skill, known, goal) do
    prerequisite =
      case skill.parent_id do
        nil -> "none"
        parent_id -> SkillGraph.get(parent_id).name
      end

    """
    Step to learn: #{skill.name} (prerequisite: #{prerequisite})
    Already known: #{if known == [], do: "nothing listed", else: Enum.map_join(known, ", ", & &1.name)}
    Goal: #{goal || "not given"}
    """
  end

  defp schema do
    session = %{
      type: "object",
      additionalProperties: false,
      required: ["title", "minutes", "task", "self_check"],
      properties: %{
        title: %{type: "string"},
        minutes: %{type: "integer"},
        task: %{type: "string"},
        self_check: %{type: "string"}
      }
    }

    %{
      type: "object",
      additionalProperties: false,
      required: ["sessions"],
      properties: %{sessions: %{type: "array", items: session}}
    }
  end
end
