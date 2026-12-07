defmodule PathfinderWeb.ProfileLive.SkillImport do
  @moduledoc """
  "Fill this in for me": suggests known skills from a GitHub profile or pasted
  CV text. The user ticks and adjusts them; the chosen ones are sent to the
  parent LiveView as `{:import_skills, [%{skill_id, level, years}]}`.
  """

  use PathfinderWeb, :live_component

  import PathfinderWeb.PathComponents

  alias Pathfinder.Agent.SkillExtractor
  alias Pathfinder.{GitHub, SkillGraph}

  @levels [
    {"1 · Heard of it", 1},
    {"2 · Tried it", 2},
    {"3 · Use it", 3},
    {"4 · Strong", 4},
    {"5 · Expert", 5}
  ]

  @impl true
  def mount(socket) do
    {:ok,
     assign(socket, tab: "github", handle: "", text: "", busy: false, result: nil, error: nil)}
  end

  @impl true
  def handle_event("tab", %{"tab" => tab}, socket) when tab in ["github", "cv"] do
    {:noreply, assign(socket, tab: tab, result: nil, error: nil)}
  end

  def handle_event("github", %{"github" => %{"handle" => handle}}, socket) do
    socket = assign(socket, handle: handle)

    case GitHub.username(handle) do
      {:ok, username} ->
        {:noreply, start(socket, fn -> read_github(username) end)}

      :error ->
        {:noreply, assign(socket, error: "That doesn't look like a GitHub username or link.")}
    end
  end

  def handle_event("cv", %{"cv" => %{"text" => text}}, socket) do
    socket = assign(socket, text: text)

    if String.trim(text) == "" do
      {:noreply, assign(socket, error: "Paste some text first.")}
    else
      {:noreply, start(socket, fn -> {:ok, SkillExtractor.from_text(text)} end)}
    end
  end

  def handle_event("add", params, socket) do
    review = Map.get(params, "review", %{})
    levels = Map.get(review, "levels", %{})
    years = Map.get(review, "years", %{})

    picked =
      for {id, "true"} <- Map.get(review, "picks", %{}) do
        %{skill_id: String.to_integer(id), level: levels[id], years: years[id] || "0"}
      end

    send(self(), {:import_skills, picked})
    {:noreply, assign(socket, result: nil, error: nil)}
  end

  defp start(socket, fun) do
    socket
    |> assign(busy: true, result: nil, error: nil)
    |> start_async(:import, fun)
  end

  defp read_github(username) do
    case GitHub.repos(username) do
      {:ok, []} -> {:error, "#{username} has no public repositories to read."}
      {:ok, repos} -> {:ok, SkillExtractor.from_github(username, repos)}
      {:error, reason} -> {:error, github_error(reason, username)}
    end
  end

  defp github_error(:not_found, username), do: "GitHub has no user called #{username}."

  defp github_error(:rate_limited, _username),
    do: "GitHub is limiting requests right now. Try again in a few minutes, or paste your CV."

  defp github_error(:unavailable, _username),
    do: "Couldn't reach GitHub. Try again, or paste your CV."

  @impl true
  def handle_async(:import, {:ok, {:ok, result}}, socket),
    do: {:noreply, assign(socket, busy: false, result: result)}

  def handle_async(:import, {:ok, {:error, message}}, socket),
    do: {:noreply, assign(socket, busy: false, error: message)}

  def handle_async(:import, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, busy: false, error: "Something went wrong. Try again.")}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, levels: @levels)

    ~H"""
    <div
      id={@id}
      class="rounded-2xl border border-primary/20 bg-gradient-to-br from-primary/5 to-secondary/5 p-4"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <p class="flex items-center gap-2 font-semibold">
          <.icon name="hero-sparkles" class="size-5 text-primary" /> Fill this in for me
        </p>
        <div role="tablist" class="flex rounded-full bg-base-100 p-0.5 text-xs font-medium shadow-sm">
          <button
            :for={{tab, label} <- [{"github", "From GitHub"}, {"cv", "From my CV"}]}
            id={"import-tab-#{tab}"}
            type="button"
            role="tab"
            aria-selected={to_string(@tab == tab)}
            phx-click="tab"
            phx-value-tab={tab}
            phx-target={@myself}
            class={[
              "rounded-full px-3 py-1 transition",
              @tab == tab && "bg-primary text-primary-content",
              @tab != tab && "text-base-content/60 hover:text-base-content"
            ]}
          >
            {label}
          </button>
        </div>
      </div>

      <.form
        :if={@tab == "github"}
        for={%{}}
        as={:github}
        id="github-import-form"
        phx-submit="github"
        phx-target={@myself}
        class="mt-3"
      >
        <p class="mb-2 text-xs text-base-content/60">
          Paste your GitHub profile link. We read your public repositories and suggest skills.
        </p>
        <div class="flex gap-2">
          <input
            id="github-handle"
            name="github[handle]"
            value={@handle}
            placeholder="github.com/your-name"
            autocomplete="off"
            class="input input-sm flex-1"
            aria-label="GitHub profile link or username"
          />
          <button id="github-import" class="btn btn-primary btn-sm" disabled={@busy}>
            Read my GitHub
          </button>
        </div>
      </.form>

      <.form
        :if={@tab == "cv"}
        for={%{}}
        as={:cv}
        id="cv-import-form"
        phx-submit="cv"
        phx-target={@myself}
        class="mt-3"
      >
        <p class="mb-2 text-xs text-base-content/60">
          Paste your CV, or the About and Experience parts of your LinkedIn profile.
        </p>
        <textarea
          id="cv-text"
          name="cv[text]"
          rows="5"
          class="textarea w-full text-sm"
          placeholder="5 years building web apps with React and Node.js…"
          aria-label="CV or profile text"
        >{@text}</textarea>
        <button id="cv-import" class="btn btn-primary btn-sm mt-2" disabled={@busy}>
          Find my skills
        </button>
      </.form>

      <div :if={@busy} class="mt-3">
        <.thinking label={
          if @tab == "github",
            do: "Reading your repositories…",
            else: "Reading your CV…"
        } />
      </div>

      <p :if={@error} id="import-error" class="mt-3 text-sm text-error">{@error}</p>

      <.form
        :if={@result && !@busy}
        for={%{}}
        as={:review}
        id="import-review"
        phx-submit="add"
        phx-target={@myself}
        class="pop mt-3 space-y-2"
      >
        <.source_badge id="import-source" result={@result} />
        <p :if={@result.value == []} class="text-sm text-base-content/70">
          No skills from our list found there. Search for them below instead.
        </p>
        <p :if={@result.value != []} class="text-xs text-base-content/60">
          Untick anything that's wrong and fix the levels, then add them.
        </p>
        <ul class="space-y-1.5">
          <li
            :for={suggestion <- @result.value}
            id={"suggested-#{suggestion.skill_id}"}
            class="flex items-center gap-3 rounded-xl bg-base-100 px-3 py-2"
          >
            <input type="hidden" name={"review[picks][#{suggestion.skill_id}]"} value="false" />
            <input
              type="hidden"
              name={"review[years][#{suggestion.skill_id}]"}
              value={suggestion.years}
            />
            <input
              type="checkbox"
              id={"pick-#{suggestion.skill_id}"}
              name={"review[picks][#{suggestion.skill_id}]"}
              value="true"
              checked={!Map.has_key?(@known, suggestion.skill_id)}
              class="checkbox checkbox-primary checkbox-sm"
            />
            <label for={"pick-#{suggestion.skill_id}"} class="min-w-0 flex-1 cursor-pointer">
              <span class="block text-sm font-semibold">
                {SkillGraph.get(suggestion.skill_id).name}
                <span
                  :if={Map.has_key?(@known, suggestion.skill_id)}
                  class="ml-1 text-xs font-normal text-base-content/50"
                >
                  already added
                </span>
              </span>
              <span class="block truncate text-xs text-base-content/55">
                <span :if={suggestion.years > 0} class="font-semibold">
                  {suggestion.years} yr{if suggestion.years > 1, do: "s"} ·
                </span>
                {suggestion.evidence}
              </span>
            </label>
            <select
              name={"review[levels][#{suggestion.skill_id}]"}
              class="select select-xs w-32"
              aria-label={"Level for #{SkillGraph.get(suggestion.skill_id).name}"}
            >
              {Phoenix.HTML.Form.options_for_select(@levels, suggestion.level)}
            </select>
          </li>
        </ul>
        <button :if={@result.value != []} id="import-add" class="btn btn-primary btn-sm w-full">
          <.icon name="hero-plus" class="size-4" /> Add the ticked skills
        </button>
      </.form>
    </div>
    """
  end
end
