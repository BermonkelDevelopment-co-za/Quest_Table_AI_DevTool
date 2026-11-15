# Quest Table (by Bermonkel Development)

## Goal
Quest Table is a Windows desktop app that works as a control room for AI coding agents.
It runs OpenAI Codex and Claude Code on Bernard's project folders as "roles" (Developer, Legal Advisor),
one at a time, and hands work between them automatically through `HANDOFF.md` and git commits.
It shows the agents' output in a chat view, checks completion criteria with real commands,
and shows usage bars for both tools.

Current state: a fresh `flutter create` template (counter app). None of the features above exist yet.
The design so far lives in `config/roles/` (see below).

## Stack
- Flutter 3.44.7 (stable), Dart SDK constraint `^3.12.2`
- Target: **Windows desktop** (other platform folders exist from the template but aren't in use)
- Dependencies: `cupertino_icons` only; dev: `flutter_test`, `flutter_lints ^6.0.0`
- Planned (unverified, not added yet): parsing `codex exec --json` and
  `claude -p --output-format stream-json --verbose` from `dart:io` `Process`, a Markdown widget, a YAML parser

## How to run
```bash
flutter pub get
flutter run -d windows
```

## How to test
```bash
flutter analyze
flutter test
```
Lint rules: `package:flutter_lints/flutter.yaml` (see `analysis_options.yaml`). Format with `dart format .`

## Project layout
- `lib/main.dart`: app entry point (still the template counter app)
- `lib/agents/agent_event.dart`: tool-neutral events (session started, text, tool use/result, rate limit, run finished, token usage)
- `lib/agents/claude/claude_stream_parser.dart`: turns `claude -p --output-format stream-json --verbose` lines into events
- `lib/agents/claude/claude_usage_report.dart`: reads the percentages from `claude -p "/usage"` (zero tokens)
- `lib/agents/codex/codex_stream_parser.dart`: turns `codex exec --json` lines into the same events (stateful: one instance per run)
- `lib/agents/status_line.dart`: reads the `STATUS: DONE|NEEDS_FIX|BLOCKED` line roles must end with
- `test/agents/`: parser tests; `test/fixtures/`: real captured CLI output (personal paths redacted)
- `test/widget_test.dart`: template smoke test
- `config/roles/`: role definitions, registered as assets in `pubspec.yaml`
  - `_common.yaml`: rules every role gets (stay in scope, honest results, `STATUS:` line)
  - `developer.yaml`: Developer role, Codex first then Claude, handover on usage/limit
  - `legal.yaml`: Legal Advisor, Claude only, on demand, writes only under `docs/legal/`
  - These are design files: nothing in the app reads them yet, and the CLI flags they map to haven't been tested
- `windows/`: Windows runner (CMake)

## Off-limits (don't edit by hand)
- `pubspec.lock`: change it only through `flutter pub get` / `flutter pub add`
- `.dart_tool/`, `build/`: generated
- `windows/flutter/generated_*`, `windows/flutter/ephemeral/` and the same generated files in other platform folders
- `.env` or any file with keys, tokens or credentials (never commit these)
- `.idea/`, `*.iml`: IDE files

## Working rules
- Keep it simple: no backend, no enterprise architecture. Role and pipeline config stays in YAML files.
- Never claim something was tested or verified unless it was actually run.
- All completion checks in the app must be real commands (exit codes), never "ask an agent".

## Handoff
Read HANDOFF.md at the start of every session; update it and commit with `handoff: <tool> → next` before stopping.
