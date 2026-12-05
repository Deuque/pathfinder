defmodule Pathfinder.Agent do
  @moduledoc """
  Runs one LLM feature safely.

  The call runs in a supervised task with a timeout, its answer is validated
  by the feature, an invalid answer gets one retry, and any failure falls back
  to the feature's deterministic rules with a notice the UI can show.
  """

  require Logger

  alias Pathfinder.Agent.CircuitBreaker

  defmodule Result do
    @moduledoc false
    @enforce_keys [:value, :source]
    defstruct [:value, :source, :notice]

    @type t :: %__MODULE__{value: term(), source: :ai | :rules, notice: String.t() | nil}
  end

  @type validator :: (map() -> {:ok, term()} | :error)

  @spec run(Pathfinder.LLM.request(), validator(), (-> term())) :: Result.t()
  def run(request, validate, fallback) do
    case attempt_with_retry(request, validate) do
      {:ok, value} ->
        %Result{value: value, source: :ai}

      {:error, reason} ->
        Logger.warning("agent #{request.feature} using rules: #{inspect(reason)}")
        %Result{value: fallback.(), source: :rules, notice: notice(reason)}
    end
  end

  defp attempt_with_retry(request, validate) do
    with {:error, :invalid_output} <- attempt(request, validate) do
      attempt(request, validate)
    end
  end

  defp attempt(request, validate) do
    if CircuitBreaker.open?() do
      {:error, :circuit_open}
    else
      result = request |> call() |> check(validate)
      record(result)
      result
    end
  end

  defp call(request) do
    task =
      Task.Supervisor.async_nolink(Pathfinder.TaskSupervisor, fn ->
        adapter().complete(request)
      end)

    case Task.yield(task, timeout()) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      {:exit, reason} -> {:error, {:crashed, reason}}
      nil -> {:error, :timeout}
    end
  end

  defp check({:ok, answer}, validate) do
    case validate.(answer) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, :invalid_output}
    end
  end

  defp check({:error, :invalid_json}, _validate), do: {:error, :invalid_output}
  defp check(error, _validate), do: error

  defp record({:ok, _}), do: CircuitBreaker.record(:ok)
  defp record({:error, :no_api_key}), do: :ok
  defp record({:error, _}), do: CircuitBreaker.record(:error)

  defp notice(:no_api_key),
    do: "AI is switched off here (no API key set up), so simple rules made this instead."

  defp notice(:timeout), do: "AI took too long, using rules."
  defp notice(:circuit_open), do: "AI paused after repeated failures, using rules."
  defp notice(:invalid_output), do: "AI gave an unusable answer twice, using rules."
  defp notice(_), do: "AI unavailable, using rules."

  defp adapter, do: config(:adapter)
  defp timeout, do: config(:timeout)

  defp config(key), do: :pathfinder |> Application.fetch_env!(__MODULE__) |> Keyword.fetch!(key)
end
