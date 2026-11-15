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
- Dependencies: `cupertino_icons`, `flutter_markdown_plus ^1.0.12`; dev: `flutter_test`, `flutter_lints ^6.0.0`
- Planned (not added yet): running `codex exec --json` and
  `claude -p --output-format stream-json --verbose` with `dart:io` `Process`, a YAML parser for `config/roles/`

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

To preview the UI in a browser (the chat screen has no Windows-only code yet):
```bash
flutter build web
python -m http.server 8090 --bind 127.0.0.1 --directory build/web
```

## Project layout
- `lib/main.dart`: app entry point; opens the chat with a sample conversation (preview mode)
- `lib/theme/app_theme.dart`: `QuestColors` (light/dark, wizard-hat purple accent), `monoStyle`
- `lib/chat/`: the chat screen
  - `chat_item.dart`: chat entries (prompt, reply, step group, handover, system note, run summary) and `AgentTool`
  - `chat_controller.dart`: turns `AgentEvent`s from either tool into chat entries; limit notice, usage per tool
  - `step_labels.dart`: "Read 2 files, ran a command", step titles, +/− line counts, token and time formatting
  - `chat_screen.dart`: header with usage pills, reversed list (opens at the newest message), limit card, composer
  - `widgets/`: Markdown replies, collapsible step groups, limit card, composer, small chat entries
  - `demo_conversation.dart`: sample quest fed through the controller; remove once agents are connected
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
