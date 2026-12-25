-- Run against a disposable Supabase local database after "supabase db reset".
\set ON_ERROR_STOP on

do $$
declare
  v_missing_rls text[];
  v_missing_policy text[];
  v_uid uuid := '10000000-0000-4000-8000-000000000001';
  v_guardian uuid := '20000000-0000-4000-8000-000000000001';
  v_inst uuid := '30000000-0000-4000-8000-000000000001';
  v_student_linked uuid := '40000000-0000-4000-8000-000000000001';
  v_student_unlinked uuid := '40000000-0000-4000-8000-000000000002';
  v_visible integer;
begin
  select array_agg(c.relname order by c.relname)
    into v_missing_rls
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'r'
    and c.relname in (
      'institutions','platform_memberships','institution_memberships','branches',
      'academic_years','academic_units','subjects','student_profiles',
      'guardian_profiles','student_guardians','teacher_profiles','teacher_assignments',
      'attendance_records','fee_policies','student_fee_accounts','fee_payments',
      'exams','exam_questions','exam_results','audit_events','sync_devices',
      'student_enrollments','timetable_entries','assignments','assignment_submissions',
      'question_banks','question_items','question_options','exam_templates',
      'omr_submissions','omr_answer_marks','notifications','notification_recipients'
    )
    and c.relrowsecurity = false;

  if v_missing_rls is not null then
    raise exception 'RLS missing on tables: %', v_missing_rls;
  end if;

  select array_agg(t.table_name order by t.table_name)
    into v_missing_policy
  from (values
    ('student_profiles'),('student_guardians'),('fee_payments'),
    ('exam_results'),('institution_memberships'),('student_enrollments'),
    ('timetable_entries'),('assignments'),('assignment_submissions'),
    ('question_banks'),('question_items'),('question_options'),
    ('exam_templates'),('omr_submissions'),('omr_answer_marks'),
    ('notifications'),('notification_recipients')
  ) as t(table_name)
  where not exists (
    select 1 from pg_policies p
    where p.schemaname='public' and p.tablename=t.table_name
  );

  if v_missing_policy is not null then
    raise exception 'Expected RLS policies missing: %', v_missing_policy;
  end if;

  if to_regprocedure('private.is_linked_guardian(uuid,uuid)') is null then
    raise exception 'Guardian relationship security helper is missing';
  end if;
  if to_regprocedure('private.is_assigned_teacher(uuid,uuid,uuid)') is null then
    raise exception 'Teacher assignment scope helper is missing';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname='public' and indexname='academic_year_one_active_per_institution'
  ) then
    raise exception 'One-active-academic-year invariant is missing';
  end if;

  if to_regprocedure('private.validate_exam_student_scope()') is null then
    raise exception 'OMR/exam student enrollment scope trigger is missing';
  end if;

  -- Synthetic identity fixture only; this inserts no real student or guardian data.
  insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,created_at,updated_at)
  values (v_uid,'authenticated','authenticated','guardian-fixture@seas.invalid','',now(),now(),now())
  on conflict (id) do nothing;

  insert into public.institutions(id,name,slug)
  values (v_inst,'RLS Test Institution','rls-test-institution')
  on conflict (id) do nothing;

  insert into public.institution_memberships(institution_id,user_id,role,status)
  values (v_inst,v_uid,'guardian','active')
  on conflict do nothing;

  insert into public.guardian_profiles(id,institution_id,user_id,full_name,status)
  values (v_guardian,v_inst,v_uid,'Synthetic Guardian','active')
  on conflict (id) do nothing;

  insert into public.student_profiles(id,institution_id,student_number,full_name)
  values
    (v_student_linked,v_inst,'RLS-LINKED','Synthetic Linked Student'),
    (v_student_unlinked,v_inst,'RLS-UNLINKED','Synthetic Unlinked Student')
  on conflict (id) do nothing;

  insert into public.student_guardians(institution_id,student_id,guardian_id,relationship,is_active)
  values (v_inst,v_student_linked,v_guardian,'parent',true)
  on conflict (institution_id,student_id,guardian_id) do nothing;

  perform set_config('request.jwt.claim.sub',v_uid::text,true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  execute 'set local role authenticated';

  select count(*) into v_visible
  from public.student_profiles
  where institution_id=v_inst;

  if v_visible <> 1 then
    raise exception 'Guardian isolation failed: visible rows %, expected exactly 1 linked student',v_visible;
  end if;

  reset role;
end;
$$;

select 'core_schema_and_rls_invariants_passed' as result;
