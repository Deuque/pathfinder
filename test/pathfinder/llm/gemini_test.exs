defmodule Pathfinder.LLM.GeminiTest do
  use ExUnit.Case, async: true

  alias Pathfinder.LLM.Gemini

  @request %{
    feature: :interpret_goal,
    system: "system prompt",
    prompt: "Goal: Docker",
    schema: %{type: "object"},
    input: %{}
  }

  test "sends the schema and returns the decoded JSON answer" do
    Req.Test.stub(Gemini, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert Plug.Conn.get_req_header(conn, "x-goog-api-key") == ["test-not-a-real-key"]
      assert body["generationConfig"]["responseJsonSchema"] == %{"type" => "object"}

      Req.Test.json(conn, %{
        "candidates" => [%{"content" => %{"parts" => [%{"text" => ~s({"ok":true})}]}}]
      })
    end)

    assert Gemini.complete(@request) == {:ok, %{"ok" => true}}
  end

  test "reports a blocked answer with no candidates as refused" do
    Req.Test.stub(Gemini, &Req.Test.json(&1, %{"promptFeedback" => %{"blockReason" => "OTHER"}}))

    assert Gemini.complete(@request) == {:error, :refused}
  end
end
