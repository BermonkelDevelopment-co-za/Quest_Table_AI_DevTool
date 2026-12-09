# Handoff
Last updated by: Codex — 2026-12-09 17:08 +02:00 (Africa/Johannesburg)

## Working on
Bernard requested a whole-system hidden-issue audit and filling gaps in the Codex integration after substantial Claude work. This pass is complete; the remaining findings are documented in docs/AUDIT-2026-12-09.md. Do not treat the audit as a claim that every issue is fixed.

## Done
- Read the previous handoff, Git history, AGENTS.md, core execution/storage/cloud/graph/meeting flows and relevant tests. Used Ponytail audit/coding guidance and reviewed the local Supabase code and SQL. No remote database changes.
- Fixed quest concurrency: QuestSession._operate reserves the slot before any asynchronous work and holds it through process startup, usage refresh, handovers, completion checks and board QA chains. Public role/project switches are blocked throughout; internal QA role transitions still work.
- Fixed cancellation: Stop prevents automatic continuation/retry/next checks/next queued cards, disables board Auto-start, and kills a process arriving after Stop. Session disposal stops its active agent. RoundTable._ask stops processes that arrive after the meeting ends. Process/event cleanup runs in finally blocks.
- Manual handOver now verifies the next agent's DONE result with the role's real completion commands.
- CodexStreamParser: fixed fully cached input being counted twice; turn.failed-only usage limits now emit RateLimitStatus, without duplicates; declined commands are errors; file-change events now have completion/error results instead of spinning forever.
- commitHandoff: use complete NUL-delimited Git status with no rename compression. Nested untracked, staged and modified secret-named paths are blocked before git add. runGit returns stderr on failures. Tested a real temporary repository containing new folder/secret.pem (dummy data only).
- Quest Graph excludes common SSH private key filenames id_rsa/id_ed25519/id_ecdsa/id_dsa; indexing test extended.
- Preserved and included PRE-EXISTING CLAUDE WORK: Round Table mic/Whisper support in lib/roundtable/round_table_mic.dart and round_table_screen.dart, spoken 'and meeting' handling, record dependency and generated registrants/lockfile, mic tests, test/real/real_whisper_test.dart, tool/install_whisper.ps1. These were already dirty/untracked at session start. Only the late-start cancellation line and regression in round_table.dart/test were added by Codex to that work. Did not hand-edit generated files or pubspec.lock.
- Codex account allowance was already implemented in lib/agents/codex/codex_usage.dart. Added test/real/real_codex_usage_test.dart and VERIFIED it against the installed CLI with QT_CODEX_USAGE=1; no model turn or token spend. Installed app-server --help confirms --stdio is supported.
- Verification: baseline 294 tests passed, 7 skipped; targeted regression suite 95 passed; full suite after fixes 302 passed, 7 skipped; final test/chat/checks_test.dart run 9 passed (includes an additional manual-handover test); live Codex account test 1 passed. Future default suite includes one additional skipped account test. flutter analyze clean; flutter build windows --debug succeeded. git diff --check clean. Ignored audit-*.log files contain command outputs.

## In progress (exactly where I stopped: file, function, what's left)
No active implementation. Audit and focused fixes are ready in this handoff commit. Windows build compiled, but the UI was not launched or installed. No live agent model quest, microphone recording/playback or Supabase policy test was run. The audit lists eight open findings with concrete triggers and smallest proposed fixes.

## Next steps (numbered, specific)
1. Read docs/AUDIT-2026-12-09.md. Prioritize recoverable/atomic board and history-index writes in FileBoardStore and FileQuestStore; preserve corrupt files rather than overwriting them as empty state.
2. Fix QuestSession.takeFromInbox retry identity and partial imports. Check photo-copy success and confirm cloud.claim actually affected the card; add failing-download, failing-claim and retry tests before changing cloud behavior.
3. Verify the deployed Supabase state before changing it. The previous handoff says Bernard ran merlin_portal.sql on 2026-11-17; stakeholder SQL deployment is unknown. Local SQL currently blocks owners from downloading stakeholder-uploaded photos and lets stakeholders delete their claimed Ideas cards. Test with two accounts and correct policies; never make the photo bucket public.
4. Completion checks currently depend on edit-tool events and miss shell-only edits (QuestSession._send). Stop prevents later checks/retries but cannot cancel the check process already inside runCheck. Add reliable completion gating and cancellable owned process cleanup.
5. Finish mic lifecycle safety in RoundTableMic: prevent double startup, check disposal after permission/start awaits, and wait for recorder release before deleting WAVs. Test delayed fakes before real hardware use.
6. Claude usage refresh reads only the session allowance, ignoring an exhausted weekly window. Choose the limiting applicable window and test it, as Codex already does.
7. Real Codex successful-stream capture, Quest Graph MCP/tool usage and resumed-session accounting still need an opt-in model run. Current parser shapes were compared with upstream source, not a fresh successful live quest. Also check live Windows Stop, terminal, board QA chaining, Piper/Whisper audio and phone import.
8. Preserve prior feature plans: Round Table meeting persistence/minutes-to-quests and voice latency improvements are unfinished; legal release/voice licence items remain in docs/legal/RELEASE-CHECKLIST.md. Review project scope with Bernard before building new features.

## Gotchas / notes (bugs found, decisions made, things to avoid)
- One Windows desktop user is the assumed load. UI/minigame code and unused native platform templates were sampled, not exhaustively reviewed line by line. No claim that deployed RLS matches the repo SQL.
- Start agent executables directly, never through a shell. Codex exec resume takes sandbox settings through -c; stdin must be closed. PATH excludes Microsoft Store WindowsApps for the Codex sandbox workaround.
- Role may_edit restrictions are not a complete filesystem boundary, notably QA on Codex. Existing configs and prompts are not equivalent to enforcement.
- Do not reset or discard the pre-existing Claude mic files. This handoff intentionally commits all current work, per Bernard's AGENTS instructions.
- Existing config/cloud.yaml contains a client-safe publishable key; never commit Resend/service-role keys or credentials. Secret filename screening is not a general content scanner.
- Dart's sandboxed formatter completed edits but then failed on its telemetry file. The wrapper also stalled once and was cancelled. Validation succeeded with approved SDK/cache access. A formatter invocation used --disable-analytics, which may have disabled Dart analytics for this local user.
- Usage/account test: PowerShell $env:QT_CODEX_USAGE='1'; flutter test test/real/real_codex_usage_test.dart. It reads allowance without starting a model. Existing paid/live tests stay opt-in.
- Settings/history/boards live under %LOCALAPPDATA%/QuestTable. The release installer was NOT run; the installed app is not updated by a debug build.
- Branch is master. Historical detail from the old long handoff remains in Git (previous HEAD 1e97a2a).
