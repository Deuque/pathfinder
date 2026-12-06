# Pathfinder

**Know where you are. See the way there.**

Pathfinder takes a developer's skills and a goal ("backend developer at a fintech", "ship a mobile app", "learn Kubernetes") and returns a personal learning path: what's missing, in a sensible order, drawn as a route from you to the goal, with one 20-minute session a day.

Built in **Elixir + Phoenix LiveView** for the Proxify "Go beyond your stack" hackathon, by a developer new to Elixir, with Claude Code as the coding agent.

**Demo video:** [watch on Google Drive](https://drive.google.com/file/d/1HMhywdcJJ7kx8vbQfzcaugKOKp52Vg0t/view?usp=sharing) (2:36)

![The learning path as a route from you to the goal](docs/images/map.png)

## Run it locally

You need Elixir 1.17 or later (built with Elixir 1.20 on Erlang/OTP 29). No database server, no Node.js, no API key.

```sh
mix setup        # dependencies, SQLite database, demo profile, assets
mix phx.server   # http://localhost:4000
```

Open http://localhost:4000 and either type a name and press **Map my path**, or press **See an example first** for a ready-made profile.

Without an API key every AI feature still works: simple rules take over and the screen says so. To turn the AI on, pick one:

| Model | How |
|---|---|
| Claude (default) | `ANTHROPIC_API_KEY=... mix phx.server` |
| Gemini, free tier | `LLM_MODE=gemini GEMINI_API_KEY=... mix phx.server` (free key from [Google AI Studio](https://aistudio.google.com)) |
| A local model, offline | `LLM_MODE=local mix phx.server` with [Ollama](https://ollama.com) running `qwen2.5:7b-instruct` (or set `OLLAMA_MODEL`) |

Keys are only ever read from the environment in `config/runtime.exs`. `scripts/llm_check.exs` times one AI suggestion against whichever model is configured.

### Make it fail on purpose

| `LLM_MODE` | What happens |
|---|---|
| `fail` | every AI call errors, so you see each rules fallback and its notice |
| `slow` | every AI call hangs past the 3 s timeout |
| `fake` | instant canned answers in the real shape, labelled `[fake AI]` |

### Travel in time

Add `?today=YYYY-MM-DD` to a profile URL to see how the plan reacts to missed days, for example `http://localhost:4000/profiles/1?today=2026-12-12`.

### Tests

```sh
mix test         # 93 tests, no network: the model and GitHub are stubbed
mix precommit    # compile with warnings as errors, format, test
```

## What it does

| Capability (from the brief) | In Pathfinder |
|---|---|
| **Skill profile** | Skills with a level (1–5) and years, and a goal: a role, a project or a new stack. Fill it in by searching skills, or let the AI read your **GitHub** profile or a pasted **CV / LinkedIn text** and suggest skills with levels, years and evidence. You review every suggestion before it's saved. |
| **Gap analysis** | Missing skills = goal targets plus their prerequisites from the skill graph, minus what you know at level 3 or above. Remove anything you don't need, add anything else; overrides are kept across re-plans. |
| **Learning path** | Steps ordered by prerequisite chains, starting from familiar ground, drawn as a route from "You" to the goal. Each step is split into ~20-minute sessions with a task and a self-check. A list view shows the same path for keyboard and screen-reader users. |
| **Progress check** | "Today" shows the one session to do now. Finishing a session or a step updates the map and says what's next. When a change to skills or goal changes the path, it becomes a new version with a plain-language "what changed" summary; finished work is never lost. Missed days don't pile up: the plan slides forward, opens with a recap, and goes shorter after a long break. |
| **Agent feature** | Five AI features, each with a deterministic fallback (below). |

![Skills suggested from a CV, each with the evidence the AI found](docs/images/import.png)

## The agent feature

| Feature | The AI… | Without the AI |
|---|---|---|
| Skill import | reads a GitHub profile (public repos: language, topics, description, last push) or CV text and suggests skills with level, years and evidence | repo languages map to skills (more repos, higher level); skill names found in the text |
| Goal interpreter | turns a goal in plain words into target skills | skill names in the goal, plus typical sets for common roles ("backend", "data analyst", …) |
| Step coach | splits a step into 20-minute sessions with a task and a self-check, aware of what you already know | template sessions |
| Transfer advisor | explains what carries over from a related skill you know, and what's new | a note naming the related skill |
| Order debate | when you move a step, agrees, or pushes back and explains the prerequisite you'd break | the same check against the skill graph, with a template message |

**It can't make things up.** Every answer is requested as JSON against a schema whose skill ids are an `enum` of the 100 ids in the skill graph, and is validated again on arrival: unknown ids are dropped, levels are clamped.

**When it fails, nothing breaks.** All calls go through `Pathfinder.Agent.run/3`:

1. The call runs in a supervised task (`Task.Supervisor.async_nolink`) with a timeout.
2. An invalid answer gets one retry.
3. Timeout, error, crash, refusal or a second invalid answer → the feature's rules produce the result, marked **Rules** with a reason ("AI took too long, using rules.").
4. After 3 failures in a row a circuit breaker (a GenServer) skips the AI for 60 seconds.

Every result carries its source, so the UI always shows whether you're looking at **AI** or **Rules**.

![The AI is down: rules answer, and the screen says so](docs/images/fallback.png)

## How it's built

```
lib/pathfinder/
  skill_graph.ex      priv/skills.json loaded once into :persistent_term; pure lookups
  profiles.ex         profiles, skills (level, years), goal
  gaps.ex             required − known, with manual overrides (pure)
  paths.ex            ordering, versioned paths and their diffs
  progress.ex         steps and sessions done, next step, what changed
  progress/schedule.ex  sessions on days; missed-day rules (pure)
  agent.ex            run/3: supervised call, timeout, retry, fallback, circuit breaker
  agent/              the five AI features, each with validate/1 and rules
  llm/                the Pathfinder.LLM behaviour: Anthropic, Gemini, Ollama, Fake, Failing, Slow
  github.ex           public repositories via the GitHub API
lib/pathfinder_web/live/profile_live/
  index.ex            home page
  show.ex             guided setup, then the dashboard
  skill_import.ex     the import as a LiveComponent
assets/js/hooks/      the map (Cytoscape.js), drag-to-reorder (SortableJS), confetti
```

- **Data:** SQLite through `ecto_sqlite3`, so it runs with no setup.
- **The map:** the server pushes nodes and links over the LiveView socket; a JS hook draws the route and animates it in step by step.
- **Long AI calls** use LiveView's `start_async`, so the page stays responsive and shows a placeholder while the model works.
- **Tests:** ExUnit and Mox for the model boundary, `Req.Test` stubs for HTTP. Pure contexts (`Gaps`, `Paths`, `Schedule`) are tested directly.

Every decision that shaped it, with the options weighed and the commits that carry it out, is in the [work log](.worklog/README.md).

## Extensions

- **Skill import from GitHub or a CV**, reviewed before saving.
- **The route map**, animated as it's built, re-planned and completed.
- **Missed days** handled without guilt: slide forward, recap, shorter session.
- **Drag to reorder** with the AI arguing back.
- **Transfer advice** from skills you already know.
- **Three model providers**, including a free tier and a fully local model.
- **Guided first run**, light and dark themes, celebrations for progress.
- **The demo video is recorded by a script** (`demo/record.mjs`): Playwright drives the app scene by scene and a synthetic voice reads the narration.

## Built with an agent

Built with Claude Code. The agent's instructions are in [CLAUDE.md](CLAUDE.md) (and the Phoenix-generated [AGENTS.md](AGENTS.md)). The scrubbed session logs are in [`agent-sessions/`](agent-sessions/). The work log records, for each decision, what the agent proposed and what I chose.

## Limitations

- One user per browser, no accounts: profiles are open to anyone using the same instance.
- LinkedIn profile links can't be read (no public API), so the import takes pasted text instead.
- Unauthenticated GitHub calls are limited to 60 an hour per IP.
- The skill graph has 100 skills; goals outside it (security, for instance) only get the nearest skills it has.
