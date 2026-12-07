defmodule PathfinderWeb.ProfileLive.Show do
  use PathfinderWeb, :live_view

  import PathfinderWeb.PathComponents, only: [skill_name: 1]
  import PathfinderWeb.ProfileLive.ShowComponents

  alias Pathfinder.Agent.{GoalInterpreter, OrderDebate, StepCoach, TransferAdvisor}
  alias Pathfinder.{Gaps, Paths, Profiles, Progress, SkillGraph}
  alias Pathfinder.Paths.Graph
  alias Pathfinder.Profiles.Profile

  @reveal_ms 380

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
    Enum.find(Ecto.Enum.values(Profile, :goal_kind), :role, &(Atom.to_string(&1) == kind))
  end

  defp to_integer(value) when is_integer(value), do: value
  defp to_integer(value) when is_binary(value), do: String.to_integer(value)

  defp first_error(changeset) do
    {field, {message, _}} = hd(changeset.errors)
    "#{Phoenix.Naming.humanize(field)} #{message}."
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
end
