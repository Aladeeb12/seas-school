-- Align teacher assignment validation with the actual table schema and create
-- question-bank items atomically with exactly one correct answer.

create or replace function private.ensure_teacher_assignment(
  p_institution_id uuid,
  p_teacher_id uuid,
  p_academic_unit_id uuid,
  p_subject_id uuid,
  p_academic_year_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.teacher_assignments ta
    where ta.institution_id=p_institution_id
      and ta.teacher_id=p_teacher_id
      and ta.academic_unit_id=p_academic_unit_id
      and ta.subject_id=p_subject_id
      and ta.academic_year_id=p_academic_year_id
  );
$$;

create or replace function public.create_question_item(
  p_institution_id uuid,
  p_question_bank_id uuid,
  p_question_type text,
  p_prompt text,
  p_points numeric,
  p_explanation text,
  p_difficulty text,
  p_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_bank public.question_banks%rowtype;
  v_question_id uuid;
  v_option jsonb;
  v_option_key text;
  v_option_text text;
  v_is_correct boolean;
  v_count integer;
  v_index integer := 0;
  v_correct_count integer := 0;
  v_correct_key text;
  v_key_count integer;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before adding a question.';
  end if;
  if p_question_type not in ('multiple_choice','true_false') then
    raise exception 'INVALID_QUESTION_TYPE: only multiple choice and true/false are supported.';
  end if;
  if p_prompt is null or length(trim(p_prompt)) not between 1 and 4000 then
    raise exception 'INVALID_QUESTION_PROMPT: question prompt is required and limited to 4000 characters.';
  end if;
  if p_points is null or p_points <= 0 or p_points > 1000 then
    raise exception 'INVALID_QUESTION_POINTS: points must be greater than zero and at most 1000.';
  end if;
  if p_difficulty not in ('easy','medium','hard') then
    raise exception 'INVALID_QUESTION_DIFFICULTY: choose easy, medium or hard.';
  end if;
  if p_explanation is not null and length(p_explanation)>4000 then
    raise exception 'EXPLANATION_TOO_LONG: explanation cannot exceed 4000 characters.';
  end if;
  if jsonb_typeof(p_options)<>'array' then
    raise exception 'INVALID_QUESTION_OPTIONS: options must be a JSON array.';
  end if;

  v_count := jsonb_array_length(p_options);
  if p_question_type='multiple_choice' and (v_count<2 or v_count>6) then
    raise exception 'INVALID_QUESTION_OPTIONS: multiple choice questions require 2 to 6 options.';
  end if;
  if p_question_type='true_false' and v_count<>2 then
    raise exception 'INVALID_QUESTION_OPTIONS: true/false questions require exactly two options.';
  end if;

  select * into v_bank
  from public.question_banks
  where institution_id=p_institution_id and id=p_question_bank_id
  for update;

  if not found or v_bank.status<>'active' then
    raise exception 'QUESTION_BANK_NOT_FOUND: active question bank was not found.';
  end if;

  if v_bank.owner_user_id<>v_actor
     and not private.has_institution_role(
       p_institution_id,array['institution_admin','school_admin','exam_officer']
     ) then
    raise exception 'QUESTION_BANK_FORBIDDEN: only the bank owner or an exam manager can add questions.';
  end if;

  select count(distinct upper(trim(value->>'option_key')))
    into v_key_count
  from jsonb_array_elements(p_options) as options(value);

  if v_key_count<>v_count then
    raise exception 'DUPLICATE_OPTION_KEY: option keys must be unique.';
  end if;

  if p_question_type='true_false' and (
    not exists (select 1 from jsonb_array_elements(p_options) x where upper(trim(x->>'option_key'))='T')
    or not exists (select 1 from jsonb_array_elements(p_options) x where upper(trim(x->>'option_key'))='F')
  ) then
    raise exception 'INVALID_TRUE_FALSE_OPTIONS: true/false keys must be T and F.';
  end if;

  for v_option in select value from jsonb_array_elements(p_options)
  loop
    v_option_key := upper(trim(coalesce(v_option->>'option_key','')));
    v_option_text := trim(coalesce(v_option->>'option_text',''));
    if v_option_key='' or length(v_option_key)>12 then
      raise exception 'INVALID_OPTION_KEY: option key is required and limited to 12 characters.';
    end if;
    if v_option_text='' or length(v_option_text)>1000 then
      raise exception 'INVALID_OPTION_TEXT: option text is required and limited to 1000 characters.';
    end if;
    if coalesce(v_option->>'is_correct','') not in ('true','false') then
      raise exception 'INVALID_CORRECT_ANSWER_FLAG: each option must declare is_correct.';
    end if;
    v_is_correct := (v_option->>'is_correct')::boolean;
    if v_is_correct then
      v_correct_count := v_correct_count+1;
      v_correct_key := v_option_key;
    end if;
  end loop;

  if v_correct_count<>1 then
    raise exception 'INVALID_CORRECT_ANSWER_COUNT: exactly one option must be correct.';
  end if;

  insert into public.question_items(
    institution_id,question_bank_id,question_type,prompt,points,
    explanation,difficulty,answer_key,status
  ) values (
    p_institution_id,p_question_bank_id,p_question_type,trim(p_prompt),p_points,
    nullif(trim(coalesce(p_explanation,'')),''),p_difficulty,
    jsonb_build_object('correct_option_key',v_correct_key),'active'
  )
  returning id into v_question_id;

  for v_option in select value from jsonb_array_elements(p_options)
  loop
    v_index := v_index+1;
    insert into public.question_options(
      institution_id,question_id,option_key,option_text,sequence_number,is_correct
    ) values (
      p_institution_id,v_question_id,
      upper(trim(v_option->>'option_key')),
      trim(v_option->>'option_text'),
      v_index,
      (v_option->>'is_correct')::boolean
    );
  end loop;

  return jsonb_build_object(
    'question_id',v_question_id,
    'question_type',p_question_type,
    'correct_option_key',v_correct_key,
    'options_count',v_count
  );
end;
$$;

-- Questions and options are created only through the validating atomic RPC.
-- Owners can archive questions and banks, but cannot partially delete answer data.
revoke insert,delete on public.question_items from anon,authenticated;
revoke insert,update,delete on public.question_options from anon,authenticated;
revoke delete on public.question_banks from anon,authenticated;
revoke update on public.question_items from anon,authenticated;
grant update(status) on public.question_items to authenticated;
grant update(name,description,visibility,status) on public.question_banks to authenticated;

revoke all on function public.create_question_item(uuid,uuid,text,text,numeric,text,text,jsonb)
  from public,anon;
grant execute on function public.create_question_item(uuid,uuid,text,text,numeric,text,text,jsonb)
  to authenticated;

revoke all on function private.ensure_teacher_assignment(uuid,uuid,uuid,uuid,uuid)
  from public,anon,authenticated;
grant execute on function private.ensure_teacher_assignment(uuid,uuid,uuid,uuid,uuid)
  to authenticated;
