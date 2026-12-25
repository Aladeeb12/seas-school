-- Publish results together with the exam and expose published exam metadata
-- only to the student/guardian who owns a published result.
-- Students and guardians may see an exam only when a result belonging to them
-- (or a linked child) has been published.
drop policy if exists exams_scoped_read on public.exams;
create policy exams_scoped_read on public.exams
for select to authenticated using (
  private.has_institution_role(
    institution_id,array['institution_admin','school_admin','registrar','exam_officer']
  )
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
  or exists (
    select 1 from public.exam_results r
    where r.institution_id=exams.institution_id
      and r.exam_id=exams.id
      and r.status='published'
      and (
        exists (
          select 1 from public.student_profiles sp
          where sp.institution_id=r.institution_id
            and sp.id=r.student_id
            and sp.user_id=auth.uid()
        )
        or private.is_linked_guardian(r.institution_id,r.student_id)
      )
  )
);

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

  if p_status='approved' then
    if exists (
      select 1 from public.omr_submissions s
      where s.institution_id=p_institution_id
        and s.exam_id=p_exam_id
        and s.processing_status not in ('approved','rejected','duplicate')
    ) then
      raise exception 'OMR_REVIEWS_PENDING: all uploaded answer sheets must be reviewed or rejected before exam approval.';
    end if;

    if not exists (
      select 1 from public.exam_results r
      where r.institution_id=p_institution_id
        and r.exam_id=p_exam_id
    ) then
      raise exception 'EXAM_RESULTS_EMPTY: no OMR results exist for this exam.';
    end if;

    if exists (
      select 1 from public.exam_results r
      where r.institution_id=p_institution_id
        and r.exam_id=p_exam_id
        and r.status not in ('approved','excluded')
    ) then
      raise exception 'EXAM_RESULTS_PENDING: every result must be approved or excluded before exam approval.';
    end if;
  end if;

  if p_status='published' then
    if not exists (
      select 1 from public.exam_results r
      where r.institution_id=p_institution_id
        and r.exam_id=p_exam_id
    ) then
      raise exception 'EXAM_RESULTS_EMPTY: no results are available to publish.';
    end if;

    if exists (
      select 1 from public.exam_results r
      where r.institution_id=p_institution_id
        and r.exam_id=p_exam_id
        and r.status not in ('approved','excluded')
    ) then
      raise exception 'EXAM_RESULTS_PENDING: results cannot be published until every result is approved or excluded.';
    end if;
  end if;

  update public.exams
  set status=p_status,
      approved_by=case when p_status='approved' then v_actor else approved_by end,
      published_at=case when p_status='published' then now() else published_at end
  where institution_id=p_institution_id and id=p_exam_id;

  if p_status='published' then
    update public.exam_results
    set status='published',
        published_at=now(),
        updated_at=now()
    where institution_id=p_institution_id
      and exam_id=p_exam_id
      and status='approved';
  end if;

  return jsonb_build_object(
    'exam_id',p_exam_id,
    'status',p_status,
    'approved_by',case when p_status='approved' then v_actor else v_exam.approved_by end
  );
end;
$$;
