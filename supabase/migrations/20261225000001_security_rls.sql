-- SEAS School: tenant, role and record-level access controls.
create or replace function private.is_institution_member(p_institution_id uuid)
returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1 from public.institution_memberships m
    where m.institution_id = p_institution_id
      and m.user_id = auth.uid()
      and m.status = 'active'
  );
$$;

create or replace function private.has_institution_role(p_institution_id uuid, p_roles text[])
returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1 from public.institution_memberships m
    where m.institution_id = p_institution_id
      and m.user_id = auth.uid()
      and m.status = 'active'
      and m.role = any(p_roles)
  );
$$;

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
    where sg.institution_id = p_institution_id
      and sg.student_id = p_student_id
      and gp.user_id = auth.uid()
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
    where tp.institution_id = p_institution_id
      and tp.user_id = auth.uid()
      and tp.status = 'active'
      and ta.academic_unit_id = p_academic_unit_id
      and (p_subject_id is null or ta.subject_id = p_subject_id)
  );
$$;

revoke all on function private.is_institution_member(uuid) from public, anon;
revoke all on function private.has_institution_role(uuid,text[]) from public, anon;
revoke all on function private.is_linked_guardian(uuid,uuid) from public, anon;
revoke all on function private.is_assigned_teacher(uuid,uuid,uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.is_institution_member(uuid) to authenticated;
grant execute on function private.has_institution_role(uuid,text[]) to authenticated;
grant execute on function private.is_linked_guardian(uuid,uuid) to authenticated;
grant execute on function private.is_assigned_teacher(uuid,uuid,uuid) to authenticated;

alter table public.institutions enable row level security;
alter table public.platform_memberships enable row level security;
alter table public.institution_memberships enable row level security;
alter table public.branches enable row level security;
alter table public.academic_years enable row level security;
alter table public.academic_units enable row level security;
alter table public.subjects enable row level security;
alter table public.student_profiles enable row level security;
alter table public.guardian_profiles enable row level security;
alter table public.student_guardians enable row level security;
alter table public.teacher_profiles enable row level security;
alter table public.teacher_assignments enable row level security;
alter table public.attendance_records enable row level security;
alter table public.fee_policies enable row level security;
alter table public.student_fee_accounts enable row level security;
alter table public.fee_payments enable row level security;
alter table public.exams enable row level security;
alter table public.exam_questions enable row level security;
alter table public.exam_results enable row level security;
alter table public.audit_events enable row level security;
alter table public.sync_devices enable row level security;

-- Platform membership grants platform scope only; it never grants school operations.
create policy platform_membership_self_read on public.platform_memberships
for select to authenticated using (user_id = auth.uid() and active);

create policy institutions_member_read on public.institutions
for select to authenticated using (private.is_institution_member(id));

create policy memberships_self_or_admin_read on public.institution_memberships
for select to authenticated using (
  user_id = auth.uid()
  or private.has_institution_role(institution_id, array['institution_admin','school_admin'])
);
create policy memberships_admin_manage on public.institution_memberships
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin']));

create policy branches_member_read on public.branches
for select to authenticated using (private.is_institution_member(institution_id));
create policy branches_admin_manage on public.branches
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin']));

create policy academic_years_member_read on public.academic_years
for select to authenticated using (private.is_institution_member(institution_id));
create policy academic_years_admin_manage on public.academic_years
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin']));

create policy academic_units_member_read on public.academic_units
for select to authenticated using (private.is_institution_member(institution_id));
create policy academic_units_admin_manage on public.academic_units
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']));

create policy subjects_member_read on public.subjects
for select to authenticated using (private.is_institution_member(institution_id));
create policy subjects_admin_manage on public.subjects
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin']));

create policy students_scoped_read on public.student_profiles
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar','finance','exam_officer'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
  or user_id = auth.uid()
  or private.is_linked_guardian(institution_id, id)
);
create policy students_admin_manage on public.student_profiles
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']));

create policy guardians_self_read on public.guardian_profiles
for select to authenticated using (
  user_id = auth.uid()
  or private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
);
create policy guardians_admin_manage on public.guardian_profiles
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']));

create policy student_guardians_scoped_read on public.student_guardians
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
  or private.is_linked_guardian(institution_id, student_id)
);
create policy student_guardians_admin_manage on public.student_guardians
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']));

create policy teachers_self_or_admin_read on public.teacher_profiles
for select to authenticated using (
  user_id = auth.uid()
  or private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar','exam_officer'])
);
create policy teachers_admin_manage on public.teacher_profiles
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar']));

create policy assignments_self_or_admin_read on public.teacher_assignments
for select to authenticated using (
  exists (select 1 from public.teacher_profiles tp where tp.institution_id = institution_id and tp.id = teacher_id and tp.user_id = auth.uid())
  or private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
);
create policy assignments_admin_manage on public.teacher_assignments
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin']));

