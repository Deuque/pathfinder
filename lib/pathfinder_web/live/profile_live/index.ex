defmodule PathfinderWeb.ProfileLive.Index do
  use PathfinderWeb, :live_view

  alias Pathfinder.{Paths, Profiles, Progress}
  alias Pathfinder.Profiles.Profile

  @how_it_works [
    {"hero-academic-cap", "Tell us what you know",
     "Pick the skills you already use and how well you know them."},
    {"hero-flag", "Say where you're headed",
     "Describe your goal in your own words. The AI turns it into skills to aim for."},
    {"hero-puzzle-piece", "See what's missing",
     "Only the skills you still need, with the ones they depend on."},
    {"hero-map", "Follow your map",
     "A step-by-step route, split into 20-minute sessions. One a day."}
  ]

  @impl true
  def mount(_params, _session, socket) do
    profiles = Profiles.list_profiles()

    {:ok,
     socket
     |> assign(page_title: "Your learning path, mapped", how_it_works: @how_it_works)
     |> assign(profile_count: length(profiles))
     |> assign(demo: Enum.find(profiles, &String.ends_with?(&1.name, "(demo)")))
     |> assign(form: to_form(Profiles.change_profile(%Profile{})))
     |> stream(:profiles, Enum.map(profiles, &with_progress/1))}
  end

  defp with_progress(profile) do
    summary =
      case Paths.current(profile) do
        nil -> nil
        path -> Progress.summary(path)
      end

    %{id: profile.id, name: profile.name, goal: profile.goal_text, summary: summary}
  end

  @impl true
  def handle_event("validate", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(%Profile{}, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("create", %{"profile" => params}, socket) do
    case Profiles.create_profile(params) do
      {:ok, profile} -> {:noreply, push_navigate(socket, to: ~p"/profiles/#{profile}")}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section class="grid items-center gap-12 py-6 lg:grid-cols-[1.1fr_0.9fr] lg:py-14">
        <div class="space-y-7">
          <span class="rise inline-flex items-center gap-2 rounded-full border border-primary/20 bg-primary/10 px-3 py-1 text-sm font-medium text-primary">
            <.icon name="hero-sparkles-mini" class="size-4" /> Your personal learning coach
          </span>
          <h1 class="rise rise-1 text-5xl font-extrabold leading-[1.05] tracking-tight sm:text-6xl">
            Know where you are.<br />
            <span class="text-gradient">See the way there.</span>
          </h1>
          <p class="rise rise-2 max-w-xl text-lg text-base-content/70">
            Tell Pathfinder what you can already do and what you want to become.
            It works out what you're missing, puts it in a sensible order, and gives you
            one 20-minute task a day.
          </p>

          <.form
            for={@form}
            id="profile-form"
            phx-change="validate"
            phx-submit="create"
            class="rise rise-3 surface flex max-w-lg items-start gap-2 rounded-2xl p-2"
          >
            <div class="flex-1 [&_.fieldset]:mb-0 [&_.fieldset]:p-0">
              <.input
                field={@form[:name]}
                placeholder="Your first name"
                autocomplete="off"
                class="input input-ghost w-full text-base focus:outline-none"
                aria-label="Your first name"
              />
            </div>
            <button id="create-profile" class="btn btn-primary btn-glow">
              Map my path <.icon name="hero-arrow-right" class="size-4" />
            </button>
          </.form>

          <div class="rise rise-4 flex flex-wrap items-center gap-x-5 gap-y-2 text-sm text-base-content/60">
            <.link
              :if={@demo}
              id="see-example"
              navigate={~p"/profiles/#{@demo}"}
              class="inline-flex items-center gap-1.5 font-semibold text-primary hover:underline"
            >
              <.icon name="hero-play-circle" class="size-5" /> See an example first
            </.link>
            <span class="inline-flex items-center gap-1.5">
              <.icon name="hero-clock" class="size-4" /> Takes about 2 minutes
            </span>
            <span class="inline-flex items-center gap-1.5">
              <.icon name="hero-lock-closed" class="size-4" /> No sign-up
            </span>
          </div>
        </div>

        <.hero_map />
      </section>

      <section id="how-it-works" class="py-10">
        <h2 class="mb-2 text-center text-sm font-bold uppercase tracking-widest text-primary">
          How it works
        </h2>
        <p class="mb-8 text-center text-2xl font-bold tracking-tight">
          Four steps, then one task a day
        </p>
        <ol class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <li
            :for={{{icon, title, text}, index} <- Enum.with_index(@how_it_works, 1)}
            class={"surface rise rise-#{index} group relative overflow-hidden rounded-3xl p-6 transition hover:-translate-y-1"}
          >
            <span class="absolute -right-3 -top-6 text-8xl font-black text-base-content/5 transition group-hover:text-primary/10">
              {index}
            </span>
            <span class="mb-4 grid size-11 place-items-center rounded-2xl bg-gradient-to-br from-primary to-secondary text-white shadow-lg shadow-primary/30">
              <.icon name={icon} class="size-6" />
            </span>
            <p class="font-bold">{title}</p>
            <p class="mt-1 text-sm text-base-content/65">{text}</p>
          </li>
        </ol>
      </section>

      <section class="grid gap-4 py-6 md:grid-cols-3">
        <.promise
          icon="hero-shield-check"
          title="The AI can't make things up"
          text="Every suggestion is checked against a fixed skill list. If the AI is slow or down, simple rules take over and you're told."
        />
        <.promise
          icon="hero-calendar-days"
          title="Missed a day? No guilt"
          text="Nothing becomes overdue. Your plan moves forward, starts with a quick recap, and goes easy after a long break."
        />
        <.promise
          icon="hero-chat-bubble-left-right"
          title="Disagree with the order"
          text="Drag a step somewhere else. The coach agrees, or explains what it depends on."
        />
      </section>

      <section :if={@profile_count > 0} class="py-10">
        <h2 class="mb-4 text-xl font-bold tracking-tight">Continue where you left off</h2>
        <ul id="profiles" phx-update="stream" class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li :for={{dom_id, profile} <- @streams.profiles} id={dom_id}>
            <.link
              navigate={~p"/profiles/#{profile.id}"}
              class="surface group flex h-full flex-col gap-3 rounded-3xl p-5 transition hover:-translate-y-1"
            >
              <span class="flex items-center gap-3">
                <span class="grid size-10 place-items-center rounded-full bg-gradient-to-br from-primary to-secondary font-bold text-white">
                  {String.first(profile.name)}
                </span>
                <span class="min-w-0 flex-1">
                  <span class="block truncate font-bold">{profile.name}</span>
                  <span class="block truncate text-sm text-base-content/60">
                    {profile.goal || "No goal yet"}
                  </span>
                </span>
                <.icon
                  name="hero-arrow-right"
                  class="size-4 text-base-content/40 transition group-hover:translate-x-1 group-hover:text-primary"
                />
              </span>
              <span :if={profile.summary} class="space-y-1">
                <span class="flex justify-between text-xs text-base-content/60">
                  <span>{profile.summary.done} of {profile.summary.total} steps</span>
                </span>
                <span class="block h-1.5 overflow-hidden rounded-full bg-base-content/10">
                  <span
                    class="block h-full rounded-full bg-gradient-to-r from-primary to-secondary"
                    style={"width: #{percent(profile.summary)}%"}
                  />
                </span>
              </span>
              <span :if={!profile.summary} class="text-xs text-base-content/50">
                Path not built yet
              </span>
            </.link>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  defp percent(%{total: 0}), do: 0
  defp percent(%{done: done, total: total}), do: round(done / total * 100)

  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :text, :string, required: true

  defp promise(assigns) do
    ~H"""
    <div class="flex gap-4 rounded-3xl border border-base-content/5 bg-base-100/50 p-5">
      <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary">
        <.icon name={@icon} class="size-5" />
      </span>
      <div>
        <p class="font-bold">{@title}</p>
        <p class="mt-1 text-sm text-base-content/65">{@text}</p>
      </div>
    </div>
    """
  end

  defp hero_map(assigns) do
    ~H"""
    <div class="rise rise-2 relative mx-auto w-full max-w-md" aria-hidden="true">
      <div class="absolute -inset-6 rounded-[2.5rem] bg-gradient-to-br from-primary/30 via-secondary/20 to-transparent blur-2xl">
      </div>
      <div class="route-board float relative aspect-[4/3.4] overflow-hidden rounded-[2rem] shadow-2xl">
        <svg viewBox="0 0 400 340" class="absolute inset-0 size-full">
          <defs>
            <linearGradient id="hero-road" x1="0" y1="1" x2="1" y2="0">
              <stop offset="0" stop-color="#10b981" />
              <stop offset="0.45" stop-color="#6366f1" />
              <stop offset="1" stop-color="#ec4899" />
            </linearGradient>
          </defs>
          <path
            d="M70 270 C 120 240, 110 190, 160 180 S 250 200, 260 140 S 320 80, 335 60"
            fill="none"
            stroke="url(#hero-road)"
            stroke-width="6"
            stroke-linecap="round"
            class="draw"
          />
        </svg>
        <span class="pop absolute left-[11%] top-[73%] grid size-12 place-items-center rounded-full bg-gradient-to-br from-[#6366f1] to-[#ec4899] text-xs font-bold text-white shadow-lg ring-4 ring-white/70">
          You
        </span>
        <.hero_stop left="36%" top="49%" delay="0.7s" text="✓" done />
        <.hero_stop left="61%" top="37%" delay="1.2s" text="2" />
        <span
          class="pop absolute left-[76%] top-[8%] flex items-center gap-1 rounded-lg bg-[#fbbf24] px-3 py-2 text-sm font-bold text-[#422006] shadow-xl"
          style="animation-delay: 1.8s"
        >
          <.icon name="hero-flag-solid" class="size-4" /> Goal
        </span>
        <div
          class="pop surface absolute bottom-4 right-4 w-48 rounded-2xl p-3 text-xs"
          style="animation-delay: 2.3s"
        >
          <p class="font-bold text-base-content">Today · 20 min</p>
          <p class="text-base-content/70">Build one tiny feature, then explain it back.</p>
        </div>
      </div>
    </div>
    """
  end

  attr :left, :string, required: true
  attr :top, :string, required: true
  attr :delay, :string, required: true
  attr :text, :string, required: true
  attr :done, :boolean, default: false

  defp hero_stop(assigns) do
    ~H"""
    <span
      class={[
        "pop absolute grid size-10 place-items-center rounded-full text-base font-extrabold shadow-lg ring-4",
        @done && "bg-[#10b981] text-white ring-[#6ee7b7]/60",
        !@done && "bg-[#ec4899] text-white ring-[#fbcfe8]/60"
      ]}
      style={"left: #{@left}; top: #{@top}; animation-delay: #{@delay}"}
    >
      {@text}
    </span>
    """
  end
end
