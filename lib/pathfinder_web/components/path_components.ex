defmodule PathfinderWeb.PathComponents do
  @moduledoc "Small building blocks shared by the profile screens."

  use Phoenix.Component

  import PathfinderWeb.CoreComponents, only: [icon: 1]

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :class, :string, default: nil
  slot :actions
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <section
      id={@id}
      class={["rounded-2xl border border-base-300 bg-base-100 p-5 shadow-sm", @class]}
    >
      <div class="mb-4 flex items-start justify-between gap-3">
        <div>
          <h2 class="text-base font-semibold">{@title}</h2>
          <p :if={@subtitle} class="text-sm text-base-content/60">{@subtitle}</p>
        </div>
        {render_slot(@actions)}
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "Shows whether a result came from the AI or from the rule-based fallback, and why."
  attr :id, :string, required: true
  attr :result, :map, required: true

  def source_badge(assigns) do
    ~H"""
    <div id={@id} class="flex flex-wrap items-center gap-2 text-xs">
      <span
        :if={@result.source == :ai}
        class="inline-flex items-center gap-1 rounded-full bg-violet-600 px-2 py-0.5 font-semibold text-white"
      >
        <.icon name="hero-sparkles-mini" class="size-3" /> AI
      </span>
      <span
        :if={@result.source == :rules}
        class="inline-flex items-center gap-1 rounded-full bg-slate-600 px-2 py-0.5 font-semibold text-white"
      >
        <.icon name="hero-cog-6-tooth-mini" class="size-3" /> Rules
      </span>
      <span
        :if={@result.notice}
        class="rounded-md bg-amber-100 px-2 py-0.5 font-medium text-amber-900"
        role="status"
      >
        {@result.notice}
      </span>
    </div>
    """
  end

  attr :reason, :atom, required: true

  def reason_badge(assigns) do
    ~H"""
    <span class={[
      "rounded-full px-2 py-0.5 text-xs font-medium",
      @reason == :target && "bg-yellow-200 text-yellow-900",
      @reason == :added && "bg-sky-100 text-sky-900",
      @reason == :prerequisite && "bg-base-200 text-base-content/70"
    ]}>
      {reason_label(@reason)}
    </span>
    """
  end

  def reason_label(:target), do: "Goal"
  def reason_label(:added), do: "You added"
  def reason_label(:prerequisite), do: "Prerequisite"

  attr :level, :integer, required: true

  def level_dots(assigns) do
    ~H"""
    <span class="inline-flex gap-0.5" aria-label={"level #{@level} of 5"}>
      <span
        :for={n <- 1..5}
        class={["size-2 rounded-full", n <= @level && "bg-primary", n > @level && "bg-base-300"]}
      />
    </span>
    """
  end
end
