defmodule PathfinderWeb.ProfileLiveTest do
  use PathfinderWeb.ConnCase, async: false

  import Mox
  import Phoenix.LiveViewTest

  alias Pathfinder.Agent.CircuitBreaker
  alias Pathfinder.LLM.Mock
  alias Pathfinder.Profiles

  @javascript 7
  @nodejs 33
  @nextjs 113
  @docker 13

  @moduletag :capture_log

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    CircuitBreaker.reset()
    :ok
  end

  test "creating a profile opens it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: "/profiles/" <> _}}} =
             view |> form("#profile-form", profile: %{name: "Ada"}) |> render_submit()
  end

  test "skills pasted from a CV are suggested, reviewed and added", %{conn: conn} do
    expect(Mock, :complete, fn %{feature: :extract_skills} -> {:error, :no_api_key} end)
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")

    view |> element("#import-tab-cv") |> render_click()

    view
    |> form("#cv-import-form", cv: %{text: "Three years of Docker and Node.js at a startup."})
    |> render_submit()

    assert render_async(view) =~ "Named in your text"
    assert has_element?(view, "#suggested-#{@docker}")

    view
    |> element("#import-review")
    |> render_submit(%{
      review: %{
        picks: %{"#{@docker}" => "true", "#{@nodejs}" => "false"},
        levels: %{"#{@docker}" => "4", "#{@nodejs}" => "3"},
        years: %{"#{@docker}" => "3", "#{@nodejs}" => "0"}
      }
    })

    assert [%{skill_id: @docker, level: 4, years: 3}] = Profiles.get_profile!(profile.id).skills
    refute has_element?(view, "#skill-#{@nodejs}")
  end

  test "profile → goal → gap → path → step → done → re-plan", %{conn: conn} do
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")

    assert has_element?(view, "#setup-skills")

    view |> form("#skill-form", skill: %{query: "javasc"}) |> render_change()
    view |> element("#pick-skill-#{@javascript}") |> render_click()
    view |> form("#skill-form", skill: %{level: 4, years: 3}) |> render_submit()

    assert has_element?(view, "#skill-#{@javascript}")

    view |> element("#setup-next") |> render_click()
    assert has_element?(view, "#setup-goal")

    expect(Mock, :complete, fn %{feature: :interpret_goal} ->
      {:ok, %{"kind" => "project", "target_ids" => [@nextjs], "rationale" => "Next.js fits."}}
    end)

    view
    |> form("#goal-form", goal: %{goal_text: "Ship a web app", goal_kind: "project"})
    |> render_change()

    view |> element("#interpret-goal") |> render_click()
    render_async(view)

    assert has_element?(view, "#interpretation-source", "AI")
    assert has_element?(view, "#target-#{@nextjs}")

    view |> form("#goal-form") |> render_submit()

    assert has_element?(view, "#gap-#{@nodejs}", "Prerequisite")
    assert has_element?(view, "#gap-#{@nextjs}", "Goal")

    view |> element("#plan-path") |> render_click()
    assert has_element?(view, "#dashboard")
    view |> element("#view-list") |> render_click()

    assert has_element?(view, "#steps li", "Node.js")
    assert has_element?(view, "#what-changed", "Your first path has 2 steps.")

    expect(Mock, :complete, fn %{feature: :coach_step} -> {:error, :no_api_key} end)
    view |> element("#plan-sessions") |> render_click()
    render_async(view)

    assert has_element?(
             view,
             "#coaching-source",
             "AI is switched off here (no API key set up), so simple rules made this instead."
           )

    assert has_element?(view, "#sessions li")
    assert has_element?(view, "#next-session", "What Node.js is for")

    view |> element("#complete-today") |> render_click()
    assert has_element?(view, "#next-session", "First hands-on with Node.js")

    view |> element("#complete-step") |> render_click()
    assert has_element?(view, "#progress-summary", "1 of 2 steps done")

    view |> element("#open-editor") |> render_click()
    view |> element("#remove-target-#{@nextjs}") |> render_click()

    view
    |> form("#target-form", target: %{skill_id: @docker})
    |> render_change()

    view |> form("#goal-form") |> render_submit()

    assert has_element?(view, "#what-changed", "Dropped: Node.js, Next.js.")
    assert has_element?(view, "#what-changed", "finished work on Node.js stays in your history")
    assert has_element?(view, "#what-changed", "Added: Docker.")
    assert has_element?(view, "#progress-summary", "v2")
  end

  test "after missed days the plan slides forward with a recap", %{conn: conn} do
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, profile} = Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [@nodejs]})
    {:ok, path} = Pathfinder.Paths.plan(profile, "first plan")

    result = %Pathfinder.Agent.Result{
      source: :rules,
      value: Pathfinder.Agent.StepCoach.rules(Pathfinder.SkillGraph.get(@javascript), [])
    }

    [first | _] = Pathfinder.Progress.save_sessions(profile.id, @javascript, result)
    Pathfinder.Progress.complete_session(profile.id, first.id, ~U[2026-12-01 18:00:00Z])

    assert path.steps |> hd() |> Map.fetch!(:skill_id) == @javascript

    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}?today=2026-12-05")

    assert has_element?(view, "#today", "3 missed days")
    assert has_element?(view, "#recap", "shorter to ease you back in")
    assert has_element?(view, "#next-session", "15 min")
  end
end
