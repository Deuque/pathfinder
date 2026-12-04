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

  test "profile → goal → gap → path → step → done → re-plan", %{conn: conn} do
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")

    view
    |> form("#skill-form", skill: %{skill_id: @javascript, level: 4, years: 3})
    |> render_submit()

    assert has_element?(view, "#skill-#{@javascript}")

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
    view |> element("#view-list") |> render_click()

    assert has_element?(view, "#steps li", "Node.js")
    assert has_element?(view, "#what-changed", "Your first path has 2 steps.")

    expect(Mock, :complete, fn %{feature: :coach_step} -> {:error, :no_api_key} end)
    view |> element("button[phx-value-skill_id='#{@nodejs}']") |> render_click()
    render_async(view)

    assert has_element?(view, "#coaching-source", "AI is off (no API key set), using rules.")
    assert has_element?(view, "#sessions li")

    view |> element("#complete-step") |> render_click()
    assert has_element?(view, "#progress-summary", "1 of 2 steps done")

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
end
