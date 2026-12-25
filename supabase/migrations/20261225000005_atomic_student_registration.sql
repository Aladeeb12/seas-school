-- Atomic student registration with idempotency and least-privilege client access.
create table private.operation_idempotency (
  institution_id uuid not null references public.institutions(id) on delete restrict,
  operation_name text not null,
  idempotency_key text not null,
  actor_user_id uuid not null references auth.users(id) on delete restrict,
  request_hash text not null,
  response jsonb,
  created_at timestamptz not null default now(),
  primary key (institution_id,operation_name,idempotency_key)
);

revoke all on table private.operation_idempotency from public,anon,authenticated;

-- Student profile and annual enrollment must be written through one transaction.
drop policy students_admin_manage on public.student_profiles;
create policy students_admin_update on public.student_profiles
for update to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']));
create policy students_admin_delete on public.student_profiles
for delete to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']));
revoke insert on public.student_profiles from authenticated;

drop policy enrollments_admin_manage on public.student_enrollments;
create policy enrollments_admin_update on public.student_enrollments
for update to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']));
create policy enrollments_admin_delete on public.student_enrollments
for delete to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']));
revoke insert on public.student_enrollments from authenticated;

create or replace function public.register_student(
  p_institution_id uuid,
  p_student_number text,
  p_full_name text,
  p_academic_year_id uuid,
  p_academic_unit_id uuid,
  p_idempotency_key text,
  p_date_of_birth date default null,
  p_user_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public,private,auth,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_hash text;
  v_existing_hash text;
  v_response jsonb;
  v_student_id uuid;
  v_enrollment_id uuid;
  v_year_status text;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before registering a student.';
  end if;

  if not private.has_institution_role(
    p_institution_id,
    array['institution_admin','school_admin','registrar']
  ) then
    raise exception 'REGISTRATION_FORBIDDEN: registrar or institution administrator role required.';
  end if;

  if p_student_number is null or length(trim(p_student_number)) not between 1 and 80 then
    raise exception 'INVALID_STUDENT_NUMBER: student number must contain 1 to 80 characters.';
  end if;
  if p_full_name is null or length(trim(p_full_name)) not between 2 and 180 then
    raise exception 'INVALID_STUDENT_NAME: full name must contain 2 to 180 characters.';
  end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) not between 12 and 160 then
    raise exception 'INVALID_IDEMPOTENCY_KEY: a stable idempotency key is required.';
  end if;

  select ay.status into v_year_status
  from public.academic_years ay
  where ay.institution_id=p_institution_id and ay.id=p_academic_year_id;

  if v_year_status is null or v_year_status not in ('planned','active') then
    raise exception 'ACADEMIC_YEAR_NOT_OPEN: selected academic year is unavailable for registration.';
  end if;

  if not exists (
    select 1 from public.academic_units au
    where au.institution_id=p_institution_id
      and au.id=p_academic_unit_id
      and au.academic_year_id=p_academic_year_id
      and au.is_active
  ) then
    raise exception 'ACADEMIC_UNIT_NOT_IN_YEAR: selected class does not belong to the selected academic year.';
  end if;

  if p_user_id is not null and not exists (
    select 1 from public.institution_memberships m
    where m.institution_id=p_institution_id
      and m.user_id=p_user_id
      and m.role='student'
      and m.status='active'
  ) then
    raise exception 'STUDENT_ACCOUNT_NOT_ACTIVE: linked account must have an active student membership in this institution.';
  end if;

  v_hash := encode(
    digest(
      concat_ws(
        '|',
        v_actor::text,
        p_institution_id::text,
        lower(trim(p_student_number)),
        trim(p_full_name),
        p_academic_year_id::text,
        p_academic_unit_id::text,
        coalesce(p_date_of_birth::text,''),
        coalesce(p_user_id::text,'')
      ),
      'sha256'
    ),
    'hex'
  );

  insert into private.operation_idempotency(
    institution_id,operation_name,idempotency_key,actor_user_id,request_hash
  ) values (
    p_institution_id,'register_student',trim(p_idempotency_key),v_actor,v_hash
  ) on conflict do nothing;

  select oi.request_hash,oi.response
    into v_existing_hash,v_response
  from private.operation_idempotency oi
  where oi.institution_id=p_institution_id
    and oi.operation_name='register_student'
    and oi.idempotency_key=trim(p_idempotency_key)
  for update;

  if v_existing_hash is distinct from v_hash then
    raise exception 'IDEMPOTENCY_KEY_REUSED: this key was already used for a different registration request.';
  end if;

  if v_response is not null then
    return v_response;
  end if;

  insert into public.student_profiles(
    institution_id,user_id,academic_unit_id,student_number,full_name,date_of_birth
  ) values (
    p_institution_id,p_user_id,p_academic_unit_id,trim(p_student_number),trim(p_full_name),p_date_of_birth
  )
  returning id into v_student_id;

  insert into public.student_enrollments(
    institution_id,student_id,academic_year_id,academic_unit_id,status,created_by
  ) values (
    p_institution_id,v_student_id,p_academic_year_id,p_academic_unit_id,'enrolled',v_actor
  )
  returning id into v_enrollment_id;

  v_response := jsonb_build_object(
    'student_id',v_student_id,
    'enrollment_id',v_enrollment_id,
    'institution_id',p_institution_id,
    'academic_year_id',p_academic_year_id,
    'academic_unit_id',p_academic_unit_id,
    'student_number',trim(p_student_number)
  );

  update private.operation_idempotency
  set response=v_response
  where institution_id=p_institution_id
    and operation_name='register_student'
    and idempotency_key=trim(p_idempotency_key);

  return v_response;
end;
$$;

revoke all on function public.register_student(uuid,text,text,uuid,uuid,text,date,uuid)
  from public,anon;
grant execute on function public.register_student(uuid,text,text,uuid,uuid,text,date,uuid)
  to authenticated;
