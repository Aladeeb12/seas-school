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
  v_teacher_uid uuid := '10000000-0000-4000-8000-000000000002';
  v_teacher_profile uuid := '50000000-0000-4000-8000-000000000001';
  v_year uuid := '60000000-0000-4000-8000-000000000001';
  v_unit uuid := '70000000-0000-4000-8000-000000000001';
  v_stage uuid := '70000000-0000-4000-8000-000000000002';
  v_subject uuid := '80000000-0000-4000-8000-000000000001';
  v_assignment uuid := '90000000-0000-4000-8000-000000000001';
  v_bank uuid := 'a0000000-0000-4000-8000-000000000001';
  v_submission_linked uuid := 'b0000000-0000-4000-8000-000000000001';
  v_submission_unlinked uuid := 'b0000000-0000-4000-8000-000000000002';
  v_notification uuid := 'c0000000-0000-4000-8000-000000000001';
  v_registrar_uid uuid := '10000000-0000-4000-8000-000000000003';
  v_registration_one jsonb;
  v_registration_two jsonb;
  v_registered_student uuid;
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
  if to_regprocedure('private.sync_guardian_profile_from_membership()') is null then
    raise exception 'Guardian membership profile synchronization function is missing';
  end if;
  if to_regprocedure('public.list_linkable_guardians(uuid)') is null
     or to_regprocedure('public.link_student_guardian(uuid,uuid,uuid,text,boolean)') is null
     or to_regprocedure('public.unlink_student_guardian(uuid,uuid)') is null then
    raise exception 'Guardian relationship RPCs are missing';
  end if;
  if has_table_privilege('authenticated','public.guardian_profiles','INSERT')
     or has_table_privilege('authenticated','public.guardian_profiles','UPDATE')
     or has_table_privilege('authenticated','public.guardian_profiles','DELETE')
     or has_table_privilege('authenticated','public.student_guardians','INSERT')
     or has_table_privilege('authenticated','public.student_guardians','UPDATE')
     or has_table_privilege('authenticated','public.student_guardians','DELETE')
     or not has_table_privilege('authenticated','public.student_guardians','SELECT') then
    raise exception 'Guardian relationships must be managed through validated RPCs.';
  end if;
  if not has_column_privilege('authenticated','public.guardian_profiles','status','SELECT')
     or not has_column_privilege('authenticated','public.student_guardians','is_active','SELECT') then
    raise exception 'Guardian profile/link lifecycle columns are missing.';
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

  if to_regprocedure('public.apply_default_fees_to_enrolled_students(uuid,uuid)') is null then
    raise exception 'Bulk default fee assessment RPC is missing';
  end if;
  if to_regprocedure('public.record_fee_payment(uuid,uuid,numeric,text,text,text)') is null then
    raise exception 'Serialized fee payment RPC is missing';
  end if;
  if to_regprocedure('public.reverse_fee_payment(uuid,uuid,text,text)') is null then
    raise exception 'Fee payment reversal RPC is missing';
  end if;
  if has_table_privilege('authenticated','public.fee_payments','INSERT') then
    raise exception 'Direct fee payment inserts must be revoked; use the serialized RPC.';
  end if;
  if has_table_privilege('authenticated','public.student_fee_accounts','INSERT')
     or has_table_privilege('authenticated','public.student_fee_accounts','DELETE') then
    raise exception 'Student fee accounts must be created by controlled RPCs and cannot be deleted by clients.';
  end if;
  if has_column_privilege('authenticated','public.student_fee_accounts','status','UPDATE')
     or not has_column_privilege('authenticated','public.student_fee_accounts','assessed_amount','UPDATE') then
    raise exception 'Fee account updates must be limited to approved assessment columns.';
  end if;
  if to_regprocedure('private.validate_fee_account_amount_update()') is null
     or to_regprocedure('private.refresh_fee_account_status_from_ledger()') is null then
    raise exception 'Fee-account balance and status guards are missing';
  end if;
  if to_regprocedure('public.list_institution_members(uuid)') is null
     or to_regprocedure('private.prevent_last_active_institution_admin()') is null then
    raise exception 'Institution member listing and last-admin guard are missing';
  end if;
  if to_regprocedure('private.sync_teacher_profile_from_membership()') is null then
    raise exception 'Teacher profile synchronization trigger function is missing';
  end if;
  if to_regprocedure('public.set_assignment_status(uuid,uuid,text)') is null
     or to_regprocedure('public.grade_assignment_submission(uuid,uuid,numeric,text,text)') is null then
    raise exception 'Protected assignment lifecycle or grading RPC is missing';
  end if;
  if has_table_privilege('authenticated','public.assignments','UPDATE')
     or has_table_privilege('authenticated','public.assignment_submissions','UPDATE') then
    raise exception 'Assignment and submission changes must use guarded RPCs.';
  end if;
  if to_regprocedure('public.create_question_item(uuid,uuid,text,text,numeric,text,text,jsonb)') is null then
    raise exception 'Atomic question creation RPC is missing';
  end if;
  if to_regprocedure('public.create_exam_from_bank_questions(uuid,uuid,uuid,uuid,uuid,text,timestamptz,timestamptz,uuid[])') is null
     or to_regprocedure('public.transition_exam_status(uuid,uuid,text)') is null then
    raise exception 'Guarded exam creation or lifecycle RPC is missing';
  end if;
  if not exists (
    select 1 from pg_policy p
    where p.polrelid='public.exams'::regclass
      and p.polname='exams_scoped_read'
  ) then
    raise exception 'Published exam metadata policy for student/guardian is missing';
  end if;
  if to_regprocedure('public.enqueue_omr_submission(uuid,uuid,uuid,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.complete_omr_processing(uuid,uuid,jsonb,integer)') is null
     or to_regprocedure('public.review_omr_submission(uuid,uuid,jsonb,text)') is null then
    raise exception 'Secure OMR intake, trusted scoring or manual review RPC is missing';
  end if;
  if has_table_privilege('authenticated','public.omr_submissions','INSERT')
     or has_table_privilege('authenticated','public.omr_submissions','UPDATE')
     or has_table_privilege('authenticated','public.omr_submissions','DELETE')
     or has_table_privilege('authenticated','public.exam_results','INSERT')
     or has_table_privilege('authenticated','public.exam_results','UPDATE')
     or has_table_privilege('authenticated','public.exam_results','DELETE')
     or has_table_privilege('authenticated','public.omr_answer_marks','INSERT')
     or has_table_privilege('authenticated','public.omr_answer_marks','UPDATE')
     or has_table_privilege('authenticated','public.omr_answer_marks','DELETE')
     or not has_table_privilege('service_role','public.omr_answer_marks','INSERT')
     or not has_table_privilege('authenticated','public.omr_answer_marks','SELECT') then
    raise exception 'OMR results and answer marks must be written only through controlled functions.';
  end if;
  if has_table_privilege('authenticated','public.exams','INSERT')
     or has_table_privilege('authenticated','public.exams','UPDATE')
     or has_table_privilege('authenticated','public.exam_questions','INSERT')
     or has_table_privilege('authenticated','public.exam_questions','UPDATE')
     or has_table_privilege('authenticated','public.exam_questions','DELETE')
     or not has_column_privilege('authenticated','public.exams','id','SELECT') then
    raise exception 'Exam changes must use guarded RPCs and read privileges.';
  end if;
  if has_table_privilege('authenticated','public.question_items','INSERT')
     or has_table_privilege('authenticated','public.question_items','DELETE')
     or has_table_privilege('authenticated','public.question_options','INSERT')
     or has_table_privilege('authenticated','public.question_options','UPDATE')
     or has_table_privilege('authenticated','public.question_options','DELETE')
     or has_table_privilege('authenticated','public.question_banks','UPDATE')
     or has_table_privilege('authenticated','public.question_banks','DELETE')
     or not has_column_privilege('authenticated','public.question_items','status','UPDATE')
     or not has_column_privilege('authenticated','public.question_banks','status','UPDATE') then
    raise exception 'Question bank privileges must enforce atomic creation and soft archival.';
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

  select id into v_guardian
  from public.guardian_profiles
  where institution_id=v_inst and user_id=v_uid;

  if v_guardian is null then
    raise exception 'Guardian membership trigger did not create a guardian profile.';
  end if;

  insert into public.student_profiles(id,institution_id,student_number,full_name)
  values
    (v_student_linked,v_inst,'RLS-LINKED','Synthetic Linked Student'),
    (v_student_unlinked,v_inst,'RLS-UNLINKED','Synthetic Unlinked Student')
  on conflict (id) do nothing;

  insert into public.student_guardians(institution_id,student_id,guardian_id,relationship,is_active)
  values (v_inst,v_student_linked,v_guardian,'parent',true)
  on conflict (institution_id,student_id,guardian_id) do nothing;

  insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,created_at,updated_at)
  values (v_teacher_uid,'authenticated','authenticated','teacher-fixture@seas.invalid','',now(),now(),now())
  on conflict (id) do nothing;

  insert into public.institution_memberships(institution_id,user_id,role,status)
  values (v_inst,v_teacher_uid,'teacher','active')
  on conflict do nothing;

  insert into public.academic_years(id,institution_id,name,starts_on,ends_on,status)
  values (v_year,v_inst,'Synthetic 2026-2027',date '2026-09-01',date '2027-06-30','active')
  on conflict (id) do nothing;

  insert into public.academic_units(id,institution_id,academic_year_id,unit_type,name,code)
  values (v_unit,v_inst,v_year,'class','Synthetic Class','SYN-1')
  on conflict (id) do nothing;
  insert into public.academic_units(id,institution_id,academic_year_id,unit_type,name,code)
  values (v_stage,v_inst,v_year,'stage','Synthetic Stage','SYN-STAGE')
  on conflict (id) do nothing;

  insert into public.subjects(id,institution_id,code,name)
  values (v_subject,v_inst,'SYN-SUB','Synthetic Subject')
  on conflict (id) do nothing;

  select id into v_teacher_profile
  from public.teacher_profiles
  where institution_id=v_inst and user_id=v_teacher_uid;

  if v_teacher_profile is null then
    raise exception 'Teacher membership trigger did not create a teacher profile.';
  end if;

  update public.teacher_profiles
  set employee_number='SYN-TEACHER',
      full_name='Synthetic Teacher',
      status='active'
  where institution_id=v_inst and id=v_teacher_profile;

  insert into public.student_enrollments(
    institution_id,student_id,academic_year_id,academic_unit_id,status
  ) values
    (v_inst,v_student_linked,v_year,v_unit,'enrolled'),
    (v_inst,v_student_unlinked,v_year,v_unit,'enrolled')
  on conflict (institution_id,student_id,academic_year_id) do nothing;

  insert into public.teacher_assignments(
    institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id
  ) values (v_inst,v_teacher_profile,v_unit,v_subject,v_year)
  on conflict (institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id) do nothing;

  insert into public.assignments(
    id,institution_id,academic_year_id,academic_unit_id,subject_id,teacher_id,
    title,instructions,status,published_at,created_by
  ) values (
    v_assignment,v_inst,v_year,v_unit,v_subject,v_teacher_profile,
    'Synthetic assignment','Fixture only','published',now(),v_teacher_uid
  ) on conflict (id) do nothing;

  insert into public.question_banks(
    id,institution_id,subject_id,owner_user_id,name,visibility,status
  ) values (
    v_bank,v_inst,v_subject,v_teacher_uid,'Synthetic private bank','private','active'
  ) on conflict (id) do nothing;

  insert into public.assignment_submissions(
    id,institution_id,assignment_id,student_id,submission_text,status,submitted_at
  ) values
    (v_submission_linked,v_inst,v_assignment,v_student_linked,'linked fixture','submitted',now()),
    (v_submission_unlinked,v_inst,v_assignment,v_student_unlinked,'unlinked fixture','submitted',now())
  on conflict (id) do nothing;

  insert into public.notifications(
    id,institution_id,title,body,category,created_by,published_at
  ) values (
    v_notification,v_inst,'Synthetic notice','Fixture only','general',v_teacher_uid,now()
  ) on conflict (id) do nothing;

  insert into public.notification_recipients(institution_id,notification_id,user_id)
  values
    (v_inst,v_notification,v_uid),
    (v_inst,v_notification,v_teacher_uid)
  on conflict (institution_id,notification_id,user_id) do nothing;

  perform set_config('request.jwt.claim.sub',v_uid::text,true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  execute 'set local role authenticated';

  select count(*) into v_visible
  from public.student_profiles
  where institution_id=v_inst;

  if v_visible <> 1 then
    raise exception 'Guardian isolation failed: visible student rows %, expected 1',v_visible;
  end if;

  select count(*) into v_visible from public.student_enrollments where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Guardian enrollment isolation failed: visible rows %, expected 1',v_visible;
  end if;

  select count(*) into v_visible from public.assignments where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Guardian assignment visibility failed: visible rows %, expected 1',v_visible;
  end if;

  select count(*) into v_visible from public.assignment_submissions where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Guardian submission isolation failed: visible rows %, expected 1',v_visible;
  end if;

  select count(*) into v_visible from public.question_banks where institution_id=v_inst;
  if v_visible <> 0 then
    raise exception 'Guardian must not read private question banks; visible rows %',v_visible;
  end if;

  select count(*) into v_visible from public.notifications where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Guardian should read only the notification explicitly addressed to them; visible rows %',v_visible;
  end if;

  select count(*) into v_visible from public.notification_recipients where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Guardian recipient isolation failed: visible rows %, expected 1',v_visible;
  end if;

  reset role;

  perform set_config('request.jwt.claim.sub',v_teacher_uid::text,true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  execute 'set local role authenticated';

  select count(*) into v_visible from public.student_profiles where institution_id=v_inst;
  if v_visible <> 2 then
    raise exception 'Assigned teacher student scope failed: visible rows %, expected 2',v_visible;
  end if;

  select count(*) into v_visible from public.student_enrollments where institution_id=v_inst;
  if v_visible <> 2 then
    raise exception 'Assigned teacher enrollment scope failed: visible rows %, expected 2',v_visible;
  end if;

  select count(*) into v_visible from public.assignment_submissions where institution_id=v_inst;
  if v_visible <> 2 then
    raise exception 'Assigned teacher submission scope failed: visible rows %, expected 2',v_visible;
  end if;

  select count(*) into v_visible from public.question_banks where institution_id=v_inst;
  if v_visible <> 1 then
    raise exception 'Question bank owner access failed: visible rows %, expected 1',v_visible;
  end if;

  reset role;

  -- Atomic student registration: account profile + annual enrollment commit together.
  insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,created_at,updated_at)
  values (v_registrar_uid,'authenticated','authenticated','registrar-fixture@seas.invalid','',now(),now(),now())
  on conflict (id) do nothing;

  insert into public.institution_memberships(institution_id,user_id,role,status)
  values (v_inst,v_registrar_uid,'registrar','active')
  on conflict do nothing;

  perform set_config('request.jwt.claim.sub',v_registrar_uid::text,true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  execute 'set local role authenticated';

  select public.register_student(
    v_inst,'RLS-REG-001','Synthetic Registered Student',v_year,v_unit,
    'test-register-student-key-0001',null,null
  ) into v_registration_one;

  select public.register_student(
    v_inst,'RLS-REG-001','Synthetic Registered Student',v_year,v_unit,
    'test-register-student-key-0001',null,null
  ) into v_registration_two;

  if v_registration_one->>'student_id' is distinct from v_registration_two->>'student_id'
     or v_registration_one->>'enrollment_id' is distinct from v_registration_two->>'enrollment_id' then
    raise exception 'Student registration idempotency failed: repeated request returned different records.';
  end if;

  v_registered_student := (v_registration_one->>'student_id')::uuid;

  select count(*) into v_visible
  from public.student_profiles
  where institution_id=v_inst and student_number='RLS-REG-001';

  if v_visible <> 1 then
    raise exception 'Student registration created % profile rows; expected 1.',v_visible;
  end if;

  select count(*) into v_visible
  from public.student_enrollments
  where institution_id=v_inst and student_id=v_registered_student and academic_year_id=v_year;

  if v_visible <> 1 then
    raise exception 'Student registration created % enrollment rows; expected 1.',v_visible;
  end if;

  begin
    perform public.register_student(
      v_inst,'RLS-REG-STAGE-001','Invalid Stage Registration',v_year,v_stage,
      'test-register-stage-invalid-0001',null,null
    );
    raise exception 'Student registration accepted a stage instead of a class or section.';
  exception when others then
    if sqlerrm not like 'ACADEMIC_UNIT_NOT_IN_YEAR:%' then
      raise;
    end if;
  end;

  reset role;
  if has_table_privilege('authenticated','public.institutions','UPDATE')
     or has_table_privilege('authenticated','public.institutions','INSERT')
     or has_table_privilege('authenticated','public.institutions','DELETE')
     or not has_column_privilege('authenticated','public.institutions','name','UPDATE')
     or not has_column_privilege('authenticated','public.institutions','logo_path','UPDATE')
     or has_column_privilege('authenticated','public.institutions','slug','UPDATE')
     or has_column_privilege('authenticated','public.institutions','status','UPDATE') then
    raise exception 'Institution settings privileges must be limited to approved branding and contact fields.';
  end if;
  if not exists (
    select 1 from storage.buckets
    where id='institution-logos' and public=true and file_size_limit=3145728
  ) then
    raise exception 'Institution logo storage bucket is missing or incorrectly configured.';
  end if;
  if not exists (
    select 1 from pg_policy
    where polrelid='storage.objects'::regclass
      and polname='institution_logos_admin_insert'
  ) then
    raise exception 'Institution logo upload policy is missing.';
  end if;
end;
$$;

select 'core_schema_and_rls_invariants_passed' as result;
