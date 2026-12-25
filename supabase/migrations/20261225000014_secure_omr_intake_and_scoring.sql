-- Secure OMR intake, immutable detected answers and server-side scoring.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values (
  'omr-sheets',
  'omr-sheets',
  false,
  12582912,
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update
set public=false,
    file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists omr_sheets_staff_upload on storage.objects;
create policy omr_sheets_staff_upload on storage.objects
for insert to authenticated
with check (
  bucket_id='omr-sheets'
  and cardinality(storage.foldername(name))=2
  and exists (
    select 1
    from public.exams e
    where e.institution_id::text=(storage.foldername(name))[1]
      and e.id::text=(storage.foldername(name))[2]
      and e.exam_type='omr'
      and e.status in ('scheduled','in_progress')
      and (
        private.has_institution_role(
          e.institution_id,array['institution_admin','school_admin','registrar','exam_officer']
        )
        or exists (
          select 1
          from public.teacher_profiles tp
          join public.teacher_assignments ta
            on ta.institution_id=tp.institution_id and ta.teacher_id=tp.id
          where tp.institution_id=e.institution_id
            and tp.user_id=auth.uid()
            and tp.status='active'
            and ta.academic_year_id=e.academic_year_id
            and ta.academic_unit_id=e.academic_unit_id
            and ta.subject_id=e.subject_id
        )
      )
  )
);

drop policy if exists omr_sheets_staff_read on storage.objects;
create policy omr_sheets_staff_read on storage.objects
for select to authenticated
using (
  bucket_id='omr-sheets'
  and cardinality(storage.foldername(name))=2
  and exists (
    select 1
    from public.exams e
    where e.institution_id::text=(storage.foldername(name))[1]
      and e.id::text=(storage.foldername(name))[2]
      and (
        private.has_institution_role(
          e.institution_id,array['institution_admin','school_admin','registrar','exam_officer']
        )
        or exists (
          select 1
          from public.teacher_profiles tp
          join public.teacher_assignments ta
            on ta.institution_id=tp.institution_id and ta.teacher_id=tp.id
          where tp.institution_id=e.institution_id
            and tp.user_id=auth.uid()
            and tp.status='active'
            and ta.academic_year_id=e.academic_year_id
            and ta.academic_unit_id=e.academic_unit_id
            and ta.subject_id=e.subject_id
        )
      )
  )
);

create table if not exists public.omr_detected_answers (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  submission_id uuid not null,
  exam_question_id uuid not null,
  selected_option_key text,
  confidence numeric(5,4) not null check (confidence between 0 and 1),
  is_correct boolean,
  review_required boolean not null default false,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,submission_id,exam_question_id),
  foreign key (institution_id,submission_id)
    references public.omr_submissions(institution_id,id) on delete restrict,
  foreign key (institution_id,exam_question_id)
    references public.exam_questions(institution_id,id) on delete restrict
);

alter table public.omr_detected_answers enable row level security;
create policy omr_detected_answers_staff_read on public.omr_detected_answers
for select to authenticated
using (
  private.has_institution_role(
    institution_id,array['institution_admin','school_admin','registrar','exam_officer']
  )
  or exists (
    select 1
    from public.omr_submissions s
    join public.exams e
      on e.institution_id=s.institution_id and e.id=s.exam_id
    join public.teacher_profiles tp on tp.institution_id=e.institution_id
    join public.teacher_assignments ta
      on ta.institution_id=tp.institution_id
     and ta.teacher_id=tp.id
     and ta.academic_year_id=e.academic_year_id
     and ta.academic_unit_id=e.academic_unit_id
     and ta.subject_id=e.subject_id
    where s.institution_id=omr_detected_answers.institution_id
      and s.id=omr_detected_answers.submission_id
      and tp.user_id=auth.uid()
      and tp.status='active'
  )
);

revoke all on public.omr_detected_answers from anon,authenticated;
grant select on public.omr_detected_answers to authenticated;
grant insert,update,delete on public.omr_detected_answers to service_role;
grant insert,update,delete on public.omr_submissions to service_role;
grant insert,update,delete on public.exam_results to service_role;

