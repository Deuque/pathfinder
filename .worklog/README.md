# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files. Keep it short: a few lines per field is enough. Don't put your name or other personal details in this file.

## Linking decisions to your git history

Every decision must be traceable in your commits. Follow these three rules:

1. **Give each decision an ID**: `D1`, `D2`, `D3`, and so on, in the order you make them.
2. **Log it when you make it.** Add the entry to this file in the same commit as the first code that carries the decision out, or in an earlier commit. Don't write the log at the end.
3. **Tag every commit that carries the decision out** with a trailer on the last line of the commit message, such as `Decision: D4`. A commit that carries out more than one decision gets one trailer line per decision.

Don't squash, rebase or force-push your history, because that removes the link between this log and your code. Check your links before you submit: `git log --grep="Decision: D4" --oneline` should list the commits for that decision, and `git log --oneline -- .worklog/README.md` should show this file growing over the five days.

## About your build

| | |
|---|---|
| Stack you built in | Elixir + Phoenix LiveView |
| Interface (API, CLI, UI, other) | Web UI (LiveView) |
| Coding agent(s) and model(s) | Claude Code (Claude Opus 5.5) |
| LLM used in the agent feature | Claude (`claude-opus-5-5`) by default; Gemini `gemini-flash-lite-latest` (free tier) in development and the demo; a local Ollama model as an option (D8) |
| Extensions built, if any | Skill import from GitHub or CV (D10), route map (D9), missed-day scheduling (D6), drag-to-reorder with order debate, transfer advice, three model providers (D8), scripted demo video (D11) |

## Decisions

### D1. Build in Elixir rather than Rust

- **When:** day 1
- **Area:** architecture
- **Context:** my far-tier options were Rust and Elixir. Five days, solo, and the brief asks for a working UI-capable service with an LLM feature that degrades gracefully.
- **Options considered:** Rust (Axum + a JS frontend); Elixir (Phoenix LiveView).
- **Choice:** Elixir + Phoenix LiveView.
- **Why:** LiveView gives me server-rendered, real-time UI in one language, so the learning path can stream onto the screen as it's built. OTP supervision and tasks with timeouts make "what happens when the LLM call fails" a first-class part of the design rather than an afterthought. Trade-off: a completely new paradigm (functional, immutable, processes) under time pressure; Rust's compile-time safety would have been the other kind of learning.
- **Agent's role:** I used an assistant to compare the two against the judging criteria; I made the call.
- **Commits:** `92e74eb`
- **Looking back:**

### D2. SQLite and a skill graph loaded into memory

- **When:** day 1
- **Area:** data
- **Context:** judges must run the service locally; the skill graph is a fixed 100-node tree from the starter kit.
- **Options considered:** PostgreSQL for everything; SQLite for user data + `skills.json` loaded into `:persistent_term` at boot.
- **Choice:** SQLite via `ecto_sqlite3`; skill graph in `:persistent_term`.
- **Why:** zero-setup local run. The graph is read-only and tiny, so querying it from memory with pure functions keeps gap analysis fast and easy to test. Trade-off: SQLite isn't what I'd deploy for many concurrent users.
- **Agent's role:**
- **Commits:** `92e74eb`, `96bcfef`
- **Looking back:**

### D3. Constrain the agent's output to the skill graph, and fail over to rules

- **When:** day 1
- **Area:** agent setup
- **Context:** judges test the agent feature hardest, including when the LLM call fails. The LLM must never put a skill on a path that isn't in the graph.
- **Options considered:** free-form JSON validated after the fact; tool calls; structured outputs (`output_config.format`) whose JSON schema lists the 100 skill ids as an `enum`.
- **Choice:** structured outputs with the id `enum`, validated again against the graph (unknown ids dropped). Each call runs in `Task.Supervisor.async_nolink` with a timeout, gets one retry on invalid output, then a deterministic rule-based fallback with a visible notice. A circuit breaker GenServer skips the LLM for 60 s after 3 failures in a row. `LLM_MODE=live|fake|fail|slow` forces each path for the demo.
- **Why:** the schema makes invented skills impossible on the happy path; the second check keeps the guarantee if the schema is ever loosened. Trade-off: a new schema costs a one-time compile latency on the first call.
- **Agent's role:** the agent proposed the id `enum` and the circuit breaker while reviewing my design; I accepted both.
- **Commits:** `5e6739d`, `22419fc`, `0f74729`, `a865f72`, `4abc7f1` (testing as a newcomer with no key, a goal like "become a backend developer" got no suggestions, so the fallback now also maps role words to a typical skill set)
- **Looking back:**

