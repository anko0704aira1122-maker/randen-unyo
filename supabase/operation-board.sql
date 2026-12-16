-- 嵐電運用表：一般投稿・会員登録・列番管理
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.operation_columns (
  id uuid primary key default gen_random_uuid(),
  column_label text not null,
  section_name text not null default '朝入庫',
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.public_members (
  id uuid primary key default gen_random_uuid(),
  member_no bigint generated always as identity unique,
  display_name text not null,
  recovery_hash text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.public_operation_posts (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.public_members(id) on delete cascade,
  column_id uuid not null references public.operation_columns(id) on delete cascade,
  post_date date not null default current_date,
  section_name text not null,
  vehicle_ids uuid[] not null default '{}',
  note text not null default '',
  created_at timestamptz not null default now()
);

alter table public.operation_columns enable row level security;
alter table public.public_members enable row level security;
alter table public.public_operation_posts enable row level security;

create or replace view public.public_member_directory as
select member_no, display_name from public.public_members;

drop policy if exists "columns public read" on public.operation_columns;
create policy "columns public read" on public.operation_columns for select to anon, authenticated using (true);
drop policy if exists "columns admin manage" on public.operation_columns;
create policy "columns admin manage" on public.operation_columns for all to authenticated using (public.is_admin()) with check (public.is_admin());


drop policy if exists "posts public read" on public.public_operation_posts;
create policy "posts public read" on public.public_operation_posts for select to anon, authenticated using (true);
drop policy if exists "posts admin delete" on public.public_operation_posts;
create policy "posts admin delete" on public.public_operation_posts for delete to authenticated using (public.is_admin());

create or replace function public.register_public_member(p_display_name text)
returns table(member_no bigint, recovery_code text)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code text;
begin
  if length(trim(coalesce(p_display_name,''))) < 1 or length(trim(p_display_name)) > 24 then
    raise exception '名前は1〜24文字で入力してください';
  end if;
  v_code := encode(extensions.gen_random_bytes(18), 'hex');
  return query
    insert into public.public_members(display_name,recovery_hash)
    values (trim(p_display_name), extensions.crypt(v_code, extensions.gen_salt('bf')))
    returning public_members.member_no, v_code;
end;
$$;

create or replace function public.create_public_operation_post(
  p_member_no bigint, p_recovery_code text, p_column_id uuid, p_post_date date,
  p_section_name text, p_vehicle_ids uuid[], p_note text
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_member_id uuid; v_post_id uuid;
begin
  select id into v_member_id from public.public_members
  where member_no=p_member_no and recovery_hash=extensions.crypt(p_recovery_code,recovery_hash);
  if v_member_id is null then raise exception '会員番号または引き継ぎコードが違います'; end if;
  if not exists(select 1 from public.operation_columns where id=p_column_id) then raise exception '列番が見つかりません'; end if;
  insert into public.public_operation_posts(member_id,column_id,post_date,section_name,vehicle_ids,note)
  values(v_member_id,p_column_id,coalesce(p_post_date,current_date),p_section_name,coalesce(p_vehicle_ids,'{}'),left(coalesce(p_note,''),300))
  returning id into v_post_id;
  return v_post_id;
end;
$$;

create or replace function public.delete_own_public_operation_post(
  p_member_no bigint, p_recovery_code text, p_post_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_member_id uuid; v_deleted integer;
begin
  select id into v_member_id from public.public_members
  where member_no=p_member_no and recovery_hash=extensions.crypt(p_recovery_code,recovery_hash);
  if v_member_id is null then raise exception '会員番号または引き継ぎコードが違います'; end if;
  delete from public.public_operation_posts where id=p_post_id and member_id=v_member_id;
  get diagnostics v_deleted = row_count;
  return v_deleted > 0;
end;
$$;

revoke all on public.public_members from anon, authenticated;
grant select on public.public_member_directory, public.operation_columns, public.public_operation_posts to anon, authenticated;
grant insert, update, delete on public.operation_columns to authenticated;
grant delete on public.public_operation_posts to authenticated;
grant execute on function public.register_public_member(text) to anon, authenticated;
grant execute on function public.create_public_operation_post(bigint,text,uuid,date,text,uuid[],text) to anon, authenticated;
grant execute on function public.delete_own_public_operation_post(bigint,text,uuid) to anon, authenticated;


-- 投稿者本人が、引き継ぎコードで認証して表示名を変更する
create or replace view public.public_member_directory as
select id, member_no, display_name from public.public_members;

create or replace function public.update_public_member_name(
  p_member_no bigint,
  p_recovery_code text,
  p_display_name text
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_member_id uuid;
  v_name text;
begin
  v_name := trim(coalesce(p_display_name, ''));
  if length(v_name) < 1 or length(v_name) > 24 then
    raise exception '名前は1〜24文字で入力してください';
  end if;

  select id into v_member_id
  from public.public_members
  where member_no = p_member_no
    and recovery_hash = extensions.crypt(p_recovery_code, recovery_hash);

  if v_member_id is null then
    raise exception '会員番号または引き継ぎコードが違います';
  end if;

  update public.public_members
  set display_name = v_name
  where id = v_member_id;

  return true;
end;
$$;

grant select on public.public_member_directory to anon, authenticated;
grant execute on function public.update_public_member_name(bigint, text, text) to anon, authenticated;
