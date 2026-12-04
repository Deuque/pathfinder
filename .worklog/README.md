# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files.

Keep it short: a few lines per field is enough. Don't put your name or other personal details in this file.

## Linking decisions to your git history

Every decision must be traceable in your commits. Follow these three rules:

1. **Give each decision an ID**: `D1`, `D2`, `D3`, and so on, in the order you make them.
2. **Log it when you make it.** Add the entry to this file in the same commit as the first code that carries the decision out, or in an earlier commit. Don't write the log at the end.
3. **Tag every commit that carries the decision out** with a trailer on the last line of the commit message:

   ```
   Add retry wrapper for outbound HTTP calls

   Decision: D4
   ```

   A commit that carries out more than one decision gets one trailer line per decision.

Don't squash, rebase or force-push your history, because that removes the link between this log and your code.

Check your links before you submit:

```
git log --grep="Decision: D4" --oneline
git log --oneline -- .worklog/README.md
```

The first command should list the commits for that decision. The second should show this file growing over the five days, not appearing in one commit at the end.

## About your build

| | |
|---|---|
| Stack you built in | Elixir + Phoenix LiveView |
| Interface (API, CLI, UI, other) | Web UI (LiveView) |
| Coding agent(s) and model(s) | Claude Code (fill in model) |
| LLM used in the agent feature | Anthropic Claude via API (fill in model) |
| Extensions built, if any | |

## Decisions

### D1. Build in Elixir rather than Rust

- **When:** day 1
- **Area:** architecture
- **Context:** my far-tier options were Rust and Elixir. Five days, solo, and the brief asks for a working UI-capable service with an LLM feature that degrades gracefully.
- **Options considered:** Rust (Axum + a JS frontend); Elixir (Phoenix LiveView).
- **Choice:** Elixir + Phoenix LiveView.
- **Why:** LiveView gives me server-rendered, real-time UI in one language, so the learning path can stream onto the screen as it's built. OTP supervision and tasks with timeouts make "what happens when the LLM call fails" a first-class part of the design rather than an afterthought. Trade-off: a completely new paradigm (functional, immutable, processes) under time pressure; Rust's compile-time safety would have been the other kind of learning.
- **Agent's role:** I used an assistant to compare the two against the judging criteria; I made the call.
- **Commits:**
- **Looking back:**

### D2. SQLite and a skill graph loaded into memory

- **When:** day 1
- **Area:** data
- **Context:** judges must run the service locally; the skill graph is a fixed 100-node tree from the starter kit.
- **Options considered:** PostgreSQL for everything; SQLite for user data + `skills.json` loaded into `:persistent_term` at boot.
- **Choice:** SQLite via `ecto_sqlite3`; skill graph in `:persistent_term`.
- **Why:** zero-setup local run. The graph is read-only and tiny, so querying it from memory with pure functions keeps gap analysis fast and easy to test. Trade-off: SQLite isn't what I'd deploy for many concurrent users.
- **Agent's role:**
- **Commits:**
- **Looking back:**

## Anything else

