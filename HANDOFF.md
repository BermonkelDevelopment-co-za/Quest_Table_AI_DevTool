# Handoff
Last updated by: Claude Code — 2026-11-30 (Round Table disagree openers)

## Working on
Quest Table: connecting the chat to real Claude Code and Codex runs.

## Done
- MERLIN'S WIZARD LINES (2026-11-30, Bernard liked both styles A (grand) and B (mischievous)): all 8 moderator lines
  (welcome, round_start, another_round, timeout, failed, not_installed, cant_start, end) live in config/roundtable.yaml
  under `moderator.lines`, 2 variants each, one picked at random (`RoundTable.line`). Placeholders {claude} {codex}
  {first} {second} {first_stance} {second_stance} {n} {rounds} {name} {tool} {seconds} {error}, filled in one pass so
  braces in error text stay as they are. Missing keys fall back to `RoundTableConfig.defaultModeratorLines` (the
  old plain lines; tests use those via `_plain`). 32 Round Table tests, suite passes. Not heard in the real app.
- DISAGREE OPENERS (2026-11-30, Bernard asked, his exact six lines, written out without asterisks at his request):
  `disagree_openers` in config/roundtable.yaml. Rebuttal prompts ask the agent to start its SAY line with
  "[DISAGREE]" if it disagrees even slightly; `RoundTable._ask` strips the tag and puts a random opener in front of
  the SPOKEN line only (the transcript keeps the agent's words). The one-line disagreement after a direct question
  always gets one. Blind answers never do. `_opener` avoids the last two picks (the two rebuttals pick in finish
  order). Tests in test/roundtable ("disagree openers"), suite 282 passed, analyze clean. Not heard in the real app.
  Follow-up (Bernard): both agents' hidden preamble (`RoundTable.preambleFor`) now says the jabs are friendly office
  banter, no offence meant, never take it personally, keep their own words friendly. Not shown in chat or voice.
- ROUND TABLE VOICES (2026-11-30, Bernard asked: "agents have voices to talk the compressed version and keep the
  chat in text", then "these voices suck" about Windows' David/Zira, then "lets try piper"):
  * Short spoken version: answers, rebuttals and direct answers end with a `SAY:` line (under `words.spoken` = 40
    words); `splitSpoken` (round_table.dart) removes it from the transcript and stores it as `Turn.spoken` (no SAY
    line → first two sentences). The one-line "disagree or PASS" reply is spoken as is. Merlin's lines are spoken in
    full; the user's never.
  * `lib/roundtable/round_table_voice.dart`: `Speech` (speak/stop/prepare/dispose), `PiperSpeech` (default),
    `WindowsSpeech` (fallback), `ssmlFor`, `RoundTableVoices` (one line at a time in transcript order, prepares the
    next lines ahead, `skip`, `setMuted` drops the queue, `interrupt` when the user sends).
  * Piper: `tool/install_piper.ps1` downloads the last MIT release of github.com/rhasspy/piper (2023.11.14-2, repo
    archived; successor piper1-gpl is GPL + Python) and voices into `%LOCALAPPDATA%\QuestTable\piper` (~219 MB on
    Bernard's PC incl. two unused voices that were deleted). Voices (all public-domain data): Merlin
    en_US-norman-medium (length_scale 1.15), Clyde en_US-john-medium, Codey en_US-bryce-medium (0.9). Also usable:
    en_US-kristin-medium. NOT usable with this Piper: joe, mike, cori, northern_english_male, sam (newer phoneme
    format: '"aI" is not a single codepoint'). NOT allowed (non-commercial data): ryan, hfc_*; unclear: amy, alan.
    Rendering takes ~3 s per line (mostly loading the 63 MB voice), hidden by preparing ahead except for the first.
  * Checked in the real app: opening the Round Table made Piper render Merlin's welcome (0.wav) and the player run.
    Bernard listened: the Windows voices were bad, Piper (Merlin's welcome, Norman) "sounded right" (2026-11-30). Clyde's and Codey's Piper voices not heard yet.
    A full round with Piper not run in the app (the Windows-voice version was: glow followed the speaker, no SAY lines
    in the chat, skip button worked, mute toggled). Esc-to-skip fixed with an app-wide key handler, widget-tested only.
  * Tests: 23 in test/roundtable (fake speech), full suite passes, analyze clean.
  * Not done: Piper for other users (they must run the install script; no in-app download yet), voice licence notes
    in docs/legal, sentence-level streaming (first voice still waits for the whole answer, ~26 s).
- ROUND TABLE PHASE 1 (2026-11-30, Bernard asked; spec = "The Round Table — Voice Council Feature Spec.docx" in his
  Downloads): text meeting room. People icon in the chat header (hidden in the web preview) opens `RoundTableScreen`
  for the open project (or a temp folder with none). Code: `lib/roundtable/round_table.dart` (config + Merlin's
  orchestrator), `round_table_screen.dart`, `config/roundtable.yaml`, `AgentCommand.meeting` in `agent_run.dart`
  (read-only, no STATUS reminder, effort from the yaml = low), `QuestSession.locator` getter.
  Tests: `test/roundtable/round_table_test.dart` (11, fake processes). flutter analyze clean, flutter test 266 passed.
  REAL RUN 2026-11-30 (`QT_ROUNDTABLE=1 flutter test test/real/real_round_table_test.dart`, almost empty temp
  folder, low effort): PASSED the done-check, 48.5 s total. Both blind answers in 26.4 s (Clyde was the slower
  one), both rebuttals at 48.5 s. Codex `exec resume` with the read-only `-c` works. The answers really did
  disagree. On a big project the first turn will likely be slower (agents may read files).
  CHECKED IN THE REAL APP 2026-11-30 (debug build, no project open): header icon opens the screen, seats + table
  render, both "thinking" rings spin, the transcript fills in order (blind, blind, rebuttal, rebuttal), Merlin's
  lines, Round 1 counter and End meeting (disables the box) all work. Fixed: with no project the agents now get an
  empty `qt_roundtable_*` temp folder instead of the whole Temp folder. Direct address was only tested with fakes.
  Left out on purpose (spec lists them outside Phase 1 or as later): usage bars and timer in the meeting header,
  saving meetings to Quest history, per-meeting effort setting, a project picker inside the Round Table.
- QA check (2026-11-27, Bernard asked): new "QA check" switch in the board header (left of Auto-start, saved in the board JSON as `qaCheck`). While on, a board card follows the roles' `on_pass` / `on_fail` (now parsed: `RoleConfig.onPass/onFail`, `finish` = none; `developer.yaml` on_pass is now `QA Engineer`): Developer DONE (after its checks) → QA Engineer (order.first, so Bugsy on Codex) with "<dev> finished the task below. Check it (start from git diff)"; QA NEEDS_FIX → back to the Developer (the card's agent) with QA's last reply as the report; then QA retests. Cap `QuestSession.maxChainRuns` = 3 extra runs per card (odd, so it ends on QA). Code: `QuestSession._followRoles` called from `startCard`. Tests: `test/board/qa_check_test.dart` (6). flutter analyze clean, flutter test 255 passed. NOT tried with real agents and not checked visually in the app. Known limits: QA's ISSUE: lines still go to the Issues column even when the chain then fixes them (Bernard clears them by hand); the chain only runs for board cards, not chat messages; after the chain the prompt bar is left on the QA role.
- Auto-start loop fix (2026-11-27): `_runNextOnBoard` now only picks To do cards with no badge. Before, a card that came back Blocked / Needs fix / Not finished went to the end of To do and Auto-start ran it again (endless loop, burning tokens, with one card left). Moving a card by hand clears its badge, so Bernard can re-queue it. Regression test in `test/board/board_test.dart` ("a card that comes back Blocked is not started again"; it hung without the fix). flutter analyze clean, flutter test all passed.
- Automation ideas (2026-11-27, nothing built, Bernard picks): on_pass/on_fail chaining Dev → QA → Issues → Dev (needs a round-trip cap), app commit after a DONE card via `commitHandoff()`, `file_changed`/`only_changed` + `may_edit` checks via git diff, legal trigger notes (pubspec/assets changed), `return_to_first: on_reset` in `_chooseAgent`, `pause_when.claude_tokens_used`.
- App icon (2026-11-26): Bernard's table + wizard hat art as `windows/runner/resources/app_icon.ico` (white background made transparent from the corners, cropped, sizes 16-256). Installed and showing on the desktop. Gotcha: `ie4uinit -show` (in install.ps1) wasn't enough; the old icon only went after deleting `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache*.db` and restarting explorer.exe (not put in the script because it closes Explorer windows).
- Legal prep for public release (2026-11-26). Bernard's strategy: Quest Table free + open source, only the hosted
  Merlin Merge Portal may become a paid subscription. His decisions: MIT licence, copyright "Bernard Judels
  (Bermonkel Development)", Claude = bring-your-own login + notices (he emails Anthropic for written OK),
  ChatGPT tab removed entirely. Done: `LICENSE`, real `README.md` (BYO accounts, not affiliated, as-is,
  Legal Advisor not legal advice), Spellbook menu "About Quest Table & licences" (`showAboutQuestTable`,
  `aboutNotice` in `lib/spellbook/spellbook.dart`; Flutter licence page), ChatGPT tab + `webview_windows` +
  `assets/topbar/chatgpt.png|quests.png` removed (header has no tab switch now), PowerShell logo replaced by
  `Icons.terminal`, `docs/legal/PRIVACY-DRAFT.md`, `TERMS-DRAFT.md`, `RELEASE-CHECKLIST.md`. Git history
  scanned for secrets: none. flutter analyze clean, flutter test all passed, Windows debug build OK.
  NOT checked visually in the running app. Open items are in `docs/legal/RELEASE-CHECKLIST.md` (avatars
  codey/clyde/cluhan show OpenAI/Claude logos and need redrawing by Bernard).
- Installed build (2026-11-26): `tool/install.ps1` = `flutter build windows --release` + robocopy /MIR to `%LOCALAPPDATA%\Programs\QuestTable` + desktop shortcut (Bernard's desktop is under OneDrive). Ran it once: installed exe starts. Settings/history/boards live in `%LOCALAPPDATA%\QuestTable`, shared with `flutter run`.
- Stakeholder cards (2026-11-26): `takeFromInbox` sets `TaskCard.stakeholder` = the sender's email when it isn't the signed-in account (saved in the board JSON). `_CardTile` draws those cards with a sky-blue (`stakeholderColor` 0xFF38BDF8) tint and 1.5 px border plus a handshake icon, "Stakeholder" and the email. Cards taken before this change have no sender saved, so they look normal. Test in `test/cloud/phone_inbox_test.dart`; sample card in the web preview. Checked in the preview (dark).
- Board Issues panel (2026-11-26): `BoardColumn.issues` (kept out of `BoardColumn.kanban`) shown as a 230 px panel at the left of Merlin's board (moved 2026-11-26; board panels now fully opaque: column tint over the surface, `_panelColor`; normal cards have a 1.2 px muted border) with a minimize button; minimized = 40 px strip (bug icon, count, "Issues"), not saved across restarts. Issues cards drag like any card (onto Codey/Clyde or a column) and can be added by hand. QA (`config/roles/qa.yaml`: `issues_to_board: true` + step 5 telling Bugsy/Clueso to write `ISSUE: <title> | <details>`) runs: `QuestSession._reportIssues` puts them on the board with "Found by <name>" and a chat note; duplicates of an open title are skipped. Other roles' ISSUE lines are ignored. Tests: `test/board/issues_test.dart`. Checked in the web preview (sample issue from Bugsy in `_previewBoards`). Not tried with a real QA run.
- Jutsu scroll layout (2026-11-26): rods drawn at their real 887x215 proportions (scroll max 640 px wide), the page grows to fit every jutsu (no inner scroll, unroll = Align heightFactor 0..1), and the scroll is now the bottom item of the reversed chat ListView in chat_screen.dart, so the chat's own scroll carries it (the start card gives way to the list while it's open). Checked in the web preview.
- Jutsu page (2026-11-25): the parchment art between the rods is replaced by a plain Container (colour #F7C479 = the art's average, dark 3 px side outline, edges at x 171..736 of the 887 px rods so it meets the rods' parchment). `assets/jutsu/scroll_parchment.png` deleted. Checked in the web preview.
- Token-saving mods (2026-11-25): Bernard's zip of 12 Claude Code mods (Ben AI's `token-saving-mods` pack) copied to `C:\Users\judel\.claude\local-marketplaces\token-saving-mods`, registered with `claude plugin marketplace add` and all 12 installed (user scope, enabled in `~/.claude/settings.json`). The jutsu scroll has a "Token-saving mods" section: one chip per enabled mod, toggling writes `~/.claude/mods/switches.json` (`"name": false` = off), the same file the pack's own /mods pane uses, so it applies to every Claude chat. `lib/agents/claude_mods.dart` + `test/agents/claude_mods_test.dart`; refreshed with Ponytail. NOTE: the mods need Claude Code 2.1.286+, the CLI was updated from 2.1.197 to 2.1.332 with `npm install -g @anthropic-ai/claude-code@latest` (`claude update` failed; npm warns it wants Node 22+, Node is 20.18.0, but claude.exe runs); model-router has 9 userConfig options unset (defaults apply). Not checked visually (web preview has no real ~/.claude).
- Jutsu + Quest Graph map on the bar (2026-11-18): closed-scroll button on the prompt bar (left of the model chip) opens the jutsu scroll: upright scroll made of three pieces cut from Bernard's open-scroll art (rods squashed to ~64 px, parchment stretches), unrolls upwards, rests on the bar at the bar's width; lists Ponytail (level per agent, moved out of the model menu) and Quest Graph (switch per agent + View graph). The import-graph map is now a panel flush on the bar like Stimulation II (bar width, square corners, ✕), opened from the jutsu, Insights' View graph or `/jutsuQuestGraph`; the old floating dialog was removed. One bar window at a time (jutsu/map); Merlin's note hides while one is open. Checked in the web preview. NOTE: this commit also contains uncommitted work from a Clyde run in Quest Table (Risk Ranger role `config/roles/risk.yaml`, board drag fix + tests, climber panel flush on the bar, VS Code server tweaks, import graph view test) because those changes share files with this work; tests pass together (242).
- Galaxy dark mode (2026-11-17): `lib/theme/galaxy_backdrop.dart` paints the dark-mode background like the Bermonkel website: base 0xFF0A0818, radial glows (blue top-left, purple right, low haze) and 140 fixed-seed stars; `_Backdrop` in chat_screen.dart uses it in dark mode, the old gradient in light. Checked in the web preview (dark).
- VS Code tab (2026-11-17): third header tab "VS Code" = real VS Code (Bernard's extensions) via the installed VS Code 1.146 `code serve-web` (code-tunnel.exe, no shell), local only with a secret token, on the open project, shown in WebView2. Licence card first ("Accept and start", saved). First start downloads Microsoft's VS Code web server (~100 MB). Tests: args/token/ready-URL parsing, licence card. Windows build OK. NOT yet run for real (needs Bernard to accept the licence; the ready-line format "Web UI available at …" is assumed from the CLI and not yet seen).
- /castAccio (2026-11-17): Spellbook spell (also castable while agents work) opening `lib/spellbook/accio.dart`: type to search the open project's Quest Graph index (`QuestGraph.search`, 12 hits, newest search wins), click a file to open it; without a project it says to open one. Note for a commercial release: "Accio" is a Harry Potter term (Warner Bros trademark), fine privately; rename (e.g. /castSummon) before selling. Tested: slash matching + dialog without a project; real search not run in a test (needs an indexed project).
- Stakeholders (2026-11-17): `docs/supabase/stakeholders.sql` (NOT yet run by Bernard): `board_members` (owner, member, role stakeholder), `board_cards.created_by` + `created_by_email` (filled by the database), RLS so a stakeholder reads only the owner's Ideas, adds ideas into the owner's inbox, and edits/deletes only their own ideas while still Ideas. `add_stakeholder(owner_email, member_email)` / `remove_stakeholder(...)` are dashboard-only (revoked from app roles). Quest Table: Phone inbox shows "from <email>" on stakeholder cards (`CloudCard.from`). Portal side: Stakeholders section added to `docs/supabase/portal_brief.md`. Only fake-cloud tests; RLS not tried against the real database.
- Phone inbox / Supabase (2026-11-17): `docs/supabase/merlin_portal.sql` (table `board_cards` shaped like Merlin's cards, RLS so a user only sees their own rows, updated_at trigger, private `card-photos` bucket with per-user folders) - Bernard must run it in the Supabase SQL editor. `supabase_flutter` added; `config/cloud.yaml` holds the URL + publishable key (client-safe; never the service-role or Resend key). `lib/cloud/`: sign-in with emailed 6-digit code, list inbox (project = inbox), take a card onto the open project's board in Ideas/To do (photos downloaded and copied in; cloud row claimed with project = folder name), delete. "Phone inbox" button on Merlin's board header. Tests with a fake cloud (test/cloud/). Windows build OK. NOT yet run against the real Supabase (needs the SQL run + Bernard's email code). Portal side: brief for Clyde in `docs/supabase/portal_brief.md`.
- Photos on Merlin's cards (2026-11-17): `TaskCard.photos` (paths, saved in the board JSON). The add/edit card dialog has Add photos (png/jpg/webp/gif/bmp), thumbnails with remove; cards show up to 3 thumbnails (+N), click one to view it large (zoomable). `Board.addPhoto` copies the file into `%LOCALAPPDATA%QuestTableboardphotos<board>` (memory boards keep the original path); removing a photo or card, or Done trimming, deletes the copies, never the original. Starting a card: its prompt lists the photo paths, and its first run gets them: Codex `--image=<path>` each, Claude `--add-dir=<folder>` so its Read tool can open them. Tests: test/board/photos_test.dart. Dialog checked in the web preview (button only; the browser cannot show local files). Not yet tried with a real agent reading a photo.
- Stimulation II (2026-11-17): `/castStimulation_II` (Spellbook too, castable while agents work) opens a tall panel above the prompt bar: the wizard bounces up by himself; steer with ← → or the mouse; ledges are parchment pages, drifting clouds, crumbling stone (one bounce) and spring scrolls (big bounce); he wraps around the sides; falling below the view ends the run; click starts / restarts. Best height saved (`QuestSession.climberBest`). Rules in `lib/game/climber_game.dart` (tests include a reachability check over generated levels, which caught gaps up to 195 vs a 192 bounce, now capped at 80%); view `climber_panel.dart`. Played in the web preview (climbed, mouse steering, camera follows).
- Stimulation I (2026-11-16): `/castStimulation_I` (also in the Spellbook, castable while an agent works via `Spell.whileBusy`) shows an endless runner on top of the prompt bar in place of the strolling wizard: he runs with his walk frames, bug and failed-build icons scroll in, click the strip or press ↑ to jump (not Space, so typing never jumps), speed rises to a cap, ✕ stops. Best score saved (`QuestSession.gameBest`, settings.json). Rules in `lib/game/runner_game.dart` (tested frame by frame), widget `runner_strip.dart`. Played in the web preview: jumped, got caught, "New best: 95!" saved.
- Purple dark mode + Bertha (2026-11-16): `QuestColors.dark` is now deep purple (background 0xFF130A22, accent 0xFFB98CFF, violet pinker 0xFFE58CFF); light mode unchanged. Bertha | HR (`config/hr.yaml`, avatar not drawn yet = initial; `BoardManager.parse(key: hr)`) is in the staff picker; picking her opens `lib/hr/hr_panel.dart` above the bar (like Merlin): a business card per staff member (all role agents, Merlin, Bertha) with name, role, provider; agent cards show `UsageLeftRing` = 100 - used % (green, amber < 30, red < 10, tooltip with reset). `QuestSession.hrSelected` / `officeSelected`; the bar sends nothing while she is picked. Checked in the web preview (dark). Tests: test/hr/hr_panel_test.dart.
- Chat centred with the bar + theme button (2026-11-16): the chat list / start card now use the same `_windowCentered` shift as the prompt bar, so both stay in the window centre when side panels open. A sun/moon button left of Quests switches light/dark (`QuestSession.themeMode`, saved as `theme` in settings.json, default follows Windows; `QuestTableApp` rebuilds via ListenableBuilder). Checked both in the web preview at 1500 px.
- Step list actually shows now (2026-11-16): Bernard's build quest had no TaskCreate at all (Clyde ignored the soft rule). `_common.yaml` now makes the step list the FIRST action for any task that edits files or runs more than one command (3-7 steps, ToolSearch "select:TaskCreate,TaskUpdate" first, keep statuses current). Real check (opt-in `QT_PLAN=1 flutter test test/real/real_step_list_test.dart`, Haiku, temp folder): ToolSearch, 5x TaskCreate, then TaskUpdate around every step. Also seen in that build log: `git add -A -n` was refused (not in Clyde's allowed tools) - expected, the app does commits.
- Spellbook art (2026-11-16): `assets/spellbook/book_closed.png`, `book_half.png` (256 px) and `book_open.png` (1200 px), transparent, made from Bernard's images (black backgrounds cleared, outline redrawn). The header button (`_BookButton`) shows closed, half open on hover, open while the menu is open. The spell dialog is drawn on the open book: inputs on the left page, the commands, progress, results and Cancel / Cast spell on the right page, always in the light theme with dark ink. Page areas are fractions in `_page()`. Checked in the web preview at 1300 px.
- Answer buttons (2026-11-16): agents asking Bernard to choose end with `QUESTION: …` + 2-4 `OPTION: …` lines (one marked "(recommended)") before `STATUS: BLOCKED` (taught in `_common.yaml`). `AgentQuestion.parse` (status_line.dart) reads them from the final reply; the chat hides those lines; `ChatController.question` holds it until the next message or dismiss. `widgets/question_card.dart` shows "Clyde asks: …" above the bar with one button per answer (recommended = filled); a click sends that answer as the next message; typing still works. Tests: test/chat/question_test.dart. Not yet seen with a real agent or in the Windows app.
- /castConjureReact (2026-11-16): `lib/spellbook/new_project.dart` (`NewProject` + `ProjectKind`, renamed from new_flutter_app.dart) now also makes React apps: `npx --yes create-vite@6 <name> --template react-ts` (or react with TypeScript off), `npm install`, `git init`, then Open project. npm name rules checked. Pinned to create-vite 6 because Vite 7 needs Node 20.19+ and this PC has Node 20.18 (marked shortcut:). Same dialog as Flutter (`showNewProjectDialog`): org field for Flutter, TypeScript box for React. Cast for real into a temp folder (2026-11-16): create-vite 7 s, npm install 88 s, git init ok, react-ts files + node_modules/react present, `npm run build` passes; temp folder deleted.
- Slash spells (2026-11-16): `spells` list + `Spell` (slash, label, description, icon, cast) in `lib/spellbook/spellbook.dart` feed both the Spellbook menu and the prompt bar. Spells are named `/cast<Name>` (`/cast` lists all). Typing `/word` shows matching spells as buttons above the bar (`spellsFor`, case-insensitive, matches the start of the name or of any camelCase word in it); click or Enter casts it, clears the bar and sends nothing to an agent (no usage), also without an open project. Text with more words after the slash is sent normally. Tests: `test/spellbook/slash_test.dart`; checked /fl in the preview.
- Spellbook (2026-11-16): book icon in the header opens a menu of tools that run fixed commands (no agent, no tokens). First spell: Conjure Flutter app, `/castConjureFlutter` (app name with Dart package-name checks, parent folder picker defaulting to the open project's parent or C:lutterapps, org default za.co.bermonkeldevelopment, Set up git on): runs `flutter create --org <org> <name>` then `git init`, shows each result, then Open project. Cast for real once into a temp folder (create 5 s, git ok, package id correct). Add more spells as more MenuItemButtons in `lib/spellbook/spellbook.dart`.
- Fixes after Bernard's test run (2026-11-16): (1) Hover never showed because InkWells sat under gradient Containers (sidebar, Insights, composer, screen backdrop) and painted ink on the Material below; each now has a transparent Material above its gradient. Checked hover on a sidebar row and a composer chip in the preview. Rows are still disabled (no hover) while a run or checks are busy, by design. (2) done_when checks now only run when the message edited files (`AgentStats.fileEdits`); a plain answer skips them (the 6+6 run had spent 100 s on flutter analyze/test). The working line says "Running `flutter test`…" during checks (`QuestSession.runningCheck`). (3) Markdown keeps single line breaks (`softLineBreak: true`). Step list: Clyde simply made no task list for three sums (no TaskCreate in the log); not a bug in the card.
- Live step list (2026-11-16): `lib/chat/plan.dart` `AgentPlan` builds the working agent's checklist from Claude Code's TaskCreate/TaskUpdate (format captured: test/fixtures/claude_tasks.jsonl) and Codex's `todo_list` item (parser emits it as a ToolUse named todo_list; shape from the binary, not yet captured). Those calls (plus ToolSearch/TaskList/TaskGet) no longer show as chat steps or count as tool calls. `widgets/plan_card.dart` shows it above the prompt bar while the run is busy (circle / spinner / tick + strike-through) and slides away when it ends; a new prompt clears it. `AgentCommand.planTools` are allowed for Claude at Read only and Approve for me. `_common.yaml` asks agents to keep a step list for multi-step work. Not yet seen in a real quest in the Windows app.
- Agents no longer hand off themselves (2026-11-16): `_common.yaml` now says simple questions get a plain answer (no reading/commands), read HANDOFF.md only when taking over, and Quest Table writes HANDOFF.md and commits at handovers, so no $handoff//handoff, no HANDOFF.md edits, no commits unless the task asks (overrides the global ~/.codex/AGENTS.md and ~/.claude/CLAUDE.md rule inside Quest Table). NEEDS_FIX/BLOCKED reasons go in the reply. developer.yaml Codex line updated. Test in roles_test.dart. Not yet seen in a real quest.
- Codex "Access is denied" fixed (2026-11-16, not yet confirmed by a real Codex run: usage limit until 20 Nov 21:58): Codex's Windows sandbox (`[windows] sandbox = "unelevated"`, restricted token) can't start Microsoft Store app shortcuts, and Codex's first-choice shell was the Store `pwsh.exe` in `%LOCALAPPDATA%\Microsoft\WindowsApps`, so every command failed (`CreateProcessAsUserW failed: 5`). Confirmed with `codex sandbox <exe> ...` (no model): Store pwsh = denied, `C:\Windows\System32\WindowsPowerShell1.0\powershell.exe` = works. Fix: `AgentCommand.codexEnvironment` passes PATH without that folder (`withoutStoreApps`). NEXT: after the reset, one Codey quest that runs a command, check it works.
- Replies no longer show the final `STATUS:` line (`withoutStatusLine` in status_line.dart; the badge shows it). Wizard on the bar lifted (Offset 9 -> 5; Windows showed his feet in the bar). Hover: theme hoverColor/highlight/splash accent tints, icon buttons turn accent on hover, text buttons get an accent overlay.
- done_when checks + retries (2026-11-16): `RoleConfig.checks` (the `command:` entries of done_when) and `maxRetries`. After STATUS: DONE, `QuestSession._verify` runs each check in the project with `lib/chat/checks.dart` `runCheck` (no shell; `findOnPath` resolves flutter.bat, which needs runInShell; 10-min timeout; last 60 lines kept). Each result is a chat note (✓/✗). On a failure the same agent gets `retryPrompt` with the output, up to max_retries; then the quest counts as NEEDS_FIX (Merlin's card goes back to To do). `isBusy` is true while checks run (`isChecking`). Tests with fake agents get a passing fake runner. Tests: `test/chat/checks_test.dart`; real flutter.bat run checked by hand. Not yet: Stop doesn't cancel a running check; the working line says the agent is working during checks.
- Settings saved (2026-11-16): `lib/history/settings_store.dart`, `%LOCALAPPDATA%\QuestTable\settings.json`: per tool model id, effort, Ponytail level, Quest Graph switch; access level (Full access is never restored); automatic handover. Saved on every change, restored on start. Tests: `test/history/settings_store_test.dart`.
- New roles (2026-11-16): `config/roles/qa.yaml` (QA Engineer: Bugsy on Codex, Clueso on Claude; Codex workspace-write + told to edit only test/, Claude limited to Edit/Write(test/**) + flutter/dart/git read) and `security.yaml` (Security Reviewer: Cobalt on Codex, Clasp on Claude; Codex sandbox read-only, Claude read-only tools). Names are placeholders, no avatars yet (tool icon shows). Loaded in `main.dart` `_roleFiles`; `devRole` now picks the role named Developer so the board stays on Codey/Clyde. Test: `test/agents/roles_test.dart`. `read_only: true` in a role file (security.yaml) turns a picked Full access into Approve for me (`RoleConfig.accessFor`, applied in both AgentCommand factories) and the access chip shows "Read-only role" with a lock.
- Prompt bar stays centred in the window (2026-11-16): `_windowCentered` in `chat_screen.dart` shifts the bottom block (Merlin note, limit card, wizard, composer) by (insights - sidebar)/2 with the same 220 ms slide, clamped so it never goes under a panel in a narrow window. Chat messages still centre in the space between panels. Checked in the web preview at 1600 px (bar did not move when Insights opened).
- Wizard on the prompt bar (2026-11-16): once the chat has a prompt (start card gone), `WalkingWizard(height: 40, jumpIn: true)` sits on top of the composer in `chat_screen.dart`: drops in from 140 px above with a bounce in the middle of the bar, then idles/walks along it. Checked walking and landing spot in the web preview; the drop itself was not caught on a screenshot.
- Board look (2026-11-16): the board is at most 1100 px wide and centred (`BoardPanel.maxWidth`), and each column has its own colour from the palette (Ideas violet, To do accent blue, In progress warning amber, Done added green): tinted fill, border and a dot. Checked in the web preview at 1700 px wide.
- Ponytail logo (2026-11-16): `assets/icons/ponytail.png` (transparent, from the Ponytail logo, MIT project) shown as `PonytailLogo` (white circle, readable in dark mode) on the Ponytail submenu in the model menu (`composer.dart`). Test checks it is there; not looked at in the preview or the Windows app.
- Wizard sprites (2026-11-16): `assets/wizard/` has transparent PNGs made from Bernard's concept art: `wizard_idle_left/right.png` (871x1248) and 8 walk frames per direction `wizard_walk_left_0..7.png` / `wizard_walk_right_0..7.png` (245x425 cells, feet on one baseline). Left = mirrored right. Registered in pubspec.yaml and used by `lib/chat/widgets/walking_wizard.dart`: on the start card he idles 1.5-4.5 s, walks (38 px/s, frames tied to distance) to a random spot at least a third of the card away, turns, idles. Stands still in widget tests (FLUTTER_TEST) and when Windows reduces animations. Checked walking in the web preview.
- Start card + Merlin without a project (2026-11-16): an empty chat (no prompt yet) shows `lib/chat/widgets/start_card.dart` in the middle: project + branch, up to 3 recent projects, 'Choose a folder to work in', with Merlin's avatar peeking on top. Picking Merlin without a project now opens a short panel ('Open a project folder to see it' + Open project) instead of nothing. Checked in the web preview; 169 tests pass.
- Branch Master board (2026-11-16): Merlin Merge (name/title/avatar in `config/board.yaml`, avatar `assets/avatars/merlin.webp`) is in the staff picker. Picking him slides the board up above the prompt bar (above the terminal when both are open) and the bar adds cards to To do; picking other staff closes it. Columns Ideas/To do/In progress/Done (Done keeps the last 25). Drag a card onto Codey/Clyde: confirm dialog unless the board's Auto-start is on; the card runs as a Developer quest; STATUS DONE -> Done, NEEDS_FIX/BLOCKED/other -> To do with a badge; during a run it is Queued and starts after. Merlin's note above the bar lists To do cards with Start buttons when a developer is idle (Later hides it until the next run). Bookmark icon on your prompts saves them to Ideas. Boards are saved per project in `%LOCALAPPDATA%\QuestTable\board\`. Code: `lib/board/`, `QuestSession.startCard/addCard/selectManager`. 10 new tests (168 total pass), analyze clean, checked in the web preview (open, add, drag to Clyde + confirm, terminal stacking). Not yet run with a real agent in the Windows app.
- Insights usage/context meters are now small rings (CircularProgressIndicator, 22px) instead of bars (2026-11-16). 158 tests pass, analyze clean. Checked in the web preview (rings show at 100% red, 20% and 3%).
- Automatic handover switch (2026-11-16): Insights panel, under "This quest", toggles `QuestSession.autoHandover` via `setAutoHandover` (on by default, not saved across restarts). Widget test added; 157 tests pass, analyze clean. Not clicked in the real Windows app.
- Replaced separate character/role menus with one Choose staff menu in composer.dart. Every configured role/provider pair appears with avatar and Name | Role | Provider; selected chip uses the same format. QuestSession.selectStaff sets role/provider together so the model menu and role-change note identify the chosen staff member. Access controls wrap rather than being hidden by the longer label; chip text truncates only when constrained. 34 chat/screen/session tests pass; analyzer clean. This change is source-only: existing open Windows builds still need rebuilding/restarting.
- Fixed account usage tracking: both tools refresh at app startup without a project, every two minutes while idle, after runs, and from Insights refresh. Codex uses authenticated app-server initialize + account/rateLimits/read (no model turn); displays the most-used primary/secondary window and its reset. Claude uses existing /usage. Failed checks clear stale percentages and show recovery guidance. Codex context reads this quest's rollout token_count record via thread/read path, persists ContextSnapshot window in history, and guards against quest switches during refresh. Before any run, context says Not started. This supersedes earlier notes that Codex usage/context cannot be read.
- Verified live: Codex account query returned 93% initially; rebuilt Windows app startup visibly showed Codex 96%, Claude 91% without any project. 104 tests passed, 1 opt-in real-agent test skipped; flutter analyze clean; flutter build windows succeeded. Release app is open alongside the older debug app. Actual post-run Codex context reading has not yet been verified against a real Quest Table Codex quest; thread/read rollout path is marked unstable by the installed CLI schema.
- Applied the user-supplied Bermonkel light/dark references as styling only: icy light surfaces/navy text, deep navy dark surfaces/light text, cyan-blue primary and violet secondary accents, subtle background/panel gradients, blue composer border/glow, Segoe UI. Existing layout/content retained; terminal keeps its fixed PowerShell theme. Final flutter analyze clean; flutter test: 99 passed, 1 real-agent test skipped. Native visual review remains pending.
- Terminal appearance updated at user request: fixed near-black background, light Consolas text, dark tabs and light controls in both app themes; supplied PowerShell icon added as assets/icons/powershell.png. flutter analyze passed and all 3 existing terminal widget tests passed. Not visually checked in the Windows app. This supersedes the earlier theme-following terminal description.
- Codex inspection (2026-11-16): compared Claude's supplied screenshot with commit 8ce8a7e and the terminal implementation; working tree was clean. Re-ran flutter analyze (no issues) and flutter test (99 passed, 1 opt-in real CLI test skipped). No app code changed; Windows UI interaction and a fresh Windows build were not performed during this inspection.
- Project setup: git, AGENTS.md, CLAUDE.md (`@AGENTS.md`), role files in `config/roles/` as assets, `.env` ignored.
- Parsers: Claude stream, Claude `/usage` report, Codex stream, STATUS line (`lib/agents/`).
- Chat screen UI (`lib/chat/`, `lib/theme/`), checked visually in a web build (light and dark).
- **Real runs connected** (this session):
  - `lib/roles/role_config.dart` reads the Developer role from `config/roles/` (order Codex → Claude, tuning).
  - `lib/agents/agent_run.dart`: `AgentCommand` builds the CLI arguments per tool; `AgentRun` streams one process
    as events and always ends with `RunFinished` (also on crash, stop, or no result).
  - `lib/agents/tool_locator.dart` finds `claude.exe` (npm install) and Codex (`CODEX_CLI_PATH`).
  - `lib/chat/quest_session.dart`: pick a project folder, send (resumes each tool's session for follow-ups),
    stop, hand over from the limit card (the other tool gets a continuation prompt pointing at HANDOFF.md),
    Claude usage pill refreshed with `/usage` on open and after each Claude run.
  - Screen: project name opens a folder picker; send turns into stop while running; "… is working" line.
- **Characters and roles**: `personas` in the role files (Codey, Clyde, CLuhan) with avatars in
  `assets/avatars/`; chat labels, handover divider ("Quest passed from Codey to Clyde"), run summaries, the
  working line and the input box use them. Role picker in the input box switches to the Legal Advisor
  (Claude only: no tool picker, no handover button). Checked in the web preview and with tests (64 pass).
- **ChatGPT tab**: header switch Quests | ChatGPT; chatgpt.com in WebView2 on Bernard's ChatGPT plan (free, no
  Codex usage). Loads only when first opened, stays loaded while switching (IndexedStack), login kept in
  `%LOCALAPPDATA%\QuestTable\WebView2`, popups (Google/Apple sign-in) open in the same tab. Header now shrinks
  to fit. 65 tests pass, Windows build works. Not yet opened in the real Windows app.
- **Insights panel** (`lib/chat/widgets/insights_panel.dart`): toggle at the top right, slides in from the
  right (Quests tab only). Environment (this computer, project folder, git branch), then per agent: usage %
  with reset time, context % (Claude only: newest message's input + cache tokens vs `modelUsage.contextWindow`),
  tokens, runs, last status, and output files (click opens with the default Windows app). 75 tests pass,
  checked in the web preview, Windows build works. Codex context shows "Unknown": its `exec --json` output has no
  context size.
- **Quest history and sidebar**: every quest is saved as it happens (first prompt creates it and names it);
  the left sidebar (menu button, top left) has New quest, Open project…, projects with their quests, and
  Recents. Reopening a quest replays its log and restores each agent's session id, so follow-ups use
  `--resume`. New quest = empty chat and fresh sessions. 86 tests pass, checked in the web preview, Windows
  build works. Not yet used in the real Windows app.
- **Codex-style prompt bar** (`lib/chat/widgets/composer.dart`): + attaches files as `@path`; character, role
  and access chips; model chip ("Opus 5.5 High") with a Claude-style menu and an Effort submenu; round
  send/stop. Access: Read only (Claude `--permission-mode default` + Read/Glob/Grep; Codex `sandbox_mode=read-only`),
  Approve for me (the role's tuning), Full access (Claude `bypassPermissions`; Codex
  `--dangerously-bypass-approvals-and-sandbox`, confirmed by a dialog). Models: Claude `--model`/`--effort`,
  Codex `-m` + `model_reasoning_effort`. Settings last until the app closes (not saved yet). 96 tests pass,
  checked in the preview, Windows build works. Not yet run with a non-default model or Full access for real.
- **Terminal panel** (`lib/terminal/`): header icon or Ctrl+` (global key handler, works without focus); slides
  up from the bottom, drag handle to resize, tabs (+ new, × close; closing the last hides the panel), each a real
  PowerShell in the project folder via `flutter_pty`; tabs keep running while hidden; right-click copies the
  selection or pastes; light/dark theme follows the app. Verified a real PowerShell through `flutter_pty` with a
  script (typed command ran in the project folder, exit 0), 99 tests pass, Windows build works. Not yet opened
  in the real Windows app window.
- Verified earlier: 58 tests pass, analyzer clean; `flutter build windows` succeeds; one **real** Claude quest
  (`QT_REAL=1 flutter test test/real`) created `hello.txt` with the Write tool, ended `STATUS: DONE`
  (66k tokens), and the usage pill updated.

## In progress (exactly where I stopped: file, function, what's left)
WAITING ON BERNARD: the Supabase database for the phone inbox (Merlin Merge Portal sync).
Quest Table's side is built and committed (`ffedc0b`): `lib/cloud/cloud.dart`, `lib/cloud/phone_inbox.dart`,
"Phone inbox" button on Merlin's board header, `config/cloud.yaml` (URL + publishable key), tests in
`test/cloud/` (fake cloud only). Nothing has touched the real Supabase project yet.
Bernard said he'll do the database setup himself shortly; the next agent picks up from "Next steps" 1-4.

## Next steps (numbered, specific)
0. ROUND TABLE: Bernard listens to the Piper voices and picks/tunes them in config/roundtable.yaml; add the
   voice licences to docs/legal; then Phase 3 (push-to-talk + local STT, barge-in, name detection). The spec's 8 s first-voice target will need streaming: blind answers took ~26 s to arrive whole.
1. SUPABASE DATABASE (Bernard does a-d in the Supabase dashboard; ask him whether it's done before testing):
   a. DONE 2026-11-17: Bernard ran `docs/supabase/merlin_portal.sql` in the SQL Editor ("Success").
      Creates `public.board_cards` (+ RLS: users only see own rows, updated_at trigger) and the private
      `card-photos` storage bucket with per-user folder policies.
   b. Check: Table Editor shows `board_cards`; Storage shows `card-photos`.
   c. Authentication -> Emails -> SMTP: host `smtp.resend.com`, port 465, user `resend`, password = Bernard's
      Resend API key (ONLY in Supabase, never in a repo or config file); sender on a domain verified in Resend
      (without one Resend only delivers to Bernard's own Resend email).
   d. Authentication -> Emails -> Magic Link template = his code template with `{{ .Token }}` (6-digit code);
      email OTP length = 6.
2. FIRST REAL TEST (after 1): run the Windows app, open any project, pick Merlin, click "Phone inbox", enter
   Bernard's email -> "Email me a code" -> type the code -> "Sign in". Expect "Nothing new from your phone."
   Then add a row by hand in Table Editor (title only, project `inbox`, user_id = his user id from
   Authentication -> Users) and press Refresh: it should list; "To Ideas" puts it on the board and sets the
   row's project to the folder name. If sign-in fails, check Supabase Auth logs and the SMTP settings first.
   Code paths: `SupabaseCloud.sendCode/verifyCode` (signInWithOtp + verifyOTP type email), `inbox()` (project =
   'inbox'), `claim()`, `QuestSession.takeFromInbox` (downloads photos to temp, `Board.addPhoto` copies them).
3. PORTAL (phone app, `C:\flutterapps\merlin_merge_portal`): give Clyde the quest in
   `docs/supabase/portal_brief.md` (swap sqflite for Supabase, same code sign-in, insert phone cards with
   project 'inbox', show taken cards read-only under "On a board"; photos via `card-photos` = optional v1.1).
4. Then end-to-end: card on phone -> Quest Table Phone inbox -> To Ideas -> phone shows it under that project.
- ⏰ REMINDER (Bernard asked to do this later, 2026-11-16): measure Quest Graph on a BIGGER project.
  Run a few similar, vaguer quests on e.g. `C:\flutterapps\mzansi_mage` or `C:\flutterapps\pigeon_pedigree_pro`,
  once with the Insights "uses it" switch ON and once OFF, and compare tool calls, new/cached/output tokens and
  time per quest (Insights → This quest / agent breakdown). Use read-only access if nothing should change.
  The opt-in test `test/real/real_graph_quest_test.dart` (QT_GRAPH_QUEST=1, add QT_GRAPH_OFF=1 for off) can be
  pointed at another project. Check `/usage` first: each real Claude quest costs ~155k tokens (mostly cached).
  Mention this reminder to Bernard at the start of the next session on Quest Table.
- STEP 6 BUILT (Ponytail, github.com/DietrichGebert/ponytail, MIT): per-agent level `PonytailLevel` off/lite/
  full/ultra in `AgentSettings` (default full), sent per run as env `PONYTAIL_DEFAULT_MODE` (Ponytail's
  `getDefaultMode()` reads it before %APPDATA%\ponytail\config.json; verified in its source). `AgentCommand.environment`
  + `ProcessStarter` now pass env. `lib/agents/ponytail.dart` detects the plugin from Claude's
  `enabledPlugins` and Codex's `[plugins."ponytail@…"]`. Model menu has a Ponytail submenu; Insights a Ponytail
  section; each run logs `{'t':'run', ponytail, questGraph}` (replayed into `AgentStats.ponytail`).
  INSTALLED in both tools (Ponytail 5.3.3, detection says installed). VERIFIED 2026-11-16 for CLAUDE: `claude -p "/usage"`
  (0 tokens) with `--include-hook-events` and `PONYTAIL_DEFAULT_MODE=lite` / `ultra` ran the SessionStart hook and
  injected "PONYTAIL MODE ACTIVE — level: lite" / "ultra"; `off` injected nothing. Side effect: the hook writes one
  global flag `~/.claude/.ponytail-active` (statusline only), so the last run's level wins there; `off` deletes it.
  CODEX NOT VERIFIED: one `codex exec` run with `lite` failed on the usage limit (resets 2026-11-20 21:58). Its
  rollout listed the Ponytail skills but had no "PONYTAIL MODE ACTIVE" text and no flag file was written, so the
  SessionStart hook probably does not run in `codex exec` (or its hooks aren't trusted yet). Retry after the
  reset. FALLBACK BUILT 2026-11-16 (Bernard asked to build it before the reset): when Ponytail is installed for Codex and the level isn't Off, `AgentCommand.codex` puts 'Use the ponytail skill at level X.' before the prompt (new and resumed runs; test in ponytail_test.dart). After the reset: run one Codey quest and check it follows the level; if the hook DOES run in codex exec, remove this line (marked `shortcut:` in agent_run.dart).
  Then compare quests by level with the metrics.
- OMAR DROPPED (2026-11-16): Bernard scrapped Omar/OmniRoute; nothing was installed or built. Do not start it again.
- NEW SPEC (2026-11-16): Bernard approved the "AI Optimization Suite" (Quest Graph, Ponytail, Omar via
  OmniRoute, automatic handovers, analytics). Gap analysis and step order are in
  `docs/plans/optimization-suite-gap-analysis.md`. Nothing from it is built yet. Open questions for Bernard are in
  its section 3 (Ponytail and OmniRoute sources: neither is installed; keep CLuhan?). Proposed first step:
  per-quest metrics, then automatic handover at 90%.
- STEP 1 DONE: per-quest metrics. `AgentStats` (per quest) now has new/cached/output tokens, tool calls, run
  time and failed runs; `ChatController.handovers`; `RunFinished.durationMs` (Claude's `duration_ms`, otherwise
  measured by `AgentRun`, saved in the quest log so reopened quests show the same numbers). Insights shows a
  "This quest" summary plus a per-agent breakdown. 110 tests pass, Windows build works; not checked visually.
  NEXT: Step 2, automatic handover at 90% (see the plan doc).
- STEP 2 DONE: automatic handover at the usage threshold (90% per tool, from `switch_when` in `developer.yaml`).
  `lib/chat/quest_session.dart`: `autoHandover` (default on), `_chooseAgent()` hands over BEFORE a run when the
  chosen agent is over the threshold, or pauses with a note (both over, or no backup like CLuhan);
  `_runWithHandovers()` continues with the other agent AFTER a run that hit the limit or crossed the threshold
  without `STATUS: DONE` (max 2 automatic hops per message). `_runTool` returns `_RunOutcome` and awaits the
  usage refresh. `RoleConfig.handoverAt(tool)` (default 90). 118 tests pass, analyzer clean, Windows build works.
  Not yet tried with real agents. Known limit: if a usage refresh is already running when a run ends, the
  decision uses the previous number. Switch in Insights (see Done).
- STEP 3 DONE: the app writes its own structured handoff at every handover (automatic or the card button).
  `lib/handoff/handoff_report.dart` (`HandoffReport.toMarkdown()`, `withHandoffSection()` puts it between
  `<!-- quest-table:handoff:start/end -->` under the first heading of the project's HANDOFF.md, replacing the
  previous app section and keeping the agents' text) and `lib/handoff/git_tools.dart` (`commitHandoff()`: commits
  everything as `handoff: Codey (Codex) → Clyde (Claude)`, but not when untracked .env/key files would be included,
  not when nothing changed, not outside a git repo). `QuestSession._writeHandoff()` collects quest, from/to, reason,
  objective, latest reply, STATUS, last test/analyze command (as the agent ran it, not re-run), changed files,
  branch, `git status --short`, `git diff HEAD --stat`; the same text goes into the continuation prompt.
  126 tests pass, Windows build works. Not yet seen on a real handover.
- STEP 4 DONE: Quest Graph foundation (no agent access yet).
  `lib/graph/graph_index.dart` (`GraphIndex`): SQLite (package `sqlite3` 3.x, SQLite bundled via native build hooks,
  works in `flutter test`) with a `files` table and an FTS5 `file_text(path, content)` index; incremental `update(root)`
  by size+mtime, removes deleted files, skips ignored dirs (`.git`, `.dart_tool`, `build`, `node_modules`…), binary
  files, files > 512 KB; `search()` = every word as a prefix, bm25 with path weighted 5x; `ftsQuery()` neutralises
  FTS5 syntax. `lib/graph/quest_graph.dart` (`QuestGraph`): per project, DB in `%LOCALAPPDATA%\QuestTable\graph  <folder>-<hash>.sqlite`, all SQLite work in `Isolate.run`, folder watcher with 750 ms debounce, `pause()`/`resume()`
  around agent runs (wired in `QuestSession._runTool`); a follow-up scan never starts while paused. Session gets
  `graphFactory` (null in tests/preview) and exposes `graph`; Insights has a Quest Graph section (status + search,
  results open the file). Real benchmark (`QT_BENCH=... flutter test test/real/graph_benchmark_test.dart`):
  quest_table 168 files 1.2 s first index / 87 ms unchanged / 9 ms search; racing_team_manager 143 files 1.6 s /
  104 ms / 1 ms. 135 tests pass (twice), Windows build works. Not yet opened in the real Windows app.
- STEP 5 DONE (measuring still to do): Quest Graph for the agents.
  `lib/graph/mcp_server.dart` (`QuestGraphMcpServer`): MCP over streamable HTTP hosted INSIDE Quest Table (no extra
  exe), 127.0.0.1 only, random 48-hex secret path, Origin check, POST only (GET 405), notifications 202. Tools (all
  read-only): `quest_context(task)` (any-word ranked search via `GraphIndex.searchAny`/`ftsAnyQuery`, stop words
  removed, plus `git status --short`), `quest_search(query)`, `quest_changes()`; output cut at 16,000 chars.
  Started per project next to `QuestGraph` in `QuestSession._startFresh`; `questGraphUrl`, per-agent
  `questGraphFor/setQuestGraph` (default on; switches in Insights). `AgentCommand`: Claude `--mcp-config` JSON
  (`type: http`) + `mcp__quest_graph` in allowed tools (also in read-only) + hint in the system prompt; Codex
  `-c mcp_servers.quest_graph.url="..."` + hint in the prompt. Metrics: `AgentStats.graphCalls`; the Codex parser now
  maps `mcp_tool_call` items (field names from the binary, unverified). Fixed a real bug: concurrent search and index
  isolates hit "database is locked" -> `PRAGMA busy_timeout = 5000` first; a failed update retries on the next trigger.
  VERIFIED: real Claude CLI connects (`QT_MCP=1 flutter test test/real/mcp_connect_test.dart` -> quest_graph
  "connected", 0 model tokens). NOT verified: Codex connecting (needs a Codex run, it costs usage); an agent actually
  calling the tools in a real quest. 147 tests pass (6 full runs clean), Windows build works.
  FIRST REAL QUEST (2026-11-16, `QT_GRAPH_QUEST=1 flutter test test/real/real_graph_quest_test.dart`, read-only,
  Claude Sonnet default, question "where is automatic handover decided?"): correct answer, STATUS DONE, 3 tool calls
  (Grep, Grep, Read), **0 Quest Graph calls**, 154.7k tokens (3.9k new, 149.6k cached, 1.2k out), 20 s. Claude IS
  offered the tools (`mcp_connect_test` now checks `mcp__quest_graph__quest_*` in its tool list) but chose Grep.
  BUILT (approved): `QuestSession._withGraphContext()` asks Quest Graph (`searchAny` on the quest, max 6 files) before
  every run and appends `graphContextSection()` (path + snippet <=160 chars each) to the agent's prompt; respects the
  per-agent switch; never blocks a run on errors; counted as `AgentStats.graphContexts`, logged as a
  `graphContext` entry and replayed. Same real quest again: correct, 3 tool calls, 155.1k tokens (3.9k new,
  150.1k cached, 1.0k out), 19.8 s; first Grep went straight to quest_session.dart (before: searched all of lib/).
  No measurable saving on this small task: ~150k of every run is Claude Code's fixed, cached start-up context and
  exploration was only 3 calls either way. Measure next on a bigger project / vaguer task (switch on vs off).
  NEXT: run comparable quests with Quest Graph on vs off (Insights switches) and compare the Step 1 metrics;
  then Step 6 (Ponytail, needs the source from Bernard).
0. First verify the terminal in the actual Windows app: open it with the header icon or Ctrl+backtick, type Get-Location, check tabs, hide/reopen, and resize. This is the explicit unfinished check from Claude's screenshot.
0. Bernard: open the ChatGPT tab in the Windows app and log in; check that the login survives a restart.
1. Bernard: run `flutter run -d windows`, choose a project folder, send a small quest to Claude, and try Stop.
2. After the Codex limit resets, capture a successful
   `codex exec --json --skip-git-repo-check --ephemeral -s read-only "Reply with exactly: hi"` run into
   `test/fixtures/codex_success.jsonl`, run it through `CodexStreamParser`, fix differences from the
   hand-written sample in `test/agents/codex_stream_parser_test.dart`, and check whether `used_percent` appears.
   Then run one real Codex quest from the app (check that the `-c sandbox_mode=...` override is accepted).
3. Automatic handover from `developer.yaml` `switch_when` (Codex limit error → Claude without a click).
4. `done_when` checks after a run (`flutter analyze`, `flutter test` as real commands) and `max_retries`.
5. The app commits after each step (`commit_by: app`) with `handoff: <Role> (<tool>) → <next>`.

## Gotchas / notes (bugs found, decisions made, things to avoid)
- Supabase decisions (2026-11-17): sign-in = email + 6-digit OTP code via Resend SMTP (not magic links: a
  desktop app can't catch the link redirect). Phone cards always go to project 'inbox'; Quest Table moves them
  onto the OPEN project's board. Keys: the publishable key in `config/cloud.yaml` is client-safe and committed;
  the Resend key and Supabase service-role key must never be in any repo/config. If `config/cloud.yaml` is
  missing/empty or Supabase fails to start, `cloud` is null and the Phone inbox button simply doesn't show.
- Bernard skipped `npx skills add supabase/agent-skills` for now (installs agent instructions; revisit later).
- Commit `ffedc0b` also swept in pre-existing uncommitted work that wasn't from this session: the Dart import-graph
  view (`lib/graph/import_graph_view.dart`, graph index changes, `test/graph/graph_index_test.dart`), Stimulation II
  panel tweaks and regenerated plugin registrants. Bernard was told; check with him before reverting any of it.
- Web preview: `lib/graph/graph_index.dart` opens SQLite through `sqlite_open_io.dart` / `sqlite_open_stub.dart` (conditional import on dart.library.ffi), so `flutter build web` works again. Keep sqlite3 imports out of other files (use `package:sqlite3/common.dart`). `.claude/launch.json` has a `web-preview` server on 8090.
- Decisions: one Developer role (Codex first, Claude backup) plus a Claude-only Legal Advisor. No Planner/QA/Reviewer roles (token cost).
- Agents run one at a time, never in parallel on the same folder.
- Start the CLIs directly, never through a shell: `claude.cmd` would mangle prompts with quotes, `&` or `%`.
  The npm shim calls `node_modules\@anthropic-ai\claude-code\bin\claude.exe`; the app runs that.
- Claude's `--allowedTools` takes every argument after it, so `AgentCommand.claude` puts the prompt right after `-p`
  and `--allowedTools` last. A prompt starting with `-` gets a leading space.
- `codex exec resume` has no `--sandbox`; the app sets sandbox and effort with `-c sandbox_mode="..."` and
  `-c model_reasoning_effort="..."` for both new and resumed runs (not yet verified on a real Codex run).
- Codex waits for stdin unless it's closed; `AgentRun.start` closes it.
- A real Claude quest costs a lot of tokens even when tiny: 66k for creating one file (role instructions plus Claude
  Code's own startup context, twice: tool call and reply). The Claude usage % also includes use outside the app.
- Usage: Claude `/usage` gives real percentages at 0 tokens (verified). Codex `used_percent` not yet seen in `exec --json`;
  the Codex pill only goes to 100% when a usage-limit error arrives.
- `developer.yaml` Claude instructions now say "If you are taking over from Codex…", since a quest can start with Claude.
- Characters: the Claude and OpenAI style marks on the avatars are fine for a personal tool; replace them
  before publishing the app or the art.
- `ToolLocator` reads the environment lazily; creating it eagerly crashed the web preview.
- UI: `Step` was renamed `AgentStep` because Flutter's Material library has its own `Step`.
- UI: the chat list is reversed so it opens at the newest message; tests must scroll up to find older entries.
- Installed CLIs: Claude Code 2.1.197 (npm, logged in with claude.ai, Pro plan) and Codex CLI 0.169.0-alpha.11.1.
  Claude Code docs describe some features from later versions; check `claude update` before relying on them.
- Fixtures in `test/fixtures/` (personal paths redacted):
  - `claude_not_logged_in.jsonl`: result has `subtype: "success"` but `is_error: true`; check `is_error`.
  - `claude_success.jsonl`: `rate_limit_event` has status and reset time but no percentage.
  - `claude_usage_report.jsonl`: `/usage` text with the real percentages.
  - `codex_usage_limit.jsonl`: `error` + `turn.failed`, reset time inside the message text.
- When testing from Git Bash, set `MSYS_NO_PATHCONV=1`, or `/usage` gets turned into a Windows path.
- Git branch is `master` (git default here).
