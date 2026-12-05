defmodule Pathfinder.GitHubTest do
  use ExUnit.Case, async: true

  alias Pathfinder.GitHub

  test "reads a username from a profile link, an @handle or a bare name" do
    for input <- ["https://github.com/ada-l/", "github.com/ada-l?tab=repos", "@ada-l", " ada-l "] do
      assert GitHub.username(input) == {:ok, "ada-l"}
    end

    assert GitHub.username("https://linkedin.com/in/ada") == :error
  end

  test "returns public repositories without forks" do
    Req.Test.stub(GitHub, fn conn ->
      assert conn.request_path == "/users/ada-l/repos"

      Req.Test.json(conn, [
        %{"name" => "api", "language" => "Go", "topics" => ["docker"], "fork" => false},
        %{"name" => "forked", "language" => "Rust", "fork" => true}
      ])
    end)

    assert {:ok, [%{name: "api", language: "Go", topics: ["docker"]}]} = GitHub.repos("ada-l")
  end

  test "tells a missing user apart from rate limiting" do
    Req.Test.stub(GitHub, &Plug.Conn.send_resp(&1, 404, ""))
    assert GitHub.repos("nobody") == {:error, :not_found}

    Req.Test.stub(GitHub, &Plug.Conn.send_resp(&1, 403, ""))
    assert GitHub.repos("nobody") == {:error, :rate_limited}
  end
end
