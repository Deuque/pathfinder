defmodule PathfinderWeb.ProfileLive.Show do
  use PathfinderWeb, :live_view

  import PathfinderWeb.PathComponents

  alias Pathfinder.{Gaps, Paths, Profiles, Progress, SkillGraph}
  alias Pathfinder.Agent.{GoalInterpreter, OrderDebate, StepCoach, TransferAdvisor}
  alias Pathfinder.Paths.Graph

  @reveal_ms 380
  @kinds [role: "A role", project: "A project", stack: "A new stack"]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    profile = Profiles.get_profile!(id)

    {:ok,
     socket
     |> assign(page_title: profile.name, profile: profile, path: Paths.current(profile))
     |> assign(
       view: "map",
       selected_skill_id: nil,
       coaching: %{},
       transfers: %{},
       explanation: []
     )
     |> assign(interpretation: nil, interpreting: false, map_ids: MapSet.new())
     |> assign(debate: nil, debating: false, today: Date.utc_today())
     |> assign(draft_targets: profile.goal_target_ids)
     |> assign(
       skill_form: to_form(%{"skill_id" => "", "level" => "3", "years" => "1"}, as: :skill)
     )
     |> assign_goal_form(profile.goal_text || "", profile.goal_kind || :role)
     |> derive()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today =
      case Date.from_iso8601(params["today"] || "") do
        {:ok, date} -> date
        {:error, _} -> Date.utc_today()
      end

    {:noreply, socket |> assign(today: today) |> derive()}
  end

  @impl true
  def handle_event("map_ready", _params, socket) do
    socket = push_event(socket, "map:reset", %{batches: socket.assigns.batches})
    {:noreply, assign(socket, map_ids: node_ids(socket.assigns.batches))}
  end

  def handle_event("add_skill", %{"skill" => params}, socket) do
    case Profiles.put_skill(socket.assigns.profile, params) do
      {:ok, profile} -> {:noreply, apply_change(socket, profile, "Skills changed")}
      {:error, _changeset} -> {:noreply, put_flash(socket, :error, "Pick a skill and a level.")}
    end
  end

  def handle_event("remove_skill", %{"skill-id" => skill_id}, socket) do
    profile = Profiles.remove_skill(socket.assigns.profile, String.to_integer(skill_id))
    {:noreply, apply_change(socket, profile, "Skills changed")}
  end

  def handle_event(
        "goal_change",
        %{"goal" => %{"goal_text" => text, "goal_kind" => kind}},
        socket
      ) do
    {:noreply, assign_goal_form(socket, text, kind_atom(kind))}
  end

  def handle_event("interpret", _params, socket) do
    case String.trim(socket.assigns.goal_text) do
      "" ->
        {:noreply, put_flash(socket, :error, "Describe your goal first.")}

      text ->
        {:noreply,
         socket
         |> assign(interpreting: true)
         |> start_async(:interpret, fn -> GoalInterpreter.interpret(text) end)}
    end
  end

  def handle_event("add_target", %{"target" => %{"skill_id" => ""}}, socket),
    do: {:noreply, socket}

  def handle_event("add_target", %{"target" => %{"skill_id" => skill_id}}, socket) do
    targets = Enum.uniq(socket.assigns.draft_targets ++ [String.to_integer(skill_id)])
    {:noreply, assign(socket, draft_targets: targets)}
  end

  def handle_event("remove_target", %{"skill-id" => skill_id}, socket) do
    targets = List.delete(socket.assigns.draft_targets, String.to_integer(skill_id))
    {:noreply, assign(socket, draft_targets: targets)}
  end

  def handle_event("save_goal", _params, socket) do
    %{profile: profile, goal_text: text, goal_kind: kind, draft_targets: targets} = socket.assigns

    case Profiles.set_goal(profile, %{goal_text: text, goal_kind: kind, goal_target_ids: targets}) do
      {:ok, profile} ->
        {:noreply, apply_change(socket, profile, "Goal changed")}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, first_error(changeset))}
    end
  end

  def handle_event("gap_remove", %{"skill-id" => skill_id}, socket),
    do: override(socket, skill_id, :remove)

  def handle_event("gap_add", %{"gap" => %{"skill_id" => ""}}, socket), do: {:noreply, socket}

  def handle_event("gap_add", %{"gap" => %{"skill_id" => skill_id}}, socket),
    do: override(socket, skill_id, :add)

  def handle_event("gap_restore", %{"skill-id" => skill_id}, socket) do
    profile = Profiles.clear_override(socket.assigns.profile, String.to_integer(skill_id))
    {:noreply, apply_change(socket, profile, "Gap adjusted")}
  end

  def handle_event("plan", _params, socket) do
    {:ok, path} = Paths.plan(socket.assigns.profile, "First plan")

    {:noreply,
     socket
     |> assign(path: path, explanation: Progress.explain_change(path))
     |> derive()
     |> animate_map()}
  end

  def handle_event("select_step", %{"skill_id" => skill_id}, socket) do
    skill_id = to_integer(skill_id)
    socket = socket |> assign(selected_skill_id: skill_id) |> maybe_advise(skill_id)

    %{profile: profile, levels: levels, coaching: coaching} = socket.assigns

    case {coaching[skill_id], Progress.list_sessions(profile.id, skill_id)} do
      {%{}, _stored} ->
        {:noreply, socket}

      {nil, [first | _] = stored} ->
        coached = %{source: first.source, notice: nil, sessions: stored}
        {:noreply, update(socket, :coaching, &Map.put(&1, skill_id, coached))}

      {nil, []} ->
        known = for {id, level} <- levels, level >= Gaps.known_level(), do: id

        {:noreply,
         start_async(socket, {:coach, skill_id}, fn ->
           StepCoach.coach(skill_id, known, profile.goal_text)
         end)}
    end
  end

  def handle_event("close_step", _params, socket),
    do: {:noreply, assign(socket, selected_skill_id: nil)}

  def handle_event("complete_step", %{"step-id" => step_id}, socket),
    do: {:noreply, finish_step(socket, String.to_integer(step_id))}

  def handle_event("complete_session", %{"session-id" => id, "skill-id" => skill_id}, socket) do
    %{profile: profile, path: path, today: today} = socket.assigns
    skill_id = String.to_integer(skill_id)
    Progress.complete_session(profile.id, String.to_integer(id), moment(today))
    sessions = Progress.list_sessions(profile.id, skill_id)

    socket =
      socket
      |> update(:coaching, fn coaching ->
        Map.update(coaching, skill_id, nil, &%{&1 | sessions: sessions})
      end)
      |> derive()

    case step_for(path, skill_id) do
      %{status: :todo, id: step_id} ->
        if Enum.all?(sessions, & &1.completed_at),
          do: {:noreply, finish_step(socket, step_id)},
          else: {:noreply, put_flash(socket, :info, "Session done. See you tomorrow.")}

      _done_or_off_path ->
        {:noreply, socket}
    end
  end

  def handle_event("reorder", %{"step_id" => step_id, "to" => to}, socket) do
    path = socket.assigns.path
    step = Enum.find(path.steps, &(&1.id == to_integer(step_id)))
    to = to |> to_integer() |> max(1) |> min(length(path.steps))

    if step == nil or step.position == to do
      {:noreply, derive(socket)}
    else
      proposed = Paths.move(path, step.id, to)

      {:noreply,
       socket
       |> assign(debating: true)
       |> start_async(:debate, fn ->
         {proposed, step.skill_id, OrderDebate.debate(path.steps, proposed, step.skill_id)}
       end)}
    end
  end

  def handle_event("set_view", %{"view" => view}, socket) when view in ["map", "list"] do
    socket = assign(socket, view: view)

    if view == "map",
      do: {:noreply, push_event(socket, "map:sync", %{batches: socket.assigns.batches})},
      else: {:noreply, socket}
  end

  def handle_event("dismiss_explanation", _params, socket),
    do: {:noreply, assign(socket, explanation: [])}

  @impl true
  def handle_async(:interpret, {:ok, result}, socket) do
    socket = assign(socket, interpreting: false, interpretation: result)

    case result.value.target_ids do
      [] ->
        {:noreply, socket}

      targets ->
        {:noreply,
         socket
         |> assign(draft_targets: targets)
         |> assign_goal_form(socket.assigns.goal_text, result.value.kind)}
    end
  end

  def handle_async(:interpret, {:exit, _reason}, socket) do
    {:noreply,
     socket |> assign(interpreting: false) |> put_flash(:error, "Couldn't read that goal.")}
  end

  def handle_async(:debate, {:ok, {proposed, skill_id, result}}, socket) do
    position = Enum.find_index(proposed, &(&1.skill_id == skill_id)) + 1

    socket =
      assign(socket,
        debating: false,
        debate: %{result: result, ask: "Move #{skill_name(skill_id)} to step #{position}?"}
      )

    case result.value.verdict do
      :accept ->
        reason = "You moved #{skill_name(skill_id)} to step #{position}"
        {:ok, path} = Paths.apply_order(socket.assigns.path, proposed, reason)

        {:noreply,
         socket
         |> assign(path: path, explanation: Progress.explain_change(path))
         |> derive()
         |> animate_map()}

      :reject ->
        {:noreply, derive(socket)}
    end
  end

  def handle_async(:debate, {:exit, _reason}, socket) do
    {:noreply,
     socket
     |> assign(debating: false)
     |> derive()
     |> put_flash(:error, "Couldn't check that order.")}
  end

  def handle_async({:coach, skill_id}, {:ok, result}, socket) do
    sessions = Progress.save_sessions(socket.assigns.profile.id, skill_id, result)
    coached = %{source: result.source, notice: result.notice, sessions: sessions}

    {:noreply,
     socket
     |> update(:coaching, &Map.put(&1, skill_id, coached))
     |> derive()}
  end

  def handle_async({:transfer, skill_id}, {:ok, result}, socket),
    do: {:noreply, update(socket, :transfers, &Map.put(&1, skill_id, result))}

  def handle_async({:transfer, _skill_id}, {:exit, _reason}, socket), do: {:noreply, socket}

  def handle_async({:coach, _skill_id}, {:exit, _reason}, socket),
    do: {:noreply, put_flash(socket, :error, "Couldn't prepare that step.")}

  @impl true
  def handle_info({:reveal, [batch | rest]}, socket) do
    case rest do
      [] -> Process.send_after(self(), :reveal_done, @reveal_ms)
      rest -> Process.send_after(self(), {:reveal, rest}, @reveal_ms)
    end

    {:noreply, push_event(socket, "map:reveal", %{batch: batch})}
  end

  def handle_info(:reveal_done, socket),
    do: {:noreply, push_event(socket, "map:sync", %{batches: socket.assigns.batches})}

  defp maybe_advise(socket, skill_id) do
    case {socket.assigns.transfers[skill_id],
          Graph.known_siblings(skill_id, socket.assigns.levels)} do
      {nil, [_ | _] = related} ->
        start_async(socket, {:transfer, skill_id}, fn ->
          TransferAdvisor.advise(skill_id, related)
        end)

      _cached_or_unrelated ->
        socket
    end
  end

  defp finish_step(socket, step_id) do
    {:ok, path} = Progress.complete_step(socket.assigns.path, step_id)
    socket = socket |> assign(path: path) |> derive()

    note =
      case socket.assigns.summary.next do
        nil -> "Path complete. Every step for this goal is done."
        next -> "Step done. Next up: #{skill_name(next.skill_id)}."
      end

    socket
    |> put_flash(:info, note)
    |> push_event("map:sync", %{batches: socket.assigns.batches})
  end

  defp moment(today) do
    if today == Date.utc_today(),
      do: DateTime.utc_now(:second),
      else: DateTime.new!(today, ~T[12:00:00])
  end

  defp override(socket, skill_id, action) do
    {:ok, profile} =
      Profiles.put_override(socket.assigns.profile, String.to_integer(skill_id), action)

    {:noreply, apply_change(socket, profile, "Gap adjusted")}
  end

  defp apply_change(socket, profile, reason) do
    socket = assign(socket, profile: profile)

    case socket.assigns.path do
      nil -> derive(socket)
      _path -> replan(socket, reason)
    end
  end

  defp replan(socket, reason) do
    old = socket.assigns.path
    {:ok, path} = Paths.plan(socket.assigns.profile, reason)
    socket = socket |> assign(path: path) |> derive()

    socket =
      if path.id != old.id,
        do: assign(socket, explanation: Progress.explain_change(path)),
        else: socket

    animate_map(socket)
  end

  defp animate_map(socket) do
    %{batches: batches, map_ids: shown} = socket.assigns
    wanted = node_ids(batches)
    removed = MapSet.difference(shown, wanted)
    fresh = Enum.reject(batches, &MapSet.member?(shown, &1.node.id))

    socket =
      if MapSet.size(removed) > 0,
        do: push_event(socket, "map:remove", %{ids: MapSet.to_list(removed)}),
        else: socket

    case fresh do
      [] -> socket |> push_event("map:sync", %{batches: batches})
      fresh -> tap(socket, fn _ -> send(self(), {:reveal, fresh}) end)
    end
    |> assign(map_ids: wanted)
  end

  defp derive(socket) do
    %{profile: profile, path: path} = socket.assigns
    levels = Map.new(profile.skills, &{&1.skill_id, &1.level})

    socket
    |> assign(levels: levels, analysis: Gaps.analyze(profile))
    |> assign(summary: path && Progress.summary(path))
    |> assign(schedule: path && Progress.schedule(path, socket.assigns.today))
    |> assign(batches: if(path, do: Graph.build(levels, path), else: []))
    |> stream(:steps, if(path, do: path.steps, else: []), reset: true)
  end

  defp assign_goal_form(socket, text, kind) do
    assign(socket,
      goal_text: text,
      goal_kind: kind,
      goal_form: to_form(%{"goal_text" => text, "goal_kind" => Atom.to_string(kind)}, as: :goal)
    )
  end

  defp node_ids(batches), do: MapSet.new(batches, & &1.node.id)

  defp kind_atom(kind) do
    Enum.find_value(@kinds, :role, fn {atom, _label} -> Atom.to_string(atom) == kind && atom end)
  end

  defp to_integer(value) when is_integer(value), do: value
  defp to_integer(value) when is_binary(value), do: String.to_integer(value)

  defp first_error(changeset) do
    {field, {message, _}} = hd(changeset.errors)
    "#{Phoenix.Naming.humanize(field)} #{message}."
  end

  defp skill_name(id), do: SkillGraph.get(id).name

  defp skill_options(exclude) do
    for skill <- Enum.sort_by(SkillGraph.all(), & &1.name), skill.id not in exclude do
      {skill.name, skill.id}
    end
  end

  defp step_for(nil, _skill_id), do: nil
  defp step_for(path, skill_id), do: Enum.find(path.steps, &(&1.skill_id == skill_id))

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <.link navigate={~p"/"} class="text-sm text-base-content/60 hover:underline">
            ← All profiles
          </.link>
          <h1 class="text-3xl font-bold tracking-tight">{@profile.name}</h1>
          <p :if={@profile.goal_text} class="text-base-content/70">Goal: {@profile.goal_text}</p>
        </div>
        <div :if={@summary} id="progress-summary" class="w-full max-w-xs">
          <div class="mb-1 flex justify-between text-sm">
            <span class="font-medium">{@summary.done} of {@summary.total} steps done</span>
            <span class="text-base-content/60">v{@path.version}</span>
          </div>
          <progress
            class="progress progress-primary w-full"
            value={@summary.done}
            max={max(@summary.total, 1)}
          ></progress>
        </div>
      </div>

      <div class="grid gap-6 lg:grid-cols-[minmax(0,380px)_minmax(0,1fr)]">
        <div class="space-y-6">
          <.skills_panel profile={@profile} skill_form={@skill_form} />
          <.goal_panel
            goal_form={@goal_form}
            draft_targets={@draft_targets}
            interpretation={@interpretation}
            interpreting={@interpreting}
          />
          <.gap_panel analysis={@analysis} />
        </div>

        <div class="space-y-6">
          <.today_card :if={@path} schedule={@schedule} summary={@summary} today={@today} />

          <div
            :if={@explanation != []}
            id="what-changed"
            class="flex items-start justify-between gap-3 rounded-2xl border border-sky-300 bg-sky-50 p-4 text-sky-950"
          >
            <div>
              <p class="font-semibold">What changed</p>
              <ul class="mt-1 list-disc space-y-0.5 pl-5 text-sm">
                <li :for={line <- @explanation}>{line}</li>
              </ul>
            </div>
            <button
              id="dismiss-explanation"
              phx-click="dismiss_explanation"
              class="btn btn-ghost btn-xs"
              aria-label="Dismiss"
            >
              <.icon name="hero-x-mark" class="size-4" />
            </button>
          </div>

          <.panel
            id="path-panel"
            title="Your learning path"
            subtitle={path_subtitle(@summary)}
            class="relative"
          >
            <:actions>
              <div class="join" role="tablist">
                <button
                  :for={{view, label} <- [{"map", "Map"}, {"list", "List"}]}
                  id={"view-#{view}"}
                  phx-click="set_view"
                  phx-value-view={view}
                  role="tab"
                  aria-selected={to_string(@view == view)}
                  class={["btn btn-sm join-item", @view == view && "btn-active"]}
                >
                  {label}
                </button>
              </div>
            </:actions>

            <div class={["relative", @view != "map" && "hidden"]}>
              <div
                id="skill-map"
                phx-hook="SkillMap"
                phx-update="ignore"
                class="corkboard h-[560px] w-full rounded-xl"
                aria-label="Skill map. The same path is available in the list view."
              >
              </div>
              <div
                :if={@path == nil}
                class="absolute inset-0 grid place-items-center rounded-xl bg-black/20"
              >
                <div class="max-w-sm rounded-xl bg-base-100 p-6 text-center shadow-xl">
                  <p class="font-semibold">Ready when you are</p>
                  <p class="mb-4 text-sm text-base-content/70">
                    Set a goal, check the gap, then pin your path to the board.
                  </p>
                  <button
                    id="plan-path"
                    phx-click="plan"
                    class="btn btn-primary"
                    disabled={@analysis.missing == []}
                  >
                    Build my path
                  </button>
                </div>
              </div>
            </div>

            <div class={["space-y-4", @view != "list" && "hidden"]}>
              <button :if={@path == nil} id="plan-path-list" phx-click="plan" class="btn btn-primary">
                Build my path
              </button>
              <div
                :if={@debating || @debate}
                id="debate"
                class="space-y-2 rounded-xl border border-base-300 bg-base-200/50 p-3 text-sm"
              >
                <p :if={@debating} class="flex items-center gap-2 text-base-content/70">
                  <span class="loading loading-dots loading-sm"></span> Checking that order…
                </p>
                <div :if={@debate && !@debating} class="space-y-1.5">
                  <p class="font-medium">You: {@debate.ask}</p>
                  <.source_badge id="debate-source" result={@debate.result} />
                  <p class={[
                    "rounded-lg p-2",
                    @debate.result.value.verdict == :accept && "bg-emerald-50 text-emerald-950",
                    @debate.result.value.verdict == :reject && "bg-rose-50 text-rose-950"
                  ]}>
                    {@debate.result.value.message}
                  </p>
                </div>
              </div>
              <p :if={@path} class="text-xs text-base-content/60">
                Drag a step by its handle, or use the arrows, to propose a new order.
              </p>
              <ol id="steps" phx-update="stream" phx-hook="StepSorter" class="space-y-2">
                <li
                  :for={{dom_id, step} <- @streams.steps}
                  id={dom_id}
                  data-step-id={step.id}
                  class={[
                    "flex items-center gap-3 rounded-xl border p-3",
                    step.status == :done && "border-base-300 bg-base-200/60 text-base-content/60",
                    step.status == :todo && "border-base-300 bg-base-100"
                  ]}
                >
                  <span
                    data-drag-handle
                    class="cursor-grab text-base-content/40 hover:text-base-content"
                    aria-hidden="true"
                  >
                    <.icon name="hero-bars-3" class="size-4" />
                  </span>
                  <span class="grid size-7 shrink-0 place-items-center rounded-full bg-base-200 text-sm font-semibold">
                    <.icon :if={step.status == :done} name="hero-check" class="size-4" />
                    <span :if={step.status == :todo}>{step.position}</span>
                  </span>
                  <button
                    id={"open-step-#{step.id}"}
                    phx-click="select_step"
                    phx-value-skill_id={step.skill_id}
                    class="flex-1 text-left font-medium hover:underline"
                  >
                    {skill_name(step.skill_id)}
                  </button>
                  <.reason_badge reason={step.reason} />
                  <span class="flex flex-col">
                    <button
                      id={"move-up-#{step.id}"}
                      phx-click="reorder"
                      phx-value-step_id={step.id}
                      phx-value-to={step.position - 1}
                      disabled={step.position == 1}
                      class="text-base-content/50 hover:text-base-content disabled:opacity-20"
                      aria-label={"Move #{skill_name(step.skill_id)} earlier"}
                    >
                      <.icon name="hero-chevron-up-mini" class="size-4" />
                    </button>
                    <button
                      id={"move-down-#{step.id}"}
                      phx-click="reorder"
                      phx-value-step_id={step.id}
                      phx-value-to={step.position + 1}
                      class="text-base-content/50 hover:text-base-content"
                      aria-label={"Move #{skill_name(step.skill_id)} later"}
                    >
                      <.icon name="hero-chevron-down-mini" class="size-4" />
                    </button>
                  </span>
                </li>
              </ol>
            </div>

            <.step_detail
              :if={@selected_skill_id}
              skill_id={@selected_skill_id}
              step={step_for(@path, @selected_skill_id)}
              coaching={@coaching[@selected_skill_id]}
              advice={@transfers[@selected_skill_id]}
              levels={@levels}
              class={
                if @view == "map",
                  do: "absolute bottom-8 right-8 top-24 w-[22rem] max-w-[calc(100%-4rem)]",
                  else: "mt-4"
              }
            />
          </.panel>

          <div class="flex flex-wrap gap-4 text-xs text-base-content/70" aria-hidden="true">
            <span class="flex items-center gap-1">
              <span class="size-3 rounded bg-[#ffd54f]"></span> Goal
            </span>
            <span class="flex items-center gap-1">
              <span class="size-3 rounded bg-[#f6efdc] ring-1 ring-[#d8cdb0]"></span> To learn
            </span>
            <span class="flex items-center gap-1">
              <span class="size-3 rounded bg-[#cfd6dc]"></span> Known
            </span>
            <span class="flex items-center gap-1">
              <span class="size-3 rounded bg-[#b8bec4]"></span> Done
            </span>
            <span class="flex items-center gap-1">
              <span class="h-0.5 w-5 bg-[#c62828]"></span> Prerequisite
            </span>
            <span class="flex items-center gap-1">
              <span class="h-0.5 w-5 border-t-2 border-dashed border-[#1e88e5]"></span>
              Builds on what you know
            </span>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :schedule, :map, required: true
  attr :summary, :map, required: true
  attr :today, Date, required: true

  defp today_card(assigns) do
    assigns = assign(assigns, next: List.first(assigns.schedule.upcoming))

    ~H"""
    <section id="today" class="rounded-2xl border border-base-300 bg-base-100 p-5 shadow-sm">
      <div class="mb-3 flex items-center justify-between">
        <h2 class="font-semibold">Today · {Calendar.strftime(@today, "%a %d %b")}</h2>
        <span :if={@schedule.missed_days > 0} class="badge badge-warning">
          {@schedule.missed_days} missed {if @schedule.missed_days == 1, do: "day", else: "days"}
        </span>
      </div>

      <p
        :if={@schedule.recap}
        id="recap"
        class="mb-3 rounded-lg bg-amber-100 p-3 text-sm text-amber-950"
      >
        {@schedule.recap}
      </p>

      <div :if={@next} id="next-session" class="space-y-2">
        <p class="text-xs uppercase tracking-wide text-base-content/60">
          {if @next.date == @today, do: "Today", else: Calendar.strftime(@next.date, "%A")} · {skill_name(
            @next.session.skill_id
          )} · {@next.session.minutes} min
        </p>
        <p class="font-semibold">{@next.session.title}</p>
        <p class="text-sm">{@next.session.task}</p>
        <div class="flex gap-2 pt-1">
          <button
            id="open-today-step"
            phx-click="select_step"
            phx-value-skill_id={@next.session.skill_id}
            class="btn btn-sm btn-outline"
          >
            Open step
          </button>
          <button
            id="complete-today"
            phx-click="complete_session"
            phx-value-session-id={@next.session.id}
            phx-value-skill-id={@next.session.skill_id}
            class="btn btn-sm btn-success"
          >
            Done
          </button>
        </div>
        <ul
          :if={length(@schedule.upcoming) > 1}
          class="mt-3 space-y-1 border-t border-base-300 pt-3 text-sm"
        >
          <li
            :for={%{date: date, session: session} <- Enum.slice(@schedule.upcoming, 1, 4)}
            class="flex justify-between text-base-content/70"
          >
            <span>{Calendar.strftime(date, "%a %d")} · {session.title}</span>
            <span>{skill_name(session.skill_id)}</span>
          </li>
        </ul>
      </div>

      <div :if={@next == nil && @summary.next} class="flex items-center justify-between gap-3">
        <p class="text-sm text-base-content/70">
          Next step: <span class="font-semibold">{skill_name(@summary.next.skill_id)}</span>. Plan its 20-minute sessions to get today's task.
        </p>
        <button
          id="plan-sessions"
          phx-click="select_step"
          phx-value-skill_id={@summary.next.skill_id}
          class="btn btn-sm btn-primary"
        >
          Plan sessions
        </button>
      </div>

      <p :if={@next == nil && @summary.next == nil} class="text-sm text-success">
        Every step is done. Time to set a new goal.
      </p>
    </section>
    """
  end

  defp path_subtitle(nil), do: "Not planned yet"
  defp path_subtitle(%{next: nil}), do: "All steps done"
  defp path_subtitle(%{next: next}), do: "Next up: #{skill_name(next.skill_id)}"

  attr :profile, :map, required: true
  attr :skill_form, :map, required: true

  defp skills_panel(assigns) do
    ~H"""
    <.panel id="skills-panel" title="What you know" subtitle="Level 3 or more counts as known.">
      <ul id="known-skills" class="mb-4 space-y-1.5">
        <li :if={@profile.skills == []} class="text-sm text-base-content/60">
          No skills yet. Add the ones you use.
        </li>
        <li
          :for={skill <- @profile.skills}
          id={"skill-#{skill.skill_id}"}
          class="flex items-center justify-between gap-2 rounded-lg bg-base-200/60 px-3 py-1.5 text-sm"
        >
          <span class="font-medium">{skill_name(skill.skill_id)}</span>
          <span class="flex items-center gap-3">
            <.level_dots level={skill.level} />
            <span class="w-8 text-right text-base-content/60">{skill.years}y</span>
            <button
              id={"remove-skill-#{skill.skill_id}"}
              phx-click="remove_skill"
              phx-value-skill-id={skill.skill_id}
              class="text-base-content/40 hover:text-error"
              aria-label={"Remove #{skill_name(skill.skill_id)}"}
            >
              <.icon name="hero-x-mark" class="size-4" />
            </button>
          </span>
        </li>
      </ul>

      <.form for={@skill_form} id="skill-form" phx-submit="add_skill" class="grid grid-cols-6 gap-2">
        <div class="col-span-6">
          <.input
            field={@skill_form[:skill_id]}
            type="select"
            prompt="Add a skill…"
            options={skill_options(Enum.map(@profile.skills, & &1.skill_id))}
          />
        </div>
        <div class="col-span-3">
          <.input
            field={@skill_form[:level]}
            type="select"
            label="Level"
            options={[
              {"1 · heard of it", 1},
              {"2 · tried it", 2},
              {"3 · use it", 3},
              {"4 · strong", 4},
              {"5 · expert", 5}
            ]}
          />
        </div>
        <div class="col-span-2">
          <.input field={@skill_form[:years]} type="number" label="Years" min="0" max="50" />
        </div>
        <div class="col-span-1 flex items-end pb-1">
          <button id="add-skill" class="btn btn-primary btn-square" aria-label="Add skill">
            <.icon name="hero-plus" class="size-5" />
          </button>
        </div>
      </.form>
    </.panel>
    """
  end

  attr :goal_form, :map, required: true
  attr :draft_targets, :list, required: true
  attr :interpretation, :map, required: true
  attr :interpreting, :boolean, required: true

  defp goal_panel(assigns) do
    assigns = assign(assigns, :kinds, Enum.map(@kinds, fn {atom, label} -> {label, atom} end))

    ~H"""
    <.panel id="goal-panel" title="Where you want to go" subtitle="A role, a project, or a new stack.">
      <.form
        for={@goal_form}
        id="goal-form"
        phx-change="goal_change"
        phx-submit="save_goal"
        class="space-y-2"
      >
        <.input
          field={@goal_form[:goal_text]}
          type="textarea"
          placeholder="e.g. Backend role at a fintech"
          rows="2"
        />
        <.input field={@goal_form[:goal_kind]} type="select" options={@kinds} />
      </.form>

      <button
        id="interpret-goal"
        phx-click="interpret"
        class="btn btn-sm btn-outline mb-3 w-full"
        disabled={@interpreting}
      >
        <span :if={@interpreting} class="loading loading-spinner loading-xs"></span>
        <.icon :if={!@interpreting} name="hero-sparkles" class="size-4" />
        {if @interpreting, do: "Reading your goal…", else: "Suggest target skills"}
      </button>

      <div :if={@interpretation} id="interpretation" class="mb-3 space-y-1.5">
        <.source_badge id="interpretation-source" result={@interpretation} />
        <p class="text-sm text-base-content/80">{@interpretation.value.rationale}</p>
      </div>

      <p class="mb-1 text-sm font-medium">Target skills</p>
      <ul id="draft-targets" class="mb-2 flex flex-wrap gap-1.5">
        <li :if={@draft_targets == []} class="text-sm text-base-content/60">None yet.</li>
        <li
          :for={skill_id <- @draft_targets}
          id={"target-#{skill_id}"}
          class="inline-flex items-center gap-1 rounded-full bg-yellow-200 py-0.5 pl-2.5 pr-1 text-sm text-yellow-950"
        >
          {skill_name(skill_id)}
          <button
            id={"remove-target-#{skill_id}"}
            phx-click="remove_target"
            phx-value-skill-id={skill_id}
            aria-label={"Remove #{skill_name(skill_id)}"}
            class="rounded-full p-0.5 hover:bg-yellow-300"
          >
            <.icon name="hero-x-mark-mini" class="size-3.5" />
          </button>
        </li>
      </ul>
      <.form for={%{}} as={:target} id="target-form" phx-change="add_target" class="mb-3">
        <.input
          name="target[skill_id]"
          value=""
          type="select"
          prompt="Add a target skill…"
          options={skill_options(@draft_targets)}
        />
      </.form>

      <button id="save-goal" type="submit" form="goal-form" class="btn btn-primary w-full">
        Save goal
      </button>
    </.panel>
    """
  end

  attr :analysis, :map, required: true

  defp gap_panel(assigns) do
    ~H"""
    <.panel
      id="gap-panel"
      title="Your gap"
      subtitle={"#{length(@analysis.missing)} skills to learn for this goal"}
    >
      <ul id="gap-missing" class="mb-3 space-y-1.5">
        <li :if={@analysis.missing == []} class="text-sm text-base-content/60">
          Nothing missing yet. Set a goal to see your gap.
        </li>
        <li
          :for={item <- @analysis.missing}
          id={"gap-#{item.skill.id}"}
          class="flex items-center justify-between gap-2 text-sm"
        >
          <span class="font-medium">{item.skill.name}</span>
          <span class="flex items-center gap-2">
            <.reason_badge reason={item.reason} />
            <button
              id={"gap-remove-#{item.skill.id}"}
              phx-click="gap_remove"
              phx-value-skill-id={item.skill.id}
              class="text-base-content/40 hover:text-error"
              aria-label={"I don't need #{item.skill.name}"}
              title="I don't need this"
            >
              <.icon name="hero-minus-circle" class="size-4" />
            </button>
          </span>
        </li>
      </ul>

      <details :if={@analysis.covered != []} id="gap-covered" class="mb-2 text-sm">
        <summary class="cursor-pointer text-base-content/70">
          Already covered ({length(@analysis.covered)})
        </summary>
        <p class="mt-1 text-base-content/70">
          {Enum.map_join(@analysis.covered, ", ", & &1.skill.name)}
        </p>
      </details>

      <div :if={@analysis.removed != []} id="gap-removed" class="mb-3 text-sm">
        <p class="text-base-content/70">Removed by you:</p>
        <button
          :for={item <- @analysis.removed}
          id={"gap-restore-#{item.skill.id}"}
          phx-click="gap_restore"
          phx-value-skill-id={item.skill.id}
          class="mr-1 mt-1 inline-flex items-center gap-1 rounded-full bg-base-200 px-2 py-0.5 line-through hover:no-underline"
          title="Put it back"
        >
          {item.skill.name}
        </button>
      </div>

      <.form for={%{}} as={:gap} id="gap-add-form" phx-change="gap_add">
        <.input
          name="gap[skill_id]"
          value=""
          type="select"
          prompt="Add a skill to learn…"
          options={skill_options(Enum.map(@analysis.missing, & &1.skill.id))}
        />
      </.form>
    </.panel>
    """
  end

  attr :skill_id, :integer, required: true
  attr :step, :map, required: true
  attr :coaching, :map, required: true
  attr :advice, :map, required: true
  attr :levels, :map, required: true
  attr :class, :string, required: true

  defp step_detail(assigns) do
    assigns =
      assign(assigns,
        skill: SkillGraph.get(assigns.skill_id),
        transfers: Graph.known_siblings(assigns.skill_id, assigns.levels)
      )

    ~H"""
    <aside
      id="step-detail"
      class={[
        "z-10 overflow-y-auto rounded-xl border border-base-300 bg-base-100 p-4 shadow-2xl",
        @class
      ]}
    >
      <div class="mb-2 flex items-start justify-between gap-2">
        <div>
          <p :if={@step} class="text-xs uppercase tracking-wide text-base-content/60">
            Step {@step.position}
          </p>
          <h3 class="text-lg font-bold">{@skill.name}</h3>
        </div>
        <button id="close-step" phx-click="close_step" class="btn btn-ghost btn-xs" aria-label="Close">
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>

      <div class="mb-3 flex flex-wrap items-center gap-2 text-sm">
        <.reason_badge :if={@step} reason={@step.reason} />
        <span :if={@skill.parent_id} class="text-base-content/70">
          Needs {SkillGraph.get(@skill.parent_id).name}
        </span>
      </div>

      <div
        :if={@transfers != []}
        id="transfer-hint"
        class="mb-3 space-y-2 rounded-lg bg-blue-50 p-3 text-sm text-blue-950"
      >
        <p class="font-semibold">
          Builds on {Enum.map_join(@transfers, " and ", & &1.name)}
        </p>
        <p :if={@advice == nil} class="flex items-center gap-2 text-blue-900/70">
          <span class="loading loading-dots loading-xs"></span> Working out what carries over…
        </p>
        <div :if={@advice} class="space-y-2">
          <.source_badge id="advice-source" result={@advice} />
          <p>{@advice.value.summary}</p>
          <div :if={@advice.value.carries_over != []}>
            <p class="text-xs font-semibold uppercase tracking-wide text-blue-900/70">
              Skim, you know this
            </p>
            <p>{Enum.join(@advice.value.carries_over, " · ")}</p>
          </div>
          <div :if={@advice.value.new_here != []}>
            <p class="text-xs font-semibold uppercase tracking-wide text-blue-900/70">
              Focus, this is new
            </p>
            <p>{Enum.join(@advice.value.new_here, " · ")}</p>
          </div>
        </div>
      </div>

      <div :if={@coaching == nil} class="flex items-center gap-2 text-sm text-base-content/70">
        <span class="loading loading-dots loading-sm"></span> Planning your sessions…
      </div>

      <div :if={@coaching} class="space-y-3">
        <.source_badge id="coaching-source" result={@coaching} />
        <ol id="sessions" class="space-y-2">
          <li
            :for={session <- @coaching.sessions}
            id={"session-#{session.id}"}
            class={[
              "rounded-lg p-3",
              session.completed_at && "bg-emerald-50/70 text-base-content/60",
              !session.completed_at && "bg-base-200/60"
            ]}
          >
            <p class="flex items-center justify-between gap-2 text-sm font-semibold">
              <span>{session.position}. {session.title}</span>
              <span class="flex items-center gap-2">
                <span class="text-base-content/60">{session.minutes} min</span>
                <button
                  :if={!session.completed_at}
                  id={"complete-session-#{session.id}"}
                  phx-click="complete_session"
                  phx-value-session-id={session.id}
                  phx-value-skill-id={session.skill_id}
                  class="btn btn-xs btn-outline btn-success"
                >
                  Done
                </button>
                <.icon
                  :if={session.completed_at}
                  name="hero-check-circle-solid"
                  class="size-5 text-success"
                />
              </span>
            </p>
            <p class="mt-1 text-sm">{session.task}</p>
            <p class="mt-1 text-sm italic text-base-content/70">Check: {session.self_check}</p>
          </li>
        </ol>
      </div>

      <button
        :if={@step && @step.status == :todo}
        id="complete-step"
        phx-click="complete_step"
        phx-value-step-id={@step.id}
        class="btn btn-success mt-4 w-full"
      >
        <.icon name="hero-check" class="size-4" /> Mark step done
      </button>
      <p :if={@step && @step.status == :done} class="mt-4 text-center text-sm text-success">
        Done. Nice work.
      </p>
    </aside>
    """
  end
end
