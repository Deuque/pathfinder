defmodule Pathfinder.LLM.OllamaTest do
  use ExUnit.Case, async: true

  alias Pathfinder.LLM.Ollama

  @request %{
    feature: :interpret_goal,
    system: "system prompt",
    prompt: "Goal: Docker",
    schema: %{type: "object"},
    input: %{}
  }

  test "sends the schema as the output format and returns the decoded JSON answer" do
    Req.Test.stub(Ollama, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert conn.request_path == "/api/chat"
      assert body["format"] == %{"type" => "object"}
      assert body["stream"] == false

      Req.Test.json(conn, %{"message" => %{"role" => "assistant", "content" => ~s({"ok":true})}})
    end)

    assert Ollama.complete(@request) == {:ok, %{"ok" => true}}
  end

  test "reports a server that isn't running as a transport error" do
    Req.Test.stub(Ollama, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, {:transport, _}} = Ollama.complete(@request)
  end
end
