-- Preserve collection of existing debts when new fee charging is disabled.
-- New assessments remain disabled by the existing fee-account INSERT guard.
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

  select fp.currency
    into v_currency
  from public.fee_policies fp
  where fp.institution_id=p_institution_id;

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

  -- A concurrent retry may have waited on the same account row. Re-check the
  -- idempotency key after acquiring the lock, before evaluating the new balance.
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
    if v_existing.reversal_of is distinct from p_original_payment_id then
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


-- Fee accounts are created only by registration/bulk RPCs. Users may update
-- assessment columns, but status, creation and deletion remain server-controlled.
drop policy if exists fee_accounts_finance_manage on public.student_fee_accounts;
create policy fee_accounts_finance_update on public.student_fee_accounts
for update to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','finance']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin','finance']));

revoke insert,update,delete on public.student_fee_accounts from anon,authenticated;
grant update (assessed_amount,discount_amount,waived_amount,due_date)
  on public.student_fee_accounts to authenticated;
