defmodule Pathfinder.AgentTest do
  use ExUnit.Case, async: false

  @moduletag :capture_log

  import Mox

  alias Pathfinder.Agent.{CircuitBreaker, GoalInterpreter, StepCoach}
  alias Pathfinder.LLM.Mock

  @java 56
  @spring_boot 80
  @postgresql 14
  @docker 13
  @nodejs 33

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    CircuitBreaker.reset()
    :ok
  end

  defp goal_answer(ids),
    do:
      {:ok,
       %{"kind" => "role", "target_ids" => ids, "rationale" => "Fintech backends run on the JVM."}}

  describe "goal interpreter" do
    test "uses the model's answer when it is valid" do
      expect(Mock, :complete, fn %{feature: :interpret_goal} ->
        goal_answer([@spring_boot, @postgresql])
      end)

      result = GoalInterpreter.interpret("backend role at a fintech")

      assert result.source == :ai
      assert result.notice == nil
      assert result.value.kind == :role
      assert result.value.target_ids == [@spring_boot, @postgresql]
    end

    test "drops skill ids that are not in the graph" do
      expect(Mock, :complete, fn _ -> goal_answer([@spring_boot, 424_242]) end)

      assert GoalInterpreter.interpret("backend").value.target_ids == [@spring_boot]
    end

    test "retries once when the answer is unusable, then accepts a good one" do
      Mock
      |> expect(:complete, fn _ -> goal_answer([424_242]) end)
      |> expect(:complete, fn _ -> goal_answer([@java]) end)

      assert %{source: :ai, value: %{target_ids: [@java]}} = GoalInterpreter.interpret("java")
    end

    test "falls back to rules after two malformed answers" do
      expect(Mock, :complete, 2, fn _ -> {:error, :invalid_json} end)

      result = GoalInterpreter.interpret("Spring Boot with PostgreSQL and Docker")

      assert result.source == :rules
      assert result.notice == "AI gave an unusable answer twice, using rules."
      assert Enum.sort(result.value.target_ids) == Enum.sort([@spring_boot, @postgresql, @docker])
    end

    test "falls back to rules on timeout without retrying" do
      expect(Mock, :complete, fn _ -> Process.sleep(:infinity) end)

      result = GoalInterpreter.interpret("Docker")

      assert %{source: :rules, notice: "AI took too long, using rules."} = result
      assert result.value.target_ids == [@docker]
    end

    test "falls back to rules on an API error without retrying" do
      expect(Mock, :complete, fn _ -> {:error, {:http_status, 529}} end)

      assert %{source: :rules, notice: "AI unavailable, using rules."} =
               GoalInterpreter.interpret("Docker")
    end

    test "falls back to rules when the adapter crashes" do
      expect(Mock, :complete, fn _ -> raise "boom" end)

      assert %{source: :rules} = GoalInterpreter.interpret("Docker")
    end

    test "says plainly when no API key is set" do
      expect(Mock, :complete, fn _ -> {:error, :no_api_key} end)

      assert GoalInterpreter.interpret("Docker").notice ==
               "AI is switched off here (no API key set up), so simple rules made this instead."
    end
  end

  test "after three failures in a row the model is skipped until the cool-down ends" do
    expect(Mock, :complete, 3, fn _ -> {:error, {:http_status, 500}} end)

    for _ <- 1..3, do: GoalInterpreter.interpret("Docker")

    assert %{source: :rules, notice: "AI paused after repeated failures, using rules."} =
             GoalInterpreter.interpret("Docker")
  end

  describe "step coach" do
    test "uses valid sessions from the model, keeping minutes in a sane range" do
      session = %{
        "title" => "Event loop",
        "minutes" => 90,
        "task" => "Trace it.",
        "self_check" => "Why?"
      }

      expect(Mock, :complete, fn %{feature: :coach_step} ->
        {:ok, %{"sessions" => [session, session]}}
      end)

      result = StepCoach.coach(@nodejs, [], "ship an API")

      assert result.source == :ai
      assert [%{title: "Event loop", minutes: 30}, _] = result.value
    end

    test "falls back to template sessions that build on a known sibling skill" do
      expect(Mock, :complete, 2, fn _ -> {:ok, %{"sessions" => []}} end)

      result = StepCoach.coach(@postgresql, [5], nil)

      assert result.source == :rules
      assert length(result.value) == 4
      assert hd(result.value).task =~ "Compare each idea with MySQL"
    end
  end

  describe "order debate" do
    alias Pathfinder.Agent.OrderDebate
    alias Pathfinder.Paths.Step

    @javascript 7

    setup do
      current = [
        %Step{id: 1, skill_id: @javascript, position: 1, status: :todo, reason: :prerequisite},
        %Step{id: 2, skill_id: @nodejs, position: 2, status: :todo, reason: :target}
      ]

      %{current: current, broken: Enum.reverse(current)}
    end

    test "uses the model's argument when it matches the rule verdict", %{current: c, broken: b} do
      expect(Mock, :complete, fn %{feature: :order_debate} ->
        {:ok, %{"verdict" => "reject", "message" => "Node.js runs JavaScript. Learn that first."}}
      end)

      assert %{source: :ai, value: %{verdict: :reject}} = OrderDebate.debate(c, b, @nodejs)
    end

    test "never lets the model accept a broken prerequisite", %{current: c, broken: b} do
      expect(Mock, :complete, 2, fn _ -> {:ok, %{"verdict" => "accept", "message" => "Sure!"}} end)

      result = OrderDebate.debate(c, b, @nodejs)

      assert result.source == :rules
      assert result.value.verdict == :reject
      assert result.value.message =~ "Node.js builds on JavaScript"
    end
  end

  describe "transfer advisor" do
    alias Pathfinder.Agent.TransferAdvisor

    @mysql 5

    test "lists what carries over and what is new" do
      expect(Mock, :complete, fn %{feature: :transfer_advice} ->
        {:ok,
         %{
           "summary" => "Most of your SQL transfers.",
           "carries_over" => ["joins", "indexes"],
           "new_here" => ["JSONB", "MVCC"]
         }}
      end)

      result = TransferAdvisor.advise(@postgresql, [Pathfinder.SkillGraph.get(@mysql)])

      assert %{source: :ai, value: %{carries_over: ["joins", "indexes"]}} = result
    end

    test "falls back to naming the related skill" do
      expect(Mock, :complete, fn _ -> {:error, :no_api_key} end)

      result = TransferAdvisor.advise(@postgresql, [Pathfinder.SkillGraph.get(@mysql)])

      assert result.source == :rules
      assert result.value.summary =~ "You know MySQL"
    end
  end
end
