-- OrgLedger Supabase schema / RLS bootstrap
-- Run in Supabase SQL Editor (as project owner). Review before production use.
-- This script maps the current local OrgLedger model to shared Postgres tables.
-- IMPORTANT: Keep app invariants enforced server-side (RLS/RPC): Member read-only,
-- no role escalation, reject/flag remarks >= 5 chars, expense-only audit,
-- Adviser_Approved-only official totals in reporting logic, no last-active-Adviser lockout.

create extension if not exists pgcrypto;

do $$ begin
  create type public.user_role as enum (
    'Member','Business_Manager','Secretary','Treasurer','Auditor','President','Adviser'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.expense_status as enum (
    'Pending','Treasurer_Verified','Auditor_Checked','President_Endorsed','Adviser_Approved','Rejected','Flagged'
  );
exception when duplicate_object then null; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  username text not null unique,
  name text not null,
  email text,
  role public.user_role not null default 'Member',
  is_active boolean not null default true,
  deactivated_at timestamptz,
  term text not null default '',
  must_change_password boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_len check (char_length(trim(username)) between 3 and 30)
);

create table if not exists public.events (
  id bigint generated always as identity primary key,
  title text not null,
  starting_budget numeric(12,2) not null default 0 check (starting_budget >= 0),
  event_type text not null default 'General',
  school_year text not null default '',
  is_archived boolean not null default false,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.expenses (
  id bigint generated always as identity primary key,
  event_id bigint not null references public.events(id) on delete restrict,
  title text not null,
  amount numeric(12,2) not null check (amount > 0),
  category text not null,
  custom_category text not null default '',
  receipt_path text not null default '',
  status public.expense_status not null default 'Pending',
  submitted_by uuid not null references public.profiles(id) on delete restrict,
  remarks text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint expenses_reject_flag_remarks check (
    status not in ('Rejected','Flagged') or char_length(trim(remarks)) >= 5
  )
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  expense_id bigint not null references public.expenses(id) on delete restrict,
  expense_title text not null default '',
  amount numeric(12,2) not null default 0,
  status text not null default '',
  action text not null,
  performed_by uuid references public.profiles(id),
  performed_by_label text not null default 'System',
  timestamp timestamptz not null default now(),
  remarks text not null default ''
);

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at before update on public.profiles
for each row execute function public.set_updated_at();
drop trigger if exists trg_events_updated_at on public.events;
create trigger trg_events_updated_at before update on public.events
for each row execute function public.set_updated_at();
drop trigger if exists trg_expenses_updated_at on public.expenses;
create trigger trg_expenses_updated_at before update on public.expenses
for each row execute function public.set_updated_at();

-- Create profile row for new Auth users. Adjust metadata keys if needed.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_username text;
  v_name text;
  v_email text;
begin
  v_email := lower(coalesce(new.email,''));
  v_username := lower(coalesce(nullif(new.raw_user_meta_data->>'username',''), split_part(v_email,'@',1), 'user'));
  v_name := coalesce(nullif(new.raw_user_meta_data->>'name',''), v_username);
  insert into public.profiles (id, username, name, email, role)
  values (new.id, v_username, v_name, nullif(v_email,''), 'Member')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Helper functions for RLS
create or replace function public.is_active_user()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles p where p.id = auth.uid() and p.is_active)
$$;

create or replace function public.has_role(roles public.user_role[])
returns boolean language sql stable security definer set search_path = public as $$
  select exists(
    select 1 from public.profiles p
    where p.id = auth.uid() and p.is_active and p.role = any(roles)
  )
$$;

alter table public.profiles enable row level security;
alter table public.events enable row level security;
alter table public.expenses enable row level security;
alter table public.audit_logs enable row level security;

-- PROFILES
drop policy if exists profiles_read_own on public.profiles;
create policy profiles_read_own on public.profiles for select
using (auth.uid() = id or public.has_role(array['Adviser']::public.user_role[]) or public.is_active_user());

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles for update
using (auth.uid() = id or public.has_role(array['Adviser']::public.user_role[]))
with check (auth.uid() = id or public.has_role(array['Adviser']::public.user_role[]));
-- TODO: add trigger to prevent users from escalating own role/is_active.

-- EVENTS
drop policy if exists events_read_active on public.events;
create policy events_read_active on public.events for select using (public.is_active_user());
drop policy if exists events_insert_adviser on public.events;
create policy events_insert_adviser on public.events for insert
with check (public.has_role(array['Adviser']::public.user_role[]));
drop policy if exists events_update_adviser on public.events;
create policy events_update_adviser on public.events for update
using (public.has_role(array['Adviser']::public.user_role[]))
with check (public.has_role(array['Adviser']::public.user_role[]));

-- EXPENSES
drop policy if exists expenses_read on public.expenses;
create policy expenses_read on public.expenses for select using (
  public.has_role(array['Business_Manager','Secretary','Treasurer','Auditor','President','Adviser']::public.user_role[])
  or (public.has_role(array['Member']::public.user_role[]) and status = 'Adviser_Approved')
);

drop policy if exists expenses_insert_officer on public.expenses;
create policy expenses_insert_officer on public.expenses for insert with check (
  public.has_role(array['Business_Manager','Secretary','Treasurer','Auditor','President','Adviser']::public.user_role[])
  and submitted_by = auth.uid()
  and status = 'Pending'
);

-- IMPORTANT: Direct expense updates should be replaced by RPC for review transitions.
-- Temporary simple policy (tighten before production):
drop policy if exists expenses_update_reviewer on public.expenses;
create policy expenses_update_reviewer on public.expenses for update
using (public.has_role(array['Treasurer','Auditor','President','Adviser']::public.user_role[]))
with check (public.has_role(array['Treasurer','Auditor','President','Adviser']::public.user_role[]));

-- AUDIT LOGS: expense-only, append-only for clients. Prefer inserts via RPC/trigger.
drop policy if exists audit_logs_read on public.audit_logs;
create policy audit_logs_read on public.audit_logs for select using (public.is_active_user());
drop policy if exists audit_logs_insert on public.audit_logs;
create policy audit_logs_insert on public.audit_logs for insert with check (public.is_active_user());

-- Storage: create private bucket named 'receipts' in Supabase Storage UI.
-- Then add storage.objects policies allowing authenticated reads for permitted users
-- and officer uploads to expense/event-prefixed paths. Use signed URLs in app.