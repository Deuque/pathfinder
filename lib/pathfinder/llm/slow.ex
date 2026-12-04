defmodule Pathfinder.LLM.Slow do
  @moduledoc "`LLM_MODE=slow`: every call hangs, to demo the timeout path."

  @behaviour Pathfinder.LLM

  @impl true
  def complete(_request), do: Process.sleep(:infinity)
end
