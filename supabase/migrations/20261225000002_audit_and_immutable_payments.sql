-- Audit only changed column names and operation metadata; never copy full row values.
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
    select coalesce(array_agg(k order by k),'{}') into v_fields from jsonb_object_keys(v_new) as k;
  elsif tg_op = 'DELETE' then
    select coalesce(array_agg(k order by k),'{}') into v_fields from jsonb_object_keys(v_old) as k;
  else
    select coalesce(array_agg(n.key order by n.key),'{}') into v_fields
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

create or replace function private.reject_fee_payment_mutation()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'FEE_PAYMENT_IMMUTABLE: record a reversal instead of changing or deleting a payment.';
end;
$$;

create trigger fee_payments_immutable
before update or delete on public.fee_payments
for each row execute function private.reject_fee_payment_mutation();

create trigger audit_student_profiles
after insert or update or delete on public.student_profiles
for each row execute function private.audit_row_change();
create trigger audit_teacher_profiles
after insert or update or delete on public.teacher_profiles
for each row execute function private.audit_row_change();
create trigger audit_memberships
after insert or update or delete on public.institution_memberships
for each row execute function private.audit_row_change();
create trigger audit_fee_accounts
after insert or update or delete on public.student_fee_accounts
for each row execute function private.audit_row_change();
create trigger audit_fee_payments
after insert or update or delete on public.fee_payments
for each row execute function private.audit_row_change();
create trigger audit_attendance
after insert or update or delete on public.attendance_records
for each row execute function private.audit_row_change();
create trigger audit_exams
after insert or update or delete on public.exams
for each row execute function private.audit_row_change();
create trigger audit_exam_results
after insert or update or delete on public.exam_results
for each row execute function private.audit_row_change();

revoke all on function private.audit_row_change() from public, anon, authenticated;
revoke all on function private.reject_fee_payment_mutation() from public, anon, authenticated;
