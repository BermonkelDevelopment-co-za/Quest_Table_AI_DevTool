-- Merlin Merge Portal <-> Quest Table: shared task cards.
-- Paste into Supabase: SQL Editor -> New query -> Run. Safe to run again.
--
-- Cards have the same shape as Merlin's board in Quest Table
-- (lib/board/board.dart). Phone cards land in project 'inbox'; Quest Table
-- moves them onto a project's board.

create table if not exists public.board_cards (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  project     text not null default 'inbox',
  title       text not null check (char_length(title) between 1 and 500),
  text        text not null default '',
  "column"    text not null default 'ideas'
              check ("column" in ('ideas', 'todo', 'inProgress', 'done')),
  badge       text,
  -- Paths inside the card-photos bucket: '<user id>/<card id>/<file>'.
  photos      text[] not null default '{}',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists board_cards_user_project
  on public.board_cards (user_id, project);

-- updated_at follows every change, so the newest edit wins when syncing.
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists board_cards_touch on public.board_cards;
create trigger board_cards_touch
  before update on public.board_cards
  for each row execute function public.touch_updated_at();

-- Row Level Security: a signed-in user only ever sees and changes their own
-- cards. Without this, anyone with the publishable key could read them.
alter table public.board_cards enable row level security;

-- New Supabase projects don't grant table access to signed-in users by
-- default; RLS below still limits them to their own rows.
grant select, insert, update, delete on public.board_cards to authenticated;

drop policy if exists "own cards: read"   on public.board_cards;
drop policy if exists "own cards: add"    on public.board_cards;
drop policy if exists "own cards: change" on public.board_cards;
drop policy if exists "own cards: delete" on public.board_cards;

create policy "own cards: read" on public.board_cards
  for select to authenticated using (user_id = auth.uid());
create policy "own cards: add" on public.board_cards
  for insert to authenticated with check (user_id = auth.uid());
create policy "own cards: change" on public.board_cards
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own cards: delete" on public.board_cards
  for delete to authenticated using (user_id = auth.uid());

-- Photos: a private bucket; each user only touches their own folder
-- ('<user id>/...').
insert into storage.buckets (id, name, public)
values ('card-photos', 'card-photos', false)
on conflict (id) do nothing;

drop policy if exists "own photos: read"   on storage.objects;
drop policy if exists "own photos: add"    on storage.objects;
drop policy if exists "own photos: delete" on storage.objects;

create policy "own photos: read" on storage.objects
  for select to authenticated
  using (bucket_id = 'card-photos'
         and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own photos: add" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'card-photos'
              and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own photos: delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'card-photos'
         and (storage.foldername(name))[1] = auth.uid()::text);
