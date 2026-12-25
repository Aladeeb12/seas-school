-- Durable exam snapshots and guarded exam lifecycle.
-- The snapshot preserves the question as authored even if the source bank is
-- later edited or archived. Correct answers remain separate from display data.
alter table public.exam_questions
  add column if not exists source_question_id uuid,
  add column if not exists question_snapshot jsonb not null default '{}'::jsonb;

alter table public.exam_questions
  add constraint exam_questions_snapshot_object_check
  check (jsonb_typeof(question_snapshot) = 'object');

create or replace function public.create_exam_from_bank_questions(
  p_institution_id uuid,
  p_academic_year_id uuid,
  p_academic_unit_id uuid,
  p_subject_id uuid,
  p_question_bank_id uuid,
  p_title text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_question_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, extensions, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_exam_id uuid;
  v_bank public.question_banks%rowtype;
  v_question public.question_items%rowtype;
  v_question_id uuid;
  v_sequence integer := 0;
  v_selected_count integer := 0;
  v_created_count integer := 0;
  v_correct_key text;
  v_options jsonb;
  v_snapshot jsonb;
  v_is_exam_manager boolean := false;
  v_is_teacher_assigned boolean := false;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before creating an exam.';
  end if;

  if p_title is null or length(trim(p_title)) not between 1 and 200 then
    raise exception 'INVALID_EXAM_TITLE: exam title is required and limited to 200 characters.';
  end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'INVALID_EXAM_WINDOW: end time must be after start time.';
  end if;
  if p_question_ids is null or cardinality(p_question_ids) < 1
     or cardinality(p_question_ids) > 300 then
    raise exception 'INVALID_EXAM_QUESTIONS: select between 1 and 300 questions.';
  end if;

  select count(distinct selected_id)
    into v_selected_count
  from unnest(p_question_ids) as selected(selected_id);
  if v_selected_count <> cardinality(p_question_ids) then
    raise exception 'DUPLICATE_EXAM_QUESTION: a question may be added only once.';
  end if;

  v_is_exam_manager := private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','exam_officer']
  );

  if not v_is_exam_manager then
    select exists (
      select 1
      from public.teacher_profiles tp
      join public.teacher_assignments ta
        on ta.institution_id=tp.institution_id
       and ta.teacher_id=tp.id
      where tp.institution_id=p_institution_id
        and tp.user_id=v_actor
        and tp.status='active'
        and ta.academic_year_id=p_academic_year_id
        and ta.academic_unit_id=p_academic_unit_id
        and ta.subject_id=p_subject_id
    ) into v_is_teacher_assigned;

    if not v_is_teacher_assigned then
      raise exception 'EXAM_CREATE_FORBIDDEN: assigned teacher or exam manager role required.';
    end if;
  end if;

  if not exists (
    select 1 from public.academic_years ay
    where ay.institution_id=p_institution_id
      and ay.id=p_academic_year_id
      and ay.status in ('planned','active')
  ) then
    raise exception 'ACADEMIC_YEAR_UNAVAILABLE: choose a planned or active academic year.';
  end if;

  if not exists (
    select 1 from public.academic_units au
    where au.institution_id=p_institution_id
      and au.id=p_academic_unit_id
      and au.academic_year_id=p_academic_year_id
      and au.is_active
      and au.unit_type in ('class','section')
  ) then
    raise exception 'EXAM_UNIT_UNAVAILABLE: choose an active class or section in the selected year.';
  end if;

  if not exists (
    select 1 from public.subjects s
    where s.institution_id=p_institution_id
      and s.id=p_subject_id
      and s.is_active
  ) then
    raise exception 'EXAM_SUBJECT_UNAVAILABLE: choose an active subject.';
  end if;

  select * into v_bank
  from public.question_banks qb
  where qb.institution_id=p_institution_id
    and qb.id=p_question_bank_id
    and qb.status='active'
  for share;

  if not found then
    raise exception 'QUESTION_BANK_NOT_FOUND: active question bank was not found.';
  end if;

  if not v_is_exam_manager
     and v_bank.owner_user_id<>v_actor
     and not (
       v_bank.visibility='institution'
       and private.has_institution_role(p_institution_id,array['teacher'])
     ) then
    raise exception 'QUESTION_BANK_FORBIDDEN: you cannot use this question bank.';
  end if;

  insert into public.exams(
    institution_id,academic_year_id,academic_unit_id,subject_id,
    title,exam_type,status,starts_at,ends_at,created_by
  ) values (
    p_institution_id,p_academic_year_id,p_academic_unit_id,p_subject_id,
    trim(p_title),'omr','draft',p_starts_at,p_ends_at,v_actor
  )
  returning id into v_exam_id;

  foreach v_question_id in array p_question_ids
  loop
    select * into v_question
    from public.question_items qi
    where qi.institution_id=p_institution_id
      and qi.question_bank_id=p_question_bank_id
      and qi.id=v_question_id
      and qi.status='active';

    if not found then
      raise exception 'QUESTION_NOT_AVAILABLE: a selected question is missing, archived or outside the chosen bank.';
    end if;

    if v_question.question_type not in ('multiple_choice','true_false') then
      raise exception 'UNSUPPORTED_QUESTION_TYPE: only multiple choice and true/false questions are supported.';
    end if;

    select
      count(*),
      count(*) filter (where qo.is_correct),
      max(qo.option_key) filter (where qo.is_correct),
      coalesce(
        jsonb_agg(
          jsonb_build_object(
            'option_key',qo.option_key,
            'option_text',qo.option_text
          ) order by qo.sequence_number
        ),
        '[]'::jsonb
      )
    into v_created_count,v_selected_count,v_correct_key,v_options
    from public.question_options qo
    where qo.institution_id=p_institution_id
      and qo.question_id=v_question_id;

    if v_created_count<2 or v_created_count>6 or v_selected_count<>1
       or v_correct_key is null then
      raise exception 'QUESTION_OPTIONS_INVALID: every exam question must have 2 to 6 options and exactly one correct answer.';
    end if;

    v_sequence := v_sequence+1;
    v_snapshot := jsonb_build_object(
      'prompt',v_question.prompt,
      'question_type',v_question.question_type,
      'points',v_question.points,
      'difficulty',v_question.difficulty,
      'explanation',v_question.explanation,
      'options',v_options
    );

    insert into public.exam_questions(
      institution_id,exam_id,sequence_number,question_type,points,
      answer_key,source_question_id,question_snapshot
    ) values (
      p_institution_id,v_exam_id,v_sequence,v_question.question_type,
      v_question.points,
      jsonb_build_object('correct_option_key',v_correct_key),
      v_question.id,v_snapshot
    );
  end loop;

  return jsonb_build_object(
    'exam_id',v_exam_id,
    'questions_count',v_sequence,
    'status','draft'
  );
