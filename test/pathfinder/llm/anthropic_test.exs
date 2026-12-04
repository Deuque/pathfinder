defmodule Pathfinder.LLM.AnthropicTest do
  use ExUnit.Case, async: true

  alias Pathfinder.LLM.Anthropic

  @request %{
    feature: :interpret_goal,
    system: "system prompt",
    prompt: "Goal: Docker",
    schema: %{type: "object"},
    input: %{}
  }

  defp reply(conn, status, body), do: conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)

  test "sends the schema and returns the decoded JSON answer" do
    Req.Test.stub(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-not-a-real-key"]
      assert body["model"] == "claude-opus-5-5"

      assert body["output_config"]["format"] == %{
               "type" => "json_schema",
               "schema" => %{"type" => "object"}
             }

      reply(conn, 200, %{
        "stop_reason" => "end_turn",
        "content" => [
          %{"type" => "thinking", "thinking" => ""},
          %{"type" => "text", "text" => ~s({"ok":true})}
        ]
      })
    end)

    assert Anthropic.complete(@request) == {:ok, %{"ok" => true}}
  end

  test "reports text that is not a JSON object as invalid" do
    Req.Test.stub(Anthropic, fn conn ->
      reply(conn, 200, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => "{oops"}]
      })
    end)

    assert Anthropic.complete(@request) == {:error, :invalid_json}
  end

  test "reports a refusal" do
    Req.Test.stub(Anthropic, &reply(&1, 200, %{"stop_reason" => "refusal", "content" => []}))

    assert Anthropic.complete(@request) == {:error, :refused}
  end

  test "reports HTTP errors with their status" do
    Req.Test.stub(Anthropic, &reply(&1, 529, %{"type" => "error"}))

    assert Anthropic.complete(@request) == {:error, {:http_status, 529}}
  end
end
