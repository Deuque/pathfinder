defmodule Pathfinder.LLM.Failing do
  @moduledoc "`LLM_MODE=fail`: every call errors at once, to demo the rule-based fallback."

  @behaviour Pathfinder.LLM

  @impl true
  def complete(_request), do: {:error, :forced_failure}
end
