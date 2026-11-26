# Quest Table

A Windows desktop control room for AI coding agents, by
[Bermonkel Development](https://bermonkeldevelopment.co.za).

Quest Table runs the **Claude Code** and **OpenAI Codex** command-line tools on your project
folders as roles (Developer, QA Engineer, Security Reviewer, Legal Advisor, ...), one at a time.
It hands work between them through `HANDOFF.md` and git commits, shows their output in a chat
view, checks "done" with real commands, and shows usage for both tools. It also has a task
board (Merlin Merge), a terminal panel, and a searchable index of your project (Quest Graph).

## Bring your own accounts

Quest Table does **not** include, sell or resell access to Claude or Codex.

- It starts the `claude` and `codex` programs **you** installed, signed in with **your own**
  accounts. It never sees your passwords or tokens. You sign in through each tool itself.
- Your use of those tools is covered by your own agreement with Anthropic or OpenAI. You are
  responsible for following their terms, usage policies and rate limits.
- Quest Table is **not affiliated with or endorsed by Anthropic or OpenAI**. Claude, Claude Code,
  OpenAI and Codex are names or trademarks of their owners and are used here only to say which
  tools Quest Table works with.

## Requirements

- Windows 10/11
- [Claude Code](https://code.claude.com) and/or [Codex CLI](https://developers.openai.com/codex),
  installed and signed in (`claude auth status`)
- Git

## Run from source

```powershell
flutter pub get
flutter run -d windows
```

Click the project name at the top left to choose a folder.

To build and install a copy with a desktop shortcut:

```powershell
powershell -ExecutionPolicy Bypass -File tool\install.ps1
```

## Test

```powershell
flutter analyze
flutter test
```

## Merlin Merge Portal (optional)

The phone inbox syncs ideas from the Merlin Merge Portal phone app through Supabase. It's off
until you sign in from Merlin's board. See `docs/supabase/` for the schema, and
`docs/legal/PRIVACY-DRAFT.md` / `docs/legal/TERMS-DRAFT.md` for the hosted service's drafts.

## Legal

- Licence: [MIT](LICENSE). © 2026 Bernard Judels (Bermonkel Development).
- Open-source package licences: in the app, Spellbook → **About Quest Table & licences** →
  View licenses.
- The **Legal Advisor** role is an AI agent, not a lawyer. Its reports are **not legal advice**.
- The software is provided "as is", without warranty (see [LICENSE](LICENSE)). AI agents can
  change or delete files in the folders you open; use git and review their changes.
