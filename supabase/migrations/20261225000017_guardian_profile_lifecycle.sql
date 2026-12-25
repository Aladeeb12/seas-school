-- Guardian profile lifecycle is driven by active institution membership.

-- These lifecycle columns were introduced by migration 00003. Keep this
-- migration safe for clean databases and installations with either column.
alter table public.guardian_profiles
  add column if not exists status text not null default 'active'
    check (status in ('active','inactive'));

alter table public.student_guardians
  add column if not exists is_active boolean not null default true;

with ranked as (
  select id,
         row_number() over (
           partition by institution_id,student_id
           order by created_at,id
         ) as position
  from public.student_guardians
  where is_active and is_primary
)
update public.student_guardians sg
set is_primary=false
from ranked
where ranked.id=sg.id and ranked.position>1;

create unique index student_guardians_one_active_primary_uq
  on public.student_guardians(institution_id,student_id)
  where is_active and is_primary;

create or replace function private.is_linked_guardian(
  p_institution_id uuid,
  p_student_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
    from public.student_guardians sg
    join public.guardian_profiles gp
      on gp.institution_id=sg.institution_id and gp.id=sg.guardian_id
    join public.institution_memberships m
      on m.institution_id=gp.institution_id
     and m.user_id=gp.user_id
     and m.role='guardian'
     and m.status='active'
    where sg.institution_id=p_institution_id
      and sg.student_id=p_student_id
      and sg.is_active
      and gp.status='active'
      and gp.user_id=auth.uid()
  );
$$;

create or replace function private.sync_guardian_profile_from_membership()
returns trigger
language plpgsql
security definer
set search_path = public, auth, private, pg_temp
as $$
declare
  v_name text;
  v_phone text;
  v_other_active boolean := false;
begin
  if tg_op='DELETE' then
    if old.role='guardian' then
      select exists (
        select 1 from public.institution_memberships m
        where m.institution_id=old.institution_id
          and m.user_id=old.user_id
          and m.role='guardian' and m.status='active'
      ) into v_other_active;
      if not v_other_active then
        update public.guardian_profiles set status='inactive'
        where institution_id=old.institution_id and user_id=old.user_id;
      end if;
    end if;
    return old;
  end if;

  if new.role='guardian' and new.status='active' then
    select
      coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),u.email,'ولي أمر'),
      nullif(trim(coalesce(u.raw_user_meta_data->>'phone','')),'')
    into v_name,v_phone
    from auth.users u where u.id=new.user_id;

    insert into public.guardian_profiles(
      institution_id,user_id,full_name,phone,status
    ) values (
      new.institution_id,new.user_id,coalesce(v_name,'ولي أمر'),v_phone,'active'
    )
    on conflict (institution_id,user_id) do update set status='active';
  elsif new.role='guardian' then
    select exists (
      select 1 from public.institution_memberships m
      where m.institution_id=new.institution_id
        and m.user_id=new.user_id
        and m.role='guardian' and m.status='active'
        and m.id<>new.id
    ) into v_other_active;
    if not v_other_active then
      update public.guardian_profiles set status='inactive'
      where institution_id=new.institution_id and user_id=new.user_id;
    end if;
  elsif tg_op='UPDATE' and old.role='guardian' then
    select exists (
      select 1 from public.institution_memberships m
      where m.institution_id=old.institution_id
        and m.user_id=old.user_id
        and m.role='guardian' and m.status='active'
        and m.id<>old.id
    ) into v_other_active;
    if not v_other_active then
      update public.guardian_profiles set status='inactive'
      where institution_id=old.institution_id and user_id=old.user_id;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists institution_memberships_sync_guardian_profile
  on public.institution_memberships;
create trigger institution_memberships_sync_guardian_profile
after insert or update of role,status or delete on public.institution_memberships
for each row execute function private.sync_guardian_profile_from_membership();

revoke all on function private.sync_guardian_profile_from_membership()
  from public,anon,authenticated;
