-- Fee assessment on registration, bulk account creation and safe ledger RPCs.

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
  v_fees_enabled boolean := false;
  v_default_fee numeric(12,2) := 0;
  v_fee_account_id uuid;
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

  -- Fee assessment is part of the same registration transaction.
  select fp.fees_enabled, fp.default_amount
    into v_fees_enabled, v_default_fee
  from public.fee_policies fp
  where fp.institution_id = p_institution_id;

  if coalesce(v_fees_enabled,false) then
    insert into public.student_fee_accounts(
      institution_id,student_id,academic_year_id,assessed_amount,status
    ) values (
      p_institution_id,v_student_id,p_academic_year_id,coalesce(v_default_fee,0),
      case when coalesce(v_default_fee,0)=0 then 'paid' else 'open' end
    )
    on conflict (institution_id,student_id,academic_year_id) do nothing
    returning id into v_fee_account_id;
  end if;

  v_response := jsonb_build_object(
    'student_id',v_student_id,
    'enrollment_id',v_enrollment_id,
    'institution_id',p_institution_id,
    'academic_year_id',p_academic_year_id,
    'academic_unit_id',p_academic_unit_id,
    'student_number',trim(p_student_number),
    'fee_account_id',v_fee_account_id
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


-- Create the default fee account for current enrolled students. Existing accounts are
-- never overwritten; repeating the operation is safe and returns only newly created rows.
create or replace function public.apply_default_fees_to_enrolled_students(
  p_institution_id uuid,
  p_academic_year_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public,private,auth,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_enabled boolean := false;
  v_default_fee numeric(12,2) := 0;
  v_created integer := 0;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before applying fees.';
  end if;

  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','finance']
  ) then
    raise exception 'FEE_APPLY_FORBIDDEN: finance or institution administrator role required.';
  end if;

  select fp.fees_enabled,fp.default_amount
    into v_enabled,v_default_fee
  from public.fee_policies fp
  where fp.institution_id=p_institution_id;

  if not coalesce(v_enabled,false) then
    raise exception 'FEES_DISABLED: enable fees before creating student fee accounts.';
  end if;

  if not exists (
    select 1 from public.academic_years ay
    where ay.institution_id=p_institution_id
      and ay.id=p_academic_year_id
      and ay.status in ('planned','active')
  ) then
    raise exception 'ACADEMIC_YEAR_UNAVAILABLE: choose a planned or active academic year.';
  end if;

  insert into public.student_fee_accounts(
    institution_id,student_id,academic_year_id,assessed_amount,status
  )
  select
    p_institution_id,se.student_id,p_academic_year_id,
    coalesce(v_default_fee,0),
    case when coalesce(v_default_fee,0)=0 then 'paid' else 'open' end
  from public.student_enrollments se
  join public.student_profiles sp
    on sp.institution_id=se.institution_id and sp.id=se.student_id
  where se.institution_id=p_institution_id
    and se.academic_year_id=p_academic_year_id
    and se.status='enrolled'
    and sp.status='active'
  on conflict (institution_id,student_id,academic_year_id) do nothing;

  get diagnostics v_created = row_count;
  return v_created;
end;
$$;

-- All fee collections must serialize on the fee account row. Direct client INSERT
-- is revoked so that concurrent payments cannot silently over-collect an account.
drop policy if exists fee_payments_finance_insert on public.fee_payments;
revoke insert on public.fee_payments from anon,authenticated;

create or replace function public.record_fee_payment(
  p_institution_id uuid,
  p_fee_account_id uuid,
  p_amount numeric(12,2),
  p_payment_method text,
  p_idempotency_key text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public,private,auth,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_enabled boolean := false;
  v_currency char(3) := 'YER';
  v_assessed numeric(12,2);
  v_discount numeric(12,2);
  v_waived numeric(12,2);
  v_paid numeric(12,2) := 0;
  v_outstanding numeric(12,2);
  v_payment_id uuid;
  v_existing public.fee_payments%rowtype;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before recording a payment.';
  end if;
  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','finance']
  ) then
    raise exception 'FEE_PAYMENT_FORBIDDEN: finance or institution administrator role required.';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'INVALID_PAYMENT_AMOUNT: payment amount must be greater than zero.';
  end if;
  if p_payment_method not in ('cash','bank','transfer','other') then
    raise exception 'INVALID_PAYMENT_METHOD: choose a supported payment method.';
  end if;
  if p_idempotency_key is null
     or length(trim(p_idempotency_key)) not between 12 and 160 then
    raise exception 'INVALID_IDEMPOTENCY_KEY: a stable idempotency key is required.';
  end if;

  select * into v_existing
  from public.fee_payments
  where institution_id=p_institution_id
    and idempotency_key=trim(p_idempotency_key);

  if found then
    if v_existing.fee_account_id <> p_fee_account_id
       or v_existing.amount <> p_amount
       or v_existing.payment_method <> p_payment_method
       or v_existing.reversal_of is not null then
      raise exception 'IDEMPOTENCY_KEY_REUSED: this key was already used for another payment.';
    end if;
    return jsonb_build_object('payment_id',v_existing.id,'replayed',true);
  end if;

  select fp.fees_enabled,fp.currency
    into v_enabled,v_currency
  from public.fee_policies fp
  where fp.institution_id=p_institution_id;

  if not coalesce(v_enabled,false) then
    raise exception 'FEES_DISABLED: payment collection is disabled for this institution.';
  end if;

  select a.assessed_amount,a.discount_amount,a.waived_amount
    into v_assessed,v_discount,v_waived
  from public.student_fee_accounts a
  where a.institution_id=p_institution_id
    and a.id=p_fee_account_id
    and a.status not in ('cancelled','waived')
  for update;

  if not found then
    raise exception 'FEE_ACCOUNT_NOT_FOUND: active fee account was not found.';
  end if;

  select coalesce(sum(case when p.reversal_of is null then p.amount else -p.amount end),0)
    into v_paid
  from public.fee_payments p
  where p.institution_id=p_institution_id
    and p.fee_account_id=p_fee_account_id;

  v_outstanding := greatest(0,v_assessed-v_discount-v_waived-v_paid);
  if p_amount > v_outstanding then
    raise exception 'PAYMENT_EXCEEDS_BALANCE: payment exceeds the outstanding balance of %.',v_outstanding;
  end if;

  insert into public.fee_payments(
    institution_id,fee_account_id,amount,currency,idempotency_key,
    payment_method,received_by,note
  ) values (
    p_institution_id,p_fee_account_id,p_amount,v_currency,trim(p_idempotency_key),
    p_payment_method,v_actor,nullif(left(trim(coalesce(p_note,'')),500),'')
  )
  on conflict (institution_id,idempotency_key) do nothing
  returning id into v_payment_id;

  if v_payment_id is null then
    select * into v_existing
    from public.fee_payments
    where institution_id=p_institution_id
      and idempotency_key=trim(p_idempotency_key);
    if v_existing.fee_account_id <> p_fee_account_id
       or v_existing.amount <> p_amount
       or v_existing.payment_method <> p_payment_method
       or v_existing.reversal_of is not null then
      raise exception 'IDEMPOTENCY_KEY_REUSED: this key was already used for another payment.';
    end if;
    return jsonb_build_object('payment_id',v_existing.id,'replayed',true);
  end if;

  return jsonb_build_object('payment_id',v_payment_id,'replayed',false);
end;
$$;

-- A posted payment is immutable. A reversal is a separate, full-value ledger row.
create or replace function public.reverse_fee_payment(
  p_institution_id uuid,
  p_original_payment_id uuid,
  p_idempotency_key text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public,private,auth,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_original public.fee_payments%rowtype;
  v_existing public.fee_payments%rowtype;
  v_reversal_id uuid;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED: sign in before reversing a payment.';
  end if;
  if not private.has_institution_role(
    p_institution_id,array['institution_admin','school_admin','finance']
  ) then
    raise exception 'FEE_REVERSAL_FORBIDDEN: finance or institution administrator role required.';
  end if;
  if p_idempotency_key is null
     or length(trim(p_idempotency_key)) not between 12 and 160 then
    raise exception 'INVALID_IDEMPOTENCY_KEY: a stable idempotency key is required.';
  end if;

  select * into v_existing
  from public.fee_payments
  where institution_id=p_institution_id
    and idempotency_key=trim(p_idempotency_key);
  if found then
    if v_existing.reversal_of <> p_original_payment_id then
      raise exception 'IDEMPOTENCY_KEY_REUSED: this key belongs to another ledger operation.';
    end if;
    return jsonb_build_object('payment_id',v_existing.id,'replayed',true);
  end if;

  select * into v_original
  from public.fee_payments
  where institution_id=p_institution_id
    and id=p_original_payment_id
    and reversal_of is null
  for update;

  if not found then
    raise exception 'ORIGINAL_PAYMENT_NOT_FOUND: original payment was not found.';
  end if;

  perform 1
  from public.student_fee_accounts a
  where a.institution_id=p_institution_id
    and a.id=v_original.fee_account_id
  for update;

  if exists (
    select 1 from public.fee_payments p
    where p.institution_id=p_institution_id
      and p.reversal_of=p_original_payment_id
  ) then
    raise exception 'PAYMENT_ALREADY_REVERSED: this payment already has a reversal.';
  end if;

  insert into public.fee_payments(
    institution_id,fee_account_id,amount,currency,idempotency_key,
    payment_method,received_by,reversal_of,note
  ) values (
    p_institution_id,v_original.fee_account_id,v_original.amount,v_original.currency,
    trim(p_idempotency_key),v_original.payment_method,v_actor,v_original.id,
    nullif(left(trim(coalesce(p_note,'Payment reversed')),500),'')
  )
  returning id into v_reversal_id;

  return jsonb_build_object('payment_id',v_reversal_id,'replayed',false);
end;
$$;

revoke all on function public.apply_default_fees_to_enrolled_students(uuid,uuid)
  from public,anon;
revoke all on function public.record_fee_payment(uuid,uuid,numeric,text,text,text)
  from public,anon;
revoke all on function public.reverse_fee_payment(uuid,uuid,text,text)
  from public,anon;

grant execute on function public.apply_default_fees_to_enrolled_students(uuid,uuid)
  to authenticated;
grant execute on function public.record_fee_payment(uuid,uuid,numeric,text,text,text)
  to authenticated;
grant execute on function public.reverse_fee_payment(uuid,uuid,text,text)
  to authenticated;
