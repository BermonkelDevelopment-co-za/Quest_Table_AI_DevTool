# Quest Table: AI Optimization Suite: gap analysis and plan

Written by Claude Code, 2026-11-16, against the "Quest Table LLM Development Handover" spec
(Quest Graph, Ponytail, OmniRoute/Omar, automatic handoffs, analytics). Based on the code at
commit `4ea38b3` (after Codex's latest handoffs). Nothing in this document is implemented yet.

## 1. What exists today

| Spec area | Status | Where / notes |
|---|---|---|
| AI staff with identities (Codey, Clyde) | **Done** | `config/roles/developer.yaml` personas, avatars, staff picker in `composer.dart` |
| CLI execution per project folder | **Done** | `agent_run.dart` (`claude.exe` and Codex started directly, no shell) |
| Quest assignment, chat, streaming output | **Done** | `quest_session.dart`, `chat_controller.dart`, parsers in `lib/agents/` |
| Approval controls | **Done** | Access levels: read only / approve for me / full access |
| Model and effort per agent | **Done** | `agent_settings.dart` |
| Real usage % per tool | **Done** | Claude: `/usage` (0 tokens). Codex: app-server `account/rateLimits/read` (no model turn). Refreshed every 2 min |
| Token reporting | **Partly** | Per run and per tool (Insights). No per-quest totals, no tool-call counts, no durations |
| Context size | **Partly** | Claude from its stream; Codex from the rollout (marked unstable by the CLI) |
| Saved quests and history | **Done** | `history/quest_store.dart` (JSONL per quest, replayable) |
| Handover between Codey and Clyde | **Partly** | Manual: limit card button → continuation prompt pointing at HANDOFF.md |
| Automatic handover at 90% | **Missing** | Usage % is now real for both tools, so this is buildable |
| App-generated structured handoff document | **Missing** | Today the agents write HANDOFF.md themselves; the app adds nothing |
| Git state / test results captured at handoff | **Missing** | Git branch is read; no diff summary, no test run |
| `done_when` checks, retries, app commits | **Missing** | In `developer.yaml`, not read by the app |
| Quest Graph (index, search, relationships, MCP) | **Missing** | No SQLite, no indexing, no MCP server |
| Ponytail | **Missing / unverified** | Not installed on this PC; not yet identified (see §3) |
| Omar via OmniRoute | **Dropped** (2026-11-16) | Bernard decided not to build Omar |
| Optimization analytics (with/without comparison) | **Missing** | Needs per-quest metrics first |
| Legal Advisor (CLuhan) | Exists, **not in the spec** | Keep unless Bernard decides otherwise |

## 2. Key technical findings

- **Usage % is real for both tools now**, so the 90% threshold doesn't need estimates: Claude via
  `/usage`, Codex via the account rate-limit API. Both refresh without spending model tokens.
- **A running agent can't be paused at a "safe checkpoint" from outside.** Each run is one
  `claude -p` / `codex exec` process. Realistic behaviour: check usage *before* each run (don't start
  a run at ≥ 90%), and if a run crosses 90%, let it finish, then hand over automatically. A hard
  limit mid-run still needs the existing emergency path (limit error → handover).
- **Quest Graph can reach both agents per run without touching global config**: Claude Code takes
  `--mcp-config <json>`, Codex takes `-c mcp_servers.<name>.command=...`. So Quest Graph can be a
  small Dart MCP server (stdio), started only for Quest Table's runs.
- **SQLite with FTS5 in Flutter desktop**: the `sqlite3` package (Dart FFI) with its bundled native
  library; FTS5 is included. No system SQLite or server needed.
- **Omar's runtime**: OmniRoute (as described) is a router, not an agent. The likely way to reuse
  existing tools is to point the Codex CLI at an OpenAI-compatible endpoint through a custom model
  provider, or Claude Code through a compatible base URL. Both need checking against the actual
  OmniRoute API. Free models with reliable tool calling are the biggest risk: many free models
  can't run an agent loop well.
- **Measure before optimizing**: there's no per-quest baseline yet, so savings from Quest Graph
  or Ponytail couldn't be proven today. Metrics come first.

## 3. Needs a decision or a source from Bernard

1. **Ponytail**: which project exactly (link or repo)? It isn't installed and I can't verify how it's
   configured (plugin, skill, prompt file). Until then, "Ponytail-style" simplicity rules can live in
   the role instructions (`_common.yaml` already says "no features nobody asked for").
2. **OmniRoute**: link to the project, and which free providers/models you want Omar to use.
3. **CLuhan**: keep the Legal Advisor role? (The spec lists only Codey, Clyde and Omar.)
4. **Usage while chatting**: Claude's % includes chats in Claude Code/claude.ai outside Quest Table, so
   automatic handover will also trigger from your own Claude use. Acceptable?

## 4. Proposed order (lowest risk, highest value first)

Each step is small, lands with tests, and keeps the app working.

**Step 1: Per-quest metrics (baseline). DONE (2026-11-16).** Per quest: input/output tokens per agent, tool calls, run
duration, handovers, final STATUS, whether checks passed. Stored in the quest log, shown in Insights.
Needed to measure everything after it. *Small.*

**Step 2: Automatic handover at 90%. DONE (2026-11-16).** Before each run, skip an agent at ≥ 90% and use the other;
after a run that crossed 90%, hand over automatically. Both above 90% → pause with reset times.
Reuses the existing continuation prompt and limit card. *Small to medium.*

**Step 3: Structured handoff from the app. DONE (2026-11-16).** At each handover the app writes a section with the
quest id, from/to, objective, `git status` and `git diff --stat`, files changed (already tracked as
outputs), last STATUS and the last test result, into `HANDOFF.md`, then commits. *Medium.*

**Step 4: Quest Graph foundation. DONE (2026-11-16).** SQLite per project in `%LOCALAPPDATA%\QuestTable\graph\`, file
index with FTS5 search, incremental updates (size/mtime, 750 ms debounce, ignore build folders),
indexing in an isolate. A search box in Insights to try it by hand. No agent access yet. *Medium.*

**Step 5: Quest Graph for the agents. BUILT (2026-11-16); on/off comparison on a bigger project still to
run (reminder at the top of HANDOFF.md's next steps).** A Dart MCP server (`quest_search`, `quest_context`,
`quest_changes` first) passed to each run; Dart import graph and top-level symbols for Dart files;
then compare Step 1 metrics with Quest Graph on vs off on similar quests. *Medium to large.*

**Step 6: Ponytail. BUILT in the app (2026-11-16); verified for Claude (level reaches the hook in `claude -p`);
Codex not verified yet (usage limit; hook likely not run by `codex exec`).**, once identified and verified (per-agent Off/Lite/Full/Ultra if the tool
supports it, otherwise as role instructions). *Depends on the tool.*

**Step 7: Omar. DROPPED by Bernard (2026-11-16), not built.** Was: after a research spike: install OmniRoute, confirm a free model that handles
tool calls, decide the runtime (Codex custom provider vs other), then standby/activation logic
with a strict free-only rule. *Large; highest uncertainty.*

Deliberately left out of the first version, as the spec allows: Tree-sitter (Dart regex/analyzer
first), embeddings, graph visualisation, CPU-aware throttling beyond a single background worker.
