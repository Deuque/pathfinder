defmodule Pathfinder.Agent.SkillExtractorTest do
  use ExUnit.Case, async: false

  @moduletag :capture_log

  import Mox

  alias Pathfinder.Agent.{CircuitBreaker, SkillExtractor}
  alias Pathfinder.LLM.Mock
  alias Pathfinder.SkillGraph

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    CircuitBreaker.reset()
    :ok
  end

  defp names(suggestions),
    do: Enum.map(suggestions, &{SkillGraph.get(&1.skill_id).name, &1.level})

  test "GitHub rules turn main languages into skills, more repositories meaning a higher level" do
    repos =
      for language <- ["Go", "Go", "Go", "Go", "Go", "TypeScript", "TypeScript", "Shell", nil],
          do: %{name: "r", language: language, topics: [], description: nil, pushed_at: nil}

    repos = [%{hd(repos) | language: nil, topics: ["spring-boot"]} | repos]

    assert names(SkillExtractor.github_rules(repos)) == [
             {"Golang", 4},
             {"TypeScript", 3},
             {"Bash", 2},
             {"Spring Boot", 2}
           ]
  end

  test "keeps the model's skills that are in the graph and drops the rest" do
    expect(Mock, :complete, fn %{feature: :extract_skills} ->
      {:ok,
       %{
         "skills" => [
           %{"skill_id" => 7, "level" => 9, "years" => 5, "evidence" => "5 years of React apps"},
           %{"skill_id" => 424_242, "level" => 3, "years" => 1, "evidence" => "made up"}
         ]
       }}
    end)

    result = SkillExtractor.from_text("Five years building React apps in JavaScript")

    assert result.source == :ai
    assert result.value == [%{skill_id: 7, level: 5, years: 5, evidence: "5 years of React apps"}]
  end

  test "a skill the evidence says was only tried is capped at level 2" do
    expect(Mock, :complete, fn %{feature: :extract_skills} ->
      {:ok,
       %{
         "skills" => [
           %{"skill_id" => 13, "level" => 3, "years" => 0, "evidence" => "Has tried Docker"},
           %{"skill_id" => 7, "level" => 4, "years" => 3, "evidence" => "Uses it every day"}
         ]
       }}
    end)

    result = SkillExtractor.from_text("I have tried Docker and use JavaScript every day.")

    assert Enum.map(result.value, &{&1.skill_id, &1.level}) == [{13, 2}, {7, 4}]
  end

  test "falls back to skill names in the text when the model is unavailable" do
    expect(Mock, :complete, fn _ -> {:error, :no_api_key} end)

    result = SkillExtractor.from_text("I use Docker and PostgreSQL every day.")

    assert result.source == :rules
    assert names(result.value) |> Enum.sort() == [{"Docker", 3}, {"PostgreSQL", 3}]
  end
end
