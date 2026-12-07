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
     |> assign(setup_step: first_setup_step(profile), editor_open: false, pending_reveal: false)
     |> assign_skill_search("", nil)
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
    if socket.assigns.pending_reveal do
      {:noreply, socket |> assign(pending_reveal: false, map_ids: MapSet.new()) |> animate_map()}
    else
      socket = push_event(socket, "map:reset", %{batches: socket.assigns.batches})
      {:noreply, assign(socket, map_ids: node_ids(socket.assigns.batches))}
    end
  end

  def handle_event("setup_go", %{"step" => step}, socket),
    do: {:noreply, assign(socket, setup_step: String.to_integer(step))}

  def handle_event("open_editor", _params, socket),
    do: {:noreply, assign(socket, editor_open: true)}

  def handle_event("close_editor", _params, socket),
    do: {:noreply, assign(socket, editor_open: false)}

  def handle_event("search_skill", %{"skill" => params}, socket) do
    {:noreply,
     socket
     |> assign_skill_search(params["query"] || "", socket.assigns.picked_skill)
     |> assign(skill_level: params["level"] || socket.assigns.skill_level)}
  end

  def handle_event("pick_skill", %{"skill-id" => skill_id}, socket),
    do: {:noreply, assign_skill_search(socket, "", SkillGraph.get(String.to_integer(skill_id)))}

  def handle_event("unpick_skill", _params, socket),
    do: {:noreply, assign_skill_search(socket, "", nil)}

  def handle_event("add_skill", %{"skill" => params}, socket) do
    case Profiles.put_skill(socket.assigns.profile, params) do
      {:ok, profile} ->
        {:noreply,
         socket
         |> assign_skill_search("", nil)
         |> apply_change(profile, "Skills changed")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Search for a skill, pick it, then choose a level.")}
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
        {:noreply,
         socket
         |> assign(setup_step: 3, editor_open: false)
         |> apply_change(profile, "Goal changed")}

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
     |> assign(path: path, explanation: Progress.explain_change(path), pending_reveal: true)
     |> derive()}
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
          else:
            {:noreply,
             socket
             |> put_flash(:info, "Session done. See you tomorrow.")
             |> push_event("confetti", %{size: "small"})}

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

  def handle_info({:import_skills, []}, socket), do: {:noreply, socket}

  def handle_info({:import_skills, picked}, socket) do
    profile =
      Enum.reduce(picked, socket.assigns.profile, fn attrs, profile ->
        {:ok, profile} = Profiles.put_skill(profile, attrs)
        profile
      end)

    {:noreply,
     socket
     |> put_flash(
       :info,
       "Added #{length(picked)} skill#{if length(picked) == 1, do: "", else: "s"}."
     )
     |> apply_change(profile, "Skills imported")}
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

    {note, size} =
      case socket.assigns.summary.next do
        nil -> {"Path complete. Every step for this goal is done.", "huge"}
        next -> {"Step done. Next up: #{skill_name(next.skill_id)}.", "big"}
      end

    socket
    |> put_flash(:info, note)
    |> push_event("confetti", %{size: size})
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

  defp first_setup_step(%{skills: []}), do: 1
  defp first_setup_step(%{goal_target_ids: []}), do: 2
  defp first_setup_step(_profile), do: 3

  defp assign_skill_search(socket, query, picked) do
    known = MapSet.new(socket.assigns.profile.skills, & &1.skill_id)

    results =
      query
      |> SkillGraph.search()
      |> Enum.reject(&MapSet.member?(known, &1.id))
      |> Enum.take(6)

    assign(socket,
      skill_query: query,
      skill_results: results,
      picked_skill: picked,
      skill_level: socket.assigns[:skill_level] || "3"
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
      <canvas
        id="confetti"
        phx-hook="Confetti"
        phx-update="ignore"
        class="pointer-events-none fixed inset-0 z-50 size-full"
      ></canvas>

      <.setup :if={@path == nil} profile={@profile} analysis={@analysis} setup_step={@setup_step}>
        <:skills_panel>
          <.skills_panel
            profile={@profile}
            skill_query={@skill_query}
            skill_results={@skill_results}
            picked_skill={@picked_skill}
            skill_level={@skill_level}
          />
        </:skills_panel>
        <:goal_panel>
          <.goal_panel
            goal_form={@goal_form}
            goal_text={@goal_text}
            goal_kind={@goal_kind}
            draft_targets={@draft_targets}
            interpretation={@interpretation}
            interpreting={@interpreting}
          />
        </:goal_panel>
      </.setup>

      <.dashboard
        :if={@path}
        profile={@profile}
        path={@path}
        summary={@summary}
        schedule={@schedule}
        today={@today}
        view={@view}
        levels={@levels}
        selected_skill_id={@selected_skill_id}
        coaching={@coaching}
        transfers={@transfers}
        debate={@debate}
        debating={@debating}
        explanation={@explanation}
        steps={@streams.steps}
      />

      <.editor_drawer :if={@path} editor_open={@editor_open} analysis={@analysis}>
        <.skills_panel
          profile={@profile}
          skill_query={@skill_query}
          skill_results={@skill_results}
          picked_skill={@picked_skill}
          skill_level={@skill_level}
        />
        <.goal_panel
          goal_form={@goal_form}
          goal_text={@goal_text}
          goal_kind={@goal_kind}
          draft_targets={@draft_targets}
          interpretation={@interpretation}
          interpreting={@interpreting}
        />
      </.editor_drawer>
    </Layouts.app>
    """
  end

  @setup_steps [{1, "What you know"}, {2, "Your goal"}, {3, "Your gap"}, {4, "Your map"}]

  attr :profile, :map, required: true
  attr :analysis, Gaps.Analysis, required: true
  attr :setup_step, :integer, required: true
  slot :skills_panel, required: true
  slot :goal_panel, required: true

  defp setup(assigns) do
    assigns = assign(assigns, steps: @setup_steps)

    ~H"""
    <div id="setup" class="mx-auto max-w-5xl">
      <.link
        navigate={~p"/"}
        class="mb-4 inline-flex items-center gap-1 text-sm text-base-content/60 hover:text-primary"
      >
        <.icon name="hero-arrow-left-mini" class="size-4" /> Home
      </.link>
      <h1 class="rise text-3xl font-extrabold tracking-tight sm:text-4xl">
        Hi {@profile.name}, let's map your path.
      </h1>
      <p class="rise rise-1 mt-1 text-base-content/65">
        Three quick steps. You can change anything later.
      </p>

      <ol id="stepper" class="rise rise-2 my-8 flex items-center gap-2 sm:gap-3">
        <li :for={{n, label} <- @steps} class="flex flex-1 items-center gap-2 sm:gap-3">
          <button
            type="button"
            phx-click={n < @setup_step && "setup_go"}
            phx-value-step={n}
            disabled={n >= @setup_step}
            class={[
              "flex items-center gap-2 text-sm font-semibold transition",
              n == @setup_step && "text-primary",
              n < @setup_step && "text-base-content/80 hover:text-primary",
              n > @setup_step && "text-base-content/40"
            ]}
          >
            <span class={[
              "grid size-8 shrink-0 place-items-center rounded-full text-sm font-bold transition",
              n == @setup_step && "bg-primary text-primary-content shadow-lg shadow-primary/40",
              n < @setup_step && "bg-success text-success-content",
              n > @setup_step && "bg-base-content/10"
            ]}>
              <.icon :if={n < @setup_step} name="hero-check-mini" class="size-4" />
              <span :if={n >= @setup_step}>{n}</span>
            </span>
            <span class="hidden sm:inline">{label}</span>
          </button>
          <span
            :if={n < 4}
            class={[
              "h-0.5 flex-1 rounded-full",
              n < @setup_step && "bg-success",
              n >= @setup_step && "bg-base-content/10"
            ]}
          />
        </li>
      </ol>

      <div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_300px]">
        <div :if={@setup_step == 1} id="setup-skills" class="rise">
          {render_slot(@skills_panel)}
          <.wizard_footer>
            <button
              id="setup-next"
              phx-click="setup_go"
              phx-value-step="2"
              class="btn btn-primary btn-glow"
            >
              {if @profile.skills == [], do: "I'm starting from zero", else: "Next: your goal"}
              <.icon name="hero-arrow-right" class="size-4" />
            </button>
          </.wizard_footer>
        </div>

        <div :if={@setup_step == 2} id="setup-goal" class="rise">
          {render_slot(@goal_panel)}
          <.wizard_footer back={1}>
            <button id="save-goal" type="submit" form="goal-form" class="btn btn-primary btn-glow">
              Next: see my gap <.icon name="hero-arrow-right" class="size-4" />
            </button>
          </.wizard_footer>
        </div>

        <div :if={@setup_step == 3} id="setup-gap" class="rise">
          <.gap_panel analysis={@analysis} />
          <.wizard_footer back={2}>
            <button
              id="plan-path"
              phx-click="plan"
              class="btn btn-primary btn-glow btn-lg"
              disabled={@analysis.missing == []}
            >
              <.icon name="hero-map" class="size-5" /> Build my map
            </button>
          </.wizard_footer>
        </div>

        <aside class="rise rise-3 surface h-fit space-y-4 rounded-3xl p-5 lg:sticky lg:top-24">
          <p class="text-xs font-bold uppercase tracking-widest text-base-content/50">So far</p>
          <.summary_row
            icon="hero-academic-cap"
            label="You know"
            value={count_label(length(@profile.skills), "skill")}
          />
          <.summary_row
            icon="hero-flag"
            label="Aiming for"
            value={
              @profile.goal_text ||
                if(@profile.goal_target_ids == [], do: "Not set yet", else: "Your target skills")
            }
          />
          <.summary_row
            icon="hero-puzzle-piece"
            label="To learn"
            value={count_label(length(@analysis.missing), "skill")}
          />
          <p class="border-t border-base-content/10 pt-4 text-sm text-base-content/60">
            Then you get a map of the route and one 20-minute task a day.
          </p>
        </aside>
      </div>
    </div>
    """
  end

  attr :back, :integer, default: nil
  slot :inner_block, required: true

  defp wizard_footer(assigns) do
    ~H"""
    <div class="mt-5 flex items-center justify-between gap-3">
      <button
        :if={@back}
        type="button"
        phx-click="setup_go"
        phx-value-step={@back}
        class="btn btn-ghost"
      >
        <.icon name="hero-arrow-left" class="size-4" /> Back
      </button>
      <span :if={!@back}></span>
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, required: true

  defp summary_row(assigns) do
    ~H"""
    <div class="flex items-start gap-3">
      <span class="grid size-9 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary">
        <.icon name={@icon} class="size-5" />
      </span>
      <div class="min-w-0">
        <p class="text-xs text-base-content/55">{@label}</p>
        <p class="truncate font-semibold">{@value}</p>
      </div>
    </div>
    """
  end

  defp count_label(1, noun), do: "1 #{noun}"
  defp count_label(n, noun), do: "#{n} #{noun}s"

  attr :profile, :map, required: true
  attr :path, :map, required: true
  attr :summary, :map, required: true
  attr :schedule, :map, required: true
  attr :today, Date, required: true
  attr :view, :string, required: true
  attr :levels, :map, required: true
  attr :selected_skill_id, :integer, default: nil
  attr :coaching, :map, required: true
  attr :transfers, :map, required: true
  attr :debate, :map, default: nil
  attr :debating, :boolean, required: true
  attr :explanation, :list, required: true
  attr :steps, :any, required: true, doc: "the steps stream"

  defp dashboard(assigns) do
    ~H"""
    <div id="dashboard" class="space-y-6">
      <section class="bg-hero rise relative overflow-hidden rounded-[2rem] p-6 shadow-2xl shadow-primary/30 sm:p-8">
        <div class="absolute -right-16 -top-24 size-72 rounded-full bg-white/10 blur-2xl"></div>
        <div class="relative flex flex-wrap items-center justify-between gap-6">
          <div class="flex items-center gap-4">
            <span class="grid size-14 shrink-0 place-items-center rounded-2xl bg-white/15 text-2xl font-black ring-1 ring-white/25">
              {String.first(@profile.name)}
            </span>
            <div>
              <.link navigate={~p"/"} class="text-sm text-white/70 hover:text-white">
                ← All profiles
              </.link>
              <h1 class="text-2xl font-extrabold tracking-tight sm:text-3xl">{@profile.name}</h1>
              <p class="flex items-center gap-1.5 text-white/80">
                <.icon name="hero-flag-mini" class="size-4" />
                {@profile.goal_text || Enum.map_join(@profile.goal_target_ids, ", ", &skill_name/1)}
              </p>
            </div>
          </div>

          <div id="progress-summary" class="flex items-center gap-4">
            <.progress_ring done={@summary.done} total={@summary.total} />
            <div>
              <p class="text-lg font-bold">{@summary.done} of {@summary.total} steps done</p>
              <p class="text-sm text-white/70">
                <span :if={@summary.next}>Next: {skill_name(@summary.next.skill_id)}</span>
                <span :if={!@summary.next}>All done!</span> · Plan v{@path.version}
              </p>
            </div>
          </div>

          <button
            id="open-editor"
            phx-click="open_editor"
            class="btn border-0 bg-white/15 text-white backdrop-blur hover:bg-white/25"
          >
            <.icon name="hero-adjustments-horizontal" class="size-5" /> Edit skills & goal
          </button>
        </div>
      </section>

      <div class="grid gap-6 lg:grid-cols-[360px_minmax(0,1fr)]">
        <div class="space-y-6 lg:sticky lg:top-24 lg:self-start">
          <.today_card schedule={@schedule} summary={@summary} today={@today} />

          <div
            :if={@explanation != []}
            id="what-changed"
            class="rise surface relative rounded-3xl border-l-4 border-l-info p-5"
          >
            <button
              id="dismiss-explanation"
              phx-click="dismiss_explanation"
              class="btn btn-ghost btn-xs btn-circle absolute right-3 top-3"
              aria-label="Dismiss"
            >
              <.icon name="hero-x-mark" class="size-4" />
            </button>
            <p class="mb-2 flex items-center gap-2 font-bold">
              <.icon name="hero-arrow-path-rounded-square" class="size-5 text-info" /> What changed
            </p>
            <ul class="space-y-1.5 text-sm">
              <li :for={line <- @explanation} class="flex gap-2">
                <span class="mt-2 size-1.5 shrink-0 rounded-full bg-info"></span>
                <span>{line}</span>
              </li>
            </ul>
          </div>
        </div>

        <.panel
          id="path-panel"
          title="Your map"
          icon="hero-map"
          subtitle="Tap a step to see its sessions. Switch to the list to reorder."
          class="rise rise-1 relative"
        >
          <:actions>
            <div class="flex rounded-full bg-base-content/5 p-1" role="tablist">
              <button
                :for={
                  {view, label, icon} <- [
                    {"map", "Map", "hero-map"},
                    {"list", "List", "hero-list-bullet"}
                  ]
                }
                id={"view-#{view}"}
                phx-click="set_view"
                phx-value-view={view}
                role="tab"
                aria-selected={to_string(@view == view)}
                class={[
                  "flex items-center gap-1.5 rounded-full px-3 py-1.5 text-sm font-semibold transition",
                  @view == view && "bg-base-100 text-primary shadow",
                  @view != view && "text-base-content/60 hover:text-base-content"
                ]}
              >
                <.icon name={icon} class="size-4" /> {label}
              </button>
            </div>
          </:actions>

          <div class={["relative", @view != "map" && "hidden"]}>
            <div
              id="skill-map"
              phx-hook="SkillMap"
              phx-update="ignore"
              class="route-board h-[620px] w-full rounded-2xl"
              aria-label="Skill map. The same path is available in the list view."
            >
            </div>
            <.legend />
            <button
              id="reorder-from-map"
              phx-click="set_view"
              phx-value-view="list"
              class="absolute right-3 top-3 flex items-center gap-1.5 rounded-full bg-white/10 px-3 py-1.5 text-xs font-semibold text-white ring-1 ring-white/20 backdrop-blur transition hover:bg-white/20"
            >
              <.icon name="hero-arrows-up-down-mini" class="size-4" /> Change the order
            </button>
          </div>

          <div class={["space-y-4", @view != "list" && "hidden"]}>
            <div
              :if={@debating || @debate}
              id="debate"
              class="rise space-y-2 rounded-2xl border border-base-content/10 bg-base-content/[0.03] p-4 text-sm"
            >
              <.thinking :if={@debating} label="Checking that order against the prerequisites…" />
              <div :if={@debate && !@debating} class="space-y-2">
                <p class="flex justify-end">
                  <span class="rounded-2xl rounded-br-sm bg-primary px-3 py-2 text-primary-content">
                    {@debate.ask}
                  </span>
                </p>
                <div class="flex items-start gap-2">
                  <span class="grid size-8 shrink-0 place-items-center rounded-full bg-gradient-to-br from-primary to-secondary text-white">
                    <.icon name="hero-sparkles-mini" class="size-4" />
                  </span>
                  <div class="space-y-1.5">
                    <.source_badge id="debate-source" result={@debate.result} />
                    <p class={[
                      "rounded-2xl rounded-tl-sm px-3 py-2",
                      @debate.result.value.verdict == :accept &&
                        "bg-emerald-100 text-emerald-950",
                      @debate.result.value.verdict == :reject && "bg-rose-100 text-rose-950"
                    ]}>
                      {@debate.result.value.message}
                    </p>
                  </div>
                </div>
              </div>
            </div>
            <p class="flex items-center gap-1.5 text-xs text-base-content/60">
              <.icon name="hero-arrows-up-down-mini" class="size-4" />
              Drag a step by its handle, or use the arrows. The coach checks your new order.
            </p>
            <ol id="steps" phx-update="stream" phx-hook="StepSorter" class="space-y-2">
              <li
                :for={{dom_id, step} <- @steps}
                id={dom_id}
                data-step-id={step.id}
                class={[
                  "group flex items-center gap-3 rounded-2xl border p-3 transition",
                  step.status == :done && "border-transparent bg-base-content/5 text-base-content/50",
                  step.status == :todo &&
                    "border-base-content/10 bg-base-100 hover:border-primary/40 hover:shadow-md"
                ]}
              >
                <span
                  data-drag-handle
                  class="cursor-grab text-base-content/30 hover:text-base-content"
                  aria-hidden="true"
                >
                  <.icon name="hero-bars-3" class="size-4" />
                </span>
                <span class={[
                  "grid size-8 shrink-0 place-items-center rounded-full text-sm font-bold",
                  step.status == :done && "bg-success text-success-content",
                  step.status == :todo && "bg-primary/10 text-primary"
                ]}>
                  <.icon :if={step.status == :done} name="hero-check-mini" class="size-4" />
                  <span :if={step.status == :todo}>{step.position}</span>
                </span>
                <button
                  id={"open-step-#{step.id}"}
                  phx-click="select_step"
                  phx-value-skill_id={step.skill_id}
                  class={[
                    "flex-1 text-left font-semibold hover:text-primary",
                    step.status == :done && "line-through"
                  ]}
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
                    class="text-base-content/40 hover:text-primary disabled:opacity-20"
                    aria-label={"Move #{skill_name(step.skill_id)} earlier"}
                  >
                    <.icon name="hero-chevron-up-mini" class="size-4" />
                  </button>
                  <button
                    id={"move-down-#{step.id}"}
                    phx-click="reorder"
                    phx-value-step_id={step.id}
                    phx-value-to={step.position + 1}
                    class="text-base-content/40 hover:text-primary"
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
                do: "absolute bottom-8 right-8 top-24 w-[24rem] max-w-[calc(100%-4rem)]",
                else: "mt-4"
            }
          />
        </.panel>
      </div>
    </div>
    """
  end

  attr :editor_open, :boolean, required: true
  attr :analysis, Gaps.Analysis, required: true
  slot :inner_block, required: true

  defp editor_drawer(assigns) do
    ~H"""
    <div id="editor">
      <div
        phx-click="close_editor"
        class={[
          "drawer-scrim fixed inset-0 z-40 bg-black/40 backdrop-blur-sm",
          @editor_open && "opacity-100",
          !@editor_open && "pointer-events-none opacity-0"
        ]}
      >
      </div>
      <aside
        class={[
          "drawer-panel fixed inset-y-0 right-0 z-40 flex w-full max-w-lg flex-col bg-base-200 shadow-2xl",
          @editor_open && "translate-x-0",
          !@editor_open && "translate-x-full"
        ]}
        inert={!@editor_open}
        phx-window-keydown={@editor_open && "close_editor"}
        phx-key="Escape"
      >
        <div class="flex items-center justify-between border-b border-base-content/10 px-6 py-4">
          <div>
            <p class="text-lg font-bold">Edit skills & goal</p>
            <p class="text-sm text-base-content/60">Your map updates as you change things.</p>
          </div>
          <button
            id="close-editor"
            phx-click="close_editor"
            class="btn btn-ghost btn-circle btn-sm"
            aria-label="Close"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <div class="flex-1 space-y-5 overflow-y-auto p-5">
          {render_slot(@inner_block)}
          <button id="save-goal" type="submit" form="goal-form" class="btn btn-primary w-full">
            Save goal and update my map
          </button>
          <.gap_panel analysis={@analysis} />
        </div>
      </aside>
    </div>
    """
  end

  defp legend(assigns) do
    ~H"""
    <div
      class="pointer-events-none absolute bottom-3 left-3 flex flex-wrap gap-x-3 gap-y-1 rounded-xl bg-black/40 px-3 py-2 text-[11px] font-medium text-white/90 backdrop-blur"
      aria-hidden="true"
    >
      <span class="flex items-center gap-1.5">
        <span class="size-2.5 rounded-full bg-gradient-to-br from-primary to-secondary"></span> You
      </span>
      <span class="flex items-center gap-1.5">
        <span class="size-2.5 rounded-full bg-[#ec4899]"></span> Next stop
      </span>
      <span class="flex items-center gap-1.5">
        <span class="size-2.5 rounded-full border-2 border-[#a5b4fc] bg-white"></span> To learn
      </span>
      <span class="flex items-center gap-1.5">
        <span class="size-2.5 rounded-full border-2 border-[#fbbf24] bg-white"></span>
        Part of your goal
      </span>
      <span class="flex items-center gap-1.5">
        <span class="size-2.5 rounded-full bg-[#10b981]"></span> Done
      </span>
      <span class="flex items-center gap-1.5">
        <span class="h-2.5 w-4 rounded bg-[#334155] ring-1 ring-[#64748b]"></span> You know this
      </span>
    </div>
    """
  end

  attr :schedule, :map, required: true
  attr :summary, :map, required: true
  attr :today, Date, required: true

  defp today_card(assigns) do
    assigns = assign(assigns, next: List.first(assigns.schedule.upcoming))

    ~H"""
    <section id="today" class="surface rise overflow-hidden rounded-3xl">
      <div class="flex items-center justify-between border-b border-base-content/10 px-5 py-4">
        <div class="flex items-center gap-3">
          <span class="relative grid size-10 place-items-center rounded-xl bg-gradient-to-br from-amber-400 to-orange-500 text-white shadow-lg shadow-orange-500/30">
            <.icon name="hero-sun" class="size-5" />
          </span>
          <div>
            <h2 class="font-bold leading-tight">Today</h2>
            <p class="text-xs text-base-content/60">{Calendar.strftime(@today, "%A %d %B")}</p>
          </div>
        </div>
        <span
          :if={@schedule.missed_days > 0}
          class="rounded-full bg-amber-100 px-2.5 py-1 text-xs font-bold text-amber-900"
        >
          {@schedule.missed_days} missed {if @schedule.missed_days == 1, do: "day", else: "days"}
        </span>
      </div>

      <div class="space-y-4 p-5">
        <div
          :if={@schedule.recap}
          id="recap"
          class="flex gap-3 rounded-2xl bg-amber-50 p-3 text-sm text-amber-950"
        >
          <.icon name="hero-hand-raised" class="mt-0.5 size-5 shrink-0 text-amber-600" />
          <p>{@schedule.recap}</p>
        </div>

        <p
          :if={@next && @next.date != @today}
          id="done-for-today"
          class="flex items-center gap-2 rounded-2xl bg-success/10 p-3 text-sm font-semibold text-success"
        >
          <.icon name="hero-check-badge" class="size-5" /> You're done for today. Here's what's next.
        </p>

        <div :if={@next} id="next-session" class="space-y-3">
          <div class="flex flex-wrap items-center gap-2 text-xs font-semibold">
            <span class="rounded-full bg-primary/10 px-2.5 py-1 text-primary">
              {skill_name(@next.session.skill_id)}
            </span>
            <span class="inline-flex items-center gap-1 rounded-full bg-base-content/5 px-2.5 py-1 text-base-content/70">
              <.icon name="hero-clock-mini" class="size-3.5" /> {@next.session.minutes} min
            </span>
            <span :if={@next.date != @today} class="text-base-content/60">
              {Calendar.strftime(@next.date, "%A")}
            </span>
          </div>
          <p class="text-lg font-bold leading-snug">{@next.session.title}</p>
          <p class="text-sm text-base-content/75">{@next.session.task}</p>
          <div class="flex gap-2 pt-1">
            <button
              id="complete-today"
              phx-click="complete_session"
              phx-value-session-id={@next.session.id}
              phx-value-skill-id={@next.session.skill_id}
              class="btn btn-success flex-1"
            >
              <.icon name="hero-check" class="size-4" />
              {if @next.date == @today, do: "I did it", else: "Do it early"}
            </button>
            <button
              id="open-today-step"
              phx-click="select_step"
              phx-value-skill_id={@next.session.skill_id}
              class="btn btn-ghost"
            >
              Details
            </button>
          </div>
        </div>

        <ul :if={length(@schedule.upcoming) > 1} class="relative space-y-3 pl-5 text-sm">
          <span class="absolute bottom-2 left-[5px] top-2 w-px bg-base-content/15"></span>
          <li
            :for={%{date: date, session: session} <- Enum.slice(@schedule.upcoming, 1, 4)}
            class="relative"
          >
            <span class="absolute -left-5 top-1.5 size-2.5 rounded-full border-2 border-base-100 bg-base-content/30"></span>
            <p class="text-xs text-base-content/50">{Calendar.strftime(date, "%a %d %b")}</p>
            <p class="font-medium">{session.title}</p>
          </li>
        </ul>

        <div :if={@next == nil && @summary.next} class="space-y-3">
          <p class="text-sm text-base-content/70">
            Your next step is <span class="font-bold text-base-content">{skill_name(@summary.next.skill_id)}</span>.
            Let the coach split it into 20-minute sessions.
          </p>
          <button
            id="plan-sessions"
            phx-click="select_step"
            phx-value-skill_id={@summary.next.skill_id}
            class="btn btn-primary btn-glow w-full"
          >
            <.icon name="hero-sparkles" class="size-4" /> Plan my sessions
          </button>
        </div>

        <div :if={@next == nil && @summary.next == nil} class="py-4 text-center">
          <p class="text-4xl">🎉</p>
          <p class="mt-2 font-bold">Every step is done.</p>
          <p class="text-sm text-base-content/60">Set a new goal to keep going.</p>
        </div>
      </div>
    </section>
    """
  end

  @levels [
    {"1", "Heard of it"},
    {"2", "Tried it"},
    {"3", "Use it"},
    {"4", "Strong"},
    {"5", "Expert"}
  ]

  attr :profile, :map, required: true
  attr :skill_query, :string, required: true
  attr :skill_results, :list, required: true
  attr :picked_skill, SkillGraph.Skill, default: nil
  attr :skill_level, :string, required: true

  defp skills_panel(assigns) do
    assigns = assign(assigns, level_options: @levels)

    ~H"""
    <.panel
      id="skills-panel"
      title="What do you already know?"
      icon="hero-academic-cap"
      subtitle="Let us fill it in from GitHub or your CV, or add skills one by one. 'Use it' or better counts as known."
    >
      <.live_component
        module={PathfinderWeb.ProfileLive.SkillImport}
        id="skill-import"
        known={Map.new(@profile.skills, &{&1.skill_id, &1.level})}
      />

      <p class="my-4 flex items-center gap-3 text-xs font-medium uppercase tracking-wider text-base-content/40">
        <span class="h-px flex-1 bg-base-content/10"></span>
        or add them one by one <span class="h-px flex-1 bg-base-content/10"></span>
      </p>

      <.form
        for={%{}}
        as={:skill}
        id="skill-form"
        phx-change="search_skill"
        phx-submit="add_skill"
        class="space-y-3"
      >
        <input type="hidden" name="skill[skill_id]" value={@picked_skill && @picked_skill.id} />

        <div :if={!@picked_skill} class="relative">
          <.icon
            name="hero-magnifying-glass"
            class="pointer-events-none absolute left-3.5 top-3 z-10 size-5 text-base-content/40"
          />
          <input
            id="skill-query"
            type="text"
            name="skill[query]"
            value={@skill_query}
            placeholder="Try JavaScript, SQL, Docker…"
            autocomplete="off"
            phx-debounce="150"
            class="input w-full pl-11"
          />
          <ul
            :if={@skill_results != []}
            id="skill-results"
            class="absolute z-20 mt-1 w-full overflow-hidden rounded-2xl border border-base-content/10 bg-base-100 shadow-xl"
          >
            <li :for={skill <- @skill_results}>
              <button
                type="button"
                id={"pick-skill-#{skill.id}"}
                phx-click="pick_skill"
                phx-value-skill-id={skill.id}
                class="flex w-full items-center justify-between px-4 py-2.5 text-left text-sm hover:bg-primary/10"
              >
                <span class="font-medium">{skill.name}</span>
                <span :if={skill.parent_id} class="text-xs text-base-content/50">
                  builds on {skill_name(skill.parent_id)}
                </span>
              </button>
            </li>
          </ul>
          <p
            :if={@skill_results == [] && String.trim(@skill_query) != ""}
            class="mt-1 px-1 text-xs text-base-content/50"
          >
            No match in the skill list.
          </p>
        </div>

        <div
          :if={@picked_skill}
          class="pop space-y-3 rounded-2xl border border-primary/30 bg-primary/5 p-3"
        >
          <div class="flex items-center justify-between">
            <span class="font-bold">{@picked_skill.name}</span>
            <button
              type="button"
              phx-click="unpick_skill"
              class="btn btn-ghost btn-xs"
              aria-label="Pick another skill"
            >
              Change
            </button>
          </div>
          <div class="grid grid-cols-5 gap-1.5" role="radiogroup" aria-label="How well you know it">
            <label :for={{value, label} <- @level_options} class="cursor-pointer">
              <input
                type="radio"
                name="skill[level]"
                value={value}
                checked={@skill_level == value}
                class="peer sr-only"
              />
              <span class="flex flex-col items-center rounded-xl border border-base-content/10 bg-base-100 px-1 py-2 text-center text-[11px] leading-tight transition peer-checked:border-primary peer-checked:bg-primary peer-checked:text-primary-content peer-focus-visible:ring-2 peer-focus-visible:ring-primary">
                <span class="text-base font-bold">{value}</span>{label}
              </span>
            </label>
          </div>
          <div class="flex items-end gap-2">
            <label class="flex-1 text-xs text-base-content/60">
              Years using it
              <input
                type="number"
                name="skill[years]"
                value="1"
                min="0"
                max="50"
                class="input input-sm mt-1 w-full"
              />
            </label>
            <button id="add-skill" class="btn btn-primary btn-sm">
              <.icon name="hero-plus" class="size-4" /> Add
            </button>
          </div>
        </div>
      </.form>

      <ul id="known-skills" class="mt-4 flex flex-wrap gap-2">
        <li
          :if={@profile.skills == []}
          class="w-full rounded-2xl border border-dashed border-base-content/15 p-4 text-center text-sm text-base-content/55"
        >
          Nothing yet. Add the tools and languages you use, even a little.
        </li>
        <li
          :for={skill <- @profile.skills}
          id={"skill-#{skill.skill_id}"}
          class="pop group inline-flex items-center gap-2 rounded-full border border-base-content/10 bg-base-100 py-1.5 pl-3 pr-1.5 text-sm"
        >
          <span class="font-semibold">{skill_name(skill.skill_id)}</span>
          <.level_dots level={skill.level} />
          <button
            id={"remove-skill-#{skill.skill_id}"}
            phx-click="remove_skill"
            phx-value-skill-id={skill.skill_id}
            class="grid size-5 place-items-center rounded-full text-base-content/40 hover:bg-error/10 hover:text-error"
            aria-label={"Remove #{skill_name(skill.skill_id)}"}
          >
            <.icon name="hero-x-mark-mini" class="size-3.5" />
          </button>
        </li>
      </ul>
    </.panel>
    """
  end

  attr :goal_form, Phoenix.HTML.Form, required: true
  attr :goal_text, :string, required: true
  attr :goal_kind, :atom, required: true
  attr :draft_targets, :list, required: true
  attr :interpretation, :map, default: nil
  attr :interpreting, :boolean, required: true

  defp goal_panel(assigns) do
    assigns = assign(assigns, :kinds, @kinds)

    ~H"""
    <.panel
      id="goal-panel"
      title="Where do you want to go?"
      icon="hero-flag"
      subtitle="In your own words: a job, something to build, or a new technology."
    >
      <.form
        for={@goal_form}
        id="goal-form"
        phx-change="goal_change"
        phx-submit="save_goal"
        class="space-y-3"
      >
        <div class="flex flex-wrap gap-2" role="radiogroup" aria-label="Kind of goal">
          <label :for={{kind, label} <- @kinds} class="cursor-pointer">
            <input
              type="radio"
              name="goal[goal_kind]"
              value={kind}
              checked={@goal_kind == kind}
              class="peer sr-only"
            />
            <span class="inline-block rounded-full border border-base-content/15 px-3.5 py-1.5 text-sm font-medium transition peer-checked:border-primary peer-checked:bg-primary peer-checked:text-primary-content peer-focus-visible:ring-2 peer-focus-visible:ring-primary">
              {label}
            </span>
          </label>
        </div>
        <textarea
          id="goal-text"
          name="goal[goal_text]"
          rows="2"
          placeholder="e.g. Backend developer at a fintech"
          phx-debounce="200"
          class="textarea w-full text-base"
        >{@goal_text}</textarea>
      </.form>

      <button
        id="interpret-goal"
        phx-click="interpret"
        class="btn btn-glow mt-3 w-full border-0 bg-gradient-to-r from-primary to-secondary text-white"
        disabled={@interpreting}
      >
        <span :if={@interpreting} class="loading loading-spinner loading-xs"></span>
        <.icon :if={!@interpreting} name="hero-sparkles" class="size-4" />
        {if @interpreting, do: "Reading your goal…", else: "Suggest the skills I need"}
      </button>

      <div :if={@interpreting} class="mt-3">
        <.thinking label="Matching your goal to the skill list…" />
      </div>

      <div
        :if={@interpretation && !@interpreting}
        id="interpretation"
        class="rise mt-3 space-y-1.5 rounded-2xl bg-base-content/[0.03] p-3"
      >
        <.source_badge id="interpretation-source" result={@interpretation} />
        <p class="text-sm text-base-content/80">{@interpretation.value.rationale}</p>
      </div>

      <p class="mb-2 mt-5 text-sm font-bold">Skills to aim for</p>
      <ul id="draft-targets" class="mb-3 flex flex-wrap gap-2">
        <li
          :if={@draft_targets == []}
          class="w-full rounded-2xl border border-dashed border-base-content/15 p-3 text-center text-sm text-base-content/55"
        >
          Let the AI suggest some, or add your own below.
        </li>
        <li
          :for={skill_id <- @draft_targets}
          id={"target-#{skill_id}"}
          class="pop inline-flex items-center gap-1 rounded-full bg-amber-200 py-1 pl-3 pr-1 text-sm font-semibold text-amber-950"
        >
          <.icon name="hero-flag-mini" class="size-3.5" />
          {skill_name(skill_id)}
          <button
            id={"remove-target-#{skill_id}"}
            phx-click="remove_target"
            phx-value-skill-id={skill_id}
            aria-label={"Remove #{skill_name(skill_id)}"}
            class="grid size-5 place-items-center rounded-full hover:bg-amber-300"
          >
            <.icon name="hero-x-mark-mini" class="size-3.5" />
          </button>
        </li>
      </ul>
      <.form for={%{}} as={:target} id="target-form" phx-change="add_target">
        <.input
          name="target[skill_id]"
          value=""
          type="select"
          prompt="+ Add a skill to aim for"
          options={skill_options(@draft_targets)}
        />
      </.form>
    </.panel>
    """
  end

  attr :analysis, :map, required: true

  defp gap_panel(assigns) do
    ~H"""
    <.panel
      id="gap-panel"
      title="Here's what you're missing"
      icon="hero-puzzle-piece"
      subtitle={gap_subtitle(@analysis)}
    >
      <ul id="gap-missing" class="mb-4 grid gap-2 sm:grid-cols-2">
        <li
          :if={@analysis.missing == []}
          class="col-span-full rounded-2xl border border-dashed border-base-content/15 p-4 text-center text-sm text-base-content/55"
        >
          Nothing to learn yet. Set a goal first.
        </li>
        <li
          :for={item <- @analysis.missing}
          id={"gap-#{item.skill.id}"}
          class="pop flex items-center justify-between gap-2 rounded-2xl border border-base-content/10 bg-base-100 px-3 py-2.5 text-sm"
        >
          <span class="font-semibold">{item.skill.name}</span>
          <span class="flex items-center gap-1.5">
            <.reason_badge reason={item.reason} />
            <button
              id={"gap-remove-#{item.skill.id}"}
              phx-click="gap_remove"
              phx-value-skill-id={item.skill.id}
              class="grid size-6 place-items-center rounded-full text-base-content/35 hover:bg-error/10 hover:text-error"
              aria-label={"I don't need #{item.skill.name}"}
              title="I don't need this"
            >
              <.icon name="hero-minus-mini" class="size-4" />
            </button>
          </span>
        </li>
      </ul>

      <div
        :if={@analysis.covered != []}
        id="gap-covered"
        class="mb-3 flex flex-wrap items-center gap-1.5 text-sm"
      >
        <span class="mr-1 inline-flex items-center gap-1 font-semibold text-success">
          <.icon name="hero-check-badge" class="size-4" /> Already covered:
        </span>
        <span
          :for={item <- @analysis.covered}
          class="rounded-full bg-success/10 px-2 py-0.5 text-xs font-medium"
        >
          {item.skill.name}
        </span>
      </div>

      <div :if={@analysis.removed != []} id="gap-removed" class="mb-3 flex flex-wrap gap-1.5 text-sm">
        <span class="mr-1 text-base-content/60">Skipped by you:</span>
        <button
          :for={item <- @analysis.removed}
          id={"gap-restore-#{item.skill.id}"}
          phx-click="gap_restore"
          phx-value-skill-id={item.skill.id}
          class="rounded-full bg-base-content/5 px-2 py-0.5 text-xs line-through hover:no-underline"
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
          prompt="+ Add something else you want to learn"
          options={skill_options(Enum.map(@analysis.missing, & &1.skill.id))}
        />
      </.form>
    </.panel>
    """
  end

  defp gap_subtitle(%{missing: []}), do: "Your goal decides what goes here."

  defp gap_subtitle(%{missing: missing}),
    do: "#{count_label(length(missing), "skill")} to learn. Tap − to skip one you don't need."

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
        "rise z-10 overflow-y-auto rounded-3xl border border-base-content/10 bg-base-100 p-5 shadow-2xl",
        @class
      ]}
    >
      <div class="mb-3 flex items-start justify-between gap-2">
        <div>
          <p :if={@step} class="text-xs font-bold uppercase tracking-widest text-primary">
            Step {@step.position}
          </p>
          <h3 class="text-xl font-extrabold tracking-tight">{@skill.name}</h3>
        </div>
        <button
          id="close-step"
          phx-click="close_step"
          class="btn btn-ghost btn-circle btn-sm"
          aria-label="Close"
        >
          <.icon name="hero-x-mark" class="size-5" />
        </button>
      </div>

      <div class="mb-4 flex flex-wrap items-center gap-2 text-sm">
        <.reason_badge :if={@step} reason={@step.reason} />
        <span :if={@skill.parent_id} class="text-base-content/60">
          Needs {SkillGraph.get(@skill.parent_id).name}
        </span>
      </div>

      <div
        :if={@transfers != []}
        id="transfer-hint"
        class="mb-4 space-y-2 rounded-2xl bg-sky-50 p-4 text-sm text-sky-950"
      >
        <p class="flex items-center gap-1.5 font-bold">
          <.icon name="hero-bolt" class="size-4 text-sky-600" />
          Head start: you know {Enum.map_join(@transfers, " and ", & &1.name)}
        </p>
        <.thinking :if={@advice == nil} label="Working out what carries over…" />
        <div :if={@advice} class="space-y-2">
          <.source_badge id="advice-source" result={@advice} />
          <p>{@advice.value.summary}</p>
          <div :if={@advice.value.carries_over != []}>
            <p class="text-xs font-bold uppercase tracking-wide text-sky-800/70">
              Skim, you know this
            </p>
            <p>{Enum.join(@advice.value.carries_over, " · ")}</p>
          </div>
          <div :if={@advice.value.new_here != []}>
            <p class="text-xs font-bold uppercase tracking-wide text-sky-800/70">
              Focus, this is new
            </p>
            <p>{Enum.join(@advice.value.new_here, " · ")}</p>
          </div>
        </div>
      </div>

      <.thinking :if={@coaching == nil} label="Splitting this step into 20-minute sessions…" />

      <div :if={@coaching} class="space-y-3">
        <div class="flex items-center justify-between gap-2">
          <p class="text-sm font-bold">Sessions</p>
          <.source_badge id="coaching-source" result={@coaching} />
        </div>
        <ol id="sessions" class="space-y-2">
          <li
            :for={session <- @coaching.sessions}
            id={"session-#{session.id}"}
            class={[
              "rounded-2xl border p-3 transition",
              session.completed_at && "border-transparent bg-success/10 text-base-content/60",
              !session.completed_at && "border-base-content/10 bg-base-100"
            ]}
          >
            <p class="flex items-center justify-between gap-2 text-sm font-bold">
              <span>{session.position}. {session.title}</span>
              <span class="flex shrink-0 items-center gap-2">
                <span class="text-xs font-medium text-base-content/50">{session.minutes} min</span>
                <button
                  :if={!session.completed_at}
                  id={"complete-session-#{session.id}"}
                  phx-click="complete_session"
                  phx-value-session-id={session.id}
                  phx-value-skill-id={session.skill_id}
                  class="btn btn-xs btn-success btn-outline rounded-full"
                >
                  Mark done
                </button>
                <.icon
                  :if={session.completed_at}
                  name="hero-check-circle-solid"
                  class="pop size-5 text-success"
                />
              </span>
            </p>
            <p class="mt-1 text-sm">{session.task}</p>
            <p class="mt-1.5 flex gap-1.5 text-sm text-base-content/60">
              <.icon name="hero-question-mark-circle" class="mt-0.5 size-4 shrink-0" />
              {session.self_check}
            </p>
          </li>
        </ol>
      </div>

      <button
        :if={@step && @step.status == :todo}
        id="complete-step"
        phx-click="complete_step"
        phx-value-step-id={@step.id}
        class="btn btn-success mt-4 w-full rounded-2xl"
      >
        <.icon name="hero-trophy" class="size-4" /> I've learned this step
      </button>
      <p
        :if={@step && @step.status == :done}
        class="mt-4 flex items-center justify-center gap-1.5 text-sm font-semibold text-success"
      >
        <.icon name="hero-check-badge-solid" class="size-5" /> Done. Nice work.
      </p>
    </aside>
    """
  end
end
