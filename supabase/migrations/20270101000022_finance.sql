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
