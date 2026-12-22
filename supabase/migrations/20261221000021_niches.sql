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