### D4. Cytoscape.js for the animated skill map

- **When:** day 1
- **Area:** interface
- **Context:** the path is shown as an animated "detective board" graph that LiveView feeds node by node.
- **Options considered:** Cytoscape.js; vis-network; D3-force.
- **Choice:** Cytoscape.js inside a LiveView JS hook.
- **Why:** built-in animated pan/zoom/fit and a tree layout, driven from a hook with a few calls. vis-network's physics is harder to steer for camera moves; D3 needs much more hand-written code. Trade-off: less visual freedom than D3.
- **Agent's role:** the agent compared the three for a LiveView hook and recommended Cytoscape.js; I approved.
- **Commits:** `c493ddd`
- **Looking back:**

### D5. Order the path by prerequisite chains, starting from familiar ground

- **When:** day 1
- **Area:** domain
- **Context:** the skill graph is a shallow forest (max depth 3), so many orders are valid. The order should feel deliberate, not arbitrary.
- **Options considered:** plain topological sort (parents first, otherwise by id/name); sort by each skill's full prerequisite chain, chains under a root the user already knows first.
- **Choice:** sort by the chain, familiar roots first.
- **Why:** parents always precede children, each chain stays together (JavaScript → Node.js → Next.js), and the path opens with what builds on existing knowledge. Pure function, easy to test. Trade-off: no interleaving of chains for variety.
- **Agent's role:** the agent proposed and implemented it with the Paths context; I approved it when the agent listed it as a decision.
- **Commits:** `3be72a8` (implemented before this entry was logged, so it has no trailer)
- **Looking back:**

### D6. Missed days slide the plan forward instead of piling up

