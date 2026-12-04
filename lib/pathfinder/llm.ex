defmodule Pathfinder.LLM do
  @moduledoc """
  The boundary to a language model. Adapters return the model's JSON answer,
  already decoded, or an error. They never validate meaning; `Pathfinder.Agent`
  does that.
  """

  @type request :: %{
          required(:feature) => atom(),
          required(:system) => String.t(),
          required(:prompt) => String.t(),
          required(:schema) => map(),
          required(:input) => map()
        }

  @callback complete(request()) :: {:ok, map()} | {:error, term()}
end
