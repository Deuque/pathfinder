# CLAUDE.md

Project: **Pathfinder**, a service that takes a developer's skills and a goal and returns a personal learning path they can work through step by step. Built for the Proxify "Go beyond your stack" hackathon in **Elixir + Phoenix LiveView** (a "far" stack for the author, who is new to Elixir).

## Context files (read these first)

- `docs/BRIEF.md`: the official hackathon brief (the starter kit README): the five core capabilities, judging, submission checklist, rules. It wins over this file if they disagree.
- `.worklog/README.md`: the decision log. Decisions get IDs (D1, D2…); commits that carry one out end with a `Decision: Dn` trailer. Never squash, rebase or force-push.
- `priv/skills.json`: the skill graph.

Plan: Fri setup + SkillGraph · Sat Profiles, Gaps, Paths · Sun Progress, re-plan, LiveView UI + animated graph · Mon Agent feature + failure modes + extensions · Tue README, demo video, scrub session logs, submit (deadline Wed 9 Dec 09:00 CET).

## How to work with me (the human)

- I'm new to Elixir. When you introduce an idiom (pattern matching in function heads, `with`, behaviours, supervisors, GenServer, Ecto changesets), add one line in your reply explaining *why* it is the idiomatic choice. Don't hide it.
- Small commits, one concern each. The agent commits finished, verified work (stage by explicit path, never `git add -A`) with a `Co-Authored-By` trailer.
- The agent keeps `.worklog/README.md` up to date and commits it. Follow the brief: log a decision in the same commit as its first code or earlier, tag every commit that carries it out with `Decision: Dn` (in the final trailer block), keep the file under 200 lines, no personal details. Record what actually happened, including what the agent proposed and what I chose.

## Hard rules

- **No secrets anywhere.** API keys only via `System.get_env/1` in `config/runtime.exs`. Never write keys, tokens or `.env` contents into code, tests, fixtures, logs or the database.
- The skill graph comes from `priv/skills.json` (copied from the starter kit). Never hardcode skills elsewhere. LLM output that names skills must be validated against this graph; unknown skills are dropped.
- Every LLM call must have a deterministic fallback. The app must work end to end with no API key set.
- Run `mix format`, `mix compile --warnings-as-errors`, `mix credo --strict` and `mix test` before declaring a task done (`mix precommit` runs them all). Report the results.

## Stack

- Elixir (latest stable), Phoenix + LiveView, Ecto with SQLite (`ecto_sqlite3`) so judges can run it with zero setup.
- HTTP: `Req`. Tests: ExUnit + `Mox` for the LLM behaviour.
- Graph rendering: a LiveView JS hook around a JS graph library; the server pushes nodes/edges as events so the path animates in.

## Architecture (Phoenix contexts)

| Context | Responsibility |
|---|---|
| `Pathfinder.SkillGraph` | Loads `skills.json` at boot (into `:persistent_term`), exposes `get/1`, `ancestors/1`, `children/1`, `search/1`. `parent_id` = prerequisite. Pure functions. |
| `Pathfinder.Profiles` | Users, `user_skills` (skill_id, level 1–5, years), goal (`:role`, `:project`, `:stack` + target skill ids). |
| `Pathfinder.Gaps` | Required = goal targets + their ancestors. Gap = required − known (level ≥ 3). Manual add/remove overrides are stored and respected. Pure, heavily tested. |
| `Pathfinder.Paths` | Orders gap skills topologically (parents first) into steps. Paths are versioned; a re-plan creates a new version and records a diff (added / removed / kept). Completed steps are never lost. |
| `Pathfinder.Progress` | Mark step done, compute next step, explain what changed when the path changes. |
| `Pathfinder.Agent` | All LLM features behind a `Pathfinder.LLM` behaviour (`Anthropic` adapter + `Fake` adapter for tests). |

## The signature view: animated skill map

The learning path is shown as an animated network graph (think "detective board" with strings between pins). This is the centrepiece of the demo video, so it must look great, but it's built **after** the engine works (Sunday) and gets at most one day.

- **Node colours:** known skills grey, skills to learn accent colour, the goal a distinct colour, "you" as the starting node.
- **Links:** solid = prerequisite (`parent_id` in the skill graph). Dashed = a shortcut/transfer ("you can skip or shorten this because you know X from another language").
- **Reveal:** when a path is generated, the server pushes nodes and links one by one over the LiveView socket; the links draw in and the camera pans/zooms to follow each new node.
- **Tap a node:** opens that step: what to learn, its ~20-minute sessions, the task and the self-check.
- **Progress:** completing a step turns its node grey and lights up the link to the next step.
- **Re-plan:** when the path changes, removed nodes fade out, new ones animate in, and a short "what changed" summary is shown.
- **Reorder:** the user can drag a step to a new position; the agent argues back if it breaks a prerequisite (see Order debate below).
- **List view fallback:** the same path as a plain accessible list, for mobile and screen readers. Always available.
- **Missed days:** steps are split into ~20-minute sessions; if the user misses a day, the next session adapts instead of the path breaking.

Library: choose one that works as a LiveView JS hook (e.g. Cytoscape.js, vis-network or D3-force). Record the choice as a decision in the worklog.

## Agent feature (the part judges test hardest)

1. **Goal interpreter:** free text goal ("backend role at a fintech", "ship a mobile app") → target skill ids from the graph.
2. **Transfer / skip advisor:** explains which steps can be shortened because the user already knows a related skill.
3. **Step coach:** turns each step into ~20-minute sessions with a concrete task and a self-check.
4. **Order debate:** the user proposes reordering; the agent pushes back if it breaks a prerequisite, or agrees and re-plans.

Failure handling, required for each:
- Calls run in `Task.Supervisor.async_nolink` with a timeout.
- Responses are parsed as JSON and validated (shape + skill ids exist). One retry on invalid output.
- On timeout, error or invalid output → deterministic fallback (keyword match for goals, template sessions for steps, rule-based prerequisite check for debates) and the UI shows a clear "AI unavailable, using rules" notice.
- A config flag `LLM_MODE=fail|slow|fake|live` lets us demo failures on purpose.

## Testing priorities

1. `SkillGraph`, `Gaps`, `Paths` pure functions: exhaustive unit tests (property tests welcome).
2. `Agent` with `Mox`: success, timeout, malformed JSON, unknown skill ids, API error.
3. LiveView tests for the main flow: create profile → set goal → see gap → see path → complete a step → re-plan.
