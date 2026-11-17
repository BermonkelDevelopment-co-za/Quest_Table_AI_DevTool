# Brief for Clyde: Merlin Merge Portal → Supabase

Paste this as a quest in Quest Table with the project `C:\flutterapps\merlin_merge_portal` open.

---

Replace the sqflite storage in this app with Supabase so cards added on the phone reach
Quest Table's "Phone inbox" on Merlin's board.

**Already done (don't redo):** the Supabase project, its table and security rules
(Bernard ran `docs/supabase/merlin_portal.sql` from the Quest Table repo), and email sign-in with a
6-digit code sent through Resend.

**Connection:** `supabase_flutter` (`flutter pub add supabase_flutter`), and in `main()`:
`await Supabase.initialize(url: 'https://yszgktclnecfvcczzkjz.supabase.co', publishableKey: 'sb_publishable_i-EoRe0cavBZ2Ng5pfEi8Q_VQ2PL_cO');`
The publishable key is meant for apps. Never add a secret/service-role key or the Resend key.

**Sign-in screen (shown when there is no session):** email field → "Email me a code"
(`signInWithOtp(email:, shouldCreateUser: true)`) → 6-digit code field → "Sign in"
(`verifyOTP(email:, token:, type: OtpType.email)`). Keep the session (supabase_flutter does), add Sign out.

**Table `board_cards`** (row level security: you only ever see your own rows):
`id uuid`, `user_id uuid` (filled in by the database), `project text` (default `'inbox'`),
`title text`, `text text`, `column text` (`ideas`/`todo`/`inProgress`/`done`), `badge text`,
`photos text[]`, `created_at`, `updated_at` (set by the database).

**Behaviour:**
1. New cards from the phone: insert with `project: 'inbox'` and `column: 'ideas'` or `'todo'`.
   Don't send `user_id`, `id`, or the timestamps.
2. The list shows the inbox (`project = 'inbox'`), newest first. Add, edit (title, text) and delete as now.
3. Cards Quest Table has taken get `project` set to that project's folder name. Show them in a
   read-only "On a board" section grouped by project, so Bernard can see where each idea went.
4. Photos (optional, v1.1): pick from camera/gallery (`image_picker`), upload to the private bucket
   `card-photos` at `<user id>/<card id>/<file name>`, and store those paths in `photos`.
   Quest Table downloads them when it takes the card.
5. Swap the repository class only: keep the model and UI. Remove sqflite if nothing else uses it.

**Done when:** sign-in with a code works on the phone; a card added on the phone appears in Quest
Table → Merlin's board → Phone inbox; taking it there moves it to "On a board" on the phone;
`flutter analyze` and `flutter test` pass (fake the repository in tests, no network).
