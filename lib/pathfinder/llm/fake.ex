defmodule Pathfinder.LLM.Fake do
  @moduledoc """
  `LLM_MODE=fake`: answers instantly in the shape the real model would, so the
  AI path of the UI can be tried offline. Every answer is labelled as fake.
  """

  @behaviour Pathfinder.LLM

  alias Pathfinder.Agent.{GoalInterpreter, SkillExtractor, StepCoach}

  @impl true
  def complete(%{feature: :interpret_goal, input: %{text: text}}) do
    guess = GoalInterpreter.rules(text)

    {:ok,
     %{
       "kind" => Atom.to_string(guess.kind),
       "target_ids" => guess.target_ids,
       "rationale" => "[fake AI] " <> guess.rationale
     }}
  end

  def complete(%{feature: :coach_step, input: %{skill: skill}}) do
    sessions =
      for session <- StepCoach.rules(skill, []) do
        %{
          "title" => "[fake AI] " <> session.title,
          "minutes" => session.minutes,
          "task" => session.task,
          "self_check" => session.self_check
        }
      end

    {:ok, %{"sessions" => sessions}}
  end

  def complete(%{feature: :order_debate, input: %{verdict: verdict}}) do
    message =
      if verdict == "accept",
        do: "[fake AI] Sounds good, that order works.",
        else: "[fake AI] That would put a step before its prerequisite."

    {:ok, %{"verdict" => verdict, "message" => message}}
  end

  def complete(%{feature: :transfer_advice, input: %{skill: skill, known: known}}) do
    {:ok,
     %{
       "summary" => "[fake AI] #{hd(known).name} gives you a head start on #{skill.name}.",
       "carries_over" => ["core concepts"],
       "new_here" => ["#{skill.name}-specific tooling"]
     }}
  end

  def complete(%{feature: :extract_skills, input: %{prompt: prompt}}) do
    skills =
      for suggestion <- SkillExtractor.text_rules(prompt) do
        %{
          "skill_id" => suggestion.skill_id,
          "level" => suggestion.level,
          "years" => suggestion.years,
          "evidence" => "[fake AI] " <> suggestion.evidence
        }
      end

    {:ok, %{"skills" => skills}}
  end
end
