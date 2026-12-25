-- Protect assignment lifecycle and grading: identity, scope and grading actor
-- are resolved by the server, not accepted from client-provided row updates.

create or replace function public.set_assignment_status(
  p_institution_id uuid,
  p_assignment_id uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_assignment public.assignments%rowtype;
  v_is_manager boolean := false;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before changing assignment state.';
  end if;

  if p_status not in ('published','closed','archived') then
    raise exception 'INVALID_ASSIGNMENT_STATUS: unsupported assignment transition.';
  end if;

  v_is_manager := private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin']
  );

  select * into v_assignment
  from public.assignments
  where institution_id=p_institution_id and id=p_assignment_id
  for update;

  if not found then
    raise exception 'ASSIGNMENT_NOT_FOUND: assignment was not found.';
  end if;

  if not v_is_manager and not private.is_assigned_teacher(
    p_institution_id,v_assignment.academic_unit_id,v_assignment.subject_id
  ) then
    raise exception 'ASSIGNMENT_FORBIDDEN: only the assigned teacher or institution manager can change its state.';
  end if;

  if v_assignment.status='archived' then
    raise exception 'ASSIGNMENT_ARCHIVED: archived assignments cannot be changed.';
  end if;

  if v_assignment.status='draft' and p_status='closed' then
    raise exception 'INVALID_ASSIGNMENT_TRANSITION: publish a draft before closing it.';
  end if;

  update public.assignments
  set status=p_status,
      published_at=case
        when p_status='published' then coalesce(published_at,now())
        else published_at
      end,
      updated_at=now()
  where institution_id=p_institution_id and id=p_assignment_id;

  return jsonb_build_object(
    'assignment_id',p_assignment_id,
    'status',p_status,
    'published_at',case
      when p_status='published' then coalesce(v_assignment.published_at,now())
      else v_assignment.published_at
    end
  );
end;
$$;

create or replace function public.grade_assignment_submission(
  p_institution_id uuid,
  p_submission_id uuid,
  p_score numeric,
  p_feedback text,
  p_status text default 'graded'
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_submission public.assignment_submissions%rowtype;
  v_assignment public.assignments%rowtype;
  v_is_manager boolean := false;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before grading submissions.';
  end if;

  if p_status not in ('graded','returned') then
    raise exception 'INVALID_SUBMISSION_STATUS: grading status must be graded or returned.';
  end if;
  if p_score is not null and p_score < 0 then
    raise exception 'INVALID_SCORE: score cannot be negative.';
  end if;
  if p_feedback is not null and length(p_feedback)>4000 then
    raise exception 'FEEDBACK_TOO_LONG: feedback cannot exceed 4000 characters.';
  end if;

  select * into v_submission
  from public.assignment_submissions
  where institution_id=p_institution_id and id=p_submission_id
  for update;

  if not found then
    raise exception 'SUBMISSION_NOT_FOUND: assignment submission was not found.';
  end if;

  select * into v_assignment
  from public.assignments
  where institution_id=p_institution_id and id=v_submission.assignment_id;

  if not found then
    raise exception 'ASSIGNMENT_NOT_FOUND: parent assignment was not found.';
  end if;

  v_is_manager := private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin']
  );

  if not v_is_manager and not private.is_assigned_teacher(
    p_institution_id,v_assignment.academic_unit_id,v_assignment.subject_id
  ) then
    raise exception 'GRADING_FORBIDDEN: only the assigned teacher or institution manager can grade this submission.';
  end if;

  update public.assignment_submissions
  set score=p_score,
      feedback=nullif(trim(coalesce(p_feedback,'')),''),
      status=p_status,
      graded_by=v_actor,
      graded_at=now(),
      updated_at=now()
  where institution_id=p_institution_id and id=p_submission_id;

  return jsonb_build_object(
    'submission_id',p_submission_id,
    'status',p_status,
    'graded_by',v_actor,
    'graded_at',now()
  );
end;
$$;

revoke update on public.assignments from anon,authenticated;
revoke update on public.assignment_submissions from anon,authenticated;

revoke all on function public.set_assignment_status(uuid,uuid,text)
  from public,anon;
revoke all on function public.grade_assignment_submission(uuid,uuid,numeric,text,text)
  from public,anon;

grant execute on function public.set_assignment_status(uuid,uuid,text)
  to authenticated;
grant execute on function public.grade_assignment_submission(uuid,uuid,numeric,text,text)
  to authenticated;
