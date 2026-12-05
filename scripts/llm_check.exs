# Times one goal suggestion against the configured model, with long timeouts,
# and prints what came back. The app server doesn't need to be stopped.
#
#   LLM_MODE=gemini GEMINI_API_KEY=... mix run scripts/llm_check.exs "Cyber security engineer"

alias Pathfinder.Agent.GoalInterpreter
alias Pathfinder.LLM.Gemini

goal = List.first(System.argv(), "Backend developer at a fintech")
agent = Application.fetch_env!(:pathfinder, Pathfinder.Agent)
Application.put_env(:pathfinder, Pathfinder.Agent, Keyword.put(agent, :timeout, 120_000))

for adapter <- [Gemini, Pathfinder.LLM.Anthropic, Pathfinder.LLM.Ollama] do
  config = Application.get_env(:pathfinder, adapter, [])
  Application.put_env(:pathfinder, adapter, Keyword.put(config, :receive_timeout, 110_000))
end

variants =
  if agent[:adapter] == Gemini do
    config = Application.fetch_env!(:pathfinder, Gemini)

    %{body: info} =
      Req.get!(
        "https://generativelanguage.googleapis.com/v1beta/models/" <> config[:model],
        headers: [{"x-goog-api-key", config[:api_key]}],
        retry: false
      )

    IO.puts(
      "Google says #{config[:model]} is: #{inspect(Map.take(info, ["name", "displayName", "version", "thinking"]))}"
    )

    [nil, %{thinkingBudget: 0}, %{thinkingLevel: "low"}, %{thinkingLevel: "minimal"}]
  else
    [nil]
  end

for thinking <- variants do
  if agent[:adapter] == Gemini do
    config = Application.fetch_env!(:pathfinder, Gemini)
    Application.put_env(:pathfinder, Gemini, Keyword.put(config, :thinking, thinking))
  end

  {micros, result} = :timer.tc(fn -> GoalInterpreter.interpret(goal) end)
  skills = Enum.map_join(result.value.target_ids, ", ", &Pathfinder.SkillGraph.get(&1).name)

  IO.puts("""

  Thinking setting: #{inspect(thinking)}
  Took #{div(micros, 1000)} ms, source: #{result.source}, notice: #{inspect(result.notice)}
  Skills: #{skills}
  """)
end
