-- Keep the fee-account state synchronized with its immutable payment ledger.
create or replace function private.validate_fee_account_amount_update()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_net_paid numeric(12,2) := 0;
  v_remaining numeric(12,2);
begin
  if new.assessed_amount < 0
     or new.discount_amount < 0
     or new.waived_amount < 0
     or new.discount_amount + new.waived_amount > new.assessed_amount then
    raise exception 'INVALID_FEE_ASSESSMENT: assessed, discount and waiver amounts are inconsistent.';
  end if;

  select coalesce(sum(case when p.reversal_of is null then p.amount else -p.amount end),0)
    into v_net_paid
  from public.fee_payments p
  where p.institution_id=new.institution_id
    and p.fee_account_id=new.id;

  v_remaining := new.assessed_amount-new.discount_amount-new.waived_amount;
  if v_remaining < v_net_paid then
    raise exception 'FEE_ASSESSMENT_BELOW_PAID: new assessment cannot be lower than the net amount already collected.';
  end if;

  if new.status not in ('cancelled','waived') then
    new.status := case when v_net_paid >= v_remaining then 'paid' else 'open' end;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create trigger fee_account_amount_update_guard
before update of assessed_amount,discount_amount,waived_amount
on public.student_fee_accounts
for each row execute function private.validate_fee_account_amount_update();

create or replace function private.refresh_fee_account_status_from_ledger()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_assessed numeric(12,2);
  v_discount numeric(12,2);
  v_waived numeric(12,2);
  v_status text;
  v_net_paid numeric(12,2) := 0;
begin
  select a.assessed_amount,a.discount_amount,a.waived_amount,a.status
    into v_assessed,v_discount,v_waived,v_status
  from public.student_fee_accounts a
  where a.institution_id=new.institution_id
    and a.id=new.fee_account_id
  for update;

  if not found or v_status in ('cancelled','waived') then
    return new;
  end if;

  select coalesce(sum(case when p.reversal_of is null then p.amount else -p.amount end),0)
    into v_net_paid
  from public.fee_payments p
  where p.institution_id=new.institution_id
    and p.fee_account_id=new.fee_account_id;

  update public.student_fee_accounts
  set status=case
      when v_net_paid >= v_assessed-v_discount-v_waived then 'paid'
      else 'open'
    end,
    updated_at=now()
  where institution_id=new.institution_id and id=new.fee_account_id;

  return new;
end;
$$;

create trigger fee_payment_refresh_account_status
after insert on public.fee_payments
for each row execute function private.refresh_fee_account_status_from_ledger();

revoke all on function private.validate_fee_account_amount_update()
  from public,anon,authenticated;
revoke all on function private.refresh_fee_account_status_from_ledger()
  from public,anon,authenticated;
