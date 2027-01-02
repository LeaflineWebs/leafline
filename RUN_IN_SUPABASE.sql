-- LEAFLINE: ALL DATABASE UPDATES (2 to 21) IN ONE FILE
-- Open this file in Notepad, press Ctrl+A then Ctrl+C, paste into Supabase > SQL Editor > New query, press Run.
-- Safe to run more than once. Nothing is deleted.

-- =================== 20261106000002_tasks.sql ===================
-- OPTIONAL second migration: lets calendar events be ticked off ("tasks completed" on the Team page).
-- The app works without it; ticks stay on that computer until this has been run, then upload by themselves.
alter table public.events add column if not exists done boolean not null default false;
alter table public.events add column if not exists done_at timestamptz;
alter table public.events add column if not exists done_by uuid references public.profiles(id);
create index if not exists events_done_idx on public.events (done_at) where done;

create or replace function public.stamp_done() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.done and (tg_op = 'INSERT' or not old.done) then
    new.done_by := coalesce(auth.uid(), new.done_by);      -- always the person who actually ticked it
    new.done_at := coalesce(new.done_at, now());
  elsif not new.done then
    new.done_by := null; new.done_at := null;
  end if;
  return new;
end $$;
drop trigger if exists stamp_done on public.events;
create trigger stamp_done before insert or update on public.events for each row execute function public.stamp_done();

-- =================== 20261106000003_avatars.sql ===================
-- OPTIONAL third migration: profile pictures that the whole team can see (Team page).
-- Pictures are stored as small (about 192x192) images inside the profile row; no extra storage service is needed.
alter table public.profiles add column if not exists avatar text
  check (avatar is null or (length(avatar) < 60000 and avatar ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$'));

-- =================== 20261107000004_profile_extras.sql ===================
-- OPTIONAL fourth migration: richer profiles that the whole team can see
-- (job title, bio, mood, accent colour, thought of the day, banner picture).
-- Safe to run more than once. Until it is run, the app keeps these on each computer and everything else keeps working.
alter table public.profiles add column if not exists title text check (title is null or length(title) <= 40);
alter table public.profiles add column if not exists bio text check (bio is null or length(bio) <= 280);
alter table public.profiles add column if not exists mood text check (mood is null or length(mood) <= 8);
alter table public.profiles add column if not exists accent text check (accent is null or accent ~ '^#[0-9A-Fa-f]{6}$');
alter table public.profiles add column if not exists thought text check (thought is null or length(thought) <= 140);
alter table public.profiles add column if not exists thought_at timestamptz;
alter table public.profiles add column if not exists banner text
  check (banner is null or (length(banner) < 150000 and banner ~ '^data:image/(jpeg|png|webp);base64,'));
-- (No new policies are needed: the existing "update own profile" policy and the guard trigger already cover these columns.)

-- =================== 20261107000005_board_posts_media.sql ===================
-- OPTIONAL fifth migration (Leafline 11): announcements & ideas board, animated profile pictures/banners
-- (GIF, WebP, PNG, JPEG, AVIF) kept in free Supabase Storage, and a guard so leaderboard money can't be faked.
-- Safe to run more than once. Until it is run, the app keeps working: the Announcements page explains what to do,
-- and pictures fall back to the small still images from migration 3/4.

-- ---------------------------------------------------------------- announcements & ideas
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'announcement' check (kind in ('announcement','idea','update')),
  title text not null check (length(btrim(title)) between 1 and 120),
  body text not null default '' check (length(body) <= 4000),
  pinned boolean not null default false,
  author_id uuid not null references public.profiles(id) default auth.uid(),
  edited_by uuid references public.profiles(id),
  edited_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists posts_created_idx on public.posts (created_at desc);

create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  author_id uuid not null references public.profiles(id) default auth.uid(),
  body text not null check (length(btrim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists post_comments_post_idx on public.post_comments (post_id, created_at);

create table if not exists public.post_reactions (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) default auth.uid(),
  emoji text not null check (emoji in ('👍','🔥','💡','🎉','❤️')),
  created_at timestamptz not null default now(),
  primary key (post_id, user_id, emoji)
);

-- Everyone on the team may edit any post (business rule chosen by the owner), but the author and the
-- creation time can never be rewritten, and every edit records who made it.
create or replace function public.guard_post() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.id := old.id; new.author_id := old.author_id; new.created_at := old.created_at;
  if new.title is distinct from old.title or new.body is distinct from old.body or new.kind is distinct from old.kind then
    new.edited_by := auth.uid(); new.edited_at := now();
  else
    new.edited_by := old.edited_by; new.edited_at := old.edited_at;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists guard_post on public.posts;
create trigger guard_post before update on public.posts for each row execute function public.guard_post();

alter table public.posts enable row level security;
alter table public.post_comments enable row level security;
alter table public.post_reactions enable row level security;
drop policy if exists posts_read on public.posts;
drop policy if exists posts_insert on public.posts;
drop policy if exists posts_update on public.posts;
drop policy if exists posts_delete on public.posts;
create policy posts_read on public.posts for select to authenticated using (public.is_active());
create policy posts_insert on public.posts for insert to authenticated with check (public.is_active() and author_id = auth.uid());
create policy posts_update on public.posts for update to authenticated using (public.is_active()) with check (public.is_active());
create policy posts_delete on public.posts for delete to authenticated using (public.is_active());
drop policy if exists pc_read on public.post_comments;
drop policy if exists pc_insert on public.post_comments;
drop policy if exists pc_update on public.post_comments;
drop policy if exists pc_delete on public.post_comments;
create policy pc_read on public.post_comments for select to authenticated using (public.is_active());
create policy pc_insert on public.post_comments for insert to authenticated with check (public.is_active() and author_id = auth.uid());
create policy pc_update on public.post_comments for update to authenticated using (public.is_active()) with check (public.is_active());
create policy pc_delete on public.post_comments for delete to authenticated using (public.is_active());
drop policy if exists pr_read on public.post_reactions;
drop policy if exists pr_insert on public.post_reactions;
drop policy if exists pr_delete on public.post_reactions;
create policy pr_read on public.post_reactions for select to authenticated using (public.is_active());
create policy pr_insert on public.post_reactions for insert to authenticated with check (public.is_active() and user_id = auth.uid());
create policy pr_delete on public.post_reactions for delete to authenticated using (public.is_active() and user_id = auth.uid());

-- ---------------------------------------------------------------- leaderboard integrity
-- Money on the leaderboard = payments collected on deals each person owns. Only an admin may give a deal
-- to someone else or move it between people; everyone else can only own their own deals.
create or replace function public.guard_deal_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  if tg_op = 'INSERT' then
    if new.owner_id is not null and new.owner_id <> auth.uid() then raise exception 'You can only add deals for yourself'; end if;
    new.owner_id := coalesce(new.owner_id, auth.uid());
  elsif new.owner_id is distinct from old.owner_id then
    raise exception 'Only an administrator can change who owns a deal';
  end if;
  return new;
end $$;
drop trigger if exists guard_deal_owner on public.deals;
create trigger guard_deal_owner before insert or update on public.deals for each row execute function public.guard_deal_owner();

-- ---------------------------------------------------------------- animated pictures & banners
alter table public.profiles add column if not exists avatar_url text
  check (avatar_url is null or avatar_url ~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?/storage/v1/object/public/media/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$');
alter table public.profiles add column if not exists banner_url text
  check (banner_url is null or banner_url ~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?/storage/v1/object/public/media/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$');
alter table public.profiles add column if not exists banner_pos smallint check (banner_pos is null or banner_pos between 0 and 100);

-- A public bucket: pictures load fast from the CDN and are cached. File names are random, max 8 MB each,
-- images only (no SVG, so no scripts). Supabase's free plan includes 1 GB of storage.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('media', 'media', true, 8388608, array['image/gif','image/webp','image/png','image/jpeg','image/avif'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists media_insert on storage.objects;
drop policy if exists media_update on storage.objects;
drop policy if exists media_delete on storage.objects;
drop policy if exists media_select on storage.objects;
-- each person can only write inside their own folder:  media/<their user id>/...
create policy media_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text and public.is_active());
create policy media_update on storage.objects for update to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);
create policy media_delete on storage.objects for delete to authenticated
  using (bucket_id = 'media' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy media_select on storage.objects for select to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);

-- =================== 20261107000006_credit.sql ===================
-- Sixth migration (Leafline 11.1). Run AFTER migration 5. Safe to run more than once.
--  A. Old calls count again: calls from before the call log existed (the imported history and any result
--     marked before logging started) are added to the team numbers and the leaderboard.
--  B. Credit can be moved to the right person (for example when someone booked a meeting for a teammate).
--
-- Who may move credit:
--   * the person who has it now (to give it to someone),
--   * the person it is for (to claim it),
--   * an admin.
-- Every move is written to the team Activity feed, so everyone can see it.
-- Calls stay with whoever dialled. Only the result (meeting booked / sale) moves.

alter table public.call_log add column if not exists credited_to uuid references public.profiles(id);

-- Team numbers: calls, connections and prospects count for the caller. Meetings and sales count for whoever has the credit.
create or replace function public.daily_stats(p_from date, p_to date)
returns table(day date, employee_id uuid, calls bigint, connections bigint, prospects bigint, meetings bigint, sales bigint)
language sql stable security invoker set search_path = '' as $$
  with c as (
    select (x.started_at at time zone 'America/Toronto')::date as d, x.employee_id as e, coalesce(x.credited_to, x.employee_id) as cr, x.outcome, x.lead_id
    from public.call_log x
    where (x.started_at at time zone 'America/Toronto')::date between p_from and p_to   -- old (imported) calls count too
  ), u as (
    select d, e as who, count(*) as calls,
           count(*) filter (where outcome in ('interested','not_interested','follow_up','meeting_booked','sale_completed')) as connections,
           count(distinct lead_id) as prospects, 0::bigint as meetings, 0::bigint as sales
    from c group by 1, 2
    union all
    select d, cr, 0, 0, 0, count(*) filter (where outcome = 'meeting_booked'), count(*) filter (where outcome = 'sale_completed')
    from c where outcome in ('meeting_booked','sale_completed') group by 1, 2
  )
  select d, who, sum(calls)::bigint, sum(connections)::bigint, sum(prospects)::bigint, sum(meetings)::bigint, sum(sales)::bigint
  from u group by 1, 2
$$;

-- The deal guard from migration 5, plus a door for reassign_credit() below.
create or replace function public.guard_deal_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.is_admin() or current_setting('leafline.credit', true) = '1' then return new; end if;
  if tg_op = 'INSERT' then
    if new.owner_id is not null and new.owner_id <> auth.uid() then raise exception 'You can only add deals for yourself'; end if;
    new.owner_id := coalesce(new.owner_id, auth.uid());
  elsif new.owner_id is distinct from old.owner_id then
    raise exception 'Use "Credited to" to move a deal to someone else';
  end if;
  return new;
end $$;

create or replace function public.reassign_credit(p_kind text, p_id text, p_to uuid)
returns json language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cur uuid; what text; who_me text; who_to text;
begin
  if me is null or not public.is_active() then raise exception 'Sign in first'; end if;
  select display_name into who_to from public.profiles where id = p_to and active;
  if who_to is null then raise exception 'Pick an active teammate'; end if;
  if p_kind = 'lead' then
    select called_by, name into cur, what from public.leads where id = p_id;
    if not found then raise exception 'That business was not found'; end if;
  elsif p_kind = 'deal' then
    select owner_id, client into cur, what from public.deals where id = p_id::uuid;
    if not found then raise exception 'That deal was not found'; end if;
  else
    raise exception 'Unknown item';
  end if;
  if cur is not distinct from p_to then return json_build_object('ok', true, 'unchanged', true); end if;
  if not (public.is_admin() or cur is null or cur = me or p_to = me) then
    raise exception 'Only the person who has it, the person it is for, or an admin can move it';
  end if;
  if p_kind = 'lead' then
    update public.leads set called_by = p_to where id = p_id;
    update public.call_log set credited_to = p_to where lead_id = p_id and outcome in ('meeting_booked','sale_completed');
  else
    perform set_config('leafline.credit', '1', true);
    update public.deals set owner_id = p_to where id = p_id::uuid;
    perform set_config('leafline.credit', '0', true);
  end if;
  select display_name into who_me from public.profiles where id = me;
  insert into public.activity(employee_id, kind, summary, ref_table, ref_id)
  values (me, 'credit', case when p_to = me then who_me || ' took credit for ' || what
                             else who_me || ' gave ' || what || ' to ' || who_to end,
          case when p_kind = 'lead' then 'leads' else 'deals' end, p_id);
  return json_build_object('ok', true);
end $$;
revoke all on function public.reassign_credit(text, text, uuid) from public;
grant execute on function public.reassign_credit(text, text, uuid) to authenticated;

-- ---------------------------------------------------------------- A. bring the old calls back into the numbers
-- 1. Imported calls with no person attached get the person the business is credited to.
update public.call_log c set employee_id = l.called_by
from public.leads l
where c.lead_id = l.id and c.employee_id is null and l.called_by is not null;

-- 2. Every called business that has NO call record at all gets one, dated when it was called and credited to
--    whoever called it. Uses a fixed id per business, so running this file again never adds doubles.
--    (The activity-feed trigger is paused so the feed isn't flooded with hundreds of old calls.)
alter table public.call_log disable trigger feed_call_log;
insert into public.call_log (client_op_id, lead_id, employee_id, phone, started_at, outcome, notes, source)
select md5('backfill-call:' || l.id)::uuid, l.id, l.called_by, coalesce(l.phone, ''), l.called_at,
       case l.status when 'green' then 'meeting_booked' when 'yellow' then 'interested' when 'orange' then 'no_answer' else 'not_interested' end,
       coalesce(l.notes, ''), 'backfill'
from public.leads l
where l.status in ('green','yellow','orange','red') and l.called_by is not null and l.called_at is not null
  and not exists (select 1 from public.call_log c where c.lead_id = l.id)
on conflict (client_op_id) do nothing;
alter table public.call_log enable trigger feed_call_log;

-- =================== 20261108000007_confirm_payments.sql ===================
-- Seventh migration (Leafline 11.3): "Confirm payment". Safe to run more than once.
-- A deal payment now counts toward the money made only after someone ticks it as really received.
-- The ticks are stored on the deal as a comma-separated list of "YYYY-MM-DD:upfront" / "YYYY-MM-DD:monthly" keys.
-- Until this is run, ticks stay on the computer that made them and upload by themselves afterwards.
alter table public.deals add column if not exists confirmed text not null default '';
do $$ begin
  alter table public.deals add constraint deals_confirmed_shape
    check (length(confirmed) < 20000 and confirmed ~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}:(upfront|monthly)(,|$))*$');
exception when duplicate_object then null; end $$;

-- =================== 20261108000008_messaging.sql ===================
-- Eighth migration (Leafline 11.4): team Messages (direct chats, group chats, mentions, reactions, replies,
-- pins, files, read receipts, typing, notifications, search). Safe to run more than once. Nothing is deleted.
--
-- Security model
--   * Every table below has row level security. People can only READ rows of conversations they belong to.
--   * Nobody writes to these tables directly. Every change goes through a msg_* function that checks who is
--     calling (auth.uid()), that they are an active teammate, and that they belong to the conversation.
--     The sender of a message is always the caller: it can never be chosen by the client.
--   * Files live in the PRIVATE bucket "message-files" under <conversation id>/<uploader id>/<file>. Only members
--     of that conversation can upload into it or read from it; links handed out are short-lived signed URLs.
--   * Reads go through SECURITY INVOKER functions, so the same row level security applies to them too.

-- ---------------------------------------------------------------- tables
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('direct', 'group')),
  name text not null default '' check (length(name) <= 80),
  description text not null default '' check (length(description) <= 500),
  avatar_url text check (avatar_url is null or (length(avatar_url) < 1000 and avatar_url ~ '^https://[^\s"''<>]+$')),
  direct_key text unique,                                   -- "<smaller id>:<larger id>": one direct chat per pair
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  check ((type = 'direct') = (direct_key is not null))
);
create index if not exists conversations_last_idx on public.conversations (last_message_at desc);

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at timestamptz not null default now(),
  last_read_at timestamptz not null default now(),
  is_muted boolean not null default false,
  is_pinned boolean not null default false,
  is_archived boolean not null default false,
  typing_at timestamptz,
  primary key (conversation_id, user_id)
);
create index if not exists conversation_members_user_idx on public.conversation_members (user_id);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid references public.profiles(id) on delete set null,
  client_op_id uuid unique,                                 -- a retried send can never create a second copy
  content text not null default '' check (length(content) <= 8000),
  message_type text not null default 'text' check (message_type in ('text', 'system')),
  meta jsonb not null default '{}'::jsonb,                  -- system messages: {"action": "added", "users": [...]}
  reply_to_message_id uuid references public.messages(id) on delete set null,
  mentions_everyone boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  deleted_by uuid references public.profiles(id) on delete set null
);
create index if not exists messages_conv_time_idx on public.messages (conversation_id, created_at desc, id desc);
create index if not exists messages_sender_idx on public.messages (sender_id, created_at desc);

create table if not exists public.message_mentions (
  message_id uuid not null references public.messages(id) on delete cascade,
  mentioned_user_id uuid not null references public.profiles(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, mentioned_user_id)
);
create index if not exists message_mentions_user_idx on public.message_mentions (mentioned_user_id, created_at desc);

create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (length(emoji) between 1 and 16 and emoji !~ '\s'),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);
create index if not exists message_reactions_conv_idx on public.message_reactions (conversation_id);

create table if not exists public.message_attachments (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 200),
  file_path text not null unique check (length(file_path) < 400),
  file_type text not null default '' check (length(file_type) <= 120),
  file_size bigint not null check (file_size between 0 and 26214400),
  uploaded_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists message_attachments_conv_idx on public.message_attachments (conversation_id, created_at desc);
create index if not exists message_attachments_msg_idx on public.message_attachments (message_id);

