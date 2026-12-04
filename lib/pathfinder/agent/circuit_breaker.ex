defmodule Pathfinder.Agent.CircuitBreaker do
  @moduledoc """
  Stops calling the LLM for a cool-down period after several failures in a
  row, so a broken or slow provider costs one timeout, not one per click.
  """

  use GenServer

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @spec open?() :: boolean()
  def open?, do: GenServer.call(__MODULE__, :open?)

  @spec record(:ok | :error) :: :ok
  def record(outcome) when outcome in [:ok, :error], do: GenServer.cast(__MODULE__, outcome)

  @spec reset() :: :ok
  def reset, do: GenServer.call(__MODULE__, :reset)

  @impl true
  def init(_opts) do
    config = Application.get_env(:pathfinder, __MODULE__, [])

    {:ok,
     %{
       failures: 0,
       open_until: nil,
       threshold: Keyword.get(config, :threshold, 3),
       cooldown_ms: Keyword.get(config, :cooldown_ms, 60_000)
     }}
  end

  @impl true
  def handle_call(:open?, _from, state) do
    open = state.open_until != nil and now() < state.open_until
    {:reply, open, state}
  end

  def handle_call(:reset, _from, state),
    do: {:reply, :ok, %{state | failures: 0, open_until: nil}}

  @impl true
  def handle_cast(:ok, state), do: {:noreply, %{state | failures: 0, open_until: nil}}

  def handle_cast(:error, %{failures: failures} = state) do
    failures = failures + 1

    open_until =
      if failures >= state.threshold, do: now() + state.cooldown_ms, else: state.open_until

    {:noreply, %{state | failures: failures, open_until: open_until}}
  end

  defp now, do: System.monotonic_time(:millisecond)
end
