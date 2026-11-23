-- Stakeholders: other people who use the Merlin Merge Portal on your board.
-- They can READ the ideas on your board and ADD ideas (into your inbox).
-- They can edit or delete only their own ideas, and only while still Ideas.
-- They can't see or touch To do / In progress / Done, or your own cards.
-- Run after merlin_portal.sql: SQL Editor -> New query -> Run (safe to re-run).

-- Who added a card (you, or a stakeholder) and their email for display.
alter table public.board_cards
  add column if not exists created_by uuid default auth.uid()
    references auth.users (id) on delete set null,
  add column if not exists created_by_email text default (auth.jwt() ->> 'email');

-- Who is a stakeholder on whose board.
create table if not exists public.board_members (
  owner_id   uuid not null references auth.users (id) on delete cascade,
  member_id  uuid not null references auth.users (id) on delete cascade,
  role       text not null default 'stakeholder' check (role in ('stakeholder')),
  created_at timestamptz not null default now(),
  primary key (owner_id, member_id)
);

alter table public.board_members enable row level security;
grant select, insert, update, delete on public.board_members to authenticated;

drop policy if exists "members: owner manages" on public.board_members;
drop policy if exists "members: member reads"  on public.board_members;

-- You manage your own members; a stakeholder can see which boards they're on.
create policy "members: owner manages" on public.board_members
  for all to authenticated
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "members: member reads" on public.board_members
  for select to authenticated using (member_id = auth.uid());

-- True when the signed-in user is a stakeholder on [owner]'s board.
create or replace function public.is_stakeholder_of(owner uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.board_members
    where owner_id = owner and member_id = auth.uid() and role = 'stakeholder'
  );
$$;

grant execute on function public.is_stakeholder_of(uuid) to authenticated;

drop policy if exists "stakeholder: read ideas"    on public.board_cards;
drop policy if exists "stakeholder: add ideas"     on public.board_cards;
drop policy if exists "stakeholder: change own"    on public.board_cards;
drop policy if exists "stakeholder: delete own"    on public.board_cards;

create policy "stakeholder: read ideas" on public.board_cards
  for select to authenticated
  using ("column" = 'ideas' and public.is_stakeholder_of(user_id));

-- New ideas go into the owner's inbox, marked as theirs.
create policy "stakeholder: add ideas" on public.board_cards
  for insert to authenticated
  with check ("column" = 'ideas' and project = 'inbox'
              and created_by = auth.uid()
              and public.is_stakeholder_of(user_id));

create policy "stakeholder: change own" on public.board_cards
  for update to authenticated
  -- project = 'inbox' on both sides: once the owner takes an idea onto a board
  -- it's theirs, and a stakeholder can't edit it or pull it back to the inbox.
  using (created_by = auth.uid() and "column" = 'ideas'
         and project = 'inbox' and public.is_stakeholder_of(user_id))
  with check (created_by = auth.uid() and "column" = 'ideas'
              and project = 'inbox' and public.is_stakeholder_of(user_id));

create policy "stakeholder: delete own" on public.board_cards
  for delete to authenticated
  using (created_by = auth.uid() and "column" = 'ideas'
         and public.is_stakeholder_of(user_id));

-- Add or remove stakeholders from the SQL Editor (the dashboard only: apps
-- can't run these). They must have signed in to the portal once.
--   select public.add_stakeholder('you@email.com', 'their@email.com');
--   select public.remove_stakeholder('you@email.com', 'their@email.com');
drop function if exists public.add_stakeholder(text);
drop function if exists public.remove_stakeholder(text);

create or replace function public.add_stakeholder(owner_email text, member_email text)
returns text language plpgsql security definer set search_path = public as $$
declare
  owner uuid;
  member uuid;
begin
  select id into owner from auth.users where lower(email) = lower(owner_email);
  select id into member from auth.users where lower(email) = lower(member_email);
  if owner is null then
    return 'No account for ' || owner_email || ': sign in to Quest Table or the portal first.';
  end if;
  if member is null then
    return 'No account for ' || member_email || ' yet: they must sign in to the portal once.';
  end if;
  insert into public.board_members (owner_id, member_id)
  values (owner, member) on conflict do nothing;
  return member_email || ' is now a stakeholder on ' || owner_email || '''s board.';
end;
$$;

create or replace function public.remove_stakeholder(owner_email text, member_email text)
returns text language plpgsql security definer set search_path = public as $$
begin
  delete from public.board_members
  where owner_id = (select id from auth.users where lower(email) = lower(owner_email))
    and member_id = (select id from auth.users where lower(email) = lower(member_email));
  return member_email || ' removed from ' || owner_email || '''s board.';
end;
$$;

-- Only the dashboard (postgres) may call these: no app user can add members.
revoke all on function public.add_stakeholder(text, text) from public, anon, authenticated;
revoke all on function public.remove_stakeholder(text, text) from public, anon, authenticated;
