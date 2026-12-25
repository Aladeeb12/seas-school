-- Tighten revocation semantics, fee-ledger invariants and audit field extraction.

alter table public.guardian_profiles
  add column status text not null default 'active'
  check (status in ('active','inactive','suspended'));

alter table public.student_guardians
  add column is_active boolean not null default true;

alter table public.teacher_assignments
  add column is_active boolean not null default true;

create or replace function private.is_linked_guardian(p_institution_id uuid, p_student_id uuid)
returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
    from public.student_guardians sg
    join public.guardian_profiles gp
      on gp.institution_id = sg.institution_id and gp.id = sg.guardian_id
    join public.institution_memberships m
      on m.institution_id = gp.institution_id and m.user_id = gp.user_id
    where sg.institution_id = p_institution_id
      and sg.student_id = p_student_id
      and sg.is_active
      and gp.status = 'active'
      and m.role = 'guardian'
      and m.status = 'active'
  );
$$;

create or replace function private.is_linked_student(p_institution_id uuid, p_student_id uuid)
returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
    from public.student_profiles s
    join public.institution_memberships m
      on m.institution_id = s.institution_id and m.user_id = s.user_id
    where s.institution_id = p_institution_id
      and s.id = p_student_id
      and s.user_id = auth.uid()
      and m.role = 'student'
      and m.status = 'active'
  );
$$;

create or replace function private.is_assigned_teacher(
  p_institution_id uuid,
  p_academic_unit_id uuid,
  p_subject_id uuid default null
)
returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
    from public.teacher_profiles tp
    join public.teacher_assignments ta
      on ta.institution_id = tp.institution_id and ta.teacher_id = tp.id
    join public.institution_memberships m
      on m.institution_id = tp.institution_id and m.user_id = tp.user_id
    where tp.institution_id = p_institution_id
      and tp.user_id = auth.uid()
      and tp.status = 'active'
      and ta.is_active
      and m.role = 'teacher'
      and m.status = 'active'
      and ta.academic_unit_id = p_academic_unit_id
      and (p_subject_id is null or ta.subject_id = p_subject_id)
  );
$$;

revoke all on function private.is_linked_guardian(uuid,uuid) from public, anon;
revoke all on function private.is_linked_student(uuid,uuid) from public, anon;
revoke all on function private.is_assigned_teacher(uuid,uuid,uuid) from public, anon;
grant execute on function private.is_linked_guardian(uuid,uuid) to authenticated;
grant execute on function private.is_linked_student(uuid,uuid) to authenticated;
grant execute on function private.is_assigned_teacher(uuid,uuid,uuid) to authenticated;

drop policy students_scoped_read on public.student_profiles;
create policy students_scoped_read on public.student_profiles
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar','finance','exam_officer'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
  or private.is_linked_student(institution_id, id)
  or private.is_linked_guardian(institution_id, id)
);

drop policy attendance_scoped_read on public.attendance_records;
create policy attendance_scoped_read on public.attendance_records
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
  or private.is_linked_student(institution_id, student_id)
  or private.is_linked_guardian(institution_id, student_id)
);

drop policy fee_accounts_scoped_read on public.student_fee_accounts;
create policy fee_accounts_scoped_read on public.student_fee_accounts
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','finance'])
  or private.is_linked_student(institution_id, student_id)
  or private.is_linked_guardian(institution_id, student_id)
);

drop policy fee_payments_scoped_read on public.fee_payments;
create policy fee_payments_scoped_read on public.fee_payments
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','finance'])
  or exists (
    select 1 from public.student_fee_accounts a
    where a.institution_id = fee_payments.institution_id
      and a.id = fee_payments.fee_account_id
      and (
        private.is_linked_student(a.institution_id,a.student_id)
        or private.is_linked_guardian(a.institution_id,a.student_id)
      )
  )
);

drop policy results_scoped_read on public.exam_results;
create policy results_scoped_read on public.exam_results
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.id = exam_id and e.institution_id = exam_results.institution_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
  or (
    status = 'published'
    and (
      private.is_linked_student(institution_id,student_id)
      or private.is_linked_guardian(institution_id,student_id)
    )
  )
);

-- An institution with no policy row is treated as fees-disabled.
create or replace function private.enforce_fees_enabled_for_new_accounts()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_enabled boolean;
begin
  select coalesce(fp.fees_enabled,false) into v_enabled
  from public.fee_policies fp
  where fp.institution_id = new.institution_id;

  if not coalesce(v_enabled,false) then
    raise exception 'FEES_DISABLED: new fee accounts are blocked while institution fees are disabled.';
  end if;
  return new;
end;
$$;

create trigger fee_accounts_require_enabled_policy
before insert on public.student_fee_accounts
for each row execute function private.enforce_fees_enabled_for_new_accounts();

create unique index fee_payments_one_reversal_per_payment
  on public.fee_payments(reversal_of) where reversal_of is not null;

create or replace function private.validate_fee_payment_reversal()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_parent_institution uuid;
  v_parent_amount numeric(12,2);
begin
  if new.reversal_of is not null then
    select institution_id, amount
      into v_parent_institution, v_parent_amount
    from public.fee_payments
    where id = new.reversal_of;

    if v_parent_institution is null or v_parent_institution <> new.institution_id then
      raise exception 'INVALID_PAYMENT_REVERSAL: original payment does not belong to this institution.';
    end if;
    if new.amount > v_parent_amount then
      raise exception 'INVALID_PAYMENT_REVERSAL: reversal amount exceeds original payment.';
    end if;
  end if;
  return new;
end;
$$;

create trigger fee_payment_reversal_validation
before insert on public.fee_payments
for each row execute function private.validate_fee_payment_reversal();

-- Correctly extract changed column names without storing row values.
create or replace function private.audit_row_change()
returns trigger
language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_old jsonb := '{}'::jsonb;
  v_new jsonb := '{}'::jsonb;
  v_institution uuid;
  v_entity uuid;
  v_fields text[] := '{}';
begin
  if tg_op in ('UPDATE','DELETE') then v_old := to_jsonb(old); end if;
  if tg_op in ('INSERT','UPDATE') then v_new := to_jsonb(new); end if;

  v_institution := coalesce(nullif(v_new->>'institution_id','')::uuid,
                            nullif(v_old->>'institution_id','')::uuid);
  v_entity := coalesce(nullif(v_new->>'id','')::uuid,
                       nullif(v_old->>'id','')::uuid);

  if tg_op = 'INSERT' then
    select coalesce(array_agg(k.key order by k.key),'{}')
      into v_fields from jsonb_each(v_new) as k(key,value);
  elsif tg_op = 'DELETE' then
    select coalesce(array_agg(k.key order by k.key),'{}')
      into v_fields from jsonb_each(v_old) as k(key,value);
  else
    select coalesce(array_agg(n.key order by n.key),'{}')
      into v_fields
    from jsonb_each(v_new) n
    full join jsonb_each(v_old) o using (key)
    where n.value is distinct from o.value;
  end if;

  if v_institution is not null then
    insert into public.audit_events(
      institution_id, actor_user_id, entity_table, entity_id, action, changed_fields, metadata
    ) values (
      v_institution, auth.uid(), tg_table_name, v_entity, lower(tg_op), v_fields,
      jsonb_build_object('source','database_trigger')
    );
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function private.enforce_fees_enabled_for_new_accounts() from public, anon, authenticated;
revoke all on function private.validate_fee_payment_reversal() from public, anon, authenticated;
revoke all on function private.audit_row_change() from public, anon, authenticated;