end;
$$;

create or replace function public.transition_exam_status(
  p_institution_id uuid,
  p_exam_id uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_exam public.exams%rowtype;
  v_is_manager boolean;
  v_is_exam_officer boolean;
  v_is_assigned_teacher boolean;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before changing an exam.';
  end if;
  if coalesce(p_status,'') not in (
    'scheduled','in_progress','under_review','approved','published','archived'
  ) then
    raise exception 'INVALID_EXAM_STATUS: unsupported exam transition.';
  end if;

  select * into v_exam
  from public.exams e
  where e.institution_id=p_institution_id and e.id=p_exam_id
  for update;

  if not found then
    raise exception 'EXAM_NOT_FOUND: exam was not found.';
  end if;

  v_is_manager := private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin']
  );
  v_is_exam_officer := private.has_institution_role(
    p_institution_id,array['exam_officer']
  );
  select exists (
    select 1
    from public.teacher_profiles tp
    join public.teacher_assignments ta
      on ta.institution_id=tp.institution_id
     and ta.teacher_id=tp.id
    where tp.institution_id=p_institution_id
      and tp.user_id=v_actor
      and tp.status='active'
      and ta.academic_year_id=v_exam.academic_year_id
      and ta.academic_unit_id=v_exam.academic_unit_id
      and ta.subject_id=v_exam.subject_id
  ) into v_is_assigned_teacher;

  if not (v_is_manager or v_is_exam_officer or v_is_assigned_teacher) then
    raise exception 'EXAM_TRANSITION_FORBIDDEN: assigned teacher or exam manager role required.';
  end if;

  if p_status in ('approved','published','archived')
     and not (v_is_manager or v_is_exam_officer) then
    raise exception 'EXAM_APPROVAL_FORBIDDEN: only institution managers or exam officers can approve, publish or archive exams.';
  end if;

  if v_exam.status='archived' then
    raise exception 'EXAM_ARCHIVED: archived exams cannot be changed.';
  end if;

  if not (
    (v_exam.status='draft' and p_status in ('scheduled','in_progress','archived'))
    or (v_exam.status='scheduled' and p_status in ('in_progress','under_review','archived'))
    or (v_exam.status='in_progress' and p_status in ('under_review','archived'))
    or (v_exam.status='under_review' and p_status in ('approved','archived'))
    or (v_exam.status='approved' and p_status in ('published','archived'))
  ) then
    raise exception 'INVALID_EXAM_TRANSITION: the requested status is not allowed from the current state.';
  end if;

  update public.exams
  set status=p_status,
      approved_by=case when p_status='approved' then v_actor else approved_by end,
      published_at=case when p_status='published' then now() else published_at end
  where institution_id=p_institution_id and id=p_exam_id;

  return jsonb_build_object(
    'exam_id',p_exam_id,
    'status',p_status,
    'approved_by',case when p_status='approved' then v_actor else v_exam.approved_by end
  );
end;
$$;

revoke insert,update,delete on public.exams from anon,authenticated;
revoke insert,update,delete on public.exam_questions from anon,authenticated;
revoke all on function public.create_exam_from_bank_questions(
  uuid,uuid,uuid,uuid,uuid,text,timestamptz,timestamptz,uuid[]
) from public,anon;
revoke all on function public.transition_exam_status(uuid,uuid,text)
  from public,anon;

grant execute on function public.create_exam_from_bank_questions(
  uuid,uuid,uuid,uuid,uuid,text,timestamptz,timestamptz,uuid[]
) to authenticated;
grant execute on function public.transition_exam_status(uuid,uuid,text)
  to authenticated;