create table if not exists public.message_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  message_id uuid references public.messages(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  notification_type text not null check (notification_type in ('direct', 'mention', 'everyone', 'reply', 'member')),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists message_notifications_user_idx on public.message_notifications (user_id, is_read, created_at desc);

create table if not exists public.pinned_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  message_id uuid not null unique references public.messages(id) on delete cascade,
  pinned_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists pinned_messages_conv_idx on public.pinned_messages (conversation_id, created_at desc);

-- ---------------------------------------------------------------- helpers
create or replace function public.msg_uuid(t text) returns uuid
language plpgsql immutable set search_path = '' as $$
begin return t::uuid; exception when others then return null; end $$;

create or replace function public.msg_is_member(c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_active() and exists (
    select 1 from public.conversation_members m where m.conversation_id = c and m.user_id = auth.uid())
$$;

create or replace function public.msg_role(c uuid) returns text
language sql stable security definer set search_path = '' as $$
  select m.role from public.conversation_members m where m.conversation_id = c and m.user_id = auth.uid()
$$;

-- a file can be read while the message holding it still exists (checked with full visibility, so deleted messages count)
create or replace function public.msg_file_open(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.msg_is_member(public.msg_uuid((storage.foldername(p_name))[1]))
     and not exists (select 1 from public.message_attachments a join public.messages m on m.id = a.message_id
                     where a.file_path = p_name and m.deleted_at is not null)
$$;

-- names for system messages and notifications
create or replace function public.msg_name(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select p.display_name from public.profiles p where p.id = u), 'Someone')
$$;

create or replace function public.msg_require_member(c uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not public.msg_is_member(c) then raise exception 'You are not in this conversation' using errcode = '42501'; end if;
end $$;

create or replace function public.msg_system(c uuid, action text, users uuid[], extra jsonb default '{}'::jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare mid uuid;
begin
  insert into public.messages (conversation_id, sender_id, message_type, meta)
  values (c, auth.uid(), 'system', jsonb_build_object('action', action, 'users', to_jsonb(coalesce(users, '{}'::uuid[]))) || extra)
  returning id into mid;
  update public.conversations set last_message_at = now(), updated_at = now() where id = c;
  return mid;
end $$;

-- ---------------------------------------------------------------- row level security (read only; writes go through msg_* functions)
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_mentions enable row level security;
alter table public.message_reactions enable row level security;
alter table public.message_attachments enable row level security;
alter table public.message_notifications enable row level security;
alter table public.pinned_messages enable row level security;

drop policy if exists conversations_read on public.conversations;
create policy conversations_read on public.conversations for select to authenticated using (public.msg_is_member(id));
drop policy if exists conversation_members_read on public.conversation_members;
create policy conversation_members_read on public.conversation_members for select to authenticated using (public.msg_is_member(conversation_id));
drop policy if exists messages_read on public.messages;
create policy messages_read on public.messages for select to authenticated using (public.msg_is_member(conversation_id));
drop policy if exists message_mentions_read on public.message_mentions;
create policy message_mentions_read on public.message_mentions for select to authenticated using (public.msg_is_member(conversation_id));
drop policy if exists message_reactions_read on public.message_reactions;
create policy message_reactions_read on public.message_reactions for select to authenticated using (public.msg_is_member(conversation_id));
drop policy if exists message_attachments_read on public.message_attachments;
create policy message_attachments_read on public.message_attachments for select to authenticated
  using (public.msg_is_member(conversation_id) and exists (select 1 from public.messages m where m.id = message_id and m.deleted_at is null));
drop policy if exists pinned_messages_read on public.pinned_messages;
create policy pinned_messages_read on public.pinned_messages for select to authenticated using (public.msg_is_member(conversation_id));
drop policy if exists message_notifications_read on public.message_notifications;
create policy message_notifications_read on public.message_notifications for select to authenticated using (user_id = auth.uid());
drop policy if exists message_notifications_mark on public.message_notifications;
create policy message_notifications_mark on public.message_notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- no direct writes at all, belt and braces on top of "no policy = no access"
revoke insert, update, delete on public.conversations, public.conversation_members, public.messages, public.message_mentions,
  public.message_reactions, public.message_attachments, public.pinned_messages from anon, authenticated;
revoke insert, update, delete on public.message_notifications from anon, authenticated;
grant update (is_read) on public.message_notifications to authenticated;
revoke all on public.conversations, public.conversation_members, public.messages, public.message_mentions,
  public.message_reactions, public.message_attachments, public.pinned_messages, public.message_notifications from anon;
grant select on public.conversations, public.conversation_members, public.messages, public.message_mentions,
  public.message_reactions, public.message_attachments, public.pinned_messages, public.message_notifications to authenticated;

-- ---------------------------------------------------------------- conversations
create or replace function public.msg_start_direct(p_other uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); k text; cid uuid;
begin
  if me is null or not public.is_active() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_other is null or p_other = me then raise exception 'Pick a teammate'; end if;
  if not exists (select 1 from public.profiles p where p.id = p_other and p.active) then raise exception 'That teammate is not active'; end if;
  k := least(me::text, p_other::text) || ':' || greatest(me::text, p_other::text);
  select id into cid from public.conversations where direct_key = k;
  if cid is null then
    insert into public.conversations (type, direct_key, created_by) values ('direct', k, me)
    on conflict (direct_key) do nothing returning id into cid;
    if cid is null then select id into cid from public.conversations where direct_key = k; end if;
  end if;
  insert into public.conversation_members (conversation_id, user_id, role) values (cid, me, 'member'), (cid, p_other, 'member')
  on conflict do nothing;
  update public.conversation_members set is_archived = false where conversation_id = cid and user_id = me;
  return cid;
end $$;

create or replace function public.msg_create_group(p_name text, p_description text, p_members uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cid uuid; nm text := btrim(coalesce(p_name, '')); added uuid[];
begin
  if me is null or not public.is_active() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if nm = '' then raise exception 'Give the group a name'; end if;
  if length(nm) > 80 then raise exception 'Group names can be up to 80 characters'; end if;
  insert into public.conversations (type, name, description, created_by)
  values ('group', nm, left(btrim(coalesce(p_description, '')), 500), me) returning id into cid;
  insert into public.conversation_members (conversation_id, user_id, role) values (cid, me, 'owner');
  select coalesce(array_agg(p.id), '{}') into added from public.profiles p
    where p.id = any (coalesce(p_members, '{}')) and p.active and p.id <> me;
  insert into public.conversation_members (conversation_id, user_id) select cid, u from unnest(added) u on conflict do nothing;
  perform public.msg_system(cid, 'created', added, jsonb_build_object('name', nm));
  insert into public.message_notifications (user_id, conversation_id, actor_id, notification_type)
    select u, cid, me, 'member' from unnest(added) u;
  return cid;
end $$;

create or replace function public.msg_update_group(p_conv uuid, p_name text default null, p_description text default null, p_avatar_url text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.conversations; nm text;
begin
  perform public.msg_require_member(p_conv);
  select * into c from public.conversations where id = p_conv;
  if c.type <> 'group' then raise exception 'Only group chats have a name and picture'; end if;
  if p_name is not null then
    nm := btrim(p_name);
    if nm = '' then raise exception 'Give the group a name'; end if;
    if length(nm) > 80 then raise exception 'Group names can be up to 80 characters'; end if;
    if nm <> c.name then
      update public.conversations set name = nm, updated_at = now() where id = p_conv;
      perform public.msg_system(p_conv, 'renamed', '{}', jsonb_build_object('name', nm, 'old', c.name));
    end if;
  end if;
  if p_description is not null then
    update public.conversations set description = left(btrim(p_description), 500), updated_at = now() where id = p_conv;
  end if;
  if p_avatar_url is not null then
    if p_avatar_url <> '' and (length(p_avatar_url) >= 1000 or p_avatar_url !~ '^https://[^\s"''<>]+$') then raise exception 'That picture link is not allowed'; end if;
    update public.conversations set avatar_url = nullif(p_avatar_url, ''), updated_at = now() where id = p_conv;
    perform public.msg_system(p_conv, 'picture', '{}');
  end if;
end $$;

create or replace function public.msg_add_members(p_conv uuid, p_users uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare added uuid[];
begin
  perform public.msg_require_member(p_conv);
  if (select type from public.conversations where id = p_conv) <> 'group' then raise exception 'Start a group chat to add more people'; end if;
  with ins as (
    insert into public.conversation_members (conversation_id, user_id)
    select p_conv, p.id from public.profiles p where p.id = any (coalesce(p_users, '{}')) and p.active
    on conflict do nothing returning user_id)
  select coalesce(array_agg(user_id), '{}') into added from ins;
  if cardinality(added) > 0 then
    perform public.msg_system(p_conv, 'added', added);
    insert into public.message_notifications (user_id, conversation_id, actor_id, notification_type)
      select u, p_conv, auth.uid(), 'member' from unnest(added) u;
  end if;
  return cardinality(added);
end $$;

-- p_user = yourself means "leave". Removing someone else needs group owner/admin or a Leafline admin.
create or replace function public.msg_remove_member(p_conv uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); r text; nxt uuid;
begin
  perform public.msg_require_member(p_conv);
  if (select type from public.conversations where id = p_conv) <> 'group' then raise exception 'You can archive a direct chat, but not leave it'; end if;
  if not exists (select 1 from public.conversation_members where conversation_id = p_conv and user_id = p_user) then return; end if;
  if p_user <> me then
    r := public.msg_role(p_conv);
    if not (r in ('owner', 'admin') or public.is_admin()) then raise exception 'Only the group owner or an admin can remove people' using errcode = '42501'; end if;
    if (select role from public.conversation_members where conversation_id = p_conv and user_id = p_user) = 'owner' and not public.is_admin() then
      raise exception 'The group owner can only be removed by a Leafline admin' using errcode = '42501'; end if;
  end if;
  perform public.msg_system(p_conv, case when p_user = me then 'left' else 'removed' end, array[p_user]);
  delete from public.conversation_members where conversation_id = p_conv and user_id = p_user;
  delete from public.message_notifications where conversation_id = p_conv and user_id = p_user;
  -- the group keeps an owner: the longest-standing member takes over
  if not exists (select 1 from public.conversation_members where conversation_id = p_conv and role = 'owner') then
    select user_id into nxt from public.conversation_members where conversation_id = p_conv order by joined_at, user_id limit 1;
    if nxt is not null then update public.conversation_members set role = 'owner' where conversation_id = p_conv and user_id = nxt; end if;
  end if;
end $$;

create or replace function public.msg_set_prefs(p_conv uuid, p_muted boolean default null, p_pinned boolean default null, p_archived boolean default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.msg_require_member(p_conv);
  update public.conversation_members set is_muted = coalesce(p_muted, is_muted), is_pinned = coalesce(p_pinned, is_pinned),
    is_archived = coalesce(p_archived, is_archived) where conversation_id = p_conv and user_id = auth.uid();
end $$;

create or replace function public.msg_typing(p_conv uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.msg_require_member(p_conv);
  update public.conversation_members set typing_at = now() where conversation_id = p_conv and user_id = auth.uid()
    and (typing_at is null or typing_at < now() - interval '2 seconds');
end $$;

create or replace function public.msg_mark_read(p_conv uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.msg_require_member(p_conv);
  update public.conversation_members set last_read_at = greatest(last_read_at, now()), typing_at = null
    where conversation_id = p_conv and user_id = auth.uid();
  update public.message_notifications set is_read = true where user_id = auth.uid() and conversation_id = p_conv and not is_read;
end $$;

create or replace function public.msg_mark_all_read() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  update public.message_notifications set is_read = true where user_id = auth.uid() and not is_read;
end $$;

-- ---------------------------------------------------------------- messages
-- Mentions are stored in the text as <@user-id> / <@everyone> AND as rows in message_mentions.
create or replace function public.msg_send(p_conv uuid, p_client_op_id uuid, p_content text, p_reply_to uuid default null,
  p_mentions uuid[] default null, p_everyone boolean default false, p_attachments jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); c public.conversations; mid uuid; body text := coalesce(p_content, ''); ment uuid[]; att jsonb;
  reply_owner uuid; files int := 0; everyone boolean := coalesce(p_everyone, false); r text;
begin
  perform public.msg_require_member(p_conv);
  if p_client_op_id is not null then
    select id into mid from public.messages where client_op_id = p_client_op_id;
    if mid is not null then                                  -- a retry of something that already arrived
      if (select sender_id from public.messages where id = mid) <> me then raise exception 'Duplicate message id'; end if;
      return jsonb_build_object('id', mid, 'duplicate', true);
    end if;
  end if;
  if length(body) > 8000 then raise exception 'Messages can be up to 8000 characters'; end if;
  if jsonb_typeof(coalesce(p_attachments, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_attachments, '[]'::jsonb)) > 10 then
    raise exception 'Up to 10 files per message'; end if;
  files := jsonb_array_length(coalesce(p_attachments, '[]'::jsonb));
  if btrim(body) = '' and files = 0 then raise exception 'Type a message first'; end if;
  select * into c from public.conversations where id = p_conv;
  if everyone then
    r := public.msg_role(p_conv);
    if c.type <> 'group' then everyone := false;
    elsif not (r in ('owner', 'admin') or public.is_admin()) then raise exception 'Only the group owner, group admins or a Leafline admin can use @everyone' using errcode = '42501'; end if;
  end if;
  if p_reply_to is not null and not exists (select 1 from public.messages where id = p_reply_to and conversation_id = p_conv) then
    raise exception 'The message you replied to is not in this conversation'; end if;
  insert into public.messages (conversation_id, sender_id, client_op_id, content, reply_to_message_id, mentions_everyone)
  values (p_conv, me, p_client_op_id, body, p_reply_to, everyone) returning id into mid;
  -- files: only your own uploads, inside this conversation's folder
  for att in select * from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb)) loop
    if (storage.foldername(att->>'path'))[1] is distinct from p_conv::text or (storage.foldername(att->>'path'))[2] is distinct from me::text then
      raise exception 'That file was not uploaded to this conversation'; end if;
    if not exists (select 1 from storage.objects o where o.bucket_id = 'message-files' and o.name = att->>'path') then
      raise exception 'That file has not finished uploading'; end if;
    insert into public.message_attachments (message_id, conversation_id, file_name, file_path, file_type, file_size, uploaded_by)
    values (mid, p_conv, left(coalesce(nullif(btrim(att->>'name'), ''), 'file'), 200), att->>'path', left(coalesce(att->>'type', ''), 120),
            greatest(0, least(26214400, coalesce((att->>'size')::bigint, 0))), me);
  end loop;
  -- mentions: only people in this conversation (never reveals the chat to anyone else)
  select coalesce(array_agg(distinct m.user_id), '{}') into ment from public.conversation_members m
    where m.conversation_id = p_conv and m.user_id = any (coalesce(p_mentions, '{}')) and m.user_id <> me;
  insert into public.message_mentions (message_id, mentioned_user_id, conversation_id) select mid, u, p_conv from unnest(ment) u;
  update public.conversations set last_message_at = now(), updated_at = now() where id = p_conv;
  update public.conversation_members set last_read_at = greatest(last_read_at, now()), typing_at = null, is_archived = false
    where conversation_id = p_conv and user_id = me;
  update public.conversation_members set is_archived = false where conversation_id = p_conv and is_archived and not is_muted;
  -- notifications: never for your own message; muted chats only notify direct mentions
  select sender_id into reply_owner from public.messages where id = p_reply_to;
  insert into public.message_notifications (user_id, conversation_id, message_id, actor_id, notification_type)
  select m.user_id, p_conv, mid, me,
         case when m.user_id = any (ment) then 'mention'
              when everyone then 'everyone'
              when m.user_id = reply_owner then 'reply'
              else 'direct' end
  from public.conversation_members m
  where m.conversation_id = p_conv and m.user_id <> me
    and (m.user_id = any (ment)
         or (not m.is_muted and (everyone or m.user_id = reply_owner or c.type = 'direct')));
  return jsonb_build_object('id', mid, 'duplicate', false);
end $$;

create or replace function public.msg_edit(p_id uuid, p_content text, p_mentions uuid[] default null, p_everyone boolean default null)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.messages; ment uuid[]; c text;
begin
  select * into m from public.messages where id = p_id;
  if m.id is null then raise exception 'Message not found'; end if;
  perform public.msg_require_member(m.conversation_id);
  if m.sender_id is distinct from auth.uid() then raise exception 'You can only edit your own messages' using errcode = '42501'; end if;
  if m.deleted_at is not null or m.message_type <> 'text' then raise exception 'This message can''t be edited'; end if;
  if btrim(coalesce(p_content, '')) = '' and not exists (select 1 from public.message_attachments where message_id = p_id) then
    raise exception 'Type a message first'; end if;
  if length(p_content) > 8000 then raise exception 'Messages can be up to 8000 characters'; end if;
  update public.messages set content = p_content, edited_at = now(), updated_at = now(),
    mentions_everyone = case when p_everyone is null then mentions_everyone else mentions_everyone and p_everyone end
    where id = p_id;
  select coalesce(array_agg(distinct cm.user_id), '{}') into ment from public.conversation_members cm
    where cm.conversation_id = m.conversation_id and cm.user_id = any (coalesce(p_mentions, '{}')) and cm.user_id <> auth.uid();
  -- newly mentioned people get a notification; people no longer mentioned lose the mention
  insert into public.message_notifications (user_id, conversation_id, message_id, actor_id, notification_type)
    select u, m.conversation_id, p_id, auth.uid(), 'mention' from unnest(ment) u
    where not exists (select 1 from public.message_mentions x where x.message_id = p_id and x.mentioned_user_id = u);
  delete from public.message_mentions where message_id = p_id and not (mentioned_user_id = any (ment));
  insert into public.message_mentions (message_id, mentioned_user_id, conversation_id)
    select p_id, u, m.conversation_id from unnest(ment) u on conflict do nothing;
end $$;

-- soft delete: the text and files disappear, a "message deleted" line stays so replies still make sense
create or replace function public.msg_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.messages; paths jsonb;
begin
  select * into m from public.messages where id = p_id;
  if m.id is null then raise exception 'Message not found'; end if;
  perform public.msg_require_member(m.conversation_id);
  if m.sender_id is distinct from auth.uid() and not public.is_admin() then raise exception 'You can only delete your own messages' using errcode = '42501'; end if;
  if m.message_type <> 'text' then raise exception 'This message can''t be deleted'; end if;
  select coalesce(jsonb_agg(file_path), '[]'::jsonb) into paths from public.message_attachments where message_id = p_id;
  update public.messages set content = '', deleted_at = coalesce(deleted_at, now()), deleted_by = auth.uid(), updated_at = now(), mentions_everyone = false where id = p_id;
  delete from public.message_mentions where message_id = p_id;
  delete from public.message_reactions where message_id = p_id;
  delete from public.pinned_messages where message_id = p_id;
  delete from public.message_notifications where message_id = p_id;
  return jsonb_build_object('files', paths);                 -- the app removes these files from storage
end $$;

create or replace function public.msg_react(p_id uuid, p_emoji text, p_on boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.messages;
begin
  select * into m from public.messages where id = p_id;
  if m.id is null then raise exception 'Message not found'; end if;
  perform public.msg_require_member(m.conversation_id);
  if m.deleted_at is not null then raise exception 'That message was deleted'; end if;
  if p_emoji is null or length(p_emoji) not between 1 and 16 or p_emoji ~ '[\s<>"''&]' then raise exception 'Pick an emoji'; end if;
  if p_on then
    if (select count(distinct emoji) from public.message_reactions where message_id = p_id) >= 20
       and not exists (select 1 from public.message_reactions where message_id = p_id and emoji = p_emoji) then
      raise exception 'This message has the most reactions it can hold'; end if;
    insert into public.message_reactions (message_id, user_id, emoji, conversation_id) values (p_id, auth.uid(), p_emoji, m.conversation_id)
    on conflict do nothing;
  else
    delete from public.message_reactions where message_id = p_id and user_id = auth.uid() and emoji = p_emoji;
  end if;
  update public.messages set updated_at = now() where id = p_id;
end $$;

create or replace function public.msg_pin(p_id uuid, p_on boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.messages;
begin
  select * into m from public.messages where id = p_id;
  if m.id is null then raise exception 'Message not found'; end if;
  perform public.msg_require_member(m.conversation_id);
  if m.deleted_at is not null or m.message_type <> 'text' then raise exception 'This message can''t be pinned'; end if;
  if p_on then
    if (select count(*) from public.pinned_messages where conversation_id = m.conversation_id) >= 50 then raise exception 'Up to 50 pinned messages per chat'; end if;
    insert into public.pinned_messages (conversation_id, message_id, pinned_by) values (m.conversation_id, p_id, auth.uid()) on conflict do nothing;
    if found then perform public.msg_system(m.conversation_id, 'pinned', '{}', jsonb_build_object('message', p_id)); end if;
  else
    delete from public.pinned_messages where message_id = p_id;
  end if;
  update public.messages set updated_at = now() where id = p_id;
end $$;

-- ---------------------------------------------------------------- reads (security invoker: row level security applies)
create or replace function public.msg_shape(m public.messages) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'id', m.id, 'conversation_id', m.conversation_id, 'sender_id', m.sender_id, 'client_op_id', m.client_op_id,
    'content', case when m.deleted_at is null then m.content else '' end, 'message_type', m.message_type, 'meta', m.meta,
    'mentions_everyone', m.mentions_everyone, 'created_at', m.created_at, 'edited_at', m.edited_at, 'deleted_at', m.deleted_at,
    'mentions', coalesce((select jsonb_agg(x.mentioned_user_id) from public.message_mentions x where x.message_id = m.id), '[]'::jsonb),
    'reactions', coalesce((select jsonb_agg(jsonb_build_object('emoji', r.emoji, 'user_id', r.user_id) order by r.created_at) from public.message_reactions r where r.message_id = m.id), '[]'::jsonb),
    'attachments', case when m.deleted_at is null then coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.file_name, 'path', a.file_path, 'type', a.file_type, 'size', a.file_size) order by a.created_at)
                     from public.message_attachments a where a.message_id = m.id), '[]'::jsonb) else '[]'::jsonb end,
    'pinned', exists (select 1 from public.pinned_messages p where p.message_id = m.id),
    'reply', (select jsonb_build_object('id', o.id, 'sender_id', o.sender_id, 'content', case when o.deleted_at is null then left(o.content, 240) else '' end,
                     'deleted', o.deleted_at is not null, 'files', (select count(*) from public.message_attachments a2 where a2.message_id = o.id))
              from public.messages o where o.id = m.reply_to_message_id))
$$;

-- newest first, cursor = (created_at, id) of the oldest message already on screen
create or replace function public.msg_history(p_conv uuid, p_before timestamptz default null, p_before_id uuid default null, p_limit integer default 40)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(public.msg_shape(m) order by m.created_at desc, m.id desc), '[]'::jsonb) from (
    select * from public.messages m
    where m.conversation_id = p_conv
      and (p_before is null or (m.created_at, m.id) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
    order by m.created_at desc, m.id desc limit least(greatest(coalesce(p_limit, 40), 1), 100)) m
$$;

-- everything around one message (opening a search result, a pin, a notification or a reply)
create or replace function public.msg_around(p_id uuid, p_each integer default 25)
returns jsonb language sql stable security invoker set search_path = '' as $$
  with t as (select * from public.messages where id = p_id),
  older as (select m.* from public.messages m, t where m.conversation_id = t.conversation_id and (m.created_at, m.id) <= (t.created_at, t.id)
            order by m.created_at desc, m.id desc limit least(greatest(p_each, 1), 60)),
  newer as (select m.* from public.messages m, t where m.conversation_id = t.conversation_id and (m.created_at, m.id) > (t.created_at, t.id)
            order by m.created_at, m.id limit least(greatest(p_each, 1), 60))
  select coalesce(jsonb_agg(public.msg_shape(x) order by x.created_at desc, x.id desc), '[]'::jsonb) from (select * from older union all select * from newer) x
$$;

create or replace function public.msg_get(p_ids uuid[]) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(public.msg_shape(m)), '[]'::jsonb) from public.messages m where m.id = any (p_ids)
$$;

create or replace function public.msg_overview() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(x order by (x->>'pinned')::boolean desc, x->>'last_message_at' desc), '[]'::jsonb) from (
    select jsonb_build_object(
      'id', c.id, 'type', c.type, 'name', c.name, 'description', c.description, 'avatar_url', c.avatar_url, 'created_by', c.created_by,
      'created_at', c.created_at, 'last_message_at', c.last_message_at,
      'role', me.role, 'last_read_at', me.last_read_at, 'muted', me.is_muted, 'pinned', me.is_pinned, 'archived', me.is_archived,
      'members', (select jsonb_agg(jsonb_build_object('user_id', mm.user_id, 'role', mm.role, 'joined_at', mm.joined_at, 'last_read_at', mm.last_read_at,
                    'typing', mm.typing_at is not null and mm.typing_at > now() - interval '6 seconds') order by mm.joined_at)
                  from public.conversation_members mm where mm.conversation_id = c.id),
      'last', (select jsonb_build_object('id', l.id, 'sender_id', l.sender_id, 'content', left(l.content, 200), 'message_type', l.message_type, 'meta', l.meta,
                  'created_at', l.created_at, 'deleted', l.deleted_at is not null,
                  'files', (select count(*) from public.message_attachments a where a.message_id = l.id))
               from public.messages l where l.conversation_id = c.id order by l.created_at desc, l.id desc limit 1),
      'unread', (select count(*) from public.messages u where u.conversation_id = c.id and u.created_at > me.last_read_at
                   and u.sender_id is distinct from auth.uid() and u.deleted_at is null and u.message_type = 'text'),
      'mentions', (select count(*) from public.messages u where u.conversation_id = c.id and u.created_at > me.last_read_at and u.deleted_at is null
                   and u.sender_id is distinct from auth.uid()
                   and (u.mentions_everyone or exists (select 1 from public.message_mentions x where x.message_id = u.id and x.mentioned_user_id = auth.uid()))),
      'pinned_count', (select count(*) from public.pinned_messages p where p.conversation_id = c.id)
    ) x
    from public.conversations c join public.conversation_members me on me.conversation_id = c.id and me.user_id = auth.uid()
  ) s
$$;

create or replace function public.msg_pins(p_conv uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(public.msg_shape(m) || jsonb_build_object('pinned_by', p.pinned_by, 'pinned_at', p.created_at) order by p.created_at desc), '[]'::jsonb)
  from public.pinned_messages p join public.messages m on m.id = p.message_id where p.conversation_id = p_conv
$$;

create or replace function public.msg_files(p_conv uuid, p_limit integer default 60) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'message_id', a.message_id, 'name', a.file_name, 'path', a.file_path, 'type', a.file_type,
           'size', a.file_size, 'uploaded_by', a.uploaded_by, 'created_at', a.created_at) order by a.created_at desc), '[]'::jsonb)
  from (select * from public.message_attachments where conversation_id = p_conv order by created_at desc limit least(greatest(p_limit, 1), 200)) a
$$;

-- messages that mention me (directly, or @everyone in my groups)
create or replace function public.msg_mentions(p_limit integer default 50) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(public.msg_shape(m) order by m.created_at desc), '[]'::jsonb) from (
    select m.* from public.messages m
    where m.deleted_at is null and m.sender_id is distinct from auth.uid()
      and (exists (select 1 from public.message_mentions x where x.message_id = m.id and x.mentioned_user_id = auth.uid()) or m.mentions_everyone)
    order by m.created_at desc limit least(greatest(p_limit, 1), 200)) m
$$;

