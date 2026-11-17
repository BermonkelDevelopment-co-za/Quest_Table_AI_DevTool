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

---

## Stakeholders (after the above works)

Other people can use this same app as **stakeholders** on Bernard's board. The database already
enforces their limits (`docs/supabase/stakeholders.sql` in the Quest Table repo): they can READ the
ideas on Bernard's board and ADD ideas; they can edit or delete only their own ideas while still Ideas.

Bernard adds one in the Supabase SQL Editor after they've signed in once:
`select public.add_stakeholder('<bernard email>', '<their email>');`

In the app:
1. After sign-in, read `board_members` where `member_id` = the signed-in user. A row means they're a
   stakeholder on `owner_id`'s board. No row: they're an owner, the app works as above.
2. Stakeholder view: list `board_cards` where `user_id = owner_id` and `column = 'ideas'`
   (the database returns nothing else). Show "from <created_by_email>" on each card.
3. New idea: insert `{user_id: owner_id, title, text, column: 'ideas', project: 'inbox'}`.
   Don't send `created_by` or `created_by_email`: the database fills them in.
4. Edit/delete buttons only on cards where `created_by` = the signed-in user.
5. No To do / In progress / Done, no "On a board" section, no moving cards for stakeholders.
