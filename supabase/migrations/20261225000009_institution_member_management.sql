-- Secure institution member listing and last-admin protection.
create or replace function public.list_institution_members(p_institution_id uuid)
returns table (
  membership_id uuid,
  user_id uuid,
  email text,
  full_name text,
  role text,
  scope_type text,
  scope_id uuid,
  status text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, auth, private, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before listing institution members.';
  end if;
  if not private.has_institution_role(p_institution_id,array['institution_admin']) then
    raise exception 'MEMBER_LIST_FORBIDDEN: institution administrator role required.';
  end if;

  return query
  select
    m.id,
    m.user_id,
    u.email::text,
    coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),u.email)::text,
    m.role,
    m.scope_type,
    m.scope_id,
    m.status,
    m.created_at
  from public.institution_memberships m
  join auth.users u on u.id=m.user_id
  where m.institution_id=p_institution_id
  order by m.status,m.role,coalesce(u.email,'');
end;
$$;

create or replace function private.prevent_last_active_institution_admin()
returns trigger
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  v_removing_active_admin boolean := false;
  v_remaining integer := 0;
begin
  -- Serialize role removals for the same institution to prevent two concurrent
  -- demotions from both observing a different last active administrator.
  perform 1 from public.institutions i where i.id=old.institution_id for update;

  if old.role='institution_admin' and old.status='active' then
    if tg_op='DELETE' then
      v_removing_active_admin := true;
    else
      v_removing_active_admin :=
        new.role is distinct from 'institution_admin'
        or new.status is distinct from 'active';
    end if;

    if v_removing_active_admin then
      select count(*) into v_remaining
      from public.institution_memberships m
      where m.institution_id=old.institution_id
        and m.role='institution_admin'
        and m.status='active'
        and m.id<>old.id;

      if v_remaining=0 then
        raise exception 'LAST_INSTITUTION_ADMIN: assign another active institution administrator before removing this one.';
      end if;
    end if;
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

drop trigger if exists institution_memberships_last_admin_guard
  on public.institution_memberships;
create trigger institution_memberships_last_admin_guard
before update of role,status or delete on public.institution_memberships
for each row execute function private.prevent_last_active_institution_admin();

revoke all on function public.list_institution_members(uuid) from public,anon;
grant execute on function public.list_institution_members(uuid) to authenticated;
revoke all on function private.prevent_last_active_institution_admin()
  from public,anon,authenticated;


-- Keep teacher profiles aligned with institution membership roles. This also
-- covers role changes made through the member-management screen, not only invites.
create or replace function private.sync_teacher_profile_from_membership()
returns trigger
language plpgsql
security definer
set search_path = public, auth, private, pg_temp
as $$
declare
  v_institution_id uuid;
  v_user_id uuid;
  v_next_status text;
  v_full_name text;
  v_email text;
begin
  if tg_op='DELETE' then
    v_institution_id := old.institution_id;
    v_user_id := old.user_id;
    if old.role='teacher' then
      if exists (
        select 1 from public.institution_memberships m
        where m.institution_id=v_institution_id
          and m.user_id=v_user_id
          and m.role='teacher'
          and m.status='active'
      ) then
        update public.teacher_profiles
        set status='active'
        where institution_id=v_institution_id and user_id=v_user_id;
      else
        update public.teacher_profiles
        set status='inactive'
        where institution_id=v_institution_id and user_id=v_user_id;
      end if;
    end if;
    return old;
  end if;

  if new.role='teacher' then
    v_institution_id := new.institution_id;
    v_user_id := new.user_id;
    v_next_status := new.status;

    if new.status='active' then
      select
        coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),u.email),
        u.email
      into v_full_name,v_email
      from auth.users u where u.id=v_user_id;

      insert into public.teacher_profiles(
        institution_id,user_id,full_name,status
      ) values (
        v_institution_id,v_user_id,
        coalesce(nullif(trim(v_full_name),''),v_email,'معلم'),
        'active'
      )
      on conflict (institution_id,user_id)
      do update set status='active';
    else
      if exists (
        select 1 from public.institution_memberships m
        where m.institution_id=v_institution_id
          and m.user_id=v_user_id
          and m.role='teacher'
          and m.status='active'
          and m.id<>new.id
      ) then
        update public.teacher_profiles
        set status='active'
        where institution_id=v_institution_id and user_id=v_user_id;
      else
        update public.teacher_profiles
        set status=v_next_status
        where institution_id=v_institution_id and user_id=v_user_id;
      end if;
    end if;
  elsif tg_op='UPDATE' and old.role='teacher' then
    if not exists (
      select 1 from public.institution_memberships m
      where m.institution_id=old.institution_id
        and m.user_id=old.user_id
        and m.role='teacher'
        and m.status='active'
        and m.id<>old.id
    ) then
      update public.teacher_profiles
      set status='inactive'
      where institution_id=old.institution_id and user_id=old.user_id;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists institution_memberships_sync_teacher_profile
  on public.institution_memberships;
create trigger institution_memberships_sync_teacher_profile
after insert or update of role,status or delete on public.institution_memberships
for each row execute function private.sync_teacher_profile_from_membership();

revoke all on function private.sync_teacher_profile_from_membership()
  from public,anon,authenticated;
