# Handoff
Last updated by: Claude Code — 2026-11-16 00:00

## Working on
Initial project setup for Quest Table (agent control room app, Windows desktop, Flutter).

## Done
- `flutter create` template (done by Bernard)
- git initialised; AGENTS.md, CLAUDE.md (`@AGENTS.md`) and this HANDOFF.md added
- Role design files moved into `config/roles/` (`_common.yaml`, `developer.yaml`, `legal.yaml`) and registered as assets in `pubspec.yaml`
- `.env` added to `.gitignore`

- Claude parsers with tests:
  `lib/agents/agent_event.dart`, `lib/agents/claude/claude_stream_parser.dart`,
  `lib/agents/claude/claude_usage_report.dart`, `lib/agents/status_line.dart`
- Codex parser with tests: `lib/agents/codex/codex_stream_parser.dart` (24 tests pass in total, analyzer clean).
  Failure path verified on the real fixture; the success path (items, `turn.completed` usage) is built from the
  event/field names in the installed binary and tested only on hand-written samples.

- Chat screen UI (`lib/chat/`, `lib/theme/`): Markdown replies, collapsible step groups with +/− line counts,
  agent labels, handover divider, run summary with STATUS chip and tokens, limit card with "Hand over",
  composer (Enter sends, Shift+Enter new line, tool picker), usage pills in the header, light and dark theme.
  The app opens with a sample conversation (`demo_conversation.dart`, marked "Preview" in the header).
  39 tests pass, analyzer clean; checked visually in a web build (light and dark).

## In progress (exactly where I stopped: file, function, what's left)
Nothing in progress. Sending a prompt only adds it plus a note that agents aren't connected:
no process running code yet. The project dropdown in the header and the role chip are display-only.

## Next steps (numbered, specific)
1. (Done) Claude success run and `/usage` report captured, see Gotchas.
2. After the Codex limit resets (Nov 16th 2026, 12:26 AM), capture a successful
   `codex exec --json --skip-git-repo-check --ephemeral -s read-only "Reply with exactly: hi"` run into
   `test/fixtures/codex_success.jsonl`, and look for the token-count / `used_percent` events.
3. Run the captured `codex_success.jsonl` through `CodexStreamParser` and fix any differences from the
   unverified sample in `test/agents/codex_stream_parser_test.dart` (item shapes, `turn.completed.usage`,
   whether `input_tokens` includes cached tokens). Replace the sample test with the real fixture.
   Also check whether `codex exec --json` reports `used_percent` anywhere; if not, the Codex usage bar
   needs another source.
4. Connect the chat to real runs: an `AgentRunner` that starts `claude`/`codex` with `Process.start` in the
   project folder (Claude: `claude.cmd` on Windows; Codex: path from `CODEX_CLI_PATH`; close stdin), feeds stdout
   lines through the parsers into `ChatController.applyEvent`, and refreshes the Claude pill with `/usage`.
   Then replace the demo in `main.dart` and make the project dropdown pick a folder.
5. Then add the Developer role with automatic Codex → Claude handover from `config/roles/developer.yaml`.

## Gotchas / notes (bugs found, decisions made, things to avoid)
- Decisions: one Developer role (Codex first, Claude backup) plus a Claude-only Legal Advisor. No separate Planner/QA/Reviewer roles (too much token use).
- Agents run one at a time, never in parallel on the same folder.
- Usage: Codex has `used_percent` in its binary, not yet seen in `exec --json` output. Claude: `/usage` gives real percentages (verified).
- UI: `Step` was renamed `AgentStep` because Flutter's Material library has its own `Step`.
- UI: the chat list is reversed so it opens at the newest message; tests must scroll up to find older entries.
- The Codex CLI is not on PATH; its folder name changes with every app update, so never hard-code it.
- Installed CLIs: Claude Code 2.1.197 (npm, at `%APPDATA%\npm\claude`, logged in with claude.ai, Pro plan) and Codex CLI 0.169.0-alpha.11.1.
- Captured fixtures (paths redacted), both failure cases:
  - `test/fixtures/claude_not_logged_in.jsonl`: events `system/init` → `assistant` → `result`. The result has
    `subtype: "success"` but `is_error: true` and the message in `result`, so check `is_error`, not `subtype`. Exit code 1.
  - `test/fixtures/codex_usage_limit.jsonl`: events `thread.started` → `turn.started` → `error` → `turn.failed`.
    The usage-limit message includes the reset time as text ("try again at Nov 16th, 2026 12:26 AM"). Exit code 1.
    This is the emergency-handover trigger.
- `test/fixtures/claude_success.jsonl` (logged in, Pro): `system/init` → `assistant` → `rate_limit_event` →
  `system/post_turn_summary` → `result`. Exit 0, `is_error: false`.
  - `rate_limit_event.rate_limit_info` has `status` ("allowed"), `resetsAt` (unix seconds), `rateLimitType` ("five_hour"),
    overage fields, but **no percentage**. Use it for "limit reached" (status) and reset time only.
  - The result has `usage` (input/output/cache tokens), `modelUsage` per model and `total_cost_usd`.
  - A trivial "hi" run cost about 32k tokens (≈29k cache write): every fresh run pays Claude Code's startup context
    (system prompt, CLAUDE.md, profile, skills). Keep runs few and meaningful; prefer `--resume` within a task.
  - `--bare` would shrink that but doesn't use the subscription login (needs an API key), so not an option.
- `test/fixtures/claude_usage_report.jsonl`: `claude -p "/usage"` works in print mode, **costs 0 tokens** (model `<synthetic>`,
  cost 0) and returns the real percentages as text in `result`, e.g.
  `Current session: 20% used · resets Nov 16, 1:39am (Africa/Johannesburg)` and
  `Current week (all models): 3% used · resets Nov 21, 12:59am (...)`. This is the source for the Claude usage bar.
  It's plain text, so parse it with a tolerant regex and show "unknown" if the format changes.
- When testing from Git Bash, set `MSYS_NO_PATHCONV=1`, or `/usage` gets turned into a Windows path. The Flutter app
  (`Process.start`) is not affected.
- `codex exec` prints "Reading additional input from stdin..." to stderr: the app must close stdin after starting it.
- Claude Code docs describe features from later versions than 2.1.197 (e.g. some `rate_limits` fields need 2.1.251+); check `claude update` before relying on them.
- Git branch is `master` (git default here).
