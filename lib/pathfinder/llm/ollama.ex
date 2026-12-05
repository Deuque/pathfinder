defmodule Pathfinder.LLM.Ollama do
  @moduledoc "A free model running locally in Ollama, with the answer constrained by a JSON schema."

  @behaviour Pathfinder.LLM

  @impl true
  def complete(%{system: system, prompt: prompt, schema: schema}) do
    config = Application.get_env(:pathfinder, __MODULE__, [])

    [
      url: Keyword.get(config, :url, "http://localhost:11434") <> "/api/chat",
      json: %{
        model: Keyword.get(config, :model, "qwen2.5:7b-instruct"),
        stream: false,
        format: schema,
        options: %{temperature: 0},
        messages: [%{role: "system", content: system}, %{role: "user", content: prompt}]
      },
      receive_timeout: Keyword.get(config, :receive_timeout, 60_000),
      retry: false
    ]
    |> Keyword.merge(Keyword.get(config, :req_options, []))
    |> Req.post()
    |> handle_response()
  end

  defp handle_response(
         {:ok, %Req.Response{status: 200, body: %{"message" => %{"content" => text}}}}
       ) do
    case JSON.decode(text) do
      {:ok, %{} = answer} -> {:ok, answer}
      _ -> {:error, :invalid_json}
    end
  end

  defp handle_response({:ok, %Req.Response{status: status}}), do: {:error, {:http_status, status}}

  defp handle_response({:error, exception}),
    do: {:error, {:transport, Exception.message(exception)}}
end