- **When:** day 1
- **Area:** domain
- **Context:** steps are split into ~20-minute sessions, one per day. If the user misses days, the path must adapt, not break or nag.
- **Options considered:** fixed due dates with an "overdue" backlog; recompute the schedule from today on every visit, with a recap after a gap and a shorter session after a long one.
- **Choice:** recompute from today. Sessions are saved per profile and skill (so they survive re-plans like finished steps do); a pure `Schedule.build/2` assigns dates, adds a recap after any missed day and caps the next session at 15 minutes after 3 or more.
- **Why:** a backlog punishes the user for a break, which is when they're most likely to quit. Pure function, so every rule is a one-line test. `?today=YYYY-MM-DD` simulates time for the demo. Trade-off: no hard deadlines.
- **Agent's role:** missed days were in my original design; the agent proposed the slide-forward rule and the recap/shorter-session details and implemented them.
- **Commits:** `000379f`, `affc9da` (a learned step's open sessions stayed on the Today card)
- **Looking back:**

### D7. A guided first run, then a dashboard built around "today"

- **When:** day 1
- **Area:** interface
- **Context:** with every feature working, the single profile page showed all panels at once. Looking at it, I found it "all over the place": someone landing on it didn't know what to do first.
- **Options considered:** polish the one-page layout; a home page that explains the idea plus a 3-step setup (what you know → goal → gap) that ends in "Build my map", then a dashboard (progress, today's session, map) with editing moved into a slide-over drawer.
- **Choice:** the guided setup and the dashboard. One primary button per screen, plain-language labels, skill search instead of a 100-item dropdown, confetti and motion for wins, light and dark themes.
- **Why:** the brief's capabilities are the same; the difference is whether a first-time user finds them. The "today" card answers the only question a returning user has. Trade-off: editing is one click further away once a path exists.
- **Agent's role:** I set the direction (clear first step, modern and engaging); the agent designed the flow and visuals, built them, and checked each screen in a browser.
- **Commits:** `98d07cb`, `5f5c65a`, `5306b00`
- **Looking back:**

### D8. Free model options besides Claude

- **When:** day 1
- **Area:** agent setup
- **Context:** testing as a newcomer, I wanted real AI suggestions without paying; buying Anthropic credits was also blocked by a failing account verification.
- **Options considered:** a local model through Ollama; free hosted tiers (Gemini, Groq, OpenRouter), all behind the existing `Pathfinder.LLM` behaviour.
- **Choice:** an `Ollama` adapter, selected with `LLM_MODE=local` (default model `qwen2.5:7b-instruct`, overridable with `OLLAMA_MODEL`). Then a `Gemini` adapter (`LLM_MODE=gemini`, free key from Google AI Studio, model `gemini-flash-lite-latest`). Claude stays the default. `scripts/llm_check.exs` times one suggestion against whichever model is configured.
- **Why:** each adapter is ~40 lines because the agent's validation, retry and fallback stay the same. Ollama needs no key and nothing leaves the machine, but on a 16 GB laptop a 7B model takes ~25 s per goal and picks less precise skills than Claude (for a document chatbot it skipped RAG and LangChain), so it's for offline use. Gemini's free tier needs only a Google account and supports JSON-schema output like Claude. Timing it with the check script: `gemini-flash-latest` took 33 s to 2 min and sometimes returned 503 (busy); `gemini-flash-lite-latest` answered in ~1 s with sensible skills, so it's the default; Groq's structured-output support varies by model.
- **Agent's role:** I asked for free models; the agent found Ollama already installed, built both adapters and tried the local one in the browser.
- **Commits:** `3d18f84`
- **Looking back:**

### D9. The skill map as a route, not a detective board

- **When:** day 1
- **Area:** interface
- **Context:** the first map (red strings on a corkboard, breadth-first tree from "you") worked, but step 1 could sit bottom right and step 2 top left: there was no visible way through, and the brown board clashed with the rest of the UI.
- **Options considered:** tune the tree layout; a winding road through numbered stops from "you" to a goal flag, positioned in the hook, with known skills as chips by the stop they help.
- **Choice:** the road. Stops are numbered (✓ when done), the next one pulses and its road segment flows; goal skills get a gold ring; step-to-step prerequisite lines are hidden (the road already respects them) and show on hover; a night-map board in the app's colours. Same server events, so reveal, re-plan and reorder needed no changes.
- **Why:** a newcomer should see "where am I, what's next, how far to go" at a glance; that's the route, not the dependency tree. Trade-off: the dependency structure is less visible (hover and the list view still show it).
- **Agent's role:** I said the map design could be better; the agent proposed the route map, built it, and checked reveal, completion and re-plan in the browser (which also exposed the D6 schedule bug fixed alongside).
- **Commits:** `57842c7`
- **Looking back:**

### D10. Import known skills from GitHub or a CV, reviewed before saving

- **When:** day 1
- **Area:** agent setup
- **Context:** searching skills one by one is the slowest part of setup. I asked for GitHub and LinkedIn links.
- **Options considered:** GitHub's public API; LinkedIn (no public API, profiles behind login, scraping breaks its terms); pasted CV or LinkedIn text.
- **Choice:** GitHub username or link (public non-fork repos: main language, topics, description, last push) and pasted CV text, both through a new `SkillExtractor` agent feature. It returns skills with a level and the evidence; ids are constrained to the graph like every other feature. The user ticks and adjusts each one before anything is saved. Rules fallback: repo languages mapped to skills (more repos, higher level) plus topic and text name matches. Built as a LiveComponent so the profile page doesn't grow further.
- **Why:** the AI proposes, the user decides; a wrong guess costs one untick. Trade-off: no LinkedIn link, and unauthenticated GitHub calls are limited to 60 an hour per IP.
- **Agent's role:** I asked for GitHub and LinkedIn; the agent explained why LinkedIn links can't work, proposed the pasted-text alternative and the review step, built it, and tried both paths in the browser with Gemini.
- **Commits:** `cfb6667`
- **Looking back:**

### D11. A demo video recorded by a script, narrated by a synthetic voice

- **When:** day 1
- **Area:** process
- **Context:** I wanted the demo made entirely by AI, with no manual recording or narration.
- **Options considered:** record by hand and add an AI voice; a Playwright script that drives the app scene by scene while macOS `say` reads a narration line per scene, joined with ffmpeg.
- **Choice:** the script (`demo/record.mjs`). Each scene waits for its narration, a visible cursor shows the clicks, the failure scene runs against the same app started with `LLM_MODE=fail`, and it writes captions too. A re-take is one command, so it can be re-recorded after any change.
- **Why:** repeatable takes and no human in the loop. The first takes caught real UX problems: banners never went away (now auto-dismissed) and a reorder scene with no prerequisite to break. Trade-off: a synthetic voice.
- **Agent's role:** the agent proposed the pipeline and wrote the script and narration; I approved the downloads (Playwright, ffmpeg).
- **Commits:** `e1fb8d2`, `d3c5ec9`
- **Looking back:**

### D12. A removed skill no longer pulls in its prerequisites

- **When:** day 2
- **Area:** gap analysis
- **Context:** an outside review of the demo: Alex removes REST API, yet API stays as step 2 though nothing needs it any more. A test locked this in.
- **Options considered:** the reference patch (prerequisites only from kept skills, and every removed skill always listed); the same, but listing a removed skill only while the goal still involves it.
- **Choice:** the second. Prerequisites come only from targets and added skills that aren't removed; one a kept target still needs stays; a removed skill stays listed so it can be restored.
- **Why:** removals are saved across goal changes, so the patch would have kept stale removals on screen forever. A re-plan now reports the orphan as dropped too.
- **Agent's role:** reviewed the patch, kept its tests, changed the removed-list rule, added tests for the stale removal and the "What changed" note.
- **Commits:** `0114c35`
- **Looking back:** the test that locked the old behaviour in was written by the agent from the spec, so the spec was wrong too: review user-facing outcomes, not just rules.

### D13. Cap a skill the evidence says was only "tried"

- **When:** day 2
- **Area:** agent feature
- **Context:** from a pasted CV, "have tried Docker" came back as level 3; the prompt says 2 = tried it, and Gemini Flash-Lite ignored it.
- **Options considered:** better prompt only; prompt plus a rule on the validated answer.
- **Choice:** both: worked examples in the prompt ("have tried Docker" → 2, "use Git every day" → 4), and evidence saying "tried", "played with", "experimented" or "dabbled" caps the level at 2.
- **Why:** a small model can ignore a scale but can't get past a check after it. The user still reviews every level.
- **Agent's role:** wrote both and a test; the fix came from an outside review.
- **Commits:** `0b0c9e3`
- **Looking back:** the check only sees the model's own evidence text, so it catches "tried" only when the model repeats the word; the prompt examples cover the rest.

### D14. Review the code against a community Elixir skill set

- **When:** day 4
- **Area:** code quality
- **Context:** judges score how idiomatic the code is, and I can't judge Elixir style myself.
- **Options considered:** install a review plugin (the highest-rated, [oliver-kriska/claude-elixir-phoenix](https://github.com/oliver-kriska/claude-elixir-phoenix), 581 stars, runs many parallel agents); read its rules (Elixir, LiveView, Ecto, contexts, testing) and review by hand against them.
- **Choice:** the second. Fixes: function components got explicit `attr`s and slots instead of the whole `assigns` map, the screens' components moved out of a 1,600-line LiveView, the `Profiles` context and every schema got typespecs, and Credo was added and passes in strict mode (also part of `mix precommit`).
- **Why:** passing all assigns defeats LiveView's change tracking and hides each component's inputs; the rest are conventions a fluent reviewer expects. Most other rules (supervised tasks, tagged tuples, no dynamic atoms, streams for lists, Mox only at the model boundary) already held.
- **Agent's role:** found the skill set, read its rules, reviewed and made the fixes; the first three commits went in before this entry, so they lack the trailer.
- **Commits:** `a4b5630`, `89059b6`, `a57a963`, `39d9547`
- **Looking back:** reviewing against a published rule set gave me a way to check idiom in a stack I don't know; it would have paid to do it on day 1, before the big LiveView grew.

## Anything else

- **Testing as a newcomer shaped the second half.** Each round of "use it without reading anything" found a real problem: no suggestions without a key, a scattered map, sessions left on "Today" after a step was learned, banners that never went away.
- **The model provider changed mid-build.** Buying Anthropic credits failed on account verification, so development and the demo use Gemini's free tier; the adapters made that a config change, not a rewrite.
- **Session logs** in `agent-sessions/` are scrubbed by `scripts/scrub_session_logs.exs`: conversation only, no paths, emails, account ids, or context from outside this project.