create or replace function public.enqueue_omr_submission(
  p_institution_id uuid,
  p_exam_id uuid,
  p_student_id uuid,
  p_template_id uuid,
  p_sheet_identifier text,
  p_source text,
  p_storage_path text,
  p_idempotency_key text,
  p_scan_metadata jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, storage, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_exam public.exams%rowtype;
  v_existing public.omr_submissions%rowtype;
  v_submission_id uuid;
  v_allowed boolean := false;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before uploading an answer sheet.';
  end if;
  if coalesce(p_source,'') not in ('android_camera','windows_scanner','manual_import') then
    raise exception 'INVALID_OMR_SOURCE: unsupported scan source.';
  end if;
  if p_storage_path is null
     or length(p_storage_path)>500
     or p_storage_path like '%..%'
     or split_part(p_storage_path,'/',1)<>p_institution_id::text
     or split_part(p_storage_path,'/',2)<>p_exam_id::text
     or split_part(p_storage_path,'/',3)='' then
    raise exception 'INVALID_OMR_STORAGE_PATH: uploaded image must use institution/exam/file path.';
  end if;
  if p_idempotency_key is null
     or length(trim(p_idempotency_key)) not between 12 and 160 then
    raise exception 'INVALID_OMR_IDEMPOTENCY_KEY: provide a stable idempotency key.';
  end if;
  if p_scan_metadata is null or jsonb_typeof(p_scan_metadata)<>'object'
     or octet_length(p_scan_metadata::text)>4096 then
    raise exception 'INVALID_SCAN_METADATA: scan metadata must be an object under 4 KB.';
  end if;

  select * into v_exam
  from public.exams e
  where e.institution_id=p_institution_id and e.id=p_exam_id
  for share;
  if not found or v_exam.exam_type<>'omr' then
    raise exception 'OMR_EXAM_NOT_FOUND: active OMR exam was not found.';
  end if;
  if v_exam.status not in ('scheduled','in_progress') then
    raise exception 'OMR_EXAM_NOT_OPEN: answer sheets can only be uploaded to scheduled or active exams.';
  end if;

  if not exists (
    select 1 from public.student_enrollments se
    where se.institution_id=p_institution_id
      and se.student_id=p_student_id
      and se.academic_year_id=v_exam.academic_year_id
      and se.academic_unit_id=v_exam.academic_unit_id
      and se.status='enrolled'
  ) then
    raise exception 'OMR_STUDENT_NOT_ENROLLED: student is not enrolled in the exam class.';
  end if;

  if p_template_id is not null and not exists (
    select 1 from public.exam_templates et
    where et.institution_id=p_institution_id
      and et.exam_id=p_exam_id
      and et.id=p_template_id
      and et.is_active
  ) then
    raise exception 'OMR_TEMPLATE_NOT_ACTIVE: the answer sheet template is not active for this exam.';
  end if;

  v_allowed := private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','registrar','exam_officer']
  );
  if not v_allowed then
    select exists (
      select 1
      from public.teacher_profiles tp
      join public.teacher_assignments ta
        on ta.institution_id=tp.institution_id and ta.teacher_id=tp.id
      where tp.institution_id=p_institution_id
        and tp.user_id=v_actor
        and tp.status='active'
        and ta.academic_year_id=v_exam.academic_year_id
        and ta.academic_unit_id=v_exam.academic_unit_id
        and ta.subject_id=v_exam.subject_id
    ) into v_allowed;
  end if;
  if not v_allowed then
    raise exception 'OMR_UPLOAD_FORBIDDEN: assigned teacher or exam staff role required.';
  end if;

  if not exists (
    select 1 from storage.objects so
    where so.bucket_id='omr-sheets' and so.name=p_storage_path
  ) then
    raise exception 'OMR_IMAGE_NOT_UPLOADED: upload the image before creating its processing record.';
  end if;

  select * into v_existing
  from public.omr_submissions s
  where s.institution_id=p_institution_id
    and s.exam_id=p_exam_id
    and s.idempotency_key=trim(p_idempotency_key);

  if found then
    if v_existing.student_id<>p_student_id
       or v_existing.storage_path<>p_storage_path then
      raise exception 'OMR_IDEMPOTENCY_KEY_REUSED: the key belongs to another answer sheet.';
    end if;
    return jsonb_build_object(
      'submission_id',v_existing.id,
      'processing_status',v_existing.processing_status,
      'replayed',true
    );
  end if;

  insert into public.omr_submissions(
    institution_id,exam_id,student_id,template_id,sheet_identifier,
    source,storage_path,idempotency_key,processing_status,
    scan_metadata,captured_by,captured_at
  ) values (
    p_institution_id,p_exam_id,p_student_id,p_template_id,
    nullif(trim(coalesce(p_sheet_identifier,'')),''),
    p_source,p_storage_path,trim(p_idempotency_key),'queued',
    p_scan_metadata,v_actor,now()
  )
  on conflict (institution_id,exam_id,idempotency_key) do nothing
  returning id into v_submission_id;

  if v_submission_id is null then
    select * into v_existing
    from public.omr_submissions s
    where s.institution_id=p_institution_id
      and s.exam_id=p_exam_id
      and s.idempotency_key=trim(p_idempotency_key);
    if v_existing.student_id<>p_student_id
       or v_existing.storage_path<>p_storage_path then
      raise exception 'OMR_IDEMPOTENCY_KEY_REUSED: the key belongs to another answer sheet.';
    end if;
    return jsonb_build_object(
      'submission_id',v_existing.id,
      'processing_status',v_existing.processing_status,
      'replayed',true
    );
  end if;

  return jsonb_build_object(
    'submission_id',v_submission_id,
    'processing_status','queued',
    'replayed',false
  );