create policy attendance_scoped_read on public.attendance_records
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
  or exists (
    select 1 from public.student_profiles s
    where s.id = student_id and s.institution_id = institution_id and s.user_id = auth.uid()
  )
  or private.is_linked_guardian(institution_id, student_id)
);
create policy attendance_staff_manage on public.attendance_records
for all to authenticated
using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
)
with check (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar'])
  or private.is_assigned_teacher(institution_id, academic_unit_id)
);

create policy fee_policy_read on public.fee_policies
for select to authenticated using (private.has_institution_role(institution_id, array['institution_admin','school_admin','finance']));
create policy fee_policy_admin_manage on public.fee_policies
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin']));

create policy fee_accounts_scoped_read on public.student_fee_accounts
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','finance'])
  or exists (
    select 1 from public.student_profiles s
    where s.id = student_id and s.institution_id = institution_id and s.user_id = auth.uid()
  )
  or private.is_linked_guardian(institution_id, student_id)
);
create policy fee_accounts_finance_manage on public.student_fee_accounts
for all to authenticated
using (private.has_institution_role(institution_id, array['institution_admin','school_admin','finance']))
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','finance']));

create policy fee_payments_scoped_read on public.fee_payments
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','finance'])
  or exists (
    select 1
    from public.student_fee_accounts a
    join public.student_profiles s on s.institution_id = a.institution_id and s.id = a.student_id
    where a.institution_id = fee_payments.institution_id
      and a.id = fee_payments.fee_account_id
      and (s.user_id = auth.uid() or private.is_linked_guardian(a.institution_id,s.id))
  )
);
create policy fee_payments_finance_insert on public.fee_payments
for insert to authenticated
with check (private.has_institution_role(institution_id, array['institution_admin','school_admin','finance']));

create policy exams_scoped_read on public.exams
for select to authenticated using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','registrar','exam_officer'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
);
create policy exams_staff_manage on public.exams
for all to authenticated
using (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','exam_officer'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
)
with check (
  private.has_institution_role(institution_id, array['institution_admin','school_admin','exam_officer'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
);

create policy exam_questions_assigned_read on public.exam_questions
for select to authenticated using (
  exists (
    select 1 from public.exams e
    where e.institution_id = exam_questions.institution_id
      and e.id = exam_questions.exam_id
      and (
        private.has_institution_role(e.institution_id,array['institution_admin','school_admin','exam_officer'])
        or private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
      )
  )
);
create policy exam_questions_staff_manage on public.exam_questions
for all to authenticated
using (
  exists (
    select 1 from public.exams e
    where e.institution_id = exam_questions.institution_id
      and e.id = exam_questions.exam_id
      and (
        private.has_institution_role(e.institution_id,array['institution_admin','school_admin','exam_officer'])
        or private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
      )
  )
)
with check (
  exists (
    select 1 from public.exams e
    where e.institution_id = exam_questions.institution_id
      and e.id = exam_questions.exam_id
      and (
        private.has_institution_role(e.institution_id,array['institution_admin','school_admin','exam_officer'])
        or private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
      )
  )
);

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
      exists (select 1 from public.student_profiles s where s.id = student_id and s.institution_id = institution_id and s.user_id = auth.uid())
      or private.is_linked_guardian(institution_id,student_id)
    )
  )
);
create policy results_staff_manage on public.exam_results
for all to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.id = exam_id and e.institution_id = exam_results.institution_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.id = exam_id and e.institution_id = exam_results.institution_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);

create policy audit_admin_read on public.audit_events
for select to authenticated using (private.has_institution_role(institution_id,array['institution_admin','school_admin']));

create policy sync_device_owner_manage on public.sync_devices
for all to authenticated
using (user_id = auth.uid() and private.is_institution_member(institution_id))
with check (user_id = auth.uid() and private.is_institution_member(institution_id));

-- Restrict write grants as a second layer; RLS remains mandatory.
grant select on public.institutions, public.platform_memberships, public.institution_memberships,
  public.branches, public.academic_years, public.academic_units, public.subjects,
  public.student_profiles, public.guardian_profiles, public.student_guardians,
  public.teacher_profiles, public.teacher_assignments, public.attendance_records,
  public.fee_policies, public.student_fee_accounts, public.fee_payments,
  public.exams, public.exam_questions, public.exam_results, public.audit_events,
  public.sync_devices to authenticated;
grant insert, update, delete on public.institution_memberships, public.branches,
  public.academic_years, public.academic_units, public.subjects, public.student_profiles,
  public.guardian_profiles, public.student_guardians, public.teacher_profiles,
  public.teacher_assignments, public.attendance_records, public.fee_policies,
  public.student_fee_accounts, public.exams, public.exam_questions, public.exam_results,
  public.sync_devices to authenticated;
grant insert on public.fee_payments to authenticated;

-- No client-facing insert/update/delete policy is defined for platform_memberships or audit_events.
