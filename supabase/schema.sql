-- 嵐電運用情報共有：Supabase 初期データベース
-- Supabase SQL Editor で実行してください。
create extension if not exists pgcrypto;

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admin_users
    where user_id = auth.uid()
  );
$$;

create table if not exists public.vehicles (
  id uuid primary key default gen_random_uuid(),
  vehicle_number text not null unique,
  vehicle_type text not null default '',
  body_color text not null default '#6536a5',
  photo_url text not null default '',
  notes text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.operations (
  id uuid primary key default gen_random_uuid(),
  operation_date date not null,
  operation_number text not null,
  vehicle_ids uuid[] not null default '{}',
  notes text not null default '',
  source text not null default 'manual',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists operations_date_idx on public.operations(operation_date);
create index if not exists operations_number_idx on public.operations(operation_number);

create table if not exists public.vehicle_positions (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.vehicles(id) on delete cascade,
  position text not null,
  status text not null default '',
  noted_at timestamptz not null default now(),
  notes text not null default ''
);

create index if not exists vehicle_positions_noted_at_idx on public.vehicle_positions(noted_at desc);

create table if not exists public.schedule_day_types (
  id uuid primary key default gen_random_uuid(),
  day_type text not null unique,
  label text not null,
  color text not null default '#6536a5',
  created_at timestamptz not null default now()
);

alter table public.admin_users enable row level security;
alter table public.vehicles enable row level security;
alter table public.operations enable row level security;
alter table public.vehicle_positions enable row level security;
alter table public.schedule_day_types enable row level security;

-- 公開サイトは情報の閲覧のみ可能
drop policy if exists "public read vehicles" on public.vehicles;
create policy "public read vehicles" on public.vehicles for select using (true);
drop policy if exists "public read operations" on public.operations;
create policy "public read operations" on public.operations for select using (true);
drop policy if exists "public read positions" on public.vehicle_positions;
create policy "public read positions" on public.vehicle_positions for select using (true);
drop policy if exists "public read day types" on public.schedule_day_types;
create policy "public read day types" on public.schedule_day_types for select using (true);

-- 管理者だけが登録・編集・削除できる
drop policy if exists "admins manage vehicles" on public.vehicles;
create policy "admins manage vehicles" on public.vehicles for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admins manage operations" on public.operations;
create policy "admins manage operations" on public.operations for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admins manage positions" on public.vehicle_positions;
create policy "admins manage positions" on public.vehicle_positions for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admins manage day types" on public.schedule_day_types;
create policy "admins manage day types" on public.schedule_day_types for all using (public.is_admin()) with check (public.is_admin());

-- admin_users は本人が自分を管理者登録できないよう、クライアントからの操作を禁止
drop policy if exists "no client access to admin users" on public.admin_users;
create policy "no client access to admin users" on public.admin_users for all using (false) with check (false);