end;
$$;

create or replace function public.complete_omr_processing(
  p_institution_id uuid,
  p_submission_id uuid,
  p_answers jsonb,
  p_grading_version integer default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_submission public.omr_submissions%rowtype;
  v_exam public.exams%rowtype;
  v_item record;
  v_answer jsonb;
  v_question_id uuid;
  v_selected_key text;
  v_confidence numeric(5,4);
  v_answer_count integer;
  v_question_count integer;
  v_processed integer := 0;
  v_review_required boolean := false;
  v_score numeric(12,2) := 0;
  v_correct boolean;
  v_option_found boolean;
begin
  if auth.role()<>'service_role' then
    raise exception 'OMR_WORKER_REQUIRED: processing results can only be recorded by the trusted worker.';
  end if;
  if p_grading_version is null or p_grading_version<1 then
    raise exception 'INVALID_GRADING_VERSION: grading version must be positive.';
  end if;
  if p_answers is null or jsonb_typeof(p_answers)<>'array' then
    raise exception 'INVALID_OMR_ANSWERS: worker answers must be a JSON array.';
  end if;

  select * into v_submission
  from public.omr_submissions s
  where s.institution_id=p_institution_id and s.id=p_submission_id
  for update;
  if not found then
    raise exception 'OMR_SUBMISSION_NOT_FOUND: submission was not found.';
  end if;
  if v_submission.processing_status in ('approved','rejected','duplicate') then
    raise exception 'OMR_SUBMISSION_FINAL: final submissions cannot be processed again.';
  end if;

  select * into v_exam
  from public.exams e
  where e.institution_id=p_institution_id and e.id=v_submission.exam_id
  for share;
  if not found then
    raise exception 'OMR_EXAM_NOT_FOUND: parent exam was not found.';
  end if;

  select count(*) into v_question_count
  from public.exam_questions q
  where q.institution_id=p_institution_id and q.exam_id=v_exam.id;
  v_answer_count := jsonb_array_length(p_answers);
  if v_answer_count<>v_question_count then
    raise exception 'OMR_ANSWER_COUNT_MISMATCH: worker must return one detection per exam question.';
  end if;

  delete from public.omr_detected_answers
  where institution_id=p_institution_id and submission_id=p_submission_id;

  for v_item in
    select q.id,q.sequence_number,q.points,q.answer_key,q.question_snapshot
    from public.exam_questions q
    where q.institution_id=p_institution_id and q.exam_id=v_exam.id
    order by q.sequence_number
  loop
    select value into v_answer
    from jsonb_array_elements(p_answers)
    where value->>'exam_question_id'=v_item.id::text;

    if v_answer is null then
      raise exception 'OMR_QUESTION_DETECTION_MISSING: every question must have a detection record.';
    end if;

    v_question_id := (v_answer->>'exam_question_id')::uuid;
    v_selected_key := nullif(upper(trim(coalesce(v_answer->>'selected_option_key',''))),'');
    v_confidence := (v_answer->>'confidence')::numeric;

    if v_confidence is null or v_confidence<0 or v_confidence>1 then
      raise exception 'INVALID_OMR_CONFIDENCE: confidence must be between zero and one.';
    end if;

    v_option_found := v_selected_key is not null and exists (
      select 1
      from jsonb_array_elements(v_item.question_snapshot->'options') option_row
      where upper(option_row->>'option_key')=v_selected_key
    );

    if v_selected_key is not null and not v_option_found then
      raise exception 'INVALID_OMR_SELECTED_OPTION: detected option does not exist in the exam snapshot.';
    end if;

    v_correct := v_selected_key is not null
      and v_selected_key=upper(v_item.answer_key->>'correct_option_key');

    if v_confidence<0.85 or v_selected_key is null then
      v_review_required := true;
    end if;

    if v_correct then
      v_score := v_score+v_item.points;
    end if;

    insert into public.omr_detected_answers(
      institution_id,submission_id,exam_question_id,selected_option_key,
      confidence,is_correct,review_required
    ) values (
      p_institution_id,p_submission_id,v_item.id,v_selected_key,
      v_confidence,v_correct,(v_confidence<0.85 or v_selected_key is null)
    );
    v_processed := v_processed+1;
  end loop;

  insert into public.exam_results(
    institution_id,exam_id,student_id,raw_score,final_score,status,grading_version
  ) values (
    p_institution_id,v_exam.id,v_submission.student_id,v_score,v_score,
    case when v_review_required then 'review_required' else 'pending' end,
    p_grading_version
  )
  on conflict (institution_id,exam_id,student_id)
  do update set
    raw_score=excluded.raw_score,
    final_score=excluded.final_score,
    status=excluded.status,
    grading_version=excluded.grading_version,
    updated_at=now()
  where public.exam_results.status not in ('approved','published');

  if not found then
    raise exception 'OMR_RESULT_FINAL: an approved or published result cannot be overwritten.';
  end if;

  update public.omr_submissions
  set processing_status=case when v_review_required then 'review_required' else 'graded' end,
      detected_score=v_score,
      grading_version=p_grading_version,
      processed_at=now()
  where institution_id=p_institution_id and id=p_submission_id;

  return jsonb_build_object(
    'submission_id',p_submission_id,
    'questions_processed',v_processed,
    'detected_score',v_score,
    'review_required',v_review_required,
    'grading_version',p_grading_version
  );
end;
$$;

revoke all on function public.enqueue_omr_submission(
  uuid,uuid,uuid,uuid,text,text,text,text,jsonb
) from public,anon;
revoke all on function public.complete_omr_processing(uuid,uuid,jsonb,integer)
  from public,anon,authenticated;

grant execute on function public.enqueue_omr_submission(
  uuid,uuid,uuid,uuid,text,text,text,text,jsonb
) to authenticated;
grant execute on function public.complete_omr_processing(uuid,uuid,jsonb,integer)
  to service_role;

revoke insert,update,delete on public.omr_submissions from anon,authenticated;
revoke insert,update,delete on public.exam_results from anon,authenticated;
