-- Validated APIs for creating and revoking student-to-guardian relationships.

create or replace function public.list_linkable_guardians(p_institution_id uuid)
returns table (
  guardian_id uuid,
  user_id uuid,
  full_name text,
  phone text,
  email text
)
language plpgsql
stable
security definer
set search_path = public, auth, private, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTHENTICATION_REQUIRED';
  end if;
  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','registrar']
  ) then
    raise exception 'GUARDIAN_LIST_FORBIDDEN';
  end if;

  return query
  select gp.id,gp.user_id,gp.full_name,gp.phone,u.email::text
  from public.guardian_profiles gp
  join public.institution_memberships m
    on m.institution_id=gp.institution_id
   and m.user_id=gp.user_id
   and m.role='guardian'
   and m.status='active'
  join auth.users u on u.id=gp.user_id
  where gp.institution_id=p_institution_id and gp.status='active'
  order by gp.full_name,u.email;
end;
$$;

create or replace function public.link_student_guardian(
  p_institution_id uuid,
  p_student_id uuid,
  p_guardian_user_id uuid,
  p_relationship text,
  p_is_primary boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, private, pg_temp
as $$
declare
  v_status text;
  v_guardian_id uuid;
  v_link_id uuid;
  v_relationship text := coalesce(nullif(trim(p_relationship),''),'other');
begin
  if auth.uid() is null then
    raise exception 'AUTHENTICATION_REQUIRED';
  end if;
  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','registrar']
  ) then
    raise exception 'GUARDIAN_LINK_FORBIDDEN';
  end if;
  if v_relationship not in ('father','mother','legal_guardian','other') then
    raise exception 'INVALID_GUARDIAN_RELATIONSHIP';
  end if;

  select sp.status into v_status
  from public.student_profiles sp
  where sp.institution_id=p_institution_id and sp.id=p_student_id
  for update;
  if not found or v_status<>'active' then
    raise exception 'STUDENT_NOT_ACTIVE';
  end if;

  if not exists (
    select 1 from public.institution_memberships m
    where m.institution_id=p_institution_id
      and m.user_id=p_guardian_user_id
      and m.role='guardian' and m.status='active'
  ) then
    raise exception 'GUARDIAN_MEMBERSHIP_REQUIRED';
  end if;

  select gp.id into v_guardian_id
  from public.guardian_profiles gp
  where gp.institution_id=p_institution_id
    and gp.user_id=p_guardian_user_id
    and gp.status='active'
  for update;
  if v_guardian_id is null then
    raise exception 'GUARDIAN_PROFILE_NOT_ACTIVE';
  end if;

  if coalesce(p_is_primary,false) then
    update public.student_guardians
    set is_primary=false
    where institution_id=p_institution_id
      and student_id=p_student_id and is_active;
  end if;

  insert into public.student_guardians(
    institution_id,student_id,guardian_id,relationship,is_primary,is_active
  ) values (
    p_institution_id,p_student_id,v_guardian_id,v_relationship,
    coalesce(p_is_primary,false),true
  )
  on conflict (institution_id,student_id,guardian_id)
  do update set
    relationship=excluded.relationship,
    is_primary=excluded.is_primary,
    is_active=true
  returning id into v_link_id;

  return jsonb_build_object(
    'student_guardian_id',v_link_id,
    'guardian_id',v_guardian_id,
    'is_primary',coalesce(p_is_primary,false),
    'is_active',true
  );
end;
$$;

create or replace function public.unlink_student_guardian(
  p_institution_id uuid,
  p_student_guardian_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, private, pg_temp
as $$
declare
  v_student_id uuid;
begin
  if auth.uid() is null then
    raise exception 'AUTHENTICATION_REQUIRED';
  end if;
  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','registrar']
  ) then
    raise exception 'GUARDIAN_UNLINK_FORBIDDEN';
  end if;

  update public.student_guardians
  set is_active=false,is_primary=false
  where institution_id=p_institution_id
    and id=p_student_guardian_id
    and is_active
  returning student_id into v_student_id;

  if v_student_id is null then
    raise exception 'GUARDIAN_LINK_NOT_FOUND';
  end if;

  return jsonb_build_object(
    'student_guardian_id',p_student_guardian_id,
    'student_id',v_student_id,
    'is_active',false
  );
end;
$$;

revoke insert,update,delete on public.guardian_profiles
  from public,anon,authenticated;
revoke insert,update,delete on public.student_guardians
  from public,anon,authenticated;
grant select on public.guardian_profiles to authenticated;
grant select on public.student_guardians to authenticated;

revoke all on function public.list_linkable_guardians(uuid) from public,anon;
revoke all on function public.link_student_guardian(uuid,uuid,uuid,text,boolean)
  from public,anon;
revoke all on function public.unlink_student_guardian(uuid,uuid)
  from public,anon;
grant execute on function public.list_linkable_guardians(uuid) to authenticated;
grant execute on function public.link_student_guardian(uuid,uuid,uuid,text,boolean)
  to authenticated;
grant execute on function public.unlink_student_guardian(uuid,uuid)
  to authenticated;
