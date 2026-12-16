-- 運用表の前後設定・前後別投稿・片側運休
alter table public.operation_columns
  add column if not exists has_front boolean not null default true,
  add column if not exists has_back boolean not null default false;

alter table public.public_operation_posts
  add column if not exists front_vehicle_id uuid references public.vehicles(id) on delete set null,
  add column if not exists back_vehicle_id uuid references public.vehicles(id) on delete set null,
  add column if not exists front_out_of_service boolean not null default false,
  add column if not exists back_out_of_service boolean not null default false,
  add column if not exists no_coupling boolean not null default false;

-- 既存投稿は、登録済みの車両配列の先頭を「前」として引き継ぐ
update public.public_operation_posts p
set front_vehicle_id = p.vehicle_ids[1]
where p.front_vehicle_id is null
  and coalesce(array_length(p.vehicle_ids, 1), 0) >= 1;

create or replace function public.create_public_operation_post_v2(
  p_member_no bigint,
  p_recovery_code text,
  p_column_id uuid,
  p_post_date date,
  p_section_name text,
  p_front_vehicle_number text,
  p_back_vehicle_number text,
  p_front_out_of_service boolean,
  p_back_out_of_service boolean,
  p_no_coupling boolean,
  p_note text
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_member_id uuid;
  v_column public.operation_columns%rowtype;
  v_front_id uuid;
  v_back_id uuid;
  v_post_id uuid;
  v_front_text text := nullif(trim(coalesce(p_front_vehicle_number, '')), '');
  v_back_text text := nullif(trim(coalesce(p_back_vehicle_number, '')), '');
  v_ids uuid[] := '{}'::uuid[];
begin
  select id into v_member_id
  from public.public_members
  where member_no = p_member_no
    and recovery_hash = extensions.crypt(p_recovery_code, recovery_hash);
  if v_member_id is null then
    raise exception '会員番号または引き継ぎコードが違います';
  end if;

  select * into v_column
  from public.operation_columns
  where id = p_column_id;
  if not found then raise exception '運用表の列番が見つかりません'; end if;

  if v_column.has_front then
    if coalesce(p_front_out_of_service, false) then
      if v_front_text is not null then raise exception '前の車両は運休か車両番号のどちらかにしてください'; end if;
    else
      if v_front_text is null then raise exception '前の車両番号を入力してください'; end if;
      select id into v_front_id from public.vehicles where vehicle_number = v_front_text;
      if v_front_id is null then raise exception '前の車両番号が車両一覧に登録されていません'; end if;
      v_ids := array_append(v_ids, v_front_id);
    end if;
  elsif v_front_text is not null or coalesce(p_front_out_of_service, false) then
    raise exception 'この運用表には前の欄がありません';
  end if;

  if v_column.has_back and not coalesce(p_no_coupling, false) then
    if coalesce(p_back_out_of_service, false) then
      if v_back_text is not null then raise exception '後の車両は運休か車両番号のどちらかにしてください'; end if;
    else
      if v_back_text is null then raise exception '後の車両番号を入力するか、運休または併結なしを選んでください'; end if;
      select id into v_back_id from public.vehicles where vehicle_number = v_back_text;
      if v_back_id is null then raise exception '後の車両番号が車両一覧に登録されていません'; end if;
      v_ids := array_append(v_ids, v_back_id);
    end if;
  elsif v_back_text is not null or coalesce(p_back_out_of_service, false) then
    if not coalesce(p_no_coupling, false) then
      raise exception 'この運用では後の車両を指定できません';
    end if;
  end if;

  if coalesce(p_no_coupling, false) and not v_column.has_back then
    raise exception 'この運用表には後の欄がありません';
  end if;
  if not v_column.has_front and not v_column.has_back then
    raise exception '前または後の欄を設定してください';
  end if;

  insert into public.public_operation_posts(
    member_id, column_id, post_date, section_name, vehicle_ids, note,
    front_vehicle_id, back_vehicle_id, front_out_of_service, back_out_of_service, no_coupling
  )
  values(
    v_member_id, p_column_id, coalesce(p_post_date, current_date), v_column.section_name,
    v_ids, left(coalesce(p_note, ''), 300),
    v_front_id, v_back_id, coalesce(p_front_out_of_service, false),
    case when coalesce(p_no_coupling, false) then false else coalesce(p_back_out_of_service, false) end,
    coalesce(p_no_coupling, false)
  )
  returning id into v_post_id;
  return v_post_id;
end;
$$;

grant execute on function public.create_public_operation_post_v2(bigint,text,uuid,date,text,text,text,boolean,boolean,boolean,text) to anon, authenticated;
