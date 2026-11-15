# Handoff
Last updated by: Claude Code — 2026-11-15 22:00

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
1. Install the Claude Code CLI (`npm install -g @anthropic-ai/claude-code`), log in, and run one real
   `claude -p "hi" --output-format stream-json --verbose` to capture the actual event format,
   including the rate-limit event and whether `/usage` works in `-p` mode.
2. Do the same for Codex: find the CLI path (`CODEX_CLI_PATH` in `~/.codex/config.toml`) and capture
   one `codex exec --json "hi"` run, including the token-count / `used_percent` events.
3. Save both captures under `test/fixtures/` and write parsers for them with unit tests.
4. Build the first screen: pick a project folder, choose Codex or Claude, send a prompt, stream the reply (Markdown) and show tokens/usage.
5. Then add the Developer role with automatic Codex → Claude handover from `config/roles/developer.yaml`.

## Gotchas / notes (bugs found, decisions made, things to avoid)
- Decisions: one Developer role (Codex first, Claude backup) plus a Claude-only Legal Advisor. No separate Planner/QA/Reviewer roles (too much token use).
- Agents run one at a time, never in parallel on the same folder.
- Usage: Codex reports `used_percent` (seen in the installed binary). Claude Code reports `rate_limits` (5-hour / 7-day `used_percentage`) per its docs for Pro/Max, but not verified on this PC yet.
- The Codex CLI is not on PATH; its folder name changes with every app update, so never hard-code it.
- The Claude Code CLI is not installed yet.
- Git branch is `master` (git default here).
