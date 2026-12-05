defmodule Pathfinder.GitHub do
  @moduledoc "Reads a developer's public repositories from the GitHub API. No token needed."

  @api "https://api.github.com"
  @max_repos 40

  @type repo :: %{
          name: String.t(),
          language: String.t() | nil,
          topics: [String.t()],
          description: String.t() | nil,
          pushed_at: String.t() | nil
        }

  @doc "Accepts `octocat`, `@octocat` or a profile link such as `https://github.com/octocat`."
  @spec username(String.t()) :: {:ok, String.t()} | :error
  def username(input) do
    name =
      input
      |> String.trim()
      |> String.replace(~r{^(https?://)?(www\.)?github\.com/}i, "")
      |> String.trim_leading("@")
      |> String.split(["/", "?", "#"])
      |> hd()

    if name =~ ~r/^[A-Za-z0-9][A-Za-z0-9-]{0,38}$/, do: {:ok, name}, else: :error
  end

  @doc "Public, non-fork repositories, most recently pushed first."
  @spec repos(String.t()) :: {:ok, [repo()]} | {:error, :not_found | :rate_limited | :unavailable}
  def repos(username) do
    [
      url: "#{@api}/users/#{username}/repos",
      params: [per_page: 100, sort: "pushed"],
      headers: [{"accept", "application/vnd.github+json"}, {"user-agent", "pathfinder-app"}],
      receive_timeout: 10_000,
      retry: false
    ]
    |> Keyword.merge(Application.get_env(:pathfinder, __MODULE__, [])[:req_options] || [])
    |> Req.get()
    |> handle_response()
  end

  defp handle_response({:ok, %Req.Response{status: 200, body: repos}}) when is_list(repos) do
    {:ok, repos |> Enum.reject(& &1["fork"]) |> Enum.take(@max_repos) |> Enum.map(&to_repo/1)}
  end

  defp handle_response({:ok, %Req.Response{status: 404}}), do: {:error, :not_found}

  defp handle_response({:ok, %Req.Response{status: status}}) when status in [403, 429],
    do: {:error, :rate_limited}

  defp handle_response(_response), do: {:error, :unavailable}

  defp to_repo(repo) do
    %{
      name: repo["name"],
      language: repo["language"],
      topics: repo["topics"] || [],
      description: repo["description"],
      pushed_at: repo["pushed_at"]
    }
  end
end
