# Handoff
Last updated by: Claude Code — 2026-11-15 22:20

## Working on
Initial project setup for Quest Table (agent control room app, Windows desktop, Flutter).

## Done
- `flutter create` template (done by Bernard)
- git initialised; AGENTS.md, CLAUDE.md (`@AGENTS.md`) and this HANDOFF.md added
- Role design files moved into `config/roles/` (`_common.yaml`, `developer.yaml`, `legal.yaml`) and registered as assets in `pubspec.yaml`
- `.env` added to `.gitignore`

## In progress (exactly where I stopped: file, function, what's left)
Nothing in progress. `lib/main.dart` is still the template counter app.

## Next steps (numbered, specific)
1. Bernard: log in to the Claude Code CLI (run `claude` in a terminal, then `/login`).
   Then capture a successful `claude -p "Reply with exactly: hi" --output-format stream-json --verbose` run
   into `test/fixtures/claude_success.jsonl`, and check for a rate-limit event and whether `/usage` works in `-p` mode.
2. After the Codex limit resets (Nov 16th 2026, 12:26 AM), capture a successful
   `codex exec --json --skip-git-repo-check --ephemeral -s read-only "Reply with exactly: hi"` run into
   `test/fixtures/codex_success.jsonl`, and look for the token-count / `used_percent` events.
3. Write parsers for both formats with unit tests against the fixtures in `test/fixtures/`.
4. Build the first screen: pick a project folder, choose Codex or Claude, send a prompt, stream the reply (Markdown) and show tokens/usage.
5. Then add the Developer role with automatic Codex → Claude handover from `config/roles/developer.yaml`.

## Gotchas / notes (bugs found, decisions made, things to avoid)
- Decisions: one Developer role (Codex first, Claude backup) plus a Claude-only Legal Advisor. No separate Planner/QA/Reviewer roles (too much token use).
- Agents run one at a time, never in parallel on the same folder.
- Usage: Codex reports `used_percent` (seen in the installed binary). Claude Code reports `rate_limits` (5-hour / 7-day `used_percentage`) per its docs for Pro/Max, but not verified on this PC yet.
- The Codex CLI is not on PATH; its folder name changes with every app update, so never hard-code it.
- Installed CLIs: Claude Code 2.1.197 (npm, at `%APPDATA%\npm\claude`, not logged in yet) and Codex CLI 0.169.0-alpha.11.1.
- Captured fixtures (paths redacted), both failure cases:
  - `test/fixtures/claude_not_logged_in.jsonl`: events `system/init` → `assistant` → `result`. The result has
    `subtype: "success"` but `is_error: true` and the message in `result`, so check `is_error`, not `subtype`. Exit code 1.
  - `test/fixtures/codex_usage_limit.jsonl`: events `thread.started` → `turn.started` → `error` → `turn.failed`.
    The usage-limit message includes the reset time as text ("try again at Nov 16th, 2026 12:26 AM"). Exit code 1.
    This is the emergency-handover trigger.
- `codex exec` prints "Reading additional input from stdin..." to stderr: the app must close stdin after starting it.
- Claude Code docs describe features from later versions than 2.1.197 (e.g. some `rate_limits` fields need 2.1.251+); check `claude update` before relying on them.
- Git branch is `master` (git default here).
