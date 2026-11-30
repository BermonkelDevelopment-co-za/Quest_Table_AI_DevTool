# Quest Table (by Bermonkel Development)

## Goal
Quest Table is a Windows desktop app that works as a control room for AI coding agents.
It runs OpenAI Codex and Claude Code on Bernard's project folders as "roles" (Developer, Legal Advisor),
one at a time, and hands work between them through `HANDOFF.md` and git commits.
It shows the agents' output in a chat view, checks completion criteria with real commands,
and shows usage bars for both tools.

Current state: the chat screen runs real Claude and Codex quests in a chosen project folder, streams
their output, refreshes Claude usage, and supports stop and a manual handover from the limit card.
Two roles with characters: Developer (Codey on Codex, Clyde on Claude) and Legal Advisor (CLuhan on
Claude), picked in the input box. An Insights panel slides in from the right with the environment and, per
agent, usage, context, tokens, runs, last status and output files. Quests are saved and listed in a
sidebar that slides in from the left (projects, their quests, recents). The Codex-style prompt bar picks the
character, role, access level (read only / approve for me / full access) and each tool's model and effort.
A terminal panel (Ctrl+`) slides up from the bottom with tabs of real PowerShell sessions in the project.
After DONE the app runs the role's `done_when` commands and retries on failure. Settings are saved in
`%LOCALAPPDATA%\QuestTable\settings.json`. Not built yet: committing from the app, the Legal Advisor's triggers, Round Table phases 3-4 (voice in, minutes to quests).

## Stack
- Flutter 3.44.7 (stable), Dart SDK constraint `^3.12.2`
- Target: **Windows desktop** (other platform folders exist from the template but aren't in use)
- Dependencies: `cupertino_icons`, `flutter_markdown_plus`, `yaml`, `file_selector`, `xterm`, `supabase_flutter`,
  `flutter_pty`, `sqlite3`, `desktop_drop`; dev: `flutter_test`, `flutter_lints ^6.0.0`
- Runs the installed CLIs with `dart:io` `Process.start` (never through a shell):
  Claude Code's `claude.exe` from the npm install, and Codex from `CODEX_CLI_PATH` in `~/.codex/config.toml`

## How to run
```bash
flutter pub get
flutter run -d windows
```
Then click the project name at the top left to choose a folder. The Claude Code CLI must be logged in
(`claude auth status`).

Installed copy (runs without VS Code): `powershell -ExecutionPolicy Bypass -File tool\install.ps1` builds release,
mirrors `build\windowsd
unner\Release` to `%LOCALAPPDATA%\Programs\QuestTable` and makes a "Quest Table"
desktop shortcut. Run it again to update (close the app first; the script refuses while it's running).

## How to test
```bash
flutter analyze
flutter test
```
Lint rules: `package:flutter_lints/flutter.yaml` (see `analysis_options.yaml`). Format with `dart format .`

One real Claude quest (uses real tokens, skipped by default):
```bash
QT_REAL=1 flutter test test/real
```

To preview the UI in a browser with the sample conversation:
```bash
flutter build web --dart-define=QT_PREVIEW=true
python -m http.server 8090 --bind 127.0.0.1 --directory build/web
```

## Project layout
- `lib/main.dart`: loads the Developer role and opens the chat (`QT_PREVIEW=true` shows the sample conversation)
- `lib/roles/role_config.dart`: reads `config/roles/*.yaml` (order, responsibilities, per-tool tuning,
  personas); `speaker(tool)` gives the character name and avatar
- `lib/agents/`
  - `agent_event.dart`: tool-neutral events (session started, text, tool use/result, rate limit, run finished, token usage)
  - `agent_settings.dart`: `AccessLevel`, `ModelOption`, `AgentSettings`; Claude's model list (fixed) and
    Codex's (read from `~/.codex/models_cache.json`)
  - `agent_run.dart`: `AgentCommand` (the CLI arguments per tool) and `AgentRun` (one process as a stream of events)
  - `tool_locator.dart`: finds `claude.exe` and the Codex executable
  - `claude/claude_stream_parser.dart`, `claude/claude_usage_report.dart`, `codex/codex_stream_parser.dart`, `status_line.dart`
- `lib/chat/`
  - `quest_session.dart`: project folder, role switching, send, stop, handover, Claude usage refresh;
    one run at a time; tool sessions are kept per role
  - `chat_controller.dart`, `chat_item.dart`: chat state built from events; each item stores its `Speaker`
    (character, role, avatar) so the chat stays right after a role switch
  - `agent_stats.dart`: per-tool stats for the Insights panel (runs, tokens, context, outputs, last status)
  - `chat_screen.dart`, `widgets/` (incl. `insights_panel.dart`, `quest_sidebar.dart`), `step_labels.dart`: the UI
  - `demo_conversation.dart`: sample quest for the preview and tests
- `lib/history/quest_store.dart`: saved projects and quests. `FileQuestStore` writes
  `%LOCALAPPDATA%\QuestTable\history\index.json` plus one `quests/<id>.jsonl` log per quest (role, prompts,
  notes, handovers, agent events); reopening a quest replays the log. `MemoryQuestStore` for tests/preview.
- `lib/agents/agent_event_json.dart`: agent events to and from JSON for the quest logs
- `lib/terminal/`: the terminal panel. `shell.dart` picks `shell_io.dart` (PowerShell in a Windows pseudo-console
  via `flutter_pty`) or `shell_stub.dart` on the web; `terminal_panel.dart` renders tabs with `xterm`.
- `lib/graph/`: Quest Graph. `graph_index.dart` (SQLite + FTS5 index of one project, incremental) and
  `quest_graph.dart` (background isolate, folder watcher, pause during agent runs). Index files live in
  `%LOCALAPPDATA%\QuestTable\graph\`, never in the project.
  `mcp_server.dart`: Quest Graph as an MCP server over HTTP inside the app (127.0.0.1, secret path, read-only
  tools quest_context / quest_search / quest_changes), passed to Codey's and Clyde's runs.
  `import_graph_view.dart`: the Dart import graph as a circular diagram (nodes on a ring, edges from each
  file's `import`/`export` statements, resolved from the already-indexed content; tap a file to highlight
  its edges, tap again to open it). Opened from the Insights panel's Quest Graph section.
- `lib/board/`: Merlin Merge (the Branch Master) and the dev team's task board. `board.dart` (cards, columns,
  Done capped at 25, `FileBoardStore` = one JSON per project in `%LOCALAPPDATA%\QuestTable\board\`, `BoardManager`
  from `config/board.yaml`), `board_panel.dart` (panel above the bar, drag to Codey/Clyde, Merlin's note; an Issues panel at the left that folds to a strip; panels fully opaque).
  Issues: a role with `issues_to_board: true` (the QA Engineer) writes `ISSUE: <title> | <details>` lines; `parseIssues`
  (`lib/agents/status_line.dart`) reads them after the run and `Board.addIssues` adds them (same open title skipped). Not an agent.
- `lib/hr/hr_panel.dart`: Bertha (HR, `config/hr.yaml`, staff picker): panel above the bar with a business card per
  staff member; agent cards show a ring of usage LEFT (100 - used) with the reset time. Not an agent.
- `lib/cloud/`: the phone inbox (Merlin Merge Portal sync over Supabase). `cloud.dart` (`Cloud` interface,
  `SupabaseCloud`: email 6-digit code sign-in, inbox = `board_cards` rows with project 'inbox', claim, delete, photo
  download from the private `card-photos` bucket; `parseCloudConfig` reads `config/cloud.yaml`), `phone_inbox.dart`
  (dialog from the Phone inbox button on Merlin's board). Schema + RLS: `docs/supabase/merlin_portal.sql`.
  Stakeholders (other portal users who may read ideas and add ideas only): `docs/supabase/stakeholders.sql`;
  the inbox shows "from <email>" for their cards (`CloudCard.from`).
  Taken onto the board, their cards keep `TaskCard.stakeholder` (the email) and are drawn sky blue (`stakeholderColor`)
  with a "Stakeholder <email>" label.
- `lib/spellbook/`: the Spellbook (book icon in the header): tools that run fixed commands in the app, no agent.
  `new_project.dart` (`NewProject`: Flutter = `flutter create --org … <name>`, React = `npx --yes create-vite@6 <name> --template react-ts|react` + `npm install`; then `git init`; name/org checks),
  `spellbook.dart` (menu + dialog; uses `QuestSession.commandRunner`, the same runner as the checks).
- `lib/game/`: Stimulation II (`/castStimulation_II`): `climber_game.dart` (pure rules: auto-bounce, steer, ledges = page / drifting cloud /
  crumbling stone / spring scroll, wrap-around, camera, level generator that keeps solid ledges within 80% of a bounce) and
  `climber_panel.dart` (panel sits flush on top of the prompt bar, matching its width; the 420x440 play area stays centred inside it; ← → or mouse; best height `climberBest`).
  Stimulation I (`/castStimulation_I`): `runner_game.dart` (pure rules: jump, gravity, bugs/failed
  builds, score, speed-up) and `runner_strip.dart` (the wizard running on top of the prompt bar; click or ↑ to jump;
  best score saved as `gameBest` in settings.json). Playable while agents work (`Spell.whileBusy`).
- `lib/jutsu/jutsu_panel.dart`: Jutsu = the agents' plugins (Ponytail level per agent, Quest Graph on/off per agent +
  View graph, token-saving mods on/off for Claude via `lib/agents/claude_mods.dart`, which reads `enabledPlugins` `*@token-saving-mods`
  in `~/.claude/settings.json` and writes `~/.claude/mods/switches.json`), on an upright scroll (`assets/jutsu/scroll_rod_top|rod_bottom.png` with a plain page between them, rods at their real proportions, page as tall as the list) that unrolls upwards
  as the bottom item of the chat list (so the chat scroll carries it); opened by the closed-scroll button left of the model chip. `lib/graph/quest_graph_panel.dart`:
  the import-graph map flush on the prompt bar (bar width, square corners), from the jutsu, Insights or `/jutsuQuestGraph`.
- `lib/roundtable/`: the Round Table (people icon in the header; spec: Phase 1 of "The Round Table — Voice Council",
  text only). `round_table.dart`: `RoundTableConfig` (`config/roundtable.yaml`: seats, stances, swap, effort, word
  limits, timeout) and `RoundTable`, Merlin's moderator (not an agent): blind round (both agents in parallel, prompts
  built before either answers), one rebuttal each, direct address ("Codey, …"; the other may add one line or PASS),
  "end meeting", 90 s per-agent timeout, speaking order and stances swap each round. Runs are read-only via
  `AgentCommand.meeting` (Claude Read/Glob/Grep, Codex read-only sandbox), one resumed session per agent per meeting.
  `round_table_screen.dart`: three seats, transcript, message box, skip (Esc, app-wide key handler) and mute.
  Voices (phase 2): agents end each answer with a `SAY:` line (`splitSpoken`; fallback = first two sentences); the
  transcript keeps the full text. `round_table_voice.dart`: `RoundTableVoices` reads the SAY lines (and Merlin's
  lines) one at a time and prepares the next lines ahead; `PiperSpeech` (Piper neural voices from
  `%LOCALAPPDATA%\QuestTable\piper`, installed by `tool/install_piper.ps1`: piper.exe renders a WAV, Windows
  PowerShell's SoundPlayer plays it) falls back to `WindowsSpeech` (System.Speech + SSML) for seats without an
  installed Piper voice. Voices per seat in `config/roundtable.yaml`. A rebuttal whose SAY line starts
  with `[DISAGREE]` (and the direct-question disagreement) is spoken with a random `disagree_openers` line first. Merlin's lines come from `moderator.lines` in the yaml
  (random variant, placeholders; plain defaults in `RoundTableConfig.defaultModeratorLines`). Not saved anywhere yet.
- `lib/handoff/`: the app's own handoff section in HANDOFF.md (`handoff_report.dart`) and safe commits (`git_tools.dart`)
- `lib/theme/app_theme.dart`: `QuestColors` (light/dark, wizard-hat purple accent), `monoStyle`
- `test/`: `agents/` (parsers, runner, commands, role config), `chat/` (controller, session, screen),
  `support/fake_process.dart` (fake processes and locator), `fixtures/` (real captured CLI output,
  personal paths redacted), `real/` (opt-in real run)
- `config/board.yaml`: the Branch Master's title, name, short name and avatar (asset); `config/hr.yaml`: Bertha (HR), same keys under `hr:`
- `config/roles/`: role definitions, registered as assets in `pubspec.yaml`
  - `_common.yaml`: rules every role gets (stay in scope, honest results, `STATUS:` line)
  - `developer.yaml`: Developer role (Codey on Codex first, Clyde on Claude as backup)
  - `qa.yaml`: QA Engineer (Bugsy on Codex, Clueso on Claude; may only edit test/)
  - `security.yaml`: Security Reviewer (Cobalt on Codex, Clasp on Claude; read-only, reports only)
  - `risk.yaml`: Risk Ranger (Twinkle Toes, Claude only, so no handover; writes docs/risk/REGISTER-<date>.md
    with High/Medium/Low sections; points security/legal risks at those roles instead of reviewing them itself)
  - `legal.yaml`: Legal Advisor (CLuhan, Claude only, so no handover)
  - Used today: `name`, `order`, `responsibilities`, `tuning`, `personas`. Not yet: `switch_when` (only its usage %),
    `pause_when`, `triggers`, `may_edit` (only enforced through Claude's allowed tools).
    `issues_to_board` is used (QA). `on_pass` / `on_fail` are used for board cards while the board's "QA check" switch
    is on (`QuestSession._followRoles`: Developer DONE → QA Engineer, QA NEEDS_FIX → Developer with the report,
    at most `maxChainRuns` = 3 extra runs per card).
    `done_when` commands and `max_retries` are used (see `lib/chat/checks.dart`).
- `assets/avatars/`: character avatars (`codey.webp`, `clyde.webp`, `cluhan.webp`), registered as assets
- `windows/`: Windows runner (CMake)

## Legal / public release
- MIT licence (`LICENSE`, © 2026 Bernard Judels (Bermonkel Development)). Strategy: the app is free and
  open source; only the hosted Merlin Merge Portal may become paid.
- Users bring their own Claude Code / Codex installs and logins; Quest Table never handles their credentials.
  Keep the "not affiliated with Anthropic/OpenAI" notice in README.md and `aboutNotice` (`lib/spellbook/spellbook.dart`) in sync.
- No other companies' logos in assets (the ChatGPT tab and the PowerShell logo were removed for this).
- Open items: `docs/legal/RELEASE-CHECKLIST.md`.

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
