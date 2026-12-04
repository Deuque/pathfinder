defmodule Pathfinder.Agent.OrderDebate do
  @moduledoc """
  Answers a proposed reordering of the path. The prerequisite rules decide the
  verdict; the model argues it in plain words. An answer whose verdict
  disagrees with the rules is invalid, so the model can't wave a broken
  prerequisite through.
  """

  alias Pathfinder.{Agent, Paths, SkillGraph}
  alias Pathfinder.Paths.Step

  @spec debate([Step.t()], [Step.t()], pos_integer()) :: Agent.Result.t()
  def debate(current, proposed, moved_skill_id) do
    conflicts = Paths.conflicts(proposed)
    verdict = if conflicts == [], do: "accept", else: "reject"

    Agent.run(
      %{
        feature: :order_debate,
        system: system_prompt(),
        prompt: prompt(current, proposed, moved_skill_id, conflicts),
        schema: schema(),
        input: %{verdict: verdict}
      },
      &validate(&1, verdict),
      fn -> rules(proposed, moved_skill_id, conflicts) end
    )
  end

  @spec validate(map(), String.t()) :: {:ok, map()} | :error
  def validate(%{"verdict" => verdict, "message" => message}, verdict)
      when is_binary(message) and message != "" do
    {:ok, %{verdict: String.to_existing_atom(verdict), message: message}}
  end

  def validate(_answer, _verdict), do: :error

  @spec rules([Step.t()], pos_integer(), list()) :: map()
  def rules(proposed, moved_skill_id, []) do
    position = Enum.find_index(proposed, &(&1.skill_id == moved_skill_id)) + 1

    %{
      verdict: :accept,
      message:
        "Fine by me: no prerequisite breaks. #{name(moved_skill_id)} is now step #{position}."
    }
  end

  def rules(_proposed, _moved_skill_id, conflicts) do
    reasons =
      Enum.map_join(conflicts, " ", fn {skill, prerequisite} ->
        "#{skill.name} builds on #{prerequisite.name}, which would still be ahead of it."
      end)

    %{
      verdict: :reject,
      message: "I'd keep the order. #{reasons} Finish or mark it done first, then move it."
    }
  end

  defp name(skill_id), do: SkillGraph.get(skill_id).name

  defp system_prompt do
    """
    You are a learning coach replying to a developer who wants to reorder their learning path. A rule check has already decided the verdict; you must return exactly that verdict. Write a short, friendly reply (2 to 3 sentences) that argues it: when rejecting, name the prerequisite that would break and what to do instead; when accepting, agree and add one practical tip about the new order, or a caution if the new order is unusual but allowed.
    """
  end

  defp prompt(current, proposed, moved_skill_id, conflicts) do
    """
    Moved step: #{name(moved_skill_id)}
    Current order: #{order_line(current)}
    Proposed order: #{order_line(proposed)}
    Rule check: #{if conflicts == [], do: "no prerequisite breaks", else: conflict_line(conflicts)}
    Verdict you must return: #{if conflicts == [], do: "accept", else: "reject"}
    """
  end

  defp order_line(steps) do
    Enum.map_join(steps, " → ", fn step ->
      suffix = if step.status == :done, do: " (done)", else: ""
      name(step.skill_id) <> suffix
    end)
  end

  defp conflict_line(conflicts) do
    Enum.map_join(conflicts, "; ", fn {skill, prerequisite} ->
      "#{skill.name} would come before its prerequisite #{prerequisite.name}"
    end)
  end

  defp schema do
    %{
      type: "object",
      additionalProperties: false,
      required: ["verdict", "message"],
      properties: %{
        verdict: %{type: "string", enum: ["accept", "reject"]},
        message: %{type: "string"}
      }
    }
  end
end