create or replace function public.msg_search(p_q text, p_limit integer default 40) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(public.msg_shape(m) order by m.created_at desc), '[]'::jsonb) from (
    select m.* from public.messages m
    where length(btrim(coalesce(p_q, ''))) >= 2 and m.deleted_at is null and m.message_type = 'text'
      and (m.content ilike '%' || replace(replace(replace(btrim(p_q), '\', '\\'), '%', '\%'), '_', '\_') || '%'
           or exists (select 1 from public.message_attachments a where a.message_id = m.id
                      and a.file_name ilike '%' || replace(replace(replace(btrim(p_q), '\', '\\'), '%', '\%'), '_', '\_') || '%'))
    order by m.created_at desc limit least(greatest(coalesce(p_limit, 40), 1), 100)) m
$$;

create or replace function public.msg_notifications(p_limit integer default 40) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'conversation_id', n.conversation_id, 'message_id', n.message_id, 'actor_id', n.actor_id,
           'type', n.notification_type, 'is_read', n.is_read, 'created_at', n.created_at,
           'preview', (select left(m.content, 160) from public.messages m where m.id = n.message_id and m.deleted_at is null),
           'conversation', (select jsonb_build_object('type', c.type, 'name', c.name) from public.conversations c where c.id = n.conversation_id))
         order by n.created_at desc), '[]'::jsonb)
  from (select * from public.message_notifications where user_id = auth.uid() order by created_at desc limit least(greatest(p_limit, 1), 100)) n
$$;

-- who is online, judged by the database clock (a wrong clock on someone's computer can't make the whole team look offline)
create or replace function public.msg_presence() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'online', p.last_seen is not null and p.last_seen > now() - interval '2 minutes',
           'last_seen', p.last_seen)), '[]'::jsonb)
  from public.profiles p where p.active
$$;

-- ---------------------------------------------------------------- function permissions
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'msg\_%' loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
-- internal helpers are not part of the app's API
revoke execute on function public.msg_system(uuid, text, uuid[], jsonb) from authenticated;
revoke execute on function public.msg_require_member(uuid) from authenticated;

-- ---------------------------------------------------------------- files: a PRIVATE bucket
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('message-files', 'message-files', false, 26214400, array[
  'image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/avif', 'image/heic',
  'application/pdf', 'text/plain', 'text/csv',
  'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/zip', 'application/x-zip-compressed', 'application/rtf', 'application/vnd.oasis.opendocument.text',
  'application/vnd.oasis.opendocument.spreadsheet', 'audio/mpeg', 'audio/mp4', 'video/mp4', 'video/quicktime'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists msgfiles_insert on storage.objects;
drop policy if exists msgfiles_select on storage.objects;
drop policy if exists msgfiles_delete on storage.objects;
-- upload: into <conversation you belong to>/<your own id>/...
create policy msgfiles_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'message-files' and (storage.foldername(name))[2] = auth.uid()::text
              and public.msg_is_member(public.msg_uuid((storage.foldername(name))[1])));
-- read: members of the conversation, unless the message holding the file was deleted
create policy msgfiles_select on storage.objects for select to authenticated
  using (bucket_id = 'message-files' and public.msg_file_open(name));
-- delete: your own uploads, or a Leafline admin
create policy msgfiles_delete on storage.objects for delete to authenticated
  using (bucket_id = 'message-files' and ((storage.foldername(name))[2] = auth.uid()::text or public.is_admin()));

-- ---------------------------------------------------------------- realtime (delivers only rows each person may read)
do $$ declare t text; begin
  foreach t in array array['conversations', 'conversation_members', 'messages', 'message_reactions', 'message_notifications', 'pinned_messages'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- =================== 20261108000009_user_settings.sql ===================
-- Leafline 11.8 — 9th database update: your own account details follow you to every device.
-- Before this, name/email/phone/company typed in Settings > Account were kept only on the device where they were typed,
-- so the website, the desktop app and a second computer each showed their own copy (it looked like they never saved).
-- It also adds reactions on notes and scripts shared with the whole team (bottom of this file).
-- Safe to run more than once. Adds two tables and four functions; nothing existing is changed or removed.

create table if not exists public.user_settings (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  data       jsonb not null default '{}'::jsonb
             check (jsonb_typeof(data) = 'object' and length(data::text) <= 4000),
  updated_at timestamptz not null default now()
);
alter table public.user_settings enable row level security;

-- Private: each person reads and writes only their own row. Admins get nothing extra.
drop policy if exists user_settings_own on public.user_settings;
create policy user_settings_own on public.user_settings for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Both functions run as the caller (security invoker), so the policy above always applies.
create or replace function public.me_settings_get() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce((select jsonb_build_object('data', s.data, 'updated_at', s.updated_at)
                   from public.user_settings s where s.user_id = auth.uid()), '{}'::jsonb)
$$;

create or replace function public.me_settings_set(p_data jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare r public.user_settings;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Settings must be an object'; end if;
  insert into public.user_settings (user_id, data, updated_at) values (auth.uid(), p_data, now())
  on conflict (user_id) do update set data = public.user_settings.data || excluded.data, updated_at = now()
  returning * into r;
  return jsonb_build_object('data', r.data, 'updated_at', r.updated_at);
end $$;

revoke all on function public.me_settings_get() from public, anon;
revoke all on function public.me_settings_set(jsonb) from public, anon;
grant execute on function public.me_settings_get() to authenticated;
grant execute on function public.me_settings_set(jsonb) to authenticated;

-- ---------------------------------------------------------------- reactions on shared notes and scripts
-- Anyone on the team can react to a note or script shared with the whole team. Private notes can't be reacted to.
create table if not exists public.note_reactions (
  note_id    uuid not null references public.notes(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade default auth.uid(),
  emoji      text not null check (emoji in ('👍','🔥','💡','🎉','❤️','😂')),
  created_at timestamptz not null default now(),
  primary key (note_id, user_id, emoji)
);
alter table public.note_reactions enable row level security;
drop policy if exists note_reactions_read on public.note_reactions;
create policy note_reactions_read on public.note_reactions for select to authenticated
  using (public.is_active() and exists (select 1 from public.notes n where n.id = note_id and n.scope = 'shared'));
-- no insert/update/delete policies: changes only go through note_react(), which checks everything.

create or replace function public.note_react(p_note uuid, p_emoji text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare added boolean;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if not exists (select 1 from public.notes where id = p_note and scope = 'shared') then
    raise exception 'Only notes and scripts shared with the team can have reactions';
  end if;
  if p_emoji is null or p_emoji not in ('👍','🔥','💡','🎉','❤️','😂') then raise exception 'Pick one of the listed reactions'; end if;
  delete from public.note_reactions where note_id = p_note and user_id = auth.uid() and emoji = p_emoji;
  added := not found;
  if added then insert into public.note_reactions (note_id, user_id, emoji) values (p_note, auth.uid(), p_emoji); end if;
  return jsonb_build_object('on', added);
end $$;

create or replace function public.note_reactions_for(p_notes uuid[]) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('note_id', x.note_id, 'emoji', x.emoji, 'n', x.n, 'mine', x.mine, 'who', x.who)), '[]'::jsonb)
  from (select r.note_id, r.emoji, count(*)::int as n, bool_or(r.user_id = auth.uid()) as mine,
               array_agg(p.display_name order by r.created_at) as who
        from public.note_reactions r join public.profiles p on p.id = r.user_id
        where r.note_id = any(p_notes) group by r.note_id, r.emoji) x
$$;

revoke all on function public.note_react(uuid, text) from public, anon;
revoke all on function public.note_reactions_for(uuid[]) from public, anon;
grant execute on function public.note_react(uuid, text) to authenticated;
grant execute on function public.note_reactions_for(uuid[]) to authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'note_reactions') then
    alter publication supabase_realtime add table public.note_reactions;
  end if;
exception when undefined_object then null;      -- no realtime publication (local test databases)
end $$;

-- =================== 20261108000010_banner_limit.sql ===================
-- Leafline 11.9 - 10th database update: profile banners up to 100 MB.
-- Raises the size limit of the 'media' storage bucket from 8 MB to 100 MB. The app still keeps profile pictures
-- to 8 MB; only banners may be larger. Safe to run more than once. Nothing is deleted.
-- Note: Supabase also has a project-wide upload limit (Storage > Settings). On the Free plan it is 50 MB and
-- cannot be raised, so banners between 50 and 100 MB need a paid plan with that limit set to 100 MB or more.
update storage.buckets set file_size_limit = 104857600 where id = 'media';

-- =================== 20261108000011_company_costs.sql ===================
-- Leafline 11.10 - 11th database update: company costs.
-- Admins record company expenses (for example software subscriptions or website hosting). Each cost is taken off
-- the money made that month and off one person's money on the leaderboard (the person it is charged to).
-- Everyone on the team can see the costs; only administrators can add or remove them.
-- Safe to run more than once. Adds one table and three functions; nothing existing is changed or removed.

create table if not exists public.expenses (
  id         uuid primary key default gen_random_uuid(),
  label      text not null check (length(btrim(label)) between 1 and 80),
  amount     numeric(12,2) not null check (amount > 0 and amount <= 1000000),
  spent_on   date not null default current_date,
  charged_to uuid references public.profiles(id) on delete set null,
  created_by uuid not null references public.profiles(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists expenses_spent_on_idx on public.expenses (spent_on);
alter table public.expenses enable row level security;

-- read: every active teammate. No insert/update/delete policies: changes only go through the admin-only functions below.
drop policy if exists expenses_read on public.expenses;
create policy expenses_read on public.expenses for select to authenticated using (public.is_active());

-- every change is recorded in the audit log (who added or removed which cost)
drop trigger if exists audit_expenses on public.expenses;
create trigger audit_expenses after insert or update or delete on public.expenses for each row execute function public.audit_row();

-- list: runs as the caller, so the read policy applies
create or replace function public.exp_list() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'label', e.label, 'amount', e.amount, 'spent_on', e.spent_on,
           'charged_to', e.charged_to, 'charged_name', c.display_name,
           'created_by', e.created_by, 'created_name', b.display_name, 'created_at', e.created_at)
         order by e.spent_on desc, e.created_at desc), '[]'::jsonb)
  from public.expenses e
  left join public.profiles c on c.id = e.charged_to
  left join public.profiles b on b.id = e.created_by
$$;

create or replace function public.exp_add(p_label text, p_amount numeric, p_on date, p_to uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.expenses; who uuid := coalesce(p_to, auth.uid());
begin
  if auth.uid() is null or not public.is_active() or not public.is_admin() then raise exception 'Only an administrator can add company costs'; end if;
  if p_label is null or length(btrim(p_label)) not between 1 and 80 then raise exception 'Describe the cost in 1 to 80 characters'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 then raise exception 'Enter an amount above 0'; end if;
  if not exists (select 1 from public.profiles where id = who and active) then raise exception 'Pick an active teammate to charge it to'; end if;
  insert into public.expenses (label, amount, spent_on, charged_to, created_by)
  values (btrim(p_label), round(p_amount, 2), coalesce(p_on, current_date), who, auth.uid())
  returning * into r;
  return jsonb_build_object('id', r.id);
end $$;

create or replace function public.exp_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() or not public.is_admin() then raise exception 'Only an administrator can remove company costs'; end if;
  delete from public.expenses where id = p_id;
  if not found then raise exception 'That cost was already removed'; end if;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.exp_list() from public, anon;
revoke all on function public.exp_add(text, numeric, date, uuid) from public, anon;
revoke all on function public.exp_delete(uuid) from public, anon;
grant execute on function public.exp_list() to authenticated;
grant execute on function public.exp_add(text, numeric, date, uuid) to authenticated;
grant execute on function public.exp_delete(uuid) to authenticated;

-- =================== 20261109000012_phone_search.sql ===================
-- Leafline 11.11 - 12th database update: finding new leads from a phone (the website).
-- 1. Google Places: an admin saves the team's Google Places API key and a monthly limit. Every request to Google is
--    counted here first; when the month's limit is reached the database refuses, so the team can stay in Google's
--    free allowance (1,000 a month) no matter how many phones search.
-- 2. "Your PC runs it": when no key is set (or the limit is used up), a phone hands the search to the same person's
--    Leafline app on their PC, which runs the normal Google Maps search and uploads what it finds.
-- 3. Saving found businesses: one function adds them to the shared leads, skipping duplicates by phone number and
--    leaving out businesses someone already called (the same rules as the PC search).
-- Safe to run more than once. Adds three tables and nine functions; nothing existing is changed or removed.

-- ---------------------------------------------------------------- settings (one row) and the monthly counter
create table if not exists public.lead_settings (
  id         boolean primary key default true check (id),
  places_key text check (places_key is null or places_key ~ '^[A-Za-z0-9_-]{20,100}$'),
  month_cap  integer not null default 900 check (month_cap between 0 and 100000),
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.lead_settings enable row level security;   -- no policies: only the functions below read or change it

create table if not exists public.lead_usage (
  month date primary key,                 -- first day of the month (America/Toronto)
  calls integer not null default 0 check (calls >= 0)
);
alter table public.lead_usage enable row level security;      -- no policies: only the functions below

create or replace function public.lead_month() returns date
language sql stable set search_path = '' as $$
  select date_trunc('month', (now() at time zone 'America/Toronto'))::date
$$;

-- everyone active: is phone search set up, how much of this month is used. The key itself is included because the
-- phone sends it to Google directly; the admin restricts it to the website's address in Google Cloud.
create or replace function public.lead_cfg() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s public.lead_settings; used integer;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  select * into s from public.lead_settings where id;
  select calls into used from public.lead_usage where month = public.lead_month();
  return jsonb_build_object('key', coalesce(s.places_key, ''), 'cap', coalesce(s.month_cap, 900), 'used', coalesce(used, 0),
                            'month', public.lead_month(), 'admin', public.is_admin());
end $$;

-- admins only. p_key: null keeps the saved key, '' removes it.
create or replace function public.lead_cfg_set(p_key text, p_cap integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare k text := btrim(coalesce(p_key, ''));
begin
  if auth.uid() is null or not public.is_active() or not public.is_admin() then raise exception 'Only an administrator can change phone search settings'; end if;
  if p_key is not null and k <> '' and k !~ '^[A-Za-z0-9_-]{20,100}$' then raise exception 'That does not look like a Google API key'; end if;
  if p_cap is null or p_cap < 0 or p_cap > 100000 then raise exception 'The monthly limit must be between 0 and 100000'; end if;
  insert into public.lead_settings (id, places_key, month_cap, updated_by, updated_at)
  values (true, nullif(k, ''), p_cap, auth.uid(), now())
  on conflict (id) do update set
    places_key = case when p_key is null then public.lead_settings.places_key else nullif(k, '') end,
    month_cap = excluded.month_cap, updated_by = excluded.updated_by, updated_at = now();
  return public.lead_cfg();
end $$;

-- called just before each request to Google. Counts it, or refuses when the month's limit is reached.
create or replace function public.lead_quota_take() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cap integer; used integer; m date := public.lead_month();
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  select month_cap into cap from public.lead_settings where id;
  cap := coalesce(cap, 900);
  insert into public.lead_usage (month, calls) values (m, 0) on conflict (month) do nothing;
  update public.lead_usage set calls = calls + 1 where month = m and calls + 1 <= cap returning calls into used;
  if not found then raise exception 'This month''s limit of % Google searches is used up', cap; end if;
  return jsonb_build_object('used', used, 'cap', cap);
end $$;

-- ---------------------------------------------------------------- saving businesses a phone found
-- p_rows: [{id, name, phone, address, website, rating, reviews, hours}], at most 100.
-- New phone number -> added. Same business not called yet -> moved into this search. Already called -> left out.
create or replace function public.lead_add_found(p_search text, p_btype text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb; pk text; ex record; ids text[] := '{}'; added integer := 0; moved integer := 0; skipped integer := 0;
  v_id text; v_name text; v_phone text; v_hours text;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p_search is null or length(btrim(p_search)) not between 1 and 300 then raise exception 'Missing search'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 100 then raise exception 'Send 0 to 100 businesses'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_id := btrim(coalesce(r->>'id', '')); v_name := btrim(coalesce(r->>'name', '')); v_phone := btrim(coalesce(r->>'phone', ''));
    v_hours := coalesce(r->>'hours', '');
    pk := right(regexp_replace(v_phone, '\D', '', 'g'), 10);
    if length(v_id) not between 1 and 300 or length(v_name) not between 1 and 200 or length(pk) < 7 or length(v_phone) > 40 then
      skipped := skipped + 1; continue;
    end if;
    if length(v_hours) > 2000 then v_hours := ''; end if;
    select id, status into ex from public.leads where id = v_id
      union all select id, status from public.leads where phone_key = pk and pk <> '' and id <> v_id
      limit 1;
    if found then
      if ex.status <> 'none' or ex.id = any(ids) then skipped := skipped + 1; continue; end if;   -- called, or already in this batch
      update public.leads set search = btrim(p_search), btype = left(coalesce(p_btype, ''), 80),
        rating = coalesce(nullif(left(r->>'rating', 10), ''), rating), reviews = coalesce(nullif(left(r->>'reviews', 12), ''), reviews),
        hours = case when v_hours <> '' then v_hours else hours end, updated_by = auth.uid()
      where id = ex.id;
      moved := moved + 1; ids := ids || ex.id;
    else
      insert into public.leads (id, name, phone, website, address, rating, reviews, hours, search, btype, added_at, added_by, source, updated_by)
      values (v_id, v_name, v_phone, coalesce(nullif(left(r->>'website', 500), ''), 'N/A'), coalesce(nullif(left(r->>'address', 300), ''), 'N/A'),
              coalesce(nullif(left(r->>'rating', 10), ''), 'N/A'), coalesce(nullif(left(r->>'reviews', 12), ''), 'N/A'), v_hours,
              btrim(p_search), left(coalesce(p_btype, ''), 80), now(), auth.uid(), 'google_places', auth.uid())
      on conflict do nothing;
      if found then added := added + 1; ids := ids || v_id; else skipped := skipped + 1; end if;
    end if;
  end loop;
  return jsonb_build_object('added', added, 'moved', moved, 'skipped', skipped,
    'rows', coalesce((select jsonb_agg(to_jsonb(l)) from public.leads l where l.id = any(ids)), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- "your PC runs it"
create table if not exists public.lead_requests (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references public.profiles(id) on delete cascade default auth.uid(),
  country    text not null default '' check (length(country) <= 80),
  state      text not null default '' check (length(state) <= 80),
  city       text not null default '' check (length(city) <= 80),
  btype      text not null check (length(btrim(btype)) between 1 and 80),
  q          text not null default '',
  status     text not null default 'pending' check (status in ('pending','running','done','failed','cancelled')),
  found      integer not null default 0 check (found >= 0),
  skipped    integer not null default 0 check (skipped >= 0),
  message    text not null default '' check (length(message) <= 300),
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  updated_at timestamptz not null default now()
);
create index if not exists lead_requests_owner_idx on public.lead_requests (owner_id, status, created_at);
alter table public.lead_requests enable row level security;
drop policy if exists lead_requests_read on public.lead_requests;
create policy lead_requests_read on public.lead_requests for select to authenticated using (owner_id = auth.uid() and public.is_active());
-- no write policies: only the functions below

create or replace function public.lead_req_json(r public.lead_requests) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'country', r.country, 'state', r.state, 'city', r.city, 'btype', r.btype, 'q', r.q,
    'status', r.status, 'found', r.found, 'skipped', r.skipped, 'message', r.message, 'created_at', r.created_at,
    'claimed_at', r.claimed_at, 'age_s', extract(epoch from now() - r.created_at)::integer)
$$;

-- a request nobody picked up within 30 minutes, or that stopped reporting for 15, is closed
create or replace function public.lead_req_expire() returns void
language sql security definer set search_path = '' as $$
  update public.lead_requests set status = 'failed', updated_at = now(),
    message = case when status = 'pending' then 'Your PC didn''t pick it up within 30 minutes. Open Leafline on your PC and try again.'
                   else 'Your PC stopped answering during the search.' end
  where owner_id = auth.uid() and ((status = 'pending' and created_at < now() - interval '30 minutes')
                                or (status = 'running' and updated_at < now() - interval '15 minutes'))
$$;

create or replace function public.lead_req_add(p_country text, p_state text, p_city text, p_btype text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.lead_requests; c text := btrim(coalesce(p_country, '')); s text := btrim(coalesce(p_state, ''));
  ci text := btrim(coalesce(p_city, '')); b text := btrim(coalesce(p_btype, ''));
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if length(b) not between 1 and 80 then raise exception 'Enter a business type'; end if;
  if c || s || ci = '' then raise exception 'Enter at least a country, state/province or city'; end if;
  if length(c) > 80 or length(s) > 80 or length(ci) > 80 then raise exception 'Keep each place name under 80 characters'; end if;
  perform public.lead_req_expire();
  if (select count(*) from public.lead_requests where owner_id = auth.uid() and status in ('pending','running')) >= 3 then
    raise exception 'You already have 3 searches waiting for your PC. Stop one first.';
  end if;
  insert into public.lead_requests (owner_id, country, state, city, btype) values (auth.uid(), c, s, ci, b) returning * into r;
  return public.lead_req_json(r);
end $$;

create or replace function public.lead_req_get(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.lead_requests;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  perform public.lead_req_expire();
  select * into r from public.lead_requests where id = p_id and owner_id = auth.uid();
  if not found then raise exception 'That search was not found'; end if;
  return public.lead_req_json(r);
end $$;

create or replace function public.lead_req_cancel(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  update public.lead_requests set status = 'cancelled', message = 'Stopped from your phone.', updated_at = now()
  where id = p_id and owner_id = auth.uid() and status in ('pending','running');
  return jsonb_build_object('ok', found);
end $$;

-- the PC app: take the oldest waiting search of the signed-in person (never anyone else's)
create or replace function public.lead_req_claim() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.lead_requests;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  perform public.lead_req_expire();
  select * into r from public.lead_requests where owner_id = auth.uid() and status = 'pending'
    order by created_at limit 1 for update skip locked;
  if not found then return null; end if;
  update public.lead_requests set status = 'running', claimed_at = now(), updated_at = now(), message = 'Your PC is starting the search...'
  where id = r.id returning * into r;
  return public.lead_req_json(r);
end $$;

-- the PC app: progress and the result. Says so if the phone stopped the search meanwhile.
create or replace function public.lead_req_update(p_id uuid, p_status text, p_found integer, p_skipped integer, p_text text, p_q text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur text;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p_status not in ('running','done','failed') then raise exception 'Bad status'; end if;
  select status into cur from public.lead_requests where id = p_id and owner_id = auth.uid() for update;
  if not found then raise exception 'That search was not found'; end if;
  if cur <> 'running' then return jsonb_build_object('ok', false, 'cancelled', cur = 'cancelled', 'status', cur); end if;
  update public.lead_requests set status = p_status, found = greatest(coalesce(p_found, 0), 0), skipped = greatest(coalesce(p_skipped, 0), 0),
    message = left(coalesce(p_text, ''), 300), q = left(coalesce(p_q, q), 300), updated_at = now()
  where id = p_id;
  return jsonb_build_object('ok', true, 'cancelled', false, 'status', p_status);
end $$;

revoke all on function public.lead_month() from public, anon;
revoke all on function public.lead_cfg() from public, anon;
revoke all on function public.lead_cfg_set(text, integer) from public, anon;
revoke all on function public.lead_quota_take() from public, anon;
revoke all on function public.lead_add_found(text, text, jsonb) from public, anon;
revoke all on function public.lead_req_json(public.lead_requests) from public, anon;
revoke all on function public.lead_req_expire() from public, anon, authenticated;
revoke all on function public.lead_req_add(text, text, text, text) from public, anon;
revoke all on function public.lead_req_get(uuid) from public, anon;
revoke all on function public.lead_req_cancel(uuid) from public, anon;
revoke all on function public.lead_req_claim() from public, anon;
revoke all on function public.lead_req_update(uuid, text, integer, integer, text, text) from public, anon;
grant execute on function public.lead_cfg() to authenticated;
grant execute on function public.lead_cfg_set(text, integer) to authenticated;
grant execute on function public.lead_quota_take() to authenticated;
grant execute on function public.lead_add_found(text, text, jsonb) to authenticated;
grant execute on function public.lead_req_add(text, text, text, text) to authenticated;
grant execute on function public.lead_req_get(uuid) to authenticated;
grant execute on function public.lead_req_cancel(uuid) to authenticated;
grant execute on function public.lead_req_claim() to authenticated;
grant execute on function public.lead_req_update(uuid, text, integer, integer, text, text) to authenticated;

-- =================== 20261110000013_meeting_checks.sql ===================
-- Leafline 11.13 - 13th database update: confirming that meetings happened.
-- A meeting is a lead marked "Meeting set up" with a meeting date and time. Once that time has passed, someone confirms
-- it took place. A confirmation belongs to one meeting time: if the meeting is moved, the new time needs confirming.
-- Times are stored exactly as the app shows them ("YYYY-MM-DD HH:MM", Toronto time), the same on every device.
-- Safe to run more than once. Adds one table and three functions; nothing existing is changed or removed.

create table if not exists public.meeting_checks (
  lead_id      text not null references public.leads(id) on delete cascade,
  meeting_key  text not null check (meeting_key ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$'),
  confirmed_by uuid references public.profiles(id) on delete set null default auth.uid(),
  confirmed_at timestamptz not null default now(),
  primary key (lead_id, meeting_key)
);
alter table public.meeting_checks enable row level security;
drop policy if exists meeting_checks_read on public.meeting_checks;
create policy meeting_checks_read on public.meeting_checks for select to authenticated using (public.is_active());
-- no write policies: changes only go through the functions below

drop trigger if exists audit_meeting_checks on public.meeting_checks;
create trigger audit_meeting_checks after insert or update or delete on public.meeting_checks for each row execute function public.audit_row();

-- confirmations for meetings since p_since (a 'YYYY-MM-DD' day; null = all)
create or replace function public.mtg_list(p_since text) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'meeting_key', m.meeting_key, 'confirmed_by', m.confirmed_by,
           'confirmed_name', p.display_name, 'confirmed_at', m.confirmed_at) order by m.meeting_key), '[]'::jsonb)
  from public.meeting_checks m left join public.profiles p on p.id = m.confirmed_by
  where p_since is null or m.meeting_key >= p_since
$$;

-- any active teammate can confirm a meeting that has already started
create or replace function public.mtg_confirm(p_lead text, p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p_key is null or p_key !~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then raise exception 'That meeting time is not valid'; end if;
  if not exists (select 1 from public.leads where id = p_lead) then raise exception 'That business was not found'; end if;
  if p_key > to_char(now() at time zone 'America/Toronto', 'YYYY-MM-DD HH24:MI') then raise exception 'This meeting hasn''t happened yet'; end if;
  insert into public.meeting_checks (lead_id, meeting_key, confirmed_by) values (p_lead, p_key, auth.uid())
  on conflict (lead_id, meeting_key) do nothing;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.mtg_unconfirm(p_lead text, p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  delete from public.meeting_checks where lead_id = p_lead and meeting_key = p_key;
  return jsonb_build_object('ok', found);
end $$;

revoke all on function public.mtg_list(text) from public, anon;
revoke all on function public.mtg_confirm(text, text) from public, anon;
revoke all on function public.mtg_unconfirm(text, text) from public, anon;
grant execute on function public.mtg_list(text) to authenticated;
grant execute on function public.mtg_confirm(text, text) to authenticated;
grant execute on function public.mtg_unconfirm(text, text) to authenticated;

-- Check: how many calls each person now has (shown under the query when you press Run)
select p.display_name, count(c.*) as calls_on_record
from public.profiles p left join public.call_log c on c.employee_id = p.id
group by p.display_name order by calls_on_record desc;

-- =================== 20261111000014_invoices_team.sql ===================
-- Leafline 11.15 - 14th database update: invoices, invoice templates, and team profile cards.
--
-- * Invoices: every active teammate can create invoices and sees the ones they created. Administrators see every
--   invoice, mark invoices paid (with the payment details), void them, edit the templates and the invoice settings
--   (company details, tax, e-Transfer email). Totals are always calculated here in the database, never trusted from the app.
-- * Templates: reusable starting points (items, payment terms, notes, terms and conditions). Only admins change them;
--   they are archived, never deleted, so old invoices keep pointing at them.
-- * Team cards: department, responsibilities, skills and work contact details on each profile. You edit your own;
--   admins can edit anyone's. Every active teammate can see them (same rule as the rest of the profile).
--
-- Safe to run more than once. Nothing existing is changed or removed: it adds columns, two tables and functions.

-- ---------------------------------------------------------------- team cards
alter table public.profiles add column if not exists department text check (department is null or length(department) <= 60);
alter table public.profiles add column if not exists responsibilities text check (responsibilities is null or length(responsibilities) <= 600);
alter table public.profiles add column if not exists skills text check (skills is null or length(skills) <= 300);
alter table public.profiles add column if not exists work_phone text check (work_phone is null or length(work_phone) <= 30);
alter table public.profiles add column if not exists work_email text check (work_email is null or (length(work_email) <= 160 and work_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));

-- every teammate's card (runs as the caller, so only signed-in active teammates get anything back)
create or replace function public.team_cards() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'username', p.username, 'name', p.display_name, 'role', p.role, 'active', p.active,
           'title', p.title, 'department', p.department, 'responsibilities', p.responsibilities, 'skills', p.skills,
           'work_phone', p.work_phone, 'work_email', p.work_email, 'joined', p.created_at, 'last_seen', p.last_seen)
         order by p.display_name), '[]'::jsonb)
  from public.profiles p
$$;

create or replace function public.team_card_set(p_id uuid, p_department text, p_responsibilities text, p_skills text, p_phone text, p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare dep text := nullif(btrim(coalesce(p_department, '')), ''); res text := nullif(btrim(coalesce(p_responsibilities, '')), '');
        sk text := nullif(btrim(coalesce(p_skills, '')), ''); ph text := nullif(btrim(coalesce(p_phone, '')), ''); em text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p_id is null or (p_id <> auth.uid() and not public.is_admin()) then raise exception 'You can only change your own card'; end if;
  if length(dep) > 60 then raise exception 'Keep the department under 60 characters'; end if;
  if length(res) > 600 then raise exception 'Keep the responsibilities under 600 characters'; end if;
  if length(sk) > 300 then raise exception 'Keep the skills under 300 characters'; end if;
  if length(ph) > 30 or ph !~ '^[0-9+()\-. ext]+$' then raise exception 'That phone number is not valid'; end if;
  if length(em) > 160 or em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'That email address is not valid'; end if;
  update public.profiles set department = dep, responsibilities = res, skills = sk, work_phone = ph, work_email = em where id = p_id;
  if not found then raise exception 'That teammate was not found'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------- invoice templates
create table if not exists public.invoice_templates (
  id            uuid primary key default gen_random_uuid(),
  name          text not null check (length(btrim(name)) between 1 and 80),
  category      text not null default '' check (length(category) <= 60),
  summary       text not null default '' check (length(summary) <= 300),
  items         jsonb not null default '[]'::jsonb check (jsonb_typeof(items) = 'array'),
  payment_terms text not null default '' check (length(payment_terms) <= 2000),
  notes         text not null default '' check (length(notes) <= 4000),
  terms         text not null default '' check (length(terms) <= 20000),
  due_days      integer not null default 14 check (due_days between 0 and 365),
  tax_rate      numeric(6,3) check (tax_rate is null or tax_rate between 0 and 30),
  source        text not null default '' check (length(source) <= 200),   -- the document it was built from
  archived      boolean not null default false,
  sort          integer not null default 0,
  created_by    uuid references public.profiles(id) default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  updated_by    uuid,
  version       integer not null default 1
);

-- ---------------------------------------------------------------- invoices
create table if not exists public.invoices (
  id             uuid primary key default gen_random_uuid(),
  number         text not null unique check (length(number) between 1 and 40),
  status         text not null default 'draft' check (status in ('draft', 'sent', 'paid', 'void')),
  template_id    uuid references public.invoice_templates(id) on delete set null,
  lead_id        text references public.leads(id) on delete set null,
  deal_id        uuid references public.deals(id) on delete set null,
  client_name    text not null check (length(btrim(client_name)) between 1 and 120),
  client_contact text not null default '' check (length(client_contact) <= 120),
  client_email   text not null default '' check (length(client_email) <= 160),
  client_phone   text not null default '' check (length(client_phone) <= 40),
  client_address text not null default '' check (length(client_address) <= 400),
  issue_date     date not null default current_date,
  due_date       date not null,
  currency       text not null default 'CAD' check (currency in ('CAD', 'USD')),
  items          jsonb not null check (jsonb_typeof(items) = 'array'),
  discount_kind  text not null default 'none' check (discount_kind in ('none', 'percent', 'amount')),
  discount_value numeric(12,2) not null default 0 check (discount_value >= 0),
  tax_label      text not null default 'HST' check (length(tax_label) <= 20),
  tax_rate       numeric(6,3) not null default 0 check (tax_rate between 0 and 30),
  subtotal       numeric(12,2) not null default 0,
  discount_total numeric(12,2) not null default 0,
  tax_total      numeric(12,2) not null default 0,
  total          numeric(12,2) not null default 0,
  payment_terms  text not null default '' check (length(payment_terms) <= 2000),
  notes          text not null default '' check (length(notes) <= 4000),
  terms          text not null default '' check (length(terms) <= 20000),
  sent_at        timestamptz,
  paid_amount    numeric(12,2),
  paid_on        date,
  paid_method    text check (paid_method is null or length(paid_method) <= 40),
  paid_ref       text check (paid_ref is null or length(paid_ref) <= 80),
  paid_note      text check (paid_note is null or length(paid_note) <= 400),
  paid_by        uuid references public.profiles(id),
  voided_at      timestamptz,
  void_reason    text check (void_reason is null or length(void_reason) <= 200),
  created_by     uuid not null references public.profiles(id) default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  updated_by     uuid,
  version        integer not null default 1,
  check (due_date >= issue_date)
);
create index if not exists invoices_created_by_idx on public.invoices (created_by);
create index if not exists invoices_issue_idx on public.invoices (issue_date desc);
create index if not exists invoices_status_idx on public.invoices (status);

alter table public.invoice_templates enable row level security;
alter table public.invoices enable row level security;

-- read: templates for every active teammate; invoices for admins, or the person who created them.
-- No insert/update/delete policies: every change goes through the checked functions below.
drop policy if exists invoice_templates_read on public.invoice_templates;
create policy invoice_templates_read on public.invoice_templates for select to authenticated using (public.is_active());
drop policy if exists invoices_read on public.invoices;
create policy invoices_read on public.invoices for select to authenticated using (public.is_active() and (public.is_admin() or created_by = auth.uid()));

drop trigger if exists touch_invoices on public.invoices;
create trigger touch_invoices before update on public.invoices for each row execute function public.touch_row();
drop trigger if exists touch_invoice_templates on public.invoice_templates;
create trigger touch_invoice_templates before update on public.invoice_templates for each row execute function public.touch_row();
drop trigger if exists audit_invoices on public.invoices;
create trigger audit_invoices after insert or update or delete on public.invoices for each row execute function public.audit_row();
drop trigger if exists audit_invoice_templates on public.invoice_templates;
create trigger audit_invoice_templates after insert or update or delete on public.invoice_templates for each row execute function public.audit_row();

-- Activity feed: who issued an invoice and when one was paid. No amounts (the feed is visible to the whole team).
create or replace function public.inv_feed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare who text;
begin
  if auth.uid() is null then return null; end if;
  select display_name into who from public.profiles where id = auth.uid();
  if new.status = 'sent' and (tg_op = 'INSERT' or old.status = 'draft') then
    insert into public.activity(employee_id, kind, summary, ref_table, ref_id)
    values (auth.uid(), 'invoice', who || ' issued invoice ' || new.number || ' to ' || new.client_name, 'invoices', new.id::text);
  elsif tg_op = 'UPDATE' and new.status = 'paid' and old.status <> 'paid' then
    insert into public.activity(employee_id, kind, summary, ref_table, ref_id)
    values (auth.uid(), 'invoice', 'Invoice ' || new.number || ' (' || new.client_name || ') was paid', 'invoices', new.id::text);
  end if;
  return null;
end $$;
drop trigger if exists feed_invoices on public.invoices;
create trigger feed_invoices after insert or update on public.invoices for each row execute function public.inv_feed();

-- ---------------------------------------------------------------- helpers
create or replace function public.inv_today() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'America/Toronto')::date $$;

-- Cleans and checks the line items: [{description, details, qty, unit_price, taxable}]. Blank rows are dropped.
create or replace function public.inv_items(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare e jsonb; res jsonb := '[]'::jsonb; d text; det text; q numeric; u numeric; n integer := 0;
begin
  if p is null or jsonb_typeof(p) <> 'array' then raise exception 'Add at least one item'; end if;
  for e in select x from jsonb_array_elements(p) as t(x) loop
    if jsonb_typeof(e) <> 'object' then raise exception 'One of the items is not valid'; end if;
    d := btrim(coalesce(e->>'description', '')); det := btrim(coalesce(e->>'details', ''));
    begin
      q := round(coalesce(nullif(btrim(e->>'qty'), ''), '1')::numeric, 2);
      u := round(coalesce(nullif(btrim(e->>'unit_price'), ''), '0')::numeric, 2);
    exception when others then raise exception 'Quantities and prices must be numbers';
    end;
    if d = '' and det = '' and u = 0 then continue; end if;
    if d = '' then raise exception 'Every item needs a description'; end if;
    if length(d) > 200 then raise exception 'Keep each item description under 200 characters'; end if;
    if length(det) > 2000 then raise exception 'Keep each item''s details under 2000 characters'; end if;
    if q <= 0 or q > 100000 then raise exception 'Quantities must be above 0'; end if;
    if u < 0 or u > 1000000 then raise exception 'Prices must be between $0 and $1,000,000'; end if;
    n := n + 1;
    if n > 60 then raise exception 'An invoice can have at most 60 items'; end if;
    res := res || jsonb_build_array(jsonb_build_object('description', d, 'details', det, 'qty', q, 'unit_price', u,
                                                       'taxable', coalesce((e->>'taxable')::boolean, true)));
  end loop;
  return res;
end $$;

-- Totals. Discount comes off the subtotal; tax is charged on the taxable items after their share of the discount.
create or replace function public.inv_totals(p_items jsonb, p_kind text, p_value numeric, p_rate numeric) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare sub numeric := 0; tx numeric := 0; disc numeric := 0; base numeric := 0; tax numeric := 0; e jsonb; line numeric;
begin
  for e in select x from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) as t(x) loop
    line := round((e->>'qty')::numeric * (e->>'unit_price')::numeric, 2);
    sub := sub + line;
    if coalesce((e->>'taxable')::boolean, true) then tx := tx + line; end if;
  end loop;
  disc := case p_kind when 'percent' then round(sub * least(greatest(coalesce(p_value, 0), 0), 100) / 100, 2)
                      when 'amount' then least(round(greatest(coalesce(p_value, 0), 0), 2), sub) else 0 end;
  base := case when sub > 0 then tx - round(disc * tx / sub, 2) else 0 end;
  tax := round(base * coalesce(p_rate, 0) / 100, 2);
  return jsonb_build_object('subtotal', sub, 'discount', disc, 'tax', tax, 'total', sub - disc + tax);
end $$;

-- Invoice settings live in the existing settings table (key 'invoice'); every active teammate can read them.
create or replace function public.inv_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'company_name', 'Leafline Web Services', 'company_address', '', 'company_phone', '', 'company_email', '', 'company_website', '',
    'tax_label', 'HST', 'tax_rate', 0, 'tax_number', '', 'currency', 'CAD', 'number_prefix', 'LF', 'default_due_days', 14,
    'etransfer_email', '', 'etransfer_name', '', 'payment_note', '', 'footer', 'Thank you for your business.')
    || coalesce((select s.value from public.settings s where s.key = 'invoice'), '{}'::jsonb)
  where public.is_active()
$$;

create or replace function public.inv_settings_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur jsonb; k text; v jsonb; out jsonb := '{}'::jsonb; s text;
        lim constant jsonb := '{"company_name":80,"company_address":300,"company_phone":40,"company_email":160,"company_website":160,
                                "tax_label":20,"tax_number":40,"etransfer_email":160,"etransfer_name":80,"payment_note":1000,"footer":300}';
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Only an administrator can change the invoice settings'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  cur := coalesce((select value from public.settings where key = 'invoice'), '{}'::jsonb);
  for k, v in select * from jsonb_each(p) loop
    if lim ? k then
      s := btrim(coalesce(v #>> '{}', ''));
      if length(s) > (lim->>k)::int then raise exception '% is too long', replace(k, '_', ' '); end if;
      if k in ('etransfer_email', 'company_email') and s <> '' and s !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'That email address is not valid'; end if;
      out := out || jsonb_build_object(k, s);
    elsif k = 'tax_rate' then
      if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric < 0 or (v #>> '{}')::numeric > 30 then raise exception 'The tax rate must be between 0 and 30 percent'; end if;
      out := out || jsonb_build_object(k, round((v #>> '{}')::numeric, 3));
    elsif k = 'default_due_days' then
      if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 0 and 365 then raise exception 'Days to pay must be between 0 and 365'; end if;
      out := out || jsonb_build_object(k, (v #>> '{}')::numeric::int);
    elsif k = 'number_prefix' then
      if coalesce(v #>> '{}', '') !~ '^[A-Z0-9]{1,8}$' then raise exception 'The invoice number prefix must be 1 to 8 capital letters or digits'; end if;
      out := out || jsonb_build_object(k, v #>> '{}');
    elsif k = 'currency' then
      if coalesce(v #>> '{}', '') not in ('CAD', 'USD') then raise exception 'The currency must be CAD or USD'; end if;
      out := out || jsonb_build_object(k, v #>> '{}');
    else raise exception 'Unknown setting: %', k;
    end if;
  end loop;
  insert into public.settings (key, value, updated_at) values ('invoice', cur || out, now())
  on conflict (key) do update set value = public.settings.value || out, updated_at = now();
  return public.inv_settings();
end $$;

-- Next number: PREFIX-YEAR-0001, counting up per prefix and year. Serialized so two people never get the same one.
create or replace function public.inv_next_number() returns text
language plpgsql security definer set search_path = '' as $$
declare pre text; yr text := to_char(public.inv_today(), 'YYYY'); n integer;
begin
  perform pg_advisory_xact_lock(hashtext('leafline_invoice_number'));
  pre := coalesce((select value->>'number_prefix' from public.settings where key = 'invoice'), 'LF');
  select coalesce(max(substring(number from '-(\d+)$')::int), 0) + 1 into n
  from public.invoices where number like pre || '-' || yr || '-%';
  return pre || '-' || yr || '-' || lpad(n::text, 4, '0');
end $$;

-- one invoice as the app sees it
create or replace function public.inv_json(i public.invoices, full_row boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', i.id, 'number', i.number, 'status', i.status,
    'overdue', i.status = 'sent' and i.due_date < public.inv_today(),
    'template_id', i.template_id, 'template_name', (select t.name from public.invoice_templates t where t.id = i.template_id),
    'lead_id', i.lead_id, 'deal_id', i.deal_id,
    'client_name', i.client_name, 'client_contact', i.client_contact, 'client_email', i.client_email,
    'client_phone', i.client_phone, 'client_address', i.client_address,
    'issue_date', i.issue_date, 'due_date', i.due_date, 'currency', i.currency,
    'discount_kind', i.discount_kind, 'discount_value', i.discount_value, 'tax_label', i.tax_label, 'tax_rate', i.tax_rate,
    'subtotal', i.subtotal, 'discount_total', i.discount_total, 'tax_total', i.tax_total, 'total', i.total,
    'sent_at', i.sent_at, 'paid_amount', i.paid_amount, 'paid_on', i.paid_on, 'paid_method', i.paid_method, 'paid_ref', i.paid_ref,
    'paid_note', i.paid_note, 'paid_by_name', (select p.display_name from public.profiles p where p.id = i.paid_by),
    'voided_at', i.voided_at, 'void_reason', i.void_reason,
    'created_by', i.created_by, 'created_name', (select p.display_name from public.profiles p where p.id = i.created_by),
    'created_at', i.created_at, 'updated_at', i.updated_at, 'version', i.version, 'item_count', jsonb_array_length(i.items))
  || case when full_row then jsonb_build_object('items', i.items, 'payment_terms', i.payment_terms, 'notes', i.notes, 'terms', i.terms) else '{}'::jsonb end
$$;
revoke all on function public.inv_json(public.invoices, boolean) from public, anon, authenticated;

-- the caller may see this invoice (admin, or they made it)
create or replace function public.inv_mine(i public.invoices) returns boolean
language sql stable security definer set search_path = '' as $$ select public.is_active() and (public.is_admin() or i.created_by = auth.uid()) $$;
revoke all on function public.inv_mine(public.invoices) from public, anon, authenticated;

-- ---------------------------------------------------------------- invoice functions
create or replace function public.inv_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  return jsonb_build_object('today', public.inv_today(), 'admin', public.is_admin(),
    'invoices', coalesce((select jsonb_agg(public.inv_json(i, false) order by i.issue_date desc, i.created_at desc)
                          from public.invoices i where public.inv_mine(i)), '[]'::jsonb));
end $$;

create or replace function public.inv_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare i public.invoices;
begin
  select * into i from public.invoices where id = p_id;
  if not found or not public.inv_mine(i) then raise exception 'That invoice was not found'; end if;
  return public.inv_json(i, true);
end $$;

-- Create (no id) or update (id + version). p_status: 'draft' or 'sent'.
create or replace function public.inv_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices; it jsonb; tot jsonb; st text := coalesce(p->>'status', 'draft'); idt date; ddt date;
        cname text := btrim(coalesce(p->>'client_name', '')); dk text := coalesce(p->>'discount_kind', 'none');
        dv numeric; rate numeric; tid uuid; lid text; did uuid; cur text;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  if st not in ('draft', 'sent') then raise exception 'An invoice can only be saved as a draft or as issued'; end if;
  if cname = '' then raise exception 'Enter the client''s name'; end if;
  if length(cname) > 120 then raise exception 'Keep the client''s name under 120 characters'; end if;
  begin
    idt := coalesce(nullif(p->>'issue_date', '')::date, public.inv_today());
    ddt := nullif(p->>'due_date', '')::date;
    dv := round(coalesce(nullif(p->>'discount_value', '')::numeric, 0), 2);
    rate := round(coalesce(nullif(p->>'tax_rate', '')::numeric, 0), 3);
  exception when others then raise exception 'Check the dates, discount and tax rate';
  end;
  if ddt is null then raise exception 'Pick the date payment is due'; end if;
  if ddt < idt then raise exception 'The due date can''t be before the invoice date'; end if;
  if dk not in ('none', 'percent', 'amount') then raise exception 'That discount type is not valid'; end if;
  if dv < 0 or (dk = 'percent' and dv > 100) then raise exception 'A percent discount must be between 0 and 100'; end if;
  if dk = 'none' then dv := 0; end if;
  if rate < 0 or rate > 30 then raise exception 'The tax rate must be between 0 and 30 percent'; end if;
  cur := coalesce(nullif(p->>'currency', ''), 'CAD');
  if cur not in ('CAD', 'USD') then raise exception 'The currency must be CAD or USD'; end if;
  it := public.inv_items(p->'items');
  if jsonb_array_length(it) = 0 then raise exception 'Add at least one item'; end if;
  tot := public.inv_totals(it, dk, dv, rate);
  tid := nullif(p->>'template_id', '')::uuid; lid := nullif(p->>'lead_id', ''); did := nullif(p->>'deal_id', '')::uuid;
  if tid is not null and not exists (select 1 from public.invoice_templates where id = tid) then tid := null; end if;
  if lid is not null and not exists (select 1 from public.leads where id = lid) then lid := null; end if;
  if did is not null and not exists (select 1 from public.deals where id = did) then did := null; end if;
  if length(coalesce(p->>'client_contact', '')) > 120 or length(coalesce(p->>'client_email', '')) > 160 or length(coalesce(p->>'client_phone', '')) > 40
     or length(coalesce(p->>'client_address', '')) > 400 then raise exception 'Some of the client details are too long'; end if;
  if length(coalesce(p->>'payment_terms', '')) > 2000 or length(coalesce(p->>'notes', '')) > 4000 or length(coalesce(p->>'terms', '')) > 20000
     then raise exception 'The payment terms, notes or terms are too long'; end if;
  if length(coalesce(p->>'tax_label', 'HST')) > 20 then raise exception 'Keep the tax name under 20 characters'; end if;

  if nullif(p->>'id', '') is null then
    insert into public.invoices (number, status, template_id, lead_id, deal_id, client_name, client_contact, client_email, client_phone, client_address,
        issue_date, due_date, currency, items, discount_kind, discount_value, tax_label, tax_rate, subtotal, discount_total, tax_total, total,
        payment_terms, notes, terms, sent_at, created_by)
    values (public.inv_next_number(), st, tid, lid, did, cname, btrim(coalesce(p->>'client_contact', '')), btrim(coalesce(p->>'client_email', '')),
        btrim(coalesce(p->>'client_phone', '')), btrim(coalesce(p->>'client_address', '')), idt, ddt, cur, it, dk, dv,
        btrim(coalesce(p->>'tax_label', 'HST')), rate, (tot->>'subtotal')::numeric, (tot->>'discount')::numeric, (tot->>'tax')::numeric,
        (tot->>'total')::numeric, coalesce(p->>'payment_terms', ''), coalesce(p->>'notes', ''), coalesce(p->>'terms', ''),
        case when st = 'sent' then now() end, auth.uid())
    returning * into i;
  else
    select * into i from public.invoices where id = (p->>'id')::uuid for update;
    if not found or not public.inv_mine(i) then raise exception 'That invoice was not found'; end if;
    if i.status in ('paid', 'void') then raise exception 'A % invoice can''t be edited', i.status; end if;
    if nullif(p->>'version', '') is not null and (p->>'version')::int <> i.version then
      raise exception 'Someone else changed this invoice. Reopen it to see their changes' using errcode = '40001'; end if;
    update public.invoices set status = st, template_id = tid, lead_id = lid, deal_id = did, client_name = cname,
        client_contact = btrim(coalesce(p->>'client_contact', '')), client_email = btrim(coalesce(p->>'client_email', '')),
        client_phone = btrim(coalesce(p->>'client_phone', '')), client_address = btrim(coalesce(p->>'client_address', '')),
        issue_date = idt, due_date = ddt, currency = cur, items = it, discount_kind = dk, discount_value = dv,
        tax_label = btrim(coalesce(p->>'tax_label', 'HST')), tax_rate = rate,
        subtotal = (tot->>'subtotal')::numeric, discount_total = (tot->>'discount')::numeric, tax_total = (tot->>'tax')::numeric, total = (tot->>'total')::numeric,
        payment_terms = coalesce(p->>'payment_terms', ''), notes = coalesce(p->>'notes', ''), terms = coalesce(p->>'terms', ''),
        sent_at = case when st = 'sent' then coalesce(i.sent_at, now()) else null end
    where id = i.id returning * into i;
  end if;
  return public.inv_json(i, true);
end $$;

-- Copy any invoice you can see into a new draft, dated today, with the same number of days to pay.
create or replace function public.inv_duplicate(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices; n public.invoices; t date := public.inv_today();
begin
  select * into i from public.invoices where id = p_id;
  if not found or not public.inv_mine(i) then raise exception 'That invoice was not found'; end if;
  insert into public.invoices (number, status, template_id, lead_id, deal_id, client_name, client_contact, client_email, client_phone, client_address,
      issue_date, due_date, currency, items, discount_kind, discount_value, tax_label, tax_rate, subtotal, discount_total, tax_total, total,
      payment_terms, notes, terms, created_by)
  values (public.inv_next_number(), 'draft', i.template_id, i.lead_id, i.deal_id, i.client_name, i.client_contact, i.client_email, i.client_phone,
      i.client_address, t, t + (i.due_date - i.issue_date), i.currency, i.items, i.discount_kind, i.discount_value, i.tax_label, i.tax_rate,
      i.subtotal, i.discount_total, i.tax_total, i.total, i.payment_terms, i.notes, i.terms, auth.uid())
  returning * into n;
  return public.inv_json(n, true);
end $$;

-- draft <-> issued (creator or admin); void (admin only). Paid invoices go back to issued with inv_unpay first.
create or replace function public.inv_set_status(p_id uuid, p_status text, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices;
begin
  select * into i from public.invoices where id = p_id for update;
  if not found or not public.inv_mine(i) then raise exception 'That invoice was not found'; end if;
  if p_status = 'void' then
    if not public.is_admin() then raise exception 'Only an administrator can void an invoice'; end if;
    if i.status = 'paid' then raise exception 'Mark it unpaid before voiding it'; end if;
    update public.invoices set status = 'void', voided_at = now(), void_reason = nullif(left(btrim(coalesce(p_reason, '')), 200), '') where id = p_id returning * into i;
  elsif p_status in ('draft', 'sent') then
    if i.status = 'paid' then raise exception 'This invoice is paid. Mark it unpaid first'; end if;
    if i.status = 'void' and not public.is_admin() then raise exception 'Only an administrator can restore a voided invoice'; end if;
    update public.invoices set status = p_status, voided_at = null, void_reason = null,
        sent_at = case when p_status = 'sent' then coalesce(sent_at, now()) else null end where id = p_id returning * into i;
  else raise exception 'That status is not valid';
  end if;
  return public.inv_json(i, false);
end $$;

create or replace function public.inv_pay(p_id uuid, p_amount numeric, p_on date, p_method text, p_ref text, p_note text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Only an administrator can mark invoices paid'; end if;
  select * into i from public.invoices where id = p_id for update;
  if not found then raise exception 'That invoice was not found'; end if;
  if i.status = 'void' then raise exception 'A voided invoice can''t be paid'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 10000000 then raise exception 'Enter the amount that was paid'; end if;
  if p_on is null or p_on > public.inv_today() then raise exception 'Pick the day it was paid (not in the future)'; end if;
  if length(coalesce(p_method, '')) > 40 or length(coalesce(p_ref, '')) > 80 or length(coalesce(p_note, '')) > 400 then raise exception 'Some of the payment details are too long'; end if;
  update public.invoices set status = 'paid', sent_at = coalesce(sent_at, now()), paid_amount = round(p_amount, 2), paid_on = p_on,
      paid_method = nullif(btrim(coalesce(p_method, '')), ''), paid_ref = nullif(btrim(coalesce(p_ref, '')), ''),
      paid_note = nullif(btrim(coalesce(p_note, '')), ''), paid_by = auth.uid()
  where id = p_id returning * into i;
  return public.inv_json(i, false);
end $$;

create or replace function public.inv_unpay(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Only an administrator can change a payment'; end if;
  update public.invoices set status = 'sent', paid_amount = null, paid_on = null, paid_method = null, paid_ref = null, paid_note = null, paid_by = null
  where id = p_id and status = 'paid' returning * into i;
  if not found then raise exception 'That invoice is not marked paid'; end if;
  return public.inv_json(i, false);
end $$;

-- Only drafts can be removed (the audit log keeps a copy). Issued invoices are voided instead.
create or replace function public.inv_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.invoices;
begin
  select * into i from public.invoices where id = p_id for update;
  if not found or not public.inv_mine(i) then raise exception 'That invoice was not found'; end if;
  if i.status <> 'draft' then raise exception 'Only drafts can be deleted. Void an issued invoice instead'; end if;
  delete from public.invoices where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- Client suggestions for the invoice form: past invoices you can see, deals and leads matching what you type.
create or replace function public.inv_clients(p_q text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare q text := btrim(coalesce(p_q, '')); pat text;
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if length(q) > 80 then q := left(q, 80); end if;
  pat := '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return coalesce((select jsonb_agg(x) from (
    select * from (
      select distinct on (lower(i.client_name)) 'invoice' as source, i.client_name as name, i.client_contact as contact, i.client_email as email,
             i.client_phone as phone, i.client_address as address, i.lead_id, i.deal_id, i.created_at as at
      from public.invoices i where public.inv_mine(i) and i.client_name ilike pat
      order by lower(i.client_name), i.created_at desc) a
    union all
    select * from (
      select 'deal', d.client, coalesce(nullif(l.owner_name, 'N/A'), ''), coalesce(nullif(l.email, 'N/A'), ''), coalesce(l.phone, ''),
             coalesce(nullif(l.address, 'N/A'), ''), d.lead_id, d.id, d.created_at
      from public.deals d left join public.leads l on l.id = d.lead_id
      where d.client ilike pat order by d.created_at desc limit 15) b
    union all
    select * from (
      select 'lead', l.name, coalesce(nullif(l.owner_name, 'N/A'), ''), coalesce(nullif(l.email, 'N/A'), ''), l.phone,
             coalesce(nullif(l.address, 'N/A'), ''), l.id, null::uuid, l.updated_at
      from public.leads l where q <> '' and l.name ilike pat order by (l.status <> 'none') desc, l.updated_at desc limit 15) c
    limit 40) x), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- template functions
create or replace function public.inv_tpl_list() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'category', t.category, 'summary', t.summary, 'items', t.items,
           'payment_terms', t.payment_terms, 'notes', t.notes, 'terms', t.terms, 'due_days', t.due_days, 'tax_rate', t.tax_rate,
           'source', t.source, 'archived', t.archived, 'sort', t.sort, 'updated_at', t.updated_at, 'version', t.version)
         order by t.archived, t.sort, t.name), '[]'::jsonb)
  from public.invoice_templates t
$$;

create or replace function public.inv_tpl_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t public.invoice_templates; nm text := btrim(coalesce(p->>'name', '')); it jsonb; dd integer; tr numeric;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Only an administrator can change invoice templates'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  if nm = '' or length(nm) > 80 then raise exception 'Give the template a name (up to 80 characters)'; end if;
  it := public.inv_items(coalesce(p->'items', '[]'::jsonb));
  begin
    dd := coalesce(nullif(p->>'due_days', '')::int, 14);
    tr := nullif(p->>'tax_rate', '')::numeric;
  exception when others then raise exception 'Check the days to pay and the tax rate';
  end;
  if dd < 0 or dd > 365 then raise exception 'Days to pay must be between 0 and 365'; end if;
  if tr is not null and (tr < 0 or tr > 30) then raise exception 'The tax rate must be between 0 and 30 percent'; end if;
  if length(coalesce(p->>'category', '')) > 60 or length(coalesce(p->>'summary', '')) > 300 or length(coalesce(p->>'source', '')) > 200
     or length(coalesce(p->>'payment_terms', '')) > 2000 or length(coalesce(p->>'notes', '')) > 4000 or length(coalesce(p->>'terms', '')) > 20000
     then raise exception 'Some of the template text is too long'; end if;
  if nullif(p->>'id', '') is null then
    insert into public.invoice_templates (name, category, summary, items, payment_terms, notes, terms, due_days, tax_rate, source, sort)
    values (nm, btrim(coalesce(p->>'category', '')), btrim(coalesce(p->>'summary', '')), it, coalesce(p->>'payment_terms', ''),
            coalesce(p->>'notes', ''), coalesce(p->>'terms', ''), dd, tr, btrim(coalesce(p->>'source', '')), coalesce(nullif(p->>'sort', '')::int, 0))
    returning * into t;
  else
    update public.invoice_templates set name = nm, category = btrim(coalesce(p->>'category', '')), summary = btrim(coalesce(p->>'summary', '')),
        items = it, payment_terms = coalesce(p->>'payment_terms', ''), notes = coalesce(p->>'notes', ''), terms = coalesce(p->>'terms', ''),
        due_days = dd, tax_rate = tr, source = btrim(coalesce(p->>'source', '')), sort = coalesce(nullif(p->>'sort', '')::int, sort)
    where id = (p->>'id')::uuid returning * into t;
    if not found then raise exception 'That template was not found'; end if;
  end if;
  return jsonb_build_object('id', t.id, 'version', t.version);
end $$;

create or replace function public.inv_tpl_archive(p_id uuid, p_archived boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Only an administrator can change invoice templates'; end if;
  update public.invoice_templates set archived = coalesce(p_archived, true) where id = p_id;
  if not found then raise exception 'That template was not found'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------- permissions
do $$
declare f text;
begin
  foreach f in array array[
    'public.team_cards()', 'public.team_card_set(uuid, text, text, text, text, text)',
    'public.inv_settings()', 'public.inv_settings_set(jsonb)', 'public.inv_list()', 'public.inv_get(uuid)', 'public.inv_save(jsonb)',
    'public.inv_duplicate(uuid)', 'public.inv_set_status(uuid, text, text)', 'public.inv_pay(uuid, numeric, date, text, text, text)',
    'public.inv_unpay(uuid)', 'public.inv_delete(uuid)', 'public.inv_clients(text)', 'public.inv_tpl_list()', 'public.inv_tpl_save(jsonb)',
    'public.inv_tpl_archive(uuid, boolean)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public.inv_next_number()', 'public.inv_items(jsonb)', 'public.inv_totals(jsonb, text, numeric, numeric)', 'public.inv_today()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

-- =================== 20261112000015_reminders.sql ===================
-- Leafline 11.16 - 15th database update: call reminders.
-- From Find Leads (or a business pop-up) you set a reminder for the business you're calling: when to call back, plus a
-- copy of the company details, the owner's name and your call notes at that moment. Reminders are PRIVATE: each person
-- sees and changes only their own (admins get nothing extra). The app shows today's reminders when you open it and
-- notifies you when one is due.
-- Safe to run more than once. Adds one table and four functions; nothing existing is changed or removed.

create table if not exists public.reminders (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references public.profiles(id) on delete cascade default auth.uid(),
  lead_id    text references public.leads(id) on delete set null,
  remind_at  timestamptz not null,
  company    text not null check (length(btrim(company)) between 1 and 120),
  owner_name text not null default '' check (length(owner_name) <= 120),
  phone      text not null default '' check (length(phone) <= 40),
  address    text not null default '' check (length(address) <= 300),
  website    text not null default '' check (length(website) <= 300),
  btype      text not null default '' check (length(btype) <= 80),
  notes      text not null default '' check (length(notes) <= 4000),
  done_at    timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists reminders_owner_at_idx on public.reminders (owner_id, remind_at);
alter table public.reminders enable row level security;

-- Your own reminders only, and only while your account is active.
drop policy if exists reminders_own on public.reminders;
create policy reminders_own on public.reminders for all to authenticated
  using (owner_id = auth.uid() and public.is_active()) with check (owner_id = auth.uid() and public.is_active());

-- All functions run as the caller (security invoker), so the policy above always applies.
create or replace function public.rem_list() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(r) - 'owner_id' order by r.remind_at), '[]'::jsonb)
  from public.reminders r
  where r.owner_id = auth.uid() and (r.done_at is null or r.done_at > now() - interval '30 days')
$$;

-- Create (no id) or change (id). Everything about the business is a copy, so it stays readable if the lead changes.
create or replace function public.rem_save(p jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare r public.reminders; at timestamptz; co text := btrim(coalesce(p->>'company', '')); lid text := nullif(p->>'lead_id', '');
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  if coalesce(p->>'remind_at', '') !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}' then raise exception 'Pick a date and time for the reminder'; end if;
  begin at := (p->>'remind_at')::timestamptz; exception when others then raise exception 'Pick a date and time for the reminder'; end;
  if at is null then raise exception 'Pick a date and time for the reminder'; end if;
  if co = '' or length(co) > 120 then raise exception 'The business name is missing'; end if;
  if lid is not null and not exists (select 1 from public.leads where id = lid) then lid := null; end if;
  if length(coalesce(p->>'notes', '')) > 4000 then raise exception 'Keep the notes under 4000 characters'; end if;
  if length(coalesce(p->>'owner_name', '')) > 120 or length(coalesce(p->>'phone', '')) > 40 or length(coalesce(p->>'address', '')) > 300
     or length(coalesce(p->>'website', '')) > 300 or length(coalesce(p->>'btype', '')) > 80 then raise exception 'Some of the details are too long'; end if;
  if nullif(p->>'id', '') is null then
    insert into public.reminders (owner_id, lead_id, remind_at, company, owner_name, phone, address, website, btype, notes)
    values (auth.uid(), lid, at, co, btrim(coalesce(p->>'owner_name', '')), btrim(coalesce(p->>'phone', '')), btrim(coalesce(p->>'address', '')),
            btrim(coalesce(p->>'website', '')), btrim(coalesce(p->>'btype', '')), coalesce(p->>'notes', ''))
    returning * into r;
  else
    update public.reminders set remind_at = at, company = co, lead_id = lid, owner_name = btrim(coalesce(p->>'owner_name', '')),
        phone = btrim(coalesce(p->>'phone', '')), address = btrim(coalesce(p->>'address', '')), website = btrim(coalesce(p->>'website', '')),
        btype = btrim(coalesce(p->>'btype', '')), notes = coalesce(p->>'notes', ''), done_at = null, updated_at = now()
    where id = (p->>'id')::uuid and owner_id = auth.uid() returning * into r;
    if not found then raise exception 'That reminder was not found'; end if;
  end if;
  return to_jsonb(r) - 'owner_id';
end $$;

-- Done / not done, or move it to a new time (snooze).
create or replace function public.rem_done(p_id uuid, p_done boolean) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare r public.reminders;
begin
  update public.reminders set done_at = case when coalesce(p_done, true) then now() end, updated_at = now()
  where id = p_id and owner_id = auth.uid() returning * into r;
  if not found then raise exception 'That reminder was not found'; end if;
  return to_jsonb(r) - 'owner_id';
end $$;

create or replace function public.rem_snooze(p_id uuid, p_at timestamptz) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare r public.reminders;
begin
  if p_at is null then raise exception 'Pick a new time'; end if;
  update public.reminders set remind_at = p_at, done_at = null, updated_at = now()
  where id = p_id and owner_id = auth.uid() returning * into r;
  if not found then raise exception 'That reminder was not found'; end if;
  return to_jsonb(r) - 'owner_id';
end $$;

create or replace function public.rem_delete(p_id uuid) returns jsonb
language plpgsql security invoker set search_path = '' as $$
begin
  delete from public.reminders where id = p_id and owner_id = auth.uid();
  if not found then raise exception 'That reminder was already removed'; end if;
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.rem_list()', 'public.rem_save(jsonb)', 'public.rem_done(uuid, boolean)', 'public.rem_snooze(uuid, timestamptz)', 'public.rem_delete(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- =================== 20261113000016_deal_splits.sql ===================
-- 16th update (Leafline 11.18): profit splits. Safe to run more than once. Nothing existing is changed or removed.
-- When a payment is confirmed, its money can be split between teammates by percent (e.g. Omar 60%, Jay 40%).
--   * A split is kept for that one payment (pay_key "YYYY-MM-DD:upfront" / "YYYY-MM-DD:monthly"), and also as the
--     deal's default (pay_key ''), which every later payment of that deal follows until someone changes it.
--   * With no split, a payment counts 100% for the person the deal is credited to (as before).
--   * Everyone signed in can read splits (the leaderboard needs them). Nobody can write the table directly:
--     only deal_split_set() below, which checks the rules.
-- Who may set a split: an admin, or the person the deal is credited to.

create table if not exists public.deal_splits (
  deal_id    uuid not null references public.deals(id) on delete cascade,
  pay_key    text not null default '' check (pay_key ~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}:(upfront|monthly))?$'),
  shares     jsonb not null check (jsonb_typeof(shares) = 'array' and jsonb_array_length(shares) between 1 and 8),
  updated_by uuid references public.profiles(id) on delete set null default auth.uid(),
  updated_at timestamptz not null default now(),
  primary key (deal_id, pay_key)
);
alter table public.deal_splits enable row level security;
drop policy if exists deal_splits_read on public.deal_splits;
create policy deal_splits_read on public.deal_splits for select to authenticated using (public.is_active());
-- no insert/update/delete policies: writes only through deal_split_set()

-- p_shares: [{"id": "<teammate uuid>", "pct": 60}, {"id": "...", "pct": 40}]   (1 to 8 people, adds up to exactly 100)
-- p_key:    the payment ("YYYY-MM-DD:upfront" or "YYYY-MM-DD:monthly"), or '' for the deal's default only
-- p_default: also make this the deal's default (later payments follow it)
create or replace function public.deal_split_set(p_deal uuid, p_key text, p_shares jsonb, p_default boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); d record; s jsonb; clean jsonb := '[]'::jsonb; total numeric := 0; pct numeric;
        pid uuid; seen uuid[] := '{}'; nm text; who_me text; names text := '';
begin
  if me is null or not public.is_active() then raise exception 'Sign in first'; end if;
  select id, client, owner_id into d from public.deals where id = p_deal;
  if not found then raise exception 'That deal was not found'; end if;
  if not (public.is_admin() or d.owner_id = me) then
    raise exception 'Only an admin or the person this deal is credited to can split it';
  end if;
  p_key := coalesce(p_key, '');
  if p_key !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}:(upfront|monthly))?$' then raise exception 'That payment is not valid'; end if;
  if jsonb_typeof(p_shares) is distinct from 'array' or jsonb_array_length(p_shares) not between 1 and 8 then
    raise exception 'Split it between 1 and 8 people';
  end if;
  for s in select * from jsonb_array_elements(p_shares) loop
    begin
      pid := (s->>'id')::uuid; pct := (s->>'pct')::numeric;
    exception when others then raise exception 'Each part needs a teammate and a percent';
    end;
    if pid is null or pct is null then raise exception 'Each part needs a teammate and a percent'; end if;
    if pct <= 0 or pct > 100 or pct <> round(pct, 2) then raise exception 'Each percent must be more than 0 and at most 100 (up to 2 decimals)'; end if;
    if pid = any(seen) then raise exception 'Each teammate can only be in the split once'; end if;
    select display_name into nm from public.profiles where id = pid and active;
    if nm is null then raise exception 'Pick active teammates only'; end if;
    seen := seen || pid; total := total + pct;
    clean := clean || jsonb_build_array(jsonb_build_object('id', pid, 'pct', pct));
    names := names || case when names = '' then '' else ', ' end || nm || ' ' || (case when pct = trunc(pct) then trunc(pct)::text else rtrim(rtrim(pct::text, '0'), '.') end) || '%';
  end loop;
  if total <> 100 then raise exception 'The percents must add up to 100 (they add up to %)', total; end if;
  if p_key <> '' then
    insert into public.deal_splits (deal_id, pay_key, shares, updated_by) values (p_deal, p_key, clean, me)
    on conflict (deal_id, pay_key) do update set shares = excluded.shares, updated_by = me, updated_at = now();
  end if;
  if p_key = '' or coalesce(p_default, true) then
    insert into public.deal_splits (deal_id, pay_key, shares, updated_by) values (p_deal, '', clean, me)
    on conflict (deal_id, pay_key) do update set shares = excluded.shares, updated_by = me, updated_at = now();
  end if;
  select display_name into who_me from public.profiles where id = me;
  insert into public.activity(employee_id, kind, summary, ref_table, ref_id)
  values (me, 'credit', who_me || ' split ' || d.client || ': ' || names, 'deals', p_deal::text);   -- percents only, never amounts
  return jsonb_build_object('ok', true, 'deal_id', p_deal, 'pay_key', p_key, 'shares', clean);
end $$;
revoke all on function public.deal_split_set(uuid, text, jsonb, boolean) from public;
grant execute on function public.deal_split_set(uuid, text, jsonb, boolean) to authenticated;

-- changes to splits are kept in the audit log like every other table
drop trigger if exists audit_deal_splits on public.deal_splits;
create trigger audit_deal_splits after insert or update or delete on public.deal_splits for each row execute function public.audit_row();

-- =================== 20261116000017_pipeline_health.sql ===================
-- 17th update (Leafline 11.19): pipeline, duplicate / do-not-call warnings, and the admin health page.
-- Safe to run more than once. Nothing existing is changed or removed.
--   * lead_stages: where a business sits on the Pipeline when someone moves it by hand (Proposal sent, Won, ...).
--     Without a row, the app works the stage out from the call result, as before. Everyone signed in can read and
--     move cards (the pipeline is shared work); writes go through lead_stage_set() and show in Activity.
--   * lead_guard(): for a list of businesses, the latest call by a teammate in the last 14 days and the latest
--     "not interested" (call log or the business's result). Read-only; runs as the caller.
--   * app_status + me_status_report(): each app reports its version and sync state. Only admins (and the person
--     themselves) can read it. team_health() gives admins that list plus which database updates have been run.

-- ---------------------------------------------------------------- pipeline stages
create table if not exists public.lead_stages (
  lead_id    text primary key references public.leads(id) on delete cascade,
  stage      text not null check (stage in ('called','interested','meeting','proposal','won','lost')),
  updated_by uuid references public.profiles(id) on delete set null default auth.uid(),
  updated_at timestamptz not null default now()
);
alter table public.lead_stages enable row level security;
drop policy if exists lead_stages_read on public.lead_stages;
create policy lead_stages_read on public.lead_stages for select to authenticated using (public.is_active());
-- no insert/update/delete policies: writes only through lead_stage_set()

create or replace function public.lead_stage_list() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('lead_id', s.lead_id, 'stage', s.stage, 'updated_by', s.updated_by, 'updated_at', s.updated_at)), '[]'::jsonb)
  from public.lead_stages s
$$;

-- p_stage: called | interested | meeting | proposal | won | lost, or '' to go back to the automatic stage
create or replace function public.lead_stage_set(p_lead text, p_stage text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); nm text; who text; lbl text;
begin
  if me is null or not public.is_active() then raise exception 'Sign in first'; end if;
  select name into nm from public.leads where id = p_lead;
  if nm is null then raise exception 'That business was not found'; end if;
  p_stage := coalesce(p_stage, '');
  if p_stage = '' then
    delete from public.lead_stages where lead_id = p_lead;
    return jsonb_build_object('ok', true, 'lead_id', p_lead, 'stage', null);
  end if;
  lbl := case p_stage when 'called' then 'Called' when 'interested' then 'Interested' when 'meeting' then 'Meeting'
                      when 'proposal' then 'Proposal sent' when 'won' then 'Won' when 'lost' then 'Lost' end;
  if lbl is null then raise exception 'That stage is not valid'; end if;
  insert into public.lead_stages (lead_id, stage, updated_by) values (p_lead, p_stage, me)
  on conflict (lead_id) do update set stage = excluded.stage, updated_by = me, updated_at = now();
  select display_name into who from public.profiles where id = me;
  insert into public.activity(employee_id, kind, summary, ref_table, ref_id)
  values (me, 'pipeline', who || ' moved ' || nm || ' to ' || lbl, 'leads', p_lead);
  return jsonb_build_object('ok', true, 'lead_id', p_lead, 'stage', p_stage);
end $$;
revoke all on function public.lead_stage_set(text, text) from public;
grant execute on function public.lead_stage_set(text, text) to authenticated;
drop trigger if exists audit_lead_stages on public.lead_stages;
create trigger audit_lead_stages after insert or update or delete on public.lead_stages for each row execute function public.audit_row();

-- ---------------------------------------------------------------- duplicate / do-not-call guard
create index if not exists call_log_lead_idx on public.call_log (lead_id);
create index if not exists call_log_phone_key_idx on public.call_log ((right(regexp_replace(coalesce(phone, ''), '\D', '', 'g'), 10)));

-- p_leads: [{"id": "<lead id>", "key": "<last 10 digits of the phone>"}]  (up to 300)
create or replace function public.lead_guard(p_leads jsonb) returns jsonb
language sql stable security invoker set search_path = '' as $$
  with q as (
    select x->>'id' as id, nullif(right(regexp_replace(coalesce(x->>'key', ''), '\D', '', 'g'), 10), '') as k
    from jsonb_array_elements(case when jsonb_typeof(p_leads) = 'array' then p_leads else '[]'::jsonb end) with ordinality as t(x, n)
    where n <= 300
  ), hits as (
    select q.id, c.started_at, c.outcome, c.employee_id from q join public.call_log c on c.lead_id = q.id
    where c.started_at > now() - interval '365 days'
    union
    select q.id, c.started_at, c.outcome, c.employee_id from q join public.call_log c
      on q.k is not null and length(q.k) >= 7 and right(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g'), 10) = q.k
    where c.started_at > now() - interval '365 days'
  ), recent as (
    select distinct on (id) id, started_at, outcome, employee_id from hits
    where employee_id is distinct from auth.uid() and started_at > now() - interval '14 days'
    order by id, started_at desc
  ), dnc as (
    select distinct on (id) id, at, who from (
      select id, started_at as at, employee_id as who from hits where outcome = 'not_interested'
      union all
      select q.id, coalesce(l.called_at, l.updated_at), l.called_by from q join public.leads l on l.id = q.id where l.status = 'red'
    ) z order by id, at desc nulls last
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', q.id,
      'last_at', r.started_at, 'last_outcome', r.outcome, 'last_by', r.employee_id, 'last_name', pr.display_name,
      'dnc_at', d.at, 'dnc_by', d.who, 'dnc_name', pd.display_name)), '[]'::jsonb)
  from q
  left join recent r on r.id = q.id left join public.profiles pr on pr.id = r.employee_id
  left join dnc d on d.id = q.id left join public.profiles pd on pd.id = d.who
  where r.id is not null or d.id is not null
$$;

-- ---------------------------------------------------------------- app status + admin health page
create table if not exists public.app_status (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  version     text not null default '' check (length(version) <= 40),
  platform    text not null default '' check (length(platform) <= 40),
  sync_state  text not null default '' check (length(sync_state) <= 40),
  pending     integer not null default 0 check (pending >= 0),
  last_error  text not null default '' check (length(last_error) <= 300),
  updated_at  timestamptz not null default now()
);
alter table public.app_status enable row level security;
drop policy if exists app_status_read on public.app_status;
create policy app_status_read on public.app_status for select to authenticated
  using (public.is_active() and (user_id = auth.uid() or public.is_admin()));
-- no insert/update/delete policies: writes only through me_status_report()

create or replace function public.me_status_report(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Nothing to report'; end if;
  insert into public.app_status (user_id, version, platform, sync_state, pending, last_error, updated_at)
  values (me, left(coalesce(p->>'version', ''), 40), left(coalesce(p->>'platform', ''), 40), left(coalesce(p->>'sync_state', ''), 40),
          greatest(0, least(1000000, coalesce((p->>'pending')::integer, 0))), left(coalesce(p->>'last_error', ''), 300), now())
  on conflict (user_id) do update set version = excluded.version, platform = excluded.platform, sync_state = excluded.sync_state,
    pending = excluded.pending, last_error = excluded.last_error, updated_at = now();
  return jsonb_build_object('ok', true);
exception when invalid_text_representation or numeric_value_out_of_range then
  raise exception 'Pending must be a number';
end $$;
revoke all on function public.me_status_report(jsonb) from public;
grant execute on function public.me_status_report(jsonb) to authenticated;

create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare col boolean; tab boolean; u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;

-- =================== 20261117000018_email_drafts.sql ===================
-- Leafline 11.20: the email writer (18th database update). Safe to run more than once. Nothing existing is changed or removed
-- (team_health() is replaced so it also reports this update).
--   * The emails themselves are written by the Supabase Edge Function "email-draft", which holds the AI key as a secret.
--     The app never sees that key.
--   * email_quota_take(): the function calls this AS THE PERSON WHO ASKED (their own sign-in), before every email. It checks
--     they are signed in and active, and keeps each person to EMAIL_DAILY_LIMIT emails in 24 hours (so a lost laptop or a
--     loop can't run up the AI bill). Only the time and the business id are kept, never the email itself, for 30 days.

-- ---------------------------------------------------------------- usage log
create table if not exists public.email_drafts (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  lead_id     text not null default '' check (length(lead_id) <= 80),
  created_at  timestamptz not null default now()
);
create index if not exists email_drafts_user_idx on public.email_drafts (user_id, created_at desc);
alter table public.email_drafts enable row level security;
drop policy if exists email_drafts_read on public.email_drafts;
create policy email_drafts_read on public.email_drafts for select to authenticated
  using (public.is_active() and (user_id = auth.uid() or public.is_admin()));
-- no insert/update/delete policies: rows are only added by email_quota_take()

create or replace function public.email_quota_take(p_lead text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); n integer; lim constant integer := 150;   -- EMAIL_DAILY_LIMIT
begin
  if me is null or not public.is_active() then
    return jsonb_build_object('ok', false, 'error', 'Sign in first.');
  end if;
  perform pg_advisory_xact_lock(hashtext('email_quota:' || me::text));   -- two clicks at once can't both slip past the limit
  delete from public.email_drafts where user_id = me and created_at < now() - interval '30 days';
  select count(*) into n from public.email_drafts where user_id = me and created_at > now() - interval '24 hours';
  if n >= lim then
    return jsonb_build_object('ok', false, 'limit_reached', true, 'used', n, 'limit', lim,
      'error', 'You''ve written ' || lim || ' emails in the last 24 hours, the most allowed. Try again later.');
  end if;
  insert into public.email_drafts (user_id, lead_id) values (me, left(coalesce(p_lead, ''), 80));
  return jsonb_build_object('ok', true, 'used', n + 1, 'limit', lim);
end $$;
revoke all on function public.email_quota_take(text) from public;
grant execute on function public.email_quota_take(text) to authenticated;

-- ---------------------------------------------------------------- System health also reports update 18
create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', to_regclass('public.lead_stages') is not null,
    '18', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;

-- =================== 20261118000019_clients.sql ===================
-- Leafline 12.0 - 19th database update: clients.
-- One place for every business you work for: who they are, how to reach them, who on the team looks after them, their
-- status, tags and priority, and a timeline of notes and changes.
--
-- What it does NOT do is copy money. A client's services ARE its deals (price, upfront, monthly, months), its payment
-- history IS those deals' confirmed payments, and its invoices are the invoices that point at those deals (or its lead).
-- client_deals only says which deals belong to which client, so a payment confirmed anywhere in the app shows up on the
-- client straight away and nothing can drift apart.
--
-- Everyone on the team (active accounts) can see and edit clients, the same as deals today. Only admins can delete a
-- client, the same as deals; deleting a client never deletes its deals or invoices, they are only unlinked.
-- All writes go through the functions below, which check the caller and the values. team_health() is replaced so it
-- also reports this update.
-- Safe to run more than once. Adds three tables and some functions; nothing existing is changed or removed.

create table if not exists public.clients (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(btrim(name)) between 1 and 120),
  company     text not null default '' check (length(company) <= 120),
  contact     text not null default '' check (length(contact) <= 120),
  phone       text not null default '' check (length(phone) <= 40),
  email       text not null default '' check (length(email) <= 160),
  address     text not null default '' check (length(address) <= 300),
  website     text not null default '' check (length(website) <= 300),
  status      text not null default 'active' check (status in ('active', 'pending', 'inactive', 'completed')),
  priority    text not null default 'normal' check (priority in ('low', 'normal', 'high')),
  tags        text[] not null default '{}' check (cardinality(tags) <= 12),
  team        jsonb not null default '[]' check (jsonb_typeof(team) = 'array' and jsonb_array_length(team) <= 8),
  notes       text not null default '' check (length(notes) <= 4000),
  start_date  date,
  next_date   date,
  next_label  text not null default '' check (length(next_label) <= 80),
  lead_id     text references public.leads(id) on delete set null,
  archived_at timestamptz,
  created_by  uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at  timestamptz not null default now(),
  updated_by  uuid references public.profiles(id) on delete set null,
  updated_at  timestamptz not null default now()
);
create index if not exists clients_name_idx on public.clients (lower(name));

-- which deals (services) belong to which client; a deal belongs to at most one client
create table if not exists public.client_deals (
  deal_id    uuid primary key references public.deals(id) on delete cascade,
  client_id  uuid not null references public.clients(id) on delete cascade,
  linked_by  uuid references public.profiles(id) on delete set null default auth.uid(),
  linked_at  timestamptz not null default now()
);
create index if not exists client_deals_client_idx on public.client_deals (client_id);

-- the client's timeline: notes, calls, meetings, updates, and changes the app writes itself
create table if not exists public.client_events (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients(id) on delete cascade,
  kind       text not null check (kind in ('note', 'call', 'meeting', 'update', 'change')),
  body       text not null check (length(btrim(body)) between 1 and 4000),
  created_by uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists client_events_client_idx on public.client_events (client_id, created_at desc);

alter table public.clients enable row level security;
alter table public.client_deals enable row level security;
alter table public.client_events enable row level security;
drop policy if exists clients_read on public.clients;
create policy clients_read on public.clients for select to authenticated using (public.is_active());
drop policy if exists client_deals_read on public.client_deals;
create policy client_deals_read on public.client_deals for select to authenticated using (public.is_active());
drop policy if exists client_events_read on public.client_events;
create policy client_events_read on public.client_events for select to authenticated using (public.is_active());
-- no insert/update/delete policies: writes only through the functions below

-- ---------------------------------------------------------------- helpers
create or replace function public.cli_json(c public.clients) returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(c) || jsonb_build_object(
    'deal_ids', coalesce((select jsonb_agg(cd.deal_id order by cd.linked_at) from public.client_deals cd where cd.client_id = c.id), '[]'::jsonb),
    'events', (select count(*) from public.client_events e where e.client_id = c.id),
    'last_event_at', (select max(e.created_at) from public.client_events e where e.client_id = c.id),
    'created_name', (select p.display_name from public.profiles p where p.id = c.created_by))
$$;

create or replace function public.cli_log(p_client uuid, p_kind text, p_body text) returns void
language sql security definer set search_path = '' as $$
  insert into public.client_events (client_id, kind, body, created_by) values (p_client, p_kind, left(p_body, 4000), auth.uid())
$$;

create or replace function public.cli_check() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
end $$;

-- ---------------------------------------------------------------- reading
create or replace function public.cli_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.cli_check();
  return jsonb_build_object('admin', public.is_admin(),
    'clients', coalesce((select jsonb_agg(public.cli_json(c) order by c.archived_at nulls first, lower(c.name)) from public.clients c), '[]'::jsonb));
end $$;

create or replace function public.cli_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clients;
begin
  perform public.cli_check();
  select * into c from public.clients where id = p_id;
  if not found then raise exception 'That client was not found'; end if;
  return public.cli_json(c) || jsonb_build_object('timeline', coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'body', e.body, 'created_at', e.created_at, 'created_by', e.created_by,
                                        'created_name', p.display_name) order by e.created_at desc)
    from (select * from public.client_events where client_id = p_id order by created_at desc limit 300) e
    left join public.profiles p on p.id = e.created_by), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- saving
-- Create (no id) or change (id). Returns the saved client.
create or replace function public.cli_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); c public.clients; old public.clients; nm text := btrim(coalesce(p->>'name', ''));
        st text := coalesce(nullif(p->>'status', ''), 'active'); pr text := coalesce(nullif(p->>'priority', ''), 'normal');
        tg text[] := '{}'; tm jsonb := '[]'::jsonb; t jsonb; tid uuid; lid text := nullif(p->>'lead_id', '');
        sd date; nd date; em text := btrim(coalesce(p->>'email', ''));
begin
  perform public.cli_check();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  if nm = '' then raise exception 'Type the client''s name'; end if;
  if length(nm) > 120 then raise exception 'Keep the name under 120 characters'; end if;
  if st not in ('active', 'pending', 'inactive', 'completed') then raise exception 'Pick a status'; end if;
  if pr not in ('low', 'normal', 'high') then raise exception 'Pick a priority'; end if;
  if em <> '' and em !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then raise exception 'That email doesn''t look right'; end if;
  if length(coalesce(p->>'company', '')) > 120 or length(coalesce(p->>'contact', '')) > 120 or length(coalesce(p->>'phone', '')) > 40
     or length(em) > 160 or length(coalesce(p->>'address', '')) > 300 or length(coalesce(p->>'website', '')) > 300
     or length(coalesce(p->>'next_label', '')) > 80 then raise exception 'Some of the details are too long'; end if;
  if length(coalesce(p->>'notes', '')) > 4000 then raise exception 'Keep the notes under 4000 characters'; end if;
  if jsonb_typeof(p->'tags') = 'array' then
    select coalesce(array_agg(distinct x), '{}') into tg from (
      select left(btrim(v), 30) x from jsonb_array_elements_text(p->'tags') v where btrim(v) <> '') s;
    if cardinality(tg) > 12 then raise exception 'Up to 12 tags'; end if;
  end if;
  if jsonb_typeof(p->'team') = 'array' then
    for t in select * from jsonb_array_elements(p->'team') loop
      begin tid := (t->>'id')::uuid; exception when others then raise exception 'Pick teammates from the list'; end;
      if not exists (select 1 from public.profiles where id = tid) then raise exception 'Pick teammates from the list'; end if;
      if tm @> jsonb_build_array(jsonb_build_object('id', tid)) then continue; end if;
      tm := tm || jsonb_build_array(jsonb_build_object('id', tid, 'role', left(btrim(coalesce(t->>'role', '')), 80)));
    end loop;
    if jsonb_array_length(tm) > 8 then raise exception 'Up to 8 teammates'; end if;
  end if;
  begin sd := nullif(p->>'start_date', '')::date; nd := nullif(p->>'next_date', '')::date;
  exception when others then raise exception 'One of the dates doesn''t look right'; end;
  if lid is not null and not exists (select 1 from public.leads where id = lid) then lid := null; end if;

  if nullif(p->>'id', '') is null then
    insert into public.clients (name, company, contact, phone, email, address, website, status, priority, tags, team, notes,
                                start_date, next_date, next_label, lead_id, created_by, updated_by)
    values (nm, btrim(coalesce(p->>'company', '')), btrim(coalesce(p->>'contact', '')), btrim(coalesce(p->>'phone', '')), em,
            btrim(coalesce(p->>'address', '')), btrim(coalesce(p->>'website', '')), st, pr, tg, tm, coalesce(p->>'notes', ''),
            coalesce(sd, current_date), nd, btrim(coalesce(p->>'next_label', '')), lid, me, me)
    returning * into c;
    perform public.cli_log(c.id, 'change', 'Client added');
  else
    select * into old from public.clients where id = (p->>'id')::uuid for update;
    if not found then raise exception 'That client was not found'; end if;
    update public.clients set name = nm, company = btrim(coalesce(p->>'company', '')), contact = btrim(coalesce(p->>'contact', '')),
        phone = btrim(coalesce(p->>'phone', '')), email = em, address = btrim(coalesce(p->>'address', '')),
        website = btrim(coalesce(p->>'website', '')), status = st, priority = pr, tags = tg, team = tm, notes = coalesce(p->>'notes', ''),
        start_date = sd, next_date = nd, next_label = btrim(coalesce(p->>'next_label', '')), lead_id = lid,
        updated_by = me, updated_at = now()
    where id = old.id returning * into c;
    if old.status is distinct from c.status then perform public.cli_log(c.id, 'change', 'Status: ' || old.status || ' → ' || c.status); end if;
    if old.priority is distinct from c.priority then perform public.cli_log(c.id, 'change', 'Priority: ' || old.priority || ' → ' || c.priority); end if;
    if old.team is distinct from c.team then perform public.cli_log(c.id, 'change', 'Team changed'); end if;
  end if;
  return public.cli_json(c);
end $$;

create or replace function public.cli_archive(p_id uuid, p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.clients;
begin
  perform public.cli_check();
  update public.clients set archived_at = case when coalesce(p_on, true) then coalesce(archived_at, now()) end,
         updated_by = auth.uid(), updated_at = now()
  where id = p_id returning * into c;
  if not found then raise exception 'That client was not found'; end if;
  perform public.cli_log(c.id, 'change', case when coalesce(p_on, true) then 'Archived' else 'Reactivated' end);
  return public.cli_json(c);
end $$;

-- Admins only. The client, its timeline and its links go; its deals and invoices stay (they are only unlinked).
create or replace function public.cli_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cli_check();
  if not public.is_admin() then raise exception 'Only an admin can delete a client. You can archive it instead.'; end if;
  delete from public.clients where id = p_id;
  if not found then raise exception 'That client was already removed'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- Add a deal (service) to a client, or take it off (p_on false). Moving a deal from another client is allowed and logged.
create or replace function public.cli_link(p_client uuid, p_deal uuid, p_on boolean default true) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d public.deals; prev uuid; c public.clients;
begin
  perform public.cli_check();
  select * into c from public.clients where id = p_client;
  if not found then raise exception 'That client was not found'; end if;
  select * into d from public.deals where id = p_deal;
  if not found then raise exception 'That deal was not found. If you just added it, wait for it to sync and try again.'; end if;
  select client_id into prev from public.client_deals where deal_id = p_deal;
  if coalesce(p_on, true) then
    if prev = p_client then return public.cli_json(c); end if;
    insert into public.client_deals (deal_id, client_id, linked_by) values (p_deal, p_client, auth.uid())
    on conflict (deal_id) do update set client_id = excluded.client_id, linked_by = excluded.linked_by, linked_at = now();
    perform public.cli_log(p_client, 'change', 'Service added: ' || d.client);
    if prev is not null then perform public.cli_log(prev, 'change', 'Service moved to ' || c.name || ': ' || d.client); end if;
  else
    delete from public.client_deals where deal_id = p_deal and client_id = p_client;
    if found then perform public.cli_log(p_client, 'change', 'Service removed: ' || d.client); end if;
  end if;
  update public.clients set updated_at = now(), updated_by = auth.uid() where id = p_client returning * into c;
  return public.cli_json(c);
end $$;

-- A note, call, meeting or update on the client's timeline.
create or replace function public.cli_note(p_client uuid, p_kind text, p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.client_events;
begin
  perform public.cli_check();
  if coalesce(p_kind, '') not in ('note', 'call', 'meeting', 'update') then raise exception 'Pick what kind of entry this is'; end if;
  if length(btrim(coalesce(p_body, ''))) = 0 then raise exception 'Write something first'; end if;
  if length(p_body) > 4000 then raise exception 'Keep it under 4000 characters'; end if;
  if not exists (select 1 from public.clients where id = p_client) then raise exception 'That client was not found'; end if;
  insert into public.client_events (client_id, kind, body, created_by) values (p_client, p_kind, btrim(p_body), auth.uid()) returning * into e;
  update public.clients set updated_at = now() where id = p_client;
  return to_jsonb(e);
end $$;

-- Your own timeline entries, or any if you're an admin. Entries the app wrote itself ('change') stay.
create or replace function public.cli_note_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cli_check();
  delete from public.client_events where id = p_id and kind <> 'change' and (created_by = auth.uid() or public.is_admin());
  if not found then raise exception 'You can only remove your own notes'; end if;
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.cli_json(public.clients)', 'public.cli_log(uuid, text, text)', 'public.cli_check()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.cli_list()', 'public.cli_get(uuid)', 'public.cli_save(jsonb)', 'public.cli_archive(uuid, boolean)',
                           'public.cli_delete(uuid)', 'public.cli_link(uuid, uuid, boolean)', 'public.cli_note(uuid, text, text)',
                           'public.cli_note_delete(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- health check reports update 19
create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', to_regclass('public.lead_stages') is not null,
    '18', to_regclass('public.email_drafts') is not null,
    '19', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;

-- =================== 20261126000020_avatar_sig.sql ===================
-- Leafline 12.0.1 - 20th database update: a fingerprint of each person's profile picture.
-- Pictures are stored inside profiles (up to 60 KB each). Re-downloading everyone's picture every minute used up the
-- free plan's monthly download allowance. With this column the app downloads only a tiny fingerprint (32 characters)
-- and fetches a picture again only when that person actually changed it. Until it is run, the app refreshes
-- pictures every 30 minutes instead.
-- Safe to run more than once. Adds one computed column (the database fills it in itself); nothing existing changes.

alter table public.profiles add column if not exists avatar_sig text generated always as (md5(coalesce(avatar, ''))) stored;

-- ---------------------------------------------------------------- health check reports update 20
create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', to_regclass('public.lead_stages') is not null,
    '18', to_regclass('public.email_drafts') is not null,
    '19', to_regclass('public.clients') is not null,
    '20', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;

-- =================== 20261221000021_niches.sql ===================
-- Leafline 12.2 - 21st database update: niche ideas.
-- A shared board where the team writes down niches (kinds of businesses) we could focus on: what we would do for them,
-- why it could work, the details (prices, competitors, research), what to type in Find Leads, and where the idea stands.
-- Teammates can add comments under each idea instead of rewriting someone else's text.
--
-- Everyone on the team (active accounts) can see, add and edit ideas. An idea can be deleted by the person who added it or
-- by an admin. Comments can be removed by the person who wrote them or by an admin.
-- All writes go through the functions below, which check the caller and the values (RLS stays on, no direct writes).
-- Saving checks the idea wasn't changed by someone else in the meantime, so nobody's text is overwritten by accident.
-- team_health() is replaced so it also reports this update.
-- Safe to run more than once. Adds two tables and some functions; nothing existing is changed or removed.

create table if not exists public.niches (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (length(btrim(name)) between 1 and 80),
  status       text not null default 'idea' check (status in ('idea', 'researching', 'testing', 'active', 'dropped')),
  pitch        text not null default '' check (length(pitch) <= 300),
  plan         text not null default '' check (length(plan) <= 8000),
  details      text not null default '' check (length(details) <= 8000),
  search_terms text not null default '' check (length(search_terms) <= 200),
  tags         text[] not null default '{}' check (cardinality(tags) <= 12),
  created_by   uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at   timestamptz not null default now(),
  updated_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now()
);
create index if not exists niches_updated_idx on public.niches (updated_at desc);

create table if not exists public.niche_comments (
  id         uuid primary key default gen_random_uuid(),
  niche_id   uuid not null references public.niches(id) on delete cascade,
  body       text not null check (length(btrim(body)) between 1 and 2000),
  created_by uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists niche_comments_niche_idx on public.niche_comments (niche_id, created_at);

alter table public.niches enable row level security;
alter table public.niche_comments enable row level security;
drop policy if exists niches_read on public.niches;
create policy niches_read on public.niches for select to authenticated using (public.is_active());
drop policy if exists niche_comments_read on public.niche_comments;
create policy niche_comments_read on public.niche_comments for select to authenticated using (public.is_active());
-- no insert/update/delete policies: writes only through the functions below

-- ---------------------------------------------------------------- helpers
create or replace function public.niche_check() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
end $$;

create or replace function public.niche_json(n public.niches) returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(n) || jsonb_build_object(
    'created_name', (select p.display_name from public.profiles p where p.id = n.created_by),
    'updated_name', (select p.display_name from public.profiles p where p.id = n.updated_by),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body, 'created_by', c.created_by, 'created_at', c.created_at,
                                          'created_name', p.display_name) order by c.created_at)
      from (select * from public.niche_comments where niche_id = n.id order by created_at desc limit 200) c
      left join public.profiles p on p.id = c.created_by), '[]'::jsonb))
$$;

-- ---------------------------------------------------------------- reading
create or replace function public.niche_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.niche_check();
  return jsonb_build_object('admin', public.is_admin(), 'me', auth.uid(),
    'niches', coalesce((select jsonb_agg(public.niche_json(n) order by n.updated_at desc) from public.niches n), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- saving
-- Add (no id) or change (id). When changing, p.updated_at is the version the person started from: if someone else saved
-- the idea since then, nothing is saved and the person is told to reload. Returns the saved idea.
create or replace function public.niche_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); n public.niches; old public.niches; nm text; st text; tg text[] := '{}'; seen timestamptz;
begin
  perform public.niche_check();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  nm := btrim(coalesce(p->>'name', ''));
  st := coalesce(nullif(p->>'status', ''), 'idea');
  if nm = '' then raise exception 'Type the niche''s name'; end if;
  if length(nm) > 80 then raise exception 'Keep the name under 80 characters'; end if;
  if st not in ('idea', 'researching', 'testing', 'active', 'dropped') then raise exception 'Pick a status'; end if;
  if length(coalesce(p->>'pitch', '')) > 300 then raise exception 'Keep the one-line summary under 300 characters'; end if;
  if length(coalesce(p->>'plan', '')) > 8000 then raise exception 'Keep the plan under 8000 characters'; end if;
  if length(coalesce(p->>'details', '')) > 8000 then raise exception 'Keep the details under 8000 characters'; end if;
  if length(coalesce(p->>'search_terms', '')) > 200 then raise exception 'Keep the search words under 200 characters'; end if;
  if jsonb_typeof(p->'tags') = 'array' then
    select coalesce(array_agg(distinct x), '{}') into tg from (
      select left(btrim(v), 30) x from jsonb_array_elements_text(p->'tags') v where btrim(v) <> '') s;
    if cardinality(tg) > 12 then raise exception 'Up to 12 tags'; end if;
  end if;

  if nullif(p->>'id', '') is null then
    insert into public.niches (name, status, pitch, plan, details, search_terms, tags, created_by, updated_by)
    values (nm, st, btrim(coalesce(p->>'pitch', '')), coalesce(p->>'plan', ''), coalesce(p->>'details', ''),
            btrim(coalesce(p->>'search_terms', '')), tg, me, me)
    returning * into n;
  else
    begin select * into old from public.niches where id = (p->>'id')::uuid for update;
    exception when invalid_text_representation then raise exception 'That idea was not found'; end;
    if not found then raise exception 'That idea was deleted by someone else'; end if;
    begin seen := nullif(p->>'updated_at', '')::timestamptz;
    exception when others then seen := null; end;
    if seen is not null and old.updated_at <> seen then
      raise exception 'Someone else changed this idea while you were editing. Copy your text, close this and open the idea again.';
    end if;
    update public.niches set name = nm, status = st, pitch = btrim(coalesce(p->>'pitch', '')), plan = coalesce(p->>'plan', ''),
        details = coalesce(p->>'details', ''), search_terms = btrim(coalesce(p->>'search_terms', '')), tags = tg,
        updated_by = me, updated_at = greatest(now(), old.updated_at + interval '1 millisecond')
    where id = old.id returning * into n;
  end if;
  return public.niche_json(n);
end $$;

-- The person who added the idea, or an admin. Its comments go with it.
create or replace function public.niche_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare who uuid;
begin
  perform public.niche_check();
  select created_by into who from public.niches where id = p_id;
  if not found then raise exception 'That idea was already removed'; end if;
  if who is distinct from auth.uid() and not public.is_admin() then
    raise exception 'Only the person who added this idea or an admin can delete it';
  end if;
  delete from public.niches where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- A comment under an idea. Returns the idea with its comments.
create or replace function public.niche_comment(p_niche uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n public.niches;
begin
  perform public.niche_check();
  if length(btrim(coalesce(p_body, ''))) = 0 then raise exception 'Write something first'; end if;
  if length(btrim(p_body)) > 2000 then raise exception 'Keep comments under 2000 characters'; end if;
  select * into n from public.niches where id = p_niche;
  if not found then raise exception 'That idea was deleted by someone else'; end if;
  insert into public.niche_comments (niche_id, body, created_by) values (p_niche, btrim(p_body), auth.uid());
  return public.niche_json(n);
end $$;

-- Your own comments, or any if you're an admin. Returns the idea with its comments.
create or replace function public.niche_comment_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare nid uuid; n public.niches;
begin
  perform public.niche_check();
  delete from public.niche_comments where id = p_id and (created_by = auth.uid() or public.is_admin()) returning niche_id into nid;
  if not found then raise exception 'You can only remove your own comments'; end if;
  select * into n from public.niches where id = nid;
  return public.niche_json(n);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.niche_json(public.niches)', 'public.niche_check()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.niche_list()', 'public.niche_save(jsonb)', 'public.niche_delete(uuid)',
                           'public.niche_comment(uuid, text)', 'public.niche_comment_delete(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- health check reports update 21
create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', to_regclass('public.lead_stages') is not null,
    '18', to_regclass('public.email_drafts') is not null,
    '19', to_regclass('public.clients') is not null,
    '20', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar_sig'),
    '21', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;

-- =================== 20270101000022_finance.sql ===================
-- Leafline 13.0 - 22nd database update: one money ledger.
-- Until now the app worked money out from each deal's planned dates, so a deal with a monthly amount kept "billing" forever.
-- From here on money comes from records: every payment, cost, repayment and refund is one row in fin_entries, every repeating
-- charge is one row in fin_recurring, and the single company card and bank figures are one row in fin_card.
--
--  * A row counts as collected only when it is paid AND verified. Pending, scheduled and possible money are kept apart.
--  * CAD and USD are never added together.
--  * Nothing is ever deleted: a row is voided with a reason. The audit log keeps every old and new value, who and when.
--  * Only admins can change money. Teammates see client payments and business costs (as today), never the company card,
--    repayments or personal spending. A teammate can suggest a sale; it counts only after an admin confirms it.
--  * deals, expenses and invoices are not changed or removed. Confirmed deal payments and costs are copied in once.
-- Safe to run more than once.

-- ---------------------------------------------------------------- clients: more statuses and who does what
alter table public.clients add column if not exists service text not null default '';
alter table public.clients add column if not exists sales_id uuid references public.profiles(id) on delete set null;
alter table public.clients add column if not exists delivery_id uuid references public.profiles(id) on delete set null;
alter table public.clients add column if not exists admin_id uuid references public.profiles(id) on delete set null;
alter table public.clients drop constraint if exists clients_status_check;
alter table public.clients add constraint clients_status_check
  check (status in ('active', 'pending', 'prospective', 'approved', 'terminated', 'inactive', 'completed'));
drop trigger if exists audit_clients on public.clients;
create trigger audit_clients after insert or update or delete on public.clients for each row execute function public.audit_row();

create or replace function public.cli_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); c public.clients; old public.clients; nm text := btrim(coalesce(p->>'name', ''));
        st text := coalesce(nullif(p->>'status', ''), 'active'); pr text := coalesce(nullif(p->>'priority', ''), 'normal');
        tg text[] := '{}'; tm jsonb := '[]'::jsonb; t jsonb; tid uuid; lid text := nullif(p->>'lead_id', '');
        sd date; nd date; k text; em text := btrim(coalesce(p->>'email', ''));
begin
  perform public.cli_check();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  if nm = '' then raise exception 'Type the client''s name'; end if;
  if length(nm) > 120 then raise exception 'Keep the name under 120 characters'; end if;
  if st not in ('active', 'pending', 'prospective', 'approved', 'terminated', 'inactive', 'completed') then raise exception 'Pick a status'; end if;
  if pr not in ('low', 'normal', 'high') then raise exception 'Pick a priority'; end if;
  if em <> '' and em !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then raise exception 'That email doesn''t look right'; end if;
  if length(coalesce(p->>'company', '')) > 120 or length(coalesce(p->>'contact', '')) > 120 or length(coalesce(p->>'phone', '')) > 40
     or length(em) > 160 or length(coalesce(p->>'address', '')) > 300 or length(coalesce(p->>'website', '')) > 300
     or length(coalesce(p->>'next_label', '')) > 80 then raise exception 'Some of the details are too long'; end if;
  if length(coalesce(p->>'notes', '')) > 4000 then raise exception 'Keep the notes under 4000 characters'; end if;
  if jsonb_typeof(p->'tags') = 'array' then
    select coalesce(array_agg(distinct x), '{}') into tg from (
      select left(btrim(v), 30) x from jsonb_array_elements_text(p->'tags') v where btrim(v) <> '') s;
    if cardinality(tg) > 12 then raise exception 'Up to 12 tags'; end if;
  end if;
  if jsonb_typeof(p->'team') = 'array' then
    for t in select * from jsonb_array_elements(p->'team') loop
      begin tid := (t->>'id')::uuid; exception when others then raise exception 'Pick teammates from the list'; end;
      if not exists (select 1 from public.profiles where id = tid) then raise exception 'Pick teammates from the list'; end if;
      if tm @> jsonb_build_array(jsonb_build_object('id', tid)) then continue; end if;
      tm := tm || jsonb_build_array(jsonb_build_object('id', tid, 'role', left(btrim(coalesce(t->>'role', '')), 80)));
    end loop;
    if jsonb_array_length(tm) > 8 then raise exception 'Up to 8 teammates'; end if;
  end if;
  begin sd := nullif(p->>'start_date', '')::date; nd := nullif(p->>'next_date', '')::date;
  exception when others then raise exception 'One of the dates doesn''t look right'; end;
  foreach k in array array['sales_id', 'delivery_id', 'admin_id'] loop
    if nullif(p->>k, '') is not null and not exists (select 1 from public.profiles where id::text = p->>k) then raise exception 'Pick teammates from the list'; end if;
  end loop;
  if length(coalesce(p->>'service', '')) > 300 then raise exception 'Keep the service under 300 characters'; end if;
  if lid is not null and not exists (select 1 from public.leads where id = lid) then lid := null; end if;

  if nullif(p->>'id', '') is null then
    insert into public.clients (name, company, contact, phone, email, address, website, status, priority, tags, team, notes,
                                start_date, next_date, next_label, lead_id, service, sales_id, delivery_id, admin_id, created_by, updated_by)
    values (nm, btrim(coalesce(p->>'company', '')), btrim(coalesce(p->>'contact', '')), btrim(coalesce(p->>'phone', '')), em,
            btrim(coalesce(p->>'address', '')), btrim(coalesce(p->>'website', '')), st, pr, tg, tm, coalesce(p->>'notes', ''),
            coalesce(sd, public.inv_today()), nd, btrim(coalesce(p->>'next_label', '')), lid, btrim(coalesce(p->>'service', '')),
            nullif(p->>'sales_id', '')::uuid, nullif(p->>'delivery_id', '')::uuid, nullif(p->>'admin_id', '')::uuid, me, me)
    returning * into c;
    perform public.cli_log(c.id, 'change', 'Client added');
  else
    select * into old from public.clients where id = (p->>'id')::uuid for update;
    if not found then raise exception 'That client was not found'; end if;
    update public.clients set name = nm, company = btrim(coalesce(p->>'company', '')), contact = btrim(coalesce(p->>'contact', '')),
        phone = btrim(coalesce(p->>'phone', '')), email = em, address = btrim(coalesce(p->>'address', '')),
        website = btrim(coalesce(p->>'website', '')), status = st, priority = pr, tags = tg, team = tm, notes = coalesce(p->>'notes', ''),
        start_date = sd, next_date = nd, next_label = btrim(coalesce(p->>'next_label', '')), lead_id = lid,
        -- an older app version doesn't send these: keep what is there
        service = case when p ? 'service' then btrim(coalesce(p->>'service', '')) else service end,
        sales_id = case when p ? 'sales_id' then nullif(p->>'sales_id', '')::uuid else sales_id end,
        delivery_id = case when p ? 'delivery_id' then nullif(p->>'delivery_id', '')::uuid else delivery_id end,
        admin_id = case when p ? 'admin_id' then nullif(p->>'admin_id', '')::uuid else admin_id end,
        updated_by = me, updated_at = now()
    where id = old.id returning * into c;
    if old.status is distinct from c.status then perform public.cli_log(c.id, 'change', 'Status: ' || old.status || ' → ' || c.status); end if;
    if old.priority is distinct from c.priority then perform public.cli_log(c.id, 'change', 'Priority: ' || old.priority || ' → ' || c.priority); end if;
    if old.team is distinct from c.team then perform public.cli_log(c.id, 'change', 'Team changed'); end if;
  end if;
  return public.cli_json(c);
end $$;

-- ---------------------------------------------------------------- repeating charges
create table if not exists public.fin_recurring (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid references public.clients(id) on delete restrict,
  label        text not null check (length(btrim(label)) between 1 and 120),
  amount       numeric(12,2) not null check (amount > 0 and amount <= 10000000),
  currency     text not null default 'CAD' check (currency in ('CAD', 'USD')),
  every        text not null default 'month' check (every in ('month', 'year')),
  status       text not null default 'pending' check (status in ('prospective', 'pending', 'active', 'cancelled')),
  optional     boolean not null default false,       -- an extra the client can ask for; never switched on by itself
  first_on     date,                                 -- first bill; needed before it can be active
  team_id      uuid references public.profiles(id) on delete set null,
  activated_on date,
  cancelled_on date,
  notes        text not null default '' check (length(notes) <= 1000),
  reason       text not null default '' check (length(reason) <= 300),
  created_by   uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at   timestamptz not null default now(),
  updated_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now(),
  check (status <> 'active' or first_on is not null)
);

-- ---------------------------------------------------------------- the ledger
create table if not exists public.fin_entries (
  id           uuid primary key default gen_random_uuid(),
  kind         text not null check (kind in ('income', 'funds', 'expense', 'repayment', 'refund')),
  on_date      date,                                 -- the day the money moved; empty = not known yet
  due_date     date,
  description  text not null check (length(btrim(description)) between 1 and 200),
  client_id    uuid references public.clients(id) on delete restrict,
  amount       numeric(12,2) not null check (amount > 0 and amount <= 10000000),
  currency     text not null default 'CAD' check (currency in ('CAD', 'USD')),
  status       text not null default 'pending' check (status in ('paid', 'pending', 'potential', 'void')),
  class        text not null default 'one_time' check (class in ('one_time', 'recurring', 'annual', 'optional')),
  category     text not null default '' check (length(category) <= 60),
  spend        text not null default '' check (spend in ('', 'business', 'personal')),     -- costs only; '' = not sorted yet
  method       text not null default '' check (length(method) <= 40),                      -- company_card, bank, etransfer, cash, other
  team_id      uuid references public.profiles(id) on delete set null,                     -- who gets the sale, or who a cost is for
  received_by  uuid references public.profiles(id) on delete set null,
  verified     boolean not null default false,
  parts        jsonb not null default '[]' check (jsonb_typeof(parts) = 'array'),          -- what one payment was made of
  in_balance   boolean not null default false,       -- repayments: already inside the bank figure, so not taken off again
  refund_of    uuid references public.fin_entries(id) on delete restrict,
  recurring_id uuid references public.fin_recurring(id) on delete restrict,
  invoice_id   uuid references public.invoices(id) on delete set null,
  source       text not null default 'manual' check (source in ('manual', 'invoice', 'recurring', 'import')),
  source_key   text,                                 -- what it came from; the same thing can never be added twice
  notes        text not null default '' check (length(notes) <= 2000),
  reason       text not null default '' check (length(reason) <= 300),     -- why it was last changed
  created_by   uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at   timestamptz not null default now(),
  updated_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now()
);
create unique index if not exists fin_entries_source_idx on public.fin_entries (source_key) where source_key is not null;
create unique index if not exists fin_entries_invoice_idx on public.fin_entries (invoice_id) where invoice_id is not null and status <> 'void';
create index if not exists fin_entries_client_idx on public.fin_entries (client_id);
create index if not exists fin_entries_date_idx on public.fin_entries (on_date);

-- ---------------------------------------------------------------- the one company card, and the bank figures
create table if not exists public.fin_card (
  id             integer primary key default 1 check (id = 1),              -- there can only ever be one
  original_funds numeric(12,2) not null default 0 check (original_funds between 0 and 100000000),
  bank_funds     numeric(12,2) not null default 0 check (bank_funds between -100000000 and 100000000),
  card_balance   numeric(12,2) not null default 0 check (card_balance between -100000000 and 100000000),   -- what is owed on the card
  credit_limit   numeric(12,2) check (credit_limit is null or credit_limit between 0 and 100000000),       -- information only, never cash
  verified       boolean not null default false,
  bank_at        timestamptz,
  reason         text not null default '' check (length(reason) <= 300),
  updated_by     uuid references public.profiles(id) on delete set null,
  updated_at     timestamptz not null default now()
);
insert into public.fin_card (id) values (1) on conflict do nothing;

alter table public.fin_recurring enable row level security;
alter table public.fin_entries enable row level security;
alter table public.fin_card enable row level security;
revoke all on public.fin_recurring, public.fin_entries, public.fin_card from anon, authenticated;
-- no policies: every read and write goes through the functions below

do $$ declare t text; begin
  foreach t in array array['fin_recurring', 'fin_entries', 'fin_card'] loop
    execute format('drop trigger if exists audit_%1$s on public.%1$s', t);
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$s for each row execute function public.audit_row()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- helpers
create or replace function public.fin_check(p_admin boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_active() then raise exception 'Sign in first'; end if;
  if p_admin and not public.is_admin() then raise exception 'Only an admin can change money records'; end if;
end $$;

create or replace function public.fin_why(p text) returns text
language plpgsql immutable set search_path = '' as $$
begin
  if length(btrim(coalesce(p, ''))) < 3 then raise exception 'Say why you are changing this'; end if;
  return left(btrim(p), 300);
end $$;

-- the k-th bill of a repeating charge (the 31st becomes the last day of a short month)
create or replace function public.fin_rec_day(p_first date, p_every text, k integer) returns date
language sql immutable set search_path = '' as $$
  select (p_first + make_interval(months => k * case when p_every = 'year' then 12 else 1 end))::date
$$;

-- Writes the bills that are due, and the next ones up to 31 days ahead, as unpaid rows. A bill is never money received.
create or replace function public.fin_rec_run() returns integer
language plpgsql security definer set search_path = '' as $$
declare r public.fin_recurring; d date; k integer; n integer := 0; c integer;
begin
  for r in select x.* from public.fin_recurring x left join public.clients cl on cl.id = x.client_id
           where x.status = 'active' and x.first_on is not null and (cl.id is null or (cl.archived_at is null and cl.status not in ('terminated', 'inactive', 'completed'))) loop
    k := 0;
    loop
      d := public.fin_rec_day(r.first_on, r.every, k);
      exit when d > public.inv_today() + 31 or k > 1200;
      insert into public.fin_entries (kind, due_date, description, client_id, amount, currency, status, class, category, team_id, recurring_id, source, source_key, created_by)
      values ('income', d, r.label, r.client_id, r.amount, r.currency, 'pending',
              case when r.optional then 'optional' when r.every = 'year' then 'annual' else 'recurring' end, 'Client payment', r.team_id, r.id,
              'recurring', 'rec:' || r.id || ':' || d, null)
      on conflict (source_key) where source_key is not null do nothing;
      get diagnostics c = row_count; n := n + c; k := k + 1;
    end loop;
  end loop;
  return n;
end $$;

-- stopping a charge takes its unpaid future bills away (voided, still in the history)
create or replace function public.fin_rec_stop(p_id uuid, p_on date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.fin_recurring set status = 'cancelled', cancelled_on = p_on, reason = p_reason, updated_by = auth.uid(), updated_at = now() where id = p_id and status <> 'cancelled';
  update public.fin_entries set status = 'void', reason = p_reason, source_key = source_key || ':stopped:' || id, updated_by = auth.uid(), updated_at = now()
  where recurring_id = p_id and status = 'pending' and due_date >= p_on;
end $$;

-- a client that is terminated, inactive, finished or archived stops being billed
create or replace function public.fin_client_ended() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r uuid;
begin
  if (new.archived_at is not null and old.archived_at is null) or (new.status in ('terminated', 'inactive', 'completed') and old.status is distinct from new.status) then
    for r in select id from public.fin_recurring where client_id = new.id and status <> 'cancelled' loop
      perform public.fin_rec_stop(r, public.inv_today(), 'Client ' || case when new.archived_at is not null then 'archived' else new.status end);
    end loop;
  end if;
  return null;
end $$;
drop trigger if exists fin_client_ended on public.clients;
create trigger fin_client_ended after update on public.clients for each row execute function public.fin_client_ended();

create or replace function public.fin_client_for(p_lead text, p_name text) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.clients c where (p_lead is not null and c.lead_id = p_lead)
     or lower(btrim(p_name)) in (lower(btrim(c.name)), nullif(lower(btrim(c.company)), ''))
  order by (c.archived_at is null) desc, (p_lead is not null and c.lead_id = p_lead) desc nulls last, c.created_at limit 1
$$;

-- a client with money records is archived, never deleted
create or replace function public.cli_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cli_check();
  if not public.is_admin() then raise exception 'Only an admin can delete a client. You can archive it instead.'; end if;
  if exists (select 1 from public.fin_entries where client_id = p_id) or exists (select 1 from public.fin_recurring where client_id = p_id) then
    raise exception 'This client has money records, so it can''t be deleted. Archive it instead'; end if;
  delete from public.clients where id = p_id;
  if not found then raise exception 'That client was already removed'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------- invoices feed the ledger (one row per invoice, never two)
create or replace function public.fin_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
declare e public.fin_entries; cur text := upper(coalesce(new.currency, 'CAD')); have boolean;
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status and new.total is not distinct from old.total
     and new.due_date is not distinct from old.due_date and new.paid_amount is not distinct from old.paid_amount
     and new.paid_on is not distinct from old.paid_on then return null; end if;
  select * into e from public.fin_entries where invoice_id = new.id and status <> 'void' for update;
  have := found;
  if new.status in ('draft', 'void') then
    if have and e.source = 'invoice' then
      update public.fin_entries set status = 'void', reason = 'Invoice ' || new.number || case when new.status = 'void' then ' voided' else ' is a draft again' end,
             source_key = null, updated_by = auth.uid(), updated_at = now() where id = e.id;
    end if;
    return null;
  end if;
  if cur not in ('CAD', 'USD') or coalesce(case when new.status = 'paid' then new.paid_amount else new.total end, 0) <= 0 then return null; end if;
  if have then
    update public.fin_entries set amount = case when new.status = 'paid' then new.paid_amount when e.source = 'invoice' then new.total else amount end,
           status = case when new.status = 'paid' then 'paid' else 'pending' end, on_date = case when new.status = 'paid' then new.paid_on end,
           verified = (new.status = 'paid'), due_date = new.due_date, method = case when new.status = 'paid' then left(coalesce(new.paid_method, ''), 40) else method end,
           reason = 'Invoice ' || new.number || case when new.status = 'paid' then ' marked paid' else ' changed' end, updated_by = auth.uid(), updated_at = now()
    where id = e.id;
  else
    insert into public.fin_entries (kind, on_date, due_date, description, client_id, amount, currency, status, category, method, team_id, verified, invoice_id, source, source_key, created_by)
    values ('income', case when new.status = 'paid' then new.paid_on end, new.due_date, 'Invoice ' || new.number, public.fin_client_for(new.lead_id, new.client_name),
            case when new.status = 'paid' then new.paid_amount else new.total end, cur, case when new.status = 'paid' then 'paid' else 'pending' end, 'Client payment',
            case when new.status = 'paid' then left(coalesce(new.paid_method, ''), 40) else '' end, new.created_by, new.status = 'paid', new.id, 'invoice', 'inv:' || new.id, auth.uid())
    on conflict (source_key) where source_key is not null do nothing;
  end if;
  return null;
end $$;
drop trigger if exists fin_invoice on public.invoices;
create trigger fin_invoice after insert or update on public.invoices for each row execute function public.fin_invoice();

-- costs added the old way still reach the ledger
create or replace function public.fin_cost() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    update public.fin_entries set status = 'void', reason = 'Cost removed', updated_by = auth.uid(), updated_at = now() where source_key = 'exp:' || old.id and status <> 'void';
  else
    insert into public.fin_entries (kind, on_date, description, amount, status, category, team_id, source, source_key, created_by, created_at)
    values ('expense', new.spent_on, new.label, new.amount, 'paid', 'Other', new.charged_to, 'import', 'exp:' || new.id, new.created_by, new.created_at)
    on conflict (source_key) where source_key is not null do nothing;
  end if;
  return null;
end $$;
drop trigger if exists fin_cost on public.expenses;
create trigger fin_cost after insert or delete on public.expenses for each row execute function public.fin_cost();

-- ---------------------------------------------------------------- reading
create or replace function public.fin_get() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare adm boolean;
begin
  perform public.fin_check(false); adm := public.is_admin();
  perform public.fin_rec_run();
  return jsonb_build_object('admin', adm, 'today', public.inv_today(),
    'entries', coalesce((select jsonb_agg(to_jsonb(e) - 'source_key' || jsonb_build_object('created_name', p.display_name) order by coalesce(e.on_date, e.due_date) desc nulls first, e.created_at desc)
                         from public.fin_entries e left join public.profiles p on p.id = e.created_by
                         where adm or (e.status <> 'void' and (e.kind in ('income', 'refund') or (e.kind = 'expense' and e.spend <> 'personal')))), '[]'::jsonb),
    'recurring', coalesce((select jsonb_agg(to_jsonb(r) order by r.status, lower(r.label)) from public.fin_recurring r), '[]'::jsonb),
    'card', case when adm then (select to_jsonb(c) || jsonb_build_object('updated_name', p.display_name) from public.fin_card c left join public.profiles p on p.id = c.updated_by where c.id = 1) end);
end $$;

-- every change to one record, or the latest 200 changes to any money record
create or replace function public.fin_history(p_id text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.fin_check(true);
  return coalesce((select jsonb_agg(x.j order by x.id desc) from (
    select a.id, jsonb_build_object('at', a.at, 'who', p.display_name, 'table', a.table_name, 'row', a.row_id, 'action', a.action, 'old', a.old_row, 'new', a.new_row) j
    from public.audit_log a left join public.profiles p on p.id = a.actor
    where a.table_name in ('fin_entries', 'fin_recurring', 'fin_card') and (p_id is null or a.row_id = p_id)
    order by a.id desc limit 200) x), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- writing
-- Add (no id) or correct (id, with a reason). p.force = true saves something that looks like a duplicate.
create or replace function public.fin_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); adm boolean; e public.fin_entries; old public.fin_entries; isnew boolean := nullif(p->>'id', '') is null;
        amt numeric; d date; due date; kd text := coalesce(p->>'kind', 'income'); st text := coalesce(p->>'status', 'pending'); k text; x jsonb; s numeric := 0; why text := '';
begin
  perform public.fin_check(false); adm := public.is_admin();
  if not adm and (not isnew or kd <> 'income') then raise exception 'Only an admin can change money records'; end if;
  if not adm then st := 'potential'; end if;         -- a teammate's sale waits for an admin
  if not isnew then
    select * into old from public.fin_entries where id = (p->>'id')::uuid for update;
    if not found then raise exception 'That record was not found'; end if;
    if old.status = 'void' then raise exception 'That record was voided and can''t be changed'; end if;
    if old.source = 'invoice' then raise exception 'This comes from an invoice. Change it on the Invoices page'; end if;
    if old.kind <> kd then raise exception 'The type can''t be changed. Void it and add a new one'; end if;
    why := public.fin_why(p->>'reason');
  end if;
  if kd not in ('income', 'funds', 'expense', 'repayment') then raise exception 'Pick what kind of record this is'; end if;
  if st not in ('paid', 'pending', 'potential') then raise exception 'Pick a status'; end if;
  if kd <> 'income' then st := 'paid'; end if;
  begin amt := round((p->>'amount')::numeric, 2); exception when others then raise exception 'Type the amount as a number'; end;
  if amt is null or amt <= 0 or amt > 10000000 then raise exception 'Enter an amount above 0'; end if;
  if length(btrim(coalesce(p->>'description', ''))) not between 1 and 200 then raise exception 'Describe it in 1 to 200 characters'; end if;
  begin d := nullif(p->>'on_date', '')::date; due := nullif(p->>'due_date', '')::date; exception when others then raise exception 'One of the dates doesn''t look right'; end;
  if st <> 'paid' then d := null; end if;
  if d > public.inv_today() then raise exception 'Money can''t be received or spent in the future'; end if;
  if kd in ('expense', 'repayment', 'funds') and d is null then raise exception 'Pick the date'; end if;
  foreach k in array array['team_id', 'received_by'] loop
    if nullif(p->>k, '') is not null and not exists (select 1 from public.profiles where id::text = p->>k) then raise exception 'Pick a teammate from the list'; end if;
  end loop;
  if nullif(p->>'client_id', '') is not null and not exists (select 1 from public.clients where id::text = p->>'client_id') then raise exception 'Pick a client from the list'; end if;
  if jsonb_typeof(p->'parts') = 'array' and jsonb_array_length(p->'parts') > 0 then
    for x in select * from jsonb_array_elements(p->'parts') loop s := s + coalesce((x->>'amount')::numeric, 0); end loop;
    if round(s, 2) <> amt then raise exception 'The parts add up to %, not %', round(s, 2), amt; end if;
  end if;
  if not coalesce((p->>'force')::boolean, false) and exists (
      select 1 from public.fin_entries f where f.status <> 'void' and f.kind = kd and f.amount = amt and f.currency = coalesce(nullif(p->>'currency', ''), 'CAD')
        and f.client_id is not distinct from nullif(p->>'client_id', '')::uuid and f.on_date is not distinct from d
        and (kd = 'income' or lower(f.description) = lower(btrim(p->>'description')))
        and f.due_date is not distinct from due and f.id is distinct from old.id) then
    raise exception 'DUPLICATE: the same amount, date and client is already recorded'; end if;

  if isnew then
    insert into public.fin_entries (kind, on_date, due_date, description, client_id, amount, currency, status, class, category, spend, method, team_id, received_by, verified, parts, in_balance, notes, created_by, updated_by)
    values (kd, d, due, btrim(p->>'description'), nullif(p->>'client_id', '')::uuid, amt, coalesce(nullif(p->>'currency', ''), 'CAD'), st,
            coalesce(nullif(p->>'class', ''), 'one_time'), btrim(coalesce(p->>'category', '')), case when kd = 'expense' then coalesce(p->>'spend', '') else '' end,
            coalesce(p->>'method', ''), case when adm then nullif(p->>'team_id', '')::uuid else me end, nullif(p->>'received_by', '')::uuid,
            adm and st = 'paid' and coalesce((p->>'verified')::boolean, false), coalesce(case when jsonb_typeof(p->'parts') = 'array' then p->'parts' end, '[]'),
            kd = 'repayment' and coalesce((p->>'in_balance')::boolean, false), coalesce(p->>'notes', ''), me, me)
    returning * into e;
  else
    update public.fin_entries set on_date = d, due_date = due, description = btrim(p->>'description'), client_id = nullif(p->>'client_id', '')::uuid, amount = amt,
           currency = coalesce(nullif(p->>'currency', ''), currency), status = st, class = coalesce(nullif(p->>'class', ''), class), category = btrim(coalesce(p->>'category', category)),
           spend = case when kd = 'expense' then coalesce(p->>'spend', spend) else '' end, method = coalesce(p->>'method', method), team_id = nullif(p->>'team_id', '')::uuid,
           received_by = nullif(p->>'received_by', '')::uuid, verified = st = 'paid' and coalesce((p->>'verified')::boolean, false),
           parts = coalesce(case when jsonb_typeof(p->'parts') = 'array' then p->'parts' end, parts), in_balance = kd = 'repayment' and coalesce((p->>'in_balance')::boolean, in_balance),
           notes = coalesce(p->>'notes', notes), reason = why, updated_by = me, updated_at = now()
    where id = old.id returning * into e;
  end if;
  return to_jsonb(e) - 'source_key';
end $$;

-- the money arrived: paid and verified
create or replace function public.fin_paid(p_id uuid, p_on date, p_to uuid default null, p_method text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.fin_entries;
begin
  perform public.fin_check(true);
  select * into e from public.fin_entries where id = p_id for update;
  if not found then raise exception 'That record was not found'; end if;
  if e.kind <> 'income' or e.status = 'void' then raise exception 'That record can''t be marked paid'; end if;
  if e.source = 'invoice' then raise exception 'This comes from an invoice. Mark the invoice paid on the Invoices page'; end if;
  if p_on is null then raise exception 'Pick the day the money arrived'; end if;
  if p_on > public.inv_today() then raise exception 'Money can''t be received in the future'; end if;
  update public.fin_entries set status = 'paid', on_date = p_on, verified = true, received_by = coalesce(p_to, received_by), method = coalesce(nullif(p_method, ''), method),
         reason = 'Payment received', updated_by = auth.uid(), updated_at = now() where id = p_id returning * into e;
  return to_jsonb(e) - 'source_key';
end $$;

create or replace function public.fin_unpaid(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.fin_entries;
begin
  perform public.fin_check(true);
  update public.fin_entries set status = 'pending', on_date = null, verified = false, reason = public.fin_why(p_reason), updated_by = auth.uid(), updated_at = now()
  where id = p_id and kind = 'income' and status = 'paid' and source <> 'invoice'
    and not exists (select 1 from public.fin_entries r where r.refund_of = p_id and r.status <> 'void') returning * into e;
  if not found then raise exception 'That payment can''t be undone here'; end if;
  return to_jsonb(e) - 'source_key';
end $$;

create or replace function public.fin_void(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.fin_entries;
begin
  perform public.fin_check(true);
  if exists (select 1 from public.fin_entries where refund_of = p_id and status <> 'void') then raise exception 'Void its refund first'; end if;
  update public.fin_entries set status = 'void', reason = public.fin_why(p_reason), updated_by = auth.uid(), updated_at = now()
  where id = p_id and status <> 'void' and source <> 'invoice' returning * into e;
  if not found then raise exception 'That record can''t be voided here'; end if;
  return to_jsonb(e) - 'source_key';
end $$;

create or replace function public.fin_refund(p_id uuid, p_amount numeric, p_on date, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.fin_entries; r public.fin_entries; done numeric;
begin
  perform public.fin_check(true);
  select * into e from public.fin_entries where id = p_id for update;
  if not found or e.kind <> 'income' or e.status <> 'paid' then raise exception 'Only a payment that was received can be refunded'; end if;
  select coalesce(sum(amount), 0) into done from public.fin_entries where refund_of = p_id and status <> 'void';
  if p_amount is null or p_amount <= 0 or round(p_amount, 2) > e.amount - done then raise exception 'The refund can be at most %', e.amount - done; end if;
  if p_on is null or p_on > public.inv_today() then raise exception 'Pick the day it was refunded'; end if;
  insert into public.fin_entries (kind, on_date, description, client_id, amount, currency, status, category, team_id, verified, refund_of, reason, created_by, updated_by)
  values ('refund', p_on, left('Refund: ' || e.description, 200), e.client_id, round(p_amount, 2), e.currency, 'paid', 'Refund', e.team_id, true, e.id, public.fin_why(p_reason), auth.uid(), auth.uid())
  returning * into r;
  return to_jsonb(r) - 'source_key';
end $$;

-- repeating charges: add or correct
create or replace function public.fin_rec_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.fin_recurring; old public.fin_recurring; amt numeric; f date; isnew boolean := nullif(p->>'id', '') is null; why text := '';
begin
  perform public.fin_check(true);
  begin amt := round((p->>'amount')::numeric, 2); exception when others then raise exception 'Type the amount as a number'; end;
  if amt is null or amt <= 0 or amt > 10000000 then raise exception 'Enter an amount above 0'; end if;
  if length(btrim(coalesce(p->>'label', ''))) not between 1 and 120 then raise exception 'Say what it is for'; end if;
  begin f := nullif(p->>'first_on', '')::date; exception when others then raise exception 'That date doesn''t look right'; end;
  if nullif(p->>'client_id', '') is null or not exists (select 1 from public.clients where id::text = p->>'client_id') then raise exception 'Pick a client'; end if;
  if nullif(p->>'team_id', '') is not null and not exists (select 1 from public.profiles where id::text = p->>'team_id') then raise exception 'Pick a teammate from the list'; end if;
  if isnew then
    insert into public.fin_recurring (client_id, label, amount, currency, every, status, optional, first_on, team_id, notes, updated_by)
    values ((p->>'client_id')::uuid, btrim(p->>'label'), amt, coalesce(nullif(p->>'currency', ''), 'CAD'), coalesce(nullif(p->>'every', ''), 'month'),
            case when p->>'status' = 'prospective' then 'prospective' else 'pending' end, coalesce((p->>'optional')::boolean, false), f, nullif(p->>'team_id', '')::uuid, coalesce(p->>'notes', ''), auth.uid())
    returning * into r;
  else
    select * into old from public.fin_recurring where id = (p->>'id')::uuid for update;
    if not found then raise exception 'That charge was not found'; end if;
    why := public.fin_why(p->>'reason');
    if old.status = 'active' and f is distinct from old.first_on then raise exception 'Stop it first to change the first bill date'; end if;
    update public.fin_recurring set client_id = (p->>'client_id')::uuid, label = btrim(p->>'label'), amount = amt, currency = coalesce(nullif(p->>'currency', ''), currency),
           every = case when old.status = 'active' then every else coalesce(nullif(p->>'every', ''), every) end, optional = coalesce((p->>'optional')::boolean, optional), first_on = f,
           status = case when old.status in ('pending', 'prospective') and p->>'status' in ('pending', 'prospective') then p->>'status' else status end,
           team_id = nullif(p->>'team_id', '')::uuid, notes = coalesce(p->>'notes', notes), reason = why, updated_by = auth.uid(), updated_at = now()
    where id = old.id returning * into r;
    update public.fin_entries set amount = r.amount, currency = r.currency, description = r.label, team_id = r.team_id, client_id = r.client_id, reason = why, updated_by = auth.uid(), updated_at = now()
    where recurring_id = r.id and status = 'pending' and due_date >= public.inv_today();
  end if;
  return to_jsonb(r);
end $$;

-- switch a charge on (from its first bill date) or off. Only a person can do this; nothing switches itself on.
create or replace function public.fin_rec_on(p_id uuid, p_first date) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.fin_recurring; c public.clients;
begin
  perform public.fin_check(true);
  select * into r from public.fin_recurring where id = p_id for update;
  if not found then raise exception 'That charge was not found'; end if;
  if r.status = 'active' then raise exception 'It''s already active'; end if;
  if p_first is null then raise exception 'Pick the first bill date'; end if;
  if p_first < public.inv_today() - 400 then raise exception 'The first bill can be at most a year ago'; end if;
  select * into c from public.clients where id = r.client_id;
  if c.archived_at is not null or c.status in ('terminated', 'inactive', 'completed') then raise exception 'This client isn''t active. Change the client''s status first'; end if;
  update public.fin_recurring set status = 'active', first_on = p_first, activated_on = public.inv_today(), cancelled_on = null, reason = 'Activated', updated_by = auth.uid(), updated_at = now() where id = p_id returning * into r;
  perform public.fin_rec_run();
  return to_jsonb(r);
end $$;

create or replace function public.fin_rec_off(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.fin_recurring;
begin
  perform public.fin_check(true);
  if not exists (select 1 from public.fin_recurring where id = p_id) then raise exception 'That charge was not found'; end if;
  perform public.fin_rec_stop(p_id, public.inv_today(), public.fin_why(p_reason));
  select * into r from public.fin_recurring where id = p_id;
  return to_jsonb(r);
end $$;

-- the card and bank figures. Saving a bank figure means "this is the balance right now", so repayments already recorded are inside it.
create or replace function public.fin_card_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.fin_card; why text; k text;
begin
  perform public.fin_check(true); why := public.fin_why(p->>'reason');
  foreach k in array array['original_funds', 'bank_funds', 'card_balance', 'credit_limit'] loop
    begin perform nullif(p->>k, '')::numeric; exception when others then raise exception 'Type the amounts as numbers'; end;
  end loop;
  if (p ? 'original_funds' and nullif(p->>'original_funds', '')::numeric < 0) then raise exception 'Original funds can''t be below 0'; end if;
  update public.fin_card set original_funds = coalesce(round(nullif(p->>'original_funds', '')::numeric, 2), original_funds),
         bank_funds = coalesce(round(nullif(p->>'bank_funds', '')::numeric, 2), bank_funds), card_balance = coalesce(round(nullif(p->>'card_balance', '')::numeric, 2), card_balance),
         credit_limit = case when p ? 'credit_limit' then round(nullif(p->>'credit_limit', '')::numeric, 2) else credit_limit end,
         verified = coalesce((p->>'verified')::boolean, false), bank_at = case when nullif(p->>'bank_funds', '') is not null then now() else bank_at end,
         reason = why, updated_by = auth.uid(), updated_at = now() where id = 1 returning * into c;
  if nullif(p->>'bank_funds', '') is not null then
    update public.fin_entries set in_balance = true, reason = 'Now part of the bank figure', updated_by = auth.uid(), updated_at = now() where kind = 'repayment' and status = 'paid' and not in_balance;
  end if;
  return to_jsonb(c);
end $$;

-- ---------------------------------------------------------------- copy in what is already confirmed (once)
-- every deal payment someone ticked as received, on the day it was ticked for, even if the deal's own dates were moved later
insert into public.fin_entries (kind, on_date, description, client_id, amount, currency, status, class, category, team_id, verified, source, source_key, notes, created_by)
select 'income', split_part(k.key, ':', 1)::date, left(d.client, 200), cd.client_id,
       case when split_part(k.key, ':', 2) = 'upfront' then d.upfront else d.monthly end, 'CAD', 'paid',
       case when split_part(k.key, ':', 2) = 'upfront' then 'one_time' else 'recurring' end, 'Client payment', d.owner_id, true, 'import', 'deal:' || d.id || ':' || k.key,
       left(coalesce(d.notes, ''), 2000), d.created_by
from public.deals d left join public.client_deals cd on cd.deal_id = d.id
cross join lateral (select btrim(x) as key from unnest(string_to_array(coalesce(d.confirmed, ''), ',')) x) k
where k.key ~ '^\d{4}-\d{2}-\d{2}:(upfront|monthly)$' and case when split_part(k.key, ':', 2) = 'upfront' then d.upfront else d.monthly end > 0
on conflict (source_key) where source_key is not null do nothing;

insert into public.fin_entries (kind, on_date, description, amount, status, category, team_id, source, source_key, created_by, created_at)
select 'expense', e.spent_on, e.label, e.amount, 'paid', 'Other', e.charged_to, 'import', 'exp:' || e.id, e.created_by, e.created_at from public.expenses e
on conflict (source_key) where source_key is not null do nothing;

insert into public.fin_entries (kind, on_date, due_date, description, client_id, amount, currency, status, category, method, team_id, verified, invoice_id, source, source_key, created_by)
select 'income', case when i.status = 'paid' then i.paid_on end, i.due_date, 'Invoice ' || i.number, public.fin_client_for(i.lead_id, i.client_name),
       case when i.status = 'paid' then i.paid_amount else i.total end, upper(i.currency), case when i.status = 'paid' then 'paid' else 'pending' end, 'Client payment',
       left(coalesce(i.paid_method, ''), 40), i.created_by, i.status = 'paid', i.id, 'invoice', 'inv:' || i.id, i.created_by
from public.invoices i where i.status in ('sent', 'paid') and i.deal_id is null and upper(i.currency) in ('CAD', 'USD') and case when i.status = 'paid' then i.paid_amount else i.total end > 0
  and not exists (select 1 from public.fin_entries f where f.invoice_id = i.id)
on conflict (source_key) where source_key is not null do nothing;

-- ---------------------------------------------------------------- who may call what
do $$ declare f text; begin
  foreach f in array array['public.fin_check(boolean)', 'public.fin_why(text)', 'public.fin_rec_day(date, text, integer)', 'public.fin_rec_run()', 'public.fin_rec_stop(uuid, date, text)',
                           'public.fin_client_ended()', 'public.fin_client_for(text, text)', 'public.fin_invoice()', 'public.fin_cost()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.fin_get()', 'public.fin_history(text)', 'public.fin_save(jsonb)', 'public.fin_paid(uuid, date, uuid, text)', 'public.fin_unpaid(uuid, text)', 'public.fin_void(uuid, text)',
                           'public.fin_refund(uuid, numeric, date, text)', 'public.fin_rec_save(jsonb)', 'public.fin_rec_on(uuid, date)', 'public.fin_rec_off(uuid, text)', 'public.fin_card_save(jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- health check reports update 22
create or replace function public.team_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u jsonb; banner boolean;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'Administrators only'; end if;
  begin
    execute 'select exists (select 1 from storage.buckets where id = ''media'' and file_size_limit >= 104857600)' into banner;
  exception when others then banner := null;   -- can't tell from here
  end;
  u := jsonb_build_object(
    '2',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'events' and column_name = 'done'),
    '3',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar'),
    '4',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'title'),
    '5',  to_regclass('public.posts') is not null,
    '6',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'call_log' and column_name = 'credited_to'),
    '7',  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'deals' and column_name = 'confirmed'),
    '8',  to_regclass('public.conversations') is not null,
    '9',  to_regclass('public.user_settings') is not null,
    '10', banner,
    '11', to_regclass('public.expenses') is not null,
    '12', to_regclass('public.lead_settings') is not null,
    '13', to_regclass('public.meeting_checks') is not null,
    '14', to_regclass('public.invoices') is not null,
    '15', to_regclass('public.reminders') is not null,
    '16', to_regclass('public.deal_splits') is not null,
    '17', to_regclass('public.lead_stages') is not null,
    '18', to_regclass('public.email_drafts') is not null,
    '19', to_regclass('public.clients') is not null,
    '20', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar_sig'),
    '21', to_regclass('public.niches') is not null,
    '22', true);
  return jsonb_build_object('updates', u, 'checked_at', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name, 'username', p.username, 'role', p.role, 'active', p.active,
                                        'last_seen', p.last_seen, 'version', s.version, 'platform', s.platform, 'sync_state', s.sync_state,
                                        'pending', s.pending, 'last_error', s.last_error, 'reported_at', s.updated_at)
                     order by p.active desc, p.display_name)
    from public.profiles p left join public.app_status s on s.user_id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.team_health() from public;
grant execute on function public.team_health() to authenticated;
