defmodule Pathfinder.LLM.Gemini do
  @moduledoc "Google Gemini (free tier works), with the answer constrained by a JSON schema."

  @behaviour Pathfinder.LLM

  @base_url "https://generativelanguage.googleapis.com/v1beta/models/"

  @impl true
  def complete(%{system: system, prompt: prompt, schema: schema}) do
    config = Application.get_env(:pathfinder, __MODULE__, [])

    case config[:api_key] do
      key when key in [nil, ""] ->
        {:error, :no_api_key}

      key ->
        [
          url:
            @base_url <>
              Keyword.get(config, :model, "gemini-flash-lite-latest") <> ":generateContent",
          headers: [{"x-goog-api-key", key}],
          json: %{
            systemInstruction: %{parts: [%{text: system}]},
            contents: [%{role: "user", parts: [%{text: prompt}]}],
            generationConfig:
              %{responseMimeType: "application/json", responseJsonSchema: schema}
              |> put_thinking(config[:thinking])
          },
          receive_timeout: Keyword.get(config, :receive_timeout, 20_000),
          retry: false
        ]
        |> Keyword.merge(Keyword.get(config, :req_options, []))
        |> Req.post()
        |> handle_response()
    end
  end

  defp put_thinking(generation_config, nil), do: generation_config

  defp put_thinking(generation_config, thinking),
    do: Map.put(generation_config, :thinkingConfig, thinking)

  defp handle_response(
         {:ok, %Req.Response{status: 200, body: %{"candidates" => [candidate | _]}}}
       ) do
    with %{"content" => %{"parts" => parts}} <- candidate,
         text = Enum.map_join(parts, &Map.get(&1, "text", "")),
         {:ok, %{} = answer} <- JSON.decode(text) do
      {:ok, answer}
    else
      _ -> {:error, :invalid_json}
    end
  end

  defp handle_response({:ok, %Req.Response{status: 200}}), do: {:error, :refused}

  defp handle_response({:ok, %Req.Response{status: status}}), do: {:error, {:http_status, status}}

  defp handle_response({:error, exception}),
    do: {:error, {:transport, Exception.message(exception)}}
end
