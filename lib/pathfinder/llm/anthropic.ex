defmodule Pathfinder.LLM.Anthropic do
  @moduledoc "Claude over the Messages API, with the answer constrained by a JSON schema."

  @behaviour Pathfinder.LLM

  @url "https://api.anthropic.com/v1/messages"
  @model "claude-opus-5-5"
  @api_version "2026-10-21"

  @impl true
  def complete(%{system: system, prompt: prompt, schema: schema}) do
    config = Application.get_env(:pathfinder, __MODULE__, [])

    case config[:api_key] do
      key when key in [nil, ""] ->
        {:error, :no_api_key}

      key ->
        [
          url: @url,
          headers: [{"x-api-key", key}, {"anthropic-version", @api_version}],
          json: %{
            model: @model,
            max_tokens: 4096,
            system: system,
            messages: [%{role: "user", content: prompt}],
            output_config: %{effort: "low", format: %{type: "json_schema", schema: schema}}
          },
          receive_timeout: Keyword.get(config, :receive_timeout, 20_000),
          retry: false
        ]
        |> Keyword.merge(Keyword.get(config, :req_options, []))
        |> Req.post()
        |> handle_response()
    end
  end

  defp handle_response({:ok, %Req.Response{status: 200, body: %{"stop_reason" => "refusal"}}}),
    do: {:error, :refused}

  defp handle_response({:ok, %Req.Response{status: 200, body: %{"content" => content}}}) do
    with %{"text" => text} <- Enum.find(content, &(&1["type"] == "text")),
         {:ok, %{} = answer} <- JSON.decode(text) do
      {:ok, answer}
    else
      _ -> {:error, :invalid_json}
    end
  end

  defp handle_response({:ok, %Req.Response{status: status}}), do: {:error, {:http_status, status}}

  defp handle_response({:error, exception}),
    do: {:error, {:transport, Exception.message(exception)}}
end
