defmodule PathfinderWeb.PathComponents do
  @moduledoc "Small building blocks shared by the profile screens."

  use Phoenix.Component

  import PathfinderWeb.CoreComponents, only: [icon: 1]

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :icon, :string, default: nil
  attr :class, :string, default: nil
  slot :actions
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <section id={@id} class={["surface rounded-3xl p-5 sm:p-6", @class]}>
      <div class="mb-4 flex items-start justify-between gap-3">
        <div class="flex items-start gap-3">
          <span
            :if={@icon}
            class="grid size-9 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary"
          >
            <.icon name={@icon} class="size-5" />
          </span>
          <div>
            <h2 class="text-base font-bold tracking-tight">{@title}</h2>
            <p :if={@subtitle} class="text-sm text-base-content/60">{@subtitle}</p>
          </div>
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
        class="chip-ai inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 font-semibold text-white shadow-sm"
        title="Written by the AI, checked against the skill graph"
      >
        <.icon name="hero-sparkles-mini" class="size-3" /> AI
      </span>
      <span
        :if={@result.source == :rules}
        class="inline-flex items-center gap-1 rounded-full bg-slate-600 px-2.5 py-0.5 font-semibold text-white"
        title="Worked out by fixed rules, no AI involved"
      >
        <.icon name="hero-cog-6-tooth-mini" class="size-3" /> Rules
      </span>
      <span
        :if={@result.notice}
        class="inline-flex items-center gap-1 rounded-full bg-amber-100 px-2.5 py-0.5 font-medium text-amber-900"
        role="status"
      >
        <.icon name="hero-information-circle-mini" class="size-3.5" /> {@result.notice}
      </span>
    </div>
    """
  end

  @doc "A shimmering placeholder shown while the AI works."
  attr :label, :string, required: true

  def thinking(assigns) do
    ~H"""
    <div class="thinking flex items-center gap-2 rounded-xl px-3 py-2.5 text-sm text-base-content/70">
      <.icon name="hero-sparkles" class="size-4 text-primary motion-safe:animate-pulse" />
      {@label}
    </div>
    """
  end

  attr :reason, :atom, required: true

  def reason_badge(assigns) do
    ~H"""
    <span class={[
      "inline-flex shrink-0 items-center gap-1 rounded-full px-2 py-0.5 text-xs font-semibold",
      @reason == :target && "bg-amber-200 text-amber-950",
      @reason == :added && "bg-sky-100 text-sky-900",
      @reason == :prerequisite && "bg-base-content/8 text-base-content/70"
    ]}>
      <.icon :if={@reason == :target} name="hero-flag-mini" class="size-3" />
      {reason_label(@reason)}
    </span>
    """
  end

  @spec skill_name(pos_integer()) :: String.t()
  def skill_name(id), do: Pathfinder.SkillGraph.get(id).name

  def reason_label(:target), do: "Goal"
  def reason_label(:added), do: "You added"
  def reason_label(:prerequisite), do: "Prerequisite"

  attr :level, :integer, required: true

  def level_dots(assigns) do
    ~H"""
    <span class="inline-flex gap-0.5" aria-label={"level #{@level} of 5"}>
      <span
        :for={n <- 1..5}
        class={[
          "h-1.5 w-3 rounded-full",
          n <= @level && "bg-primary",
          n > @level && "bg-base-content/15"
        ]}
      />
    </span>
    """
  end

  @doc "A circular progress meter."
  attr :done, :integer, required: true
  attr :total, :integer, required: true
  attr :size, :integer, default: 72

  def progress_ring(assigns) do
    circumference = 2 * :math.pi() * 30
    ratio = if assigns.total == 0, do: 0, else: assigns.done / assigns.total

    assigns =
      assign(assigns,
        circumference: circumference,
        offset: circumference * (1 - ratio),
        percent: round(ratio * 100)
      )

    ~H"""
    <div class="relative shrink-0" style={"width: #{@size}px; height: #{@size}px"}>
      <svg viewBox="0 0 72 72" class="ring-progress size-full -rotate-90">
        <circle
          cx="36"
          cy="36"
          r="30"
          fill="none"
          stroke="currentColor"
          stroke-width="7"
          class="text-white/20"
        />
        <circle
          cx="36"
          cy="36"
          r="30"
          fill="none"
          stroke="url(#ring-gradient)"
          stroke-width="7"
          stroke-linecap="round"
          stroke-dasharray={@circumference}
          stroke-dashoffset={@offset}
        />
        <defs>
          <linearGradient id="ring-gradient" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#fde68a" />
            <stop offset="100%" stop-color="#f472b6" />
          </linearGradient>
        </defs>
      </svg>
      <span class="absolute inset-0 grid place-items-center text-sm font-bold">{@percent}%</span>
    </div>
    """
  end
end
