-- SEAS School: annual enrollments, timetables, assignments, question bank, OMR and notifications.
-- These are tenant-owned operational records; RLS is mandatory on every table.

create table public.student_enrollments (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  student_id uuid not null,
  academic_year_id uuid not null,
  academic_unit_id uuid not null,
  roll_number text,
  status text not null default 'enrolled'
    check (status in ('enrolled','transferred','withdrawn','completed','suspended')),
  enrolled_at timestamptz not null default now(),
  ended_at timestamptz,
  created_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,student_id,academic_year_id),
  foreign key (institution_id,student_id)
    references public.student_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_year_id)
    references public.academic_years(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id)
    references public.academic_units(institution_id,id) on delete restrict,
  check (ended_at is null or ended_at >= enrolled_at)
);
create index student_enrollments_unit_idx
  on public.student_enrollments(institution_id,academic_year_id,academic_unit_id,status);
create index student_enrollments_student_idx
  on public.student_enrollments(institution_id,student_id,academic_year_id);

create table public.timetable_entries (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  academic_year_id uuid not null,
  academic_unit_id uuid not null,
  subject_id uuid not null,
  teacher_id uuid not null,
  weekday smallint not null check (weekday between 0 and 6),
  period_number smallint not null check (period_number > 0),
  starts_at time not null,
  ends_at time not null,
  room_label text,
  created_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  foreign key (institution_id,academic_year_id)
    references public.academic_years(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id)
    references public.academic_units(institution_id,id) on delete restrict,
  foreign key (institution_id,subject_id)
    references public.subjects(institution_id,id) on delete restrict,
  foreign key (institution_id,teacher_id)
    references public.teacher_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id)
    references public.teacher_assignments(institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id)
    on delete restrict,
  check (ends_at > starts_at),
  unique (institution_id,academic_year_id,academic_unit_id,weekday,period_number)
);
create index timetable_teacher_idx
  on public.timetable_entries(institution_id,teacher_id,academic_year_id,weekday);

create table public.assignments (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  academic_year_id uuid not null,
  academic_unit_id uuid not null,
  subject_id uuid not null,
  teacher_id uuid not null,
  title text not null check (length(trim(title)) between 1 and 200),
  instructions text,
  due_at timestamptz,
  status text not null default 'draft'
    check (status in ('draft','published','closed','archived')),
  published_at timestamptz,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id,id),
  foreign key (institution_id,academic_year_id)
    references public.academic_years(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id)
    references public.academic_units(institution_id,id) on delete restrict,
  foreign key (institution_id,subject_id)
    references public.subjects(institution_id,id) on delete restrict,
  foreign key (institution_id,teacher_id)
    references public.teacher_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id)
    references public.teacher_assignments(institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id)
    on delete restrict
);
create index assignments_unit_due_idx
  on public.assignments(institution_id,academic_unit_id,due_at,status);

create table public.assignment_submissions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  assignment_id uuid not null,
  student_id uuid not null,
  submission_text text,
  attachment_paths jsonb not null default '[]'::jsonb
    check (jsonb_typeof(attachment_paths) = 'array'),
  status text not null default 'submitted'
    check (status in ('draft','submitted','late','graded','returned')),
  submitted_at timestamptz,
  score numeric(10,2),
  feedback text,
  graded_by uuid references auth.users(id) on delete restrict,
  graded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,assignment_id,student_id),
  foreign key (institution_id,assignment_id)
    references public.assignments(institution_id,id) on delete restrict,
  foreign key (institution_id,student_id)
    references public.student_profiles(institution_id,id) on delete restrict,
  check (score is null or score >= 0)
);
create index assignment_submissions_student_idx
  on public.assignment_submissions(institution_id,student_id,status);

create table public.question_banks (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  subject_id uuid,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  name text not null check (length(trim(name)) between 1 and 160),
  description text,
  visibility text not null default 'private' check (visibility in ('private','institution')),
  status text not null default 'active' check (status in ('active','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id,id),
  foreign key (institution_id,subject_id)
    references public.subjects(institution_id,id) on delete restrict
);
create index question_banks_owner_idx
  on public.question_banks(institution_id,owner_user_id,status);

create table public.question_items (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  question_bank_id uuid not null,
  question_type text not null check (question_type in ('multiple_choice','true_false')),
  prompt text not null,
  points numeric(8,2) not null default 1 check (points > 0),
  explanation text,
  difficulty text not null default 'medium' check (difficulty in ('easy','medium','hard')),
  answer_key jsonb not null,
  status text not null default 'active' check (status in ('active','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id,id),
  foreign key (institution_id,question_bank_id)
    references public.question_banks(institution_id,id) on delete restrict
);
create index question_items_bank_idx
  on public.question_items(institution_id,question_bank_id,status);

create table public.question_options (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  question_id uuid not null,
  option_key text not null,
  option_text text not null,
  sequence_number smallint not null check (sequence_number > 0),
  is_correct boolean not null default false,
  created_at timestamptz not null default now(),
  foreign key (institution_id,question_id)
    references public.question_items(institution_id,id) on delete restrict,
  unique (institution_id,question_id,option_key),
  unique (institution_id,question_id,sequence_number)
);
create unique index question_options_one_correct_idx
  on public.question_options(institution_id,question_id) where is_correct;

-- Composite key required for institution-scoped foreign keys from OMR answer marks.
alter table public.exam_questions
  add constraint exam_questions_institution_id_id_uq unique (institution_id,id);

alter table public.exam_questions
  add column source_question_id uuid,
  add column source_bank_id uuid,
  add column question_snapshot jsonb not null default '{}'::jsonb
    check (jsonb_typeof(question_snapshot) = 'object');

alter table public.exam_questions
  add constraint exam_questions_source_question_fk
    foreign key (institution_id,source_question_id)
    references public.question_items(institution_id,id) on delete restrict,
  add constraint exam_questions_source_bank_fk
    foreign key (institution_id,source_bank_id)
    references public.question_banks(institution_id,id) on delete restrict;

create table public.exam_templates (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  exam_id uuid not null,
  version_number integer not null default 1 check (version_number > 0),
  template_code text not null,
  page_size text not null default 'A4' check (page_size in ('A4','A5','Letter','custom')),
  orientation text not null default 'portrait' check (orientation in ('portrait','landscape')),
  layout_definition jsonb not null,
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,exam_id,version_number),
  foreign key (institution_id,exam_id)
    references public.exams(institution_id,id) on delete restrict
);

create table public.omr_submissions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  exam_id uuid not null,
  student_id uuid not null,
  template_id uuid,
  sheet_identifier text not null,
  source text not null check (source in ('android_camera','windows_scanner','manual_import')),
  storage_path text,
  idempotency_key text not null,
  processing_status text not null default 'queued'
    check (processing_status in ('queued','processing','review_required','graded','approved','rejected','duplicate')),
  scan_metadata jsonb not null default '{}'::jsonb
    check (jsonb_typeof(scan_metadata) = 'object'),
  detected_score numeric(10,2),
  grading_version integer not null default 1,
  captured_by uuid references auth.users(id) on delete restrict,
  captured_at timestamptz not null default now(),
  processed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,exam_id,idempotency_key),
  foreign key (institution_id,exam_id)
    references public.exams(institution_id,id) on delete restrict,
  foreign key (institution_id,student_id)
    references public.student_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,template_id)
    references public.exam_templates(institution_id,id) on delete restrict
);
create index omr_submissions_queue_idx
  on public.omr_submissions(institution_id,processing_status,captured_at);

create table public.omr_answer_marks (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  submission_id uuid not null,
  exam_question_id uuid not null,
  detected_answer jsonb not null,
  confidence numeric(5,4) check (confidence between 0 and 1),
  is_correct boolean,
  review_status text not null default 'pending'
    check (review_status in ('pending','accepted','corrected','rejected')),
  reviewed_by uuid references auth.users(id) on delete restrict,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (institution_id,submission_id)
    references public.omr_submissions(institution_id,id) on delete restrict,
  foreign key (institution_id,exam_question_id)
    references public.exam_questions(institution_id,id) on delete restrict,
  unique (institution_id,submission_id,exam_question_id)
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  title text not null check (length(trim(title)) between 1 and 180),
  body text not null,
  category text not null default 'general'
    check (category in ('general','attendance','assignment','exam','result','finance','announcement')),
  created_by uuid not null references auth.users(id) on delete restrict,
  scheduled_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (institution_id,id)
);

create table public.notification_recipients (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  notification_id uuid not null,
  user_id uuid not null references auth.users(id) on delete restrict,
  read_at timestamptz,
  delivery_status text not null default 'pending'
    check (delivery_status in ('pending','delivered','failed')),
  created_at timestamptz not null default now(),
  foreign key (institution_id,notification_id)
    references public.notifications(institution_id,id) on delete restrict,
  unique (institution_id,notification_id,user_id)
);
create index notification_recipients_user_idx
  on public.notification_recipients(user_id,read_at,delivery_status);

-- Enforce that a timetable/assignment's teacher has an active assignment at write time.
create or replace function private.ensure_teacher_assignment(
  p_institution_id uuid,
  p_teacher_id uuid,
  p_academic_unit_id uuid,
  p_subject_id uuid,
  p_academic_year_id uuid
)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.teacher_assignments ta
    where ta.institution_id=p_institution_id
      and ta.teacher_id=p_teacher_id
      and ta.academic_unit_id=p_academic_unit_id
      and ta.subject_id=p_subject_id
      and ta.academic_year_id=p_academic_year_id
      and ta.is_active
  );
$$;

create or replace function private.validate_teacher_owned_activity()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if not private.ensure_teacher_assignment(
    new.institution_id,new.teacher_id,new.academic_unit_id,new.subject_id,new.academic_year_id
  ) then
    raise exception 'TEACHER_ASSIGNMENT_REQUIRED: teacher is not actively assigned to this class and subject.';
  end if;
  return new;
end;
$$;

create trigger timetable_teacher_assignment_guard
before insert or update on public.timetable_entries
for each row execute function private.validate_teacher_owned_activity();

create trigger assignment_teacher_assignment_guard
before insert or update on public.assignments
for each row execute function private.validate_teacher_owned_activity();

-- RLS is enabled before grants so a newly exposed table is never briefly unrestricted.
alter table public.student_enrollments enable row level security;
alter table public.timetable_entries enable row level security;
alter table public.assignments enable row level security;
alter table public.assignment_submissions enable row level security;
alter table public.question_banks enable row level security;
alter table public.question_items enable row level security;
alter table public.question_options enable row level security;
alter table public.exam_templates enable row level security;
alter table public.omr_submissions enable row level security;
alter table public.omr_answer_marks enable row level security;
alter table public.notifications enable row level security;
alter table public.notification_recipients enable row level security;

-- Use annual enrollment, not the profile's convenience/current class column, to scope teacher student access.
drop policy students_scoped_read on public.student_profiles;
create policy students_scoped_read on public.student_profiles
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar','finance','exam_officer'])
  or user_id=auth.uid() and private.is_linked_student(institution_id,id)
  or private.is_linked_guardian(institution_id,id)
  or exists (
    select 1 from public.student_enrollments e
    where e.institution_id=student_profiles.institution_id
      and e.student_id=student_profiles.id
      and e.status in ('enrolled','completed')
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id)
  )
);

create policy enrollments_scoped_read on public.student_enrollments
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar','finance','exam_officer'])
  or private.is_assigned_teacher(institution_id,academic_unit_id)
  or private.is_linked_student(institution_id,student_id)
  or private.is_linked_guardian(institution_id,student_id)
);
create policy enrollments_admin_manage on public.student_enrollments
for all to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar']));

create policy timetable_scoped_read on public.timetable_entries
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
  or exists (
    select 1 from public.student_enrollments e
    where e.institution_id=timetable_entries.institution_id
      and e.academic_year_id=timetable_entries.academic_year_id
      and e.academic_unit_id=timetable_entries.academic_unit_id
      and e.status='enrolled'
      and (
        private.is_linked_student(e.institution_id,e.student_id)
        or private.is_linked_guardian(e.institution_id,e.student_id)
      )
  )
);
create policy timetable_admin_manage on public.timetable_entries
for all to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin']));

create policy assignments_scoped_read on public.assignments
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar','exam_officer'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
  or exists (
    select 1 from public.student_enrollments e
    where e.institution_id=assignments.institution_id
      and e.academic_year_id=assignments.academic_year_id
      and e.academic_unit_id=assignments.academic_unit_id
      and e.status='enrolled'
      and (
        private.is_linked_student(e.institution_id,e.student_id)
        or private.is_linked_guardian(e.institution_id,e.student_id)
      )
  )
);
create policy assignments_staff_manage on public.assignments
for all to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin'])
  or private.is_assigned_teacher(institution_id,academic_unit_id,subject_id)
);

create policy assignment_submissions_scoped_read on public.assignment_submissions
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar'])
  or private.is_linked_student(institution_id,student_id)
  or private.is_linked_guardian(institution_id,student_id)
  or exists (
    select 1 from public.assignments a
    where a.institution_id=assignment_submissions.institution_id
      and a.id=assignment_submissions.assignment_id
      and private.is_assigned_teacher(a.institution_id,a.academic_unit_id,a.subject_id)
  )
);
create policy assignment_submissions_student_insert on public.assignment_submissions
for insert to authenticated
with check (
  private.is_linked_student(institution_id,student_id)
  and exists (
    select 1
    from public.assignments a
    join public.student_enrollments e
      on e.institution_id=a.institution_id
      and e.academic_year_id=a.academic_year_id
      and e.academic_unit_id=a.academic_unit_id
      and e.student_id=assignment_submissions.student_id
      and e.status='enrolled'
    where a.institution_id=assignment_submissions.institution_id
      and a.id=assignment_submissions.assignment_id
      and a.status='published'
  )
);
create policy assignment_submissions_staff_update on public.assignment_submissions
for update to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin'])
  or exists (
    select 1 from public.assignments a
    where a.institution_id=assignment_submissions.institution_id
      and a.id=assignment_submissions.assignment_id
      and private.is_assigned_teacher(a.institution_id,a.academic_unit_id,a.subject_id)
  )
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin'])
  or exists (
    select 1 from public.assignments a
    where a.institution_id=assignment_submissions.institution_id
      and a.id=assignment_submissions.assignment_id
      and private.is_assigned_teacher(a.institution_id,a.academic_unit_id,a.subject_id)
  )
);

create policy question_banks_scoped_read on public.question_banks
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or owner_user_id=auth.uid()
  or (visibility='institution' and private.has_institution_role(institution_id,array['teacher']))
);
create policy question_banks_create on public.question_banks
for insert to authenticated
with check (
  owner_user_id=auth.uid()
  and private.has_institution_role(institution_id,array['institution_admin','school_admin','teacher','exam_officer'])
);
create policy question_banks_owner_manage on public.question_banks
for update to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or owner_user_id=auth.uid()
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or owner_user_id=auth.uid()
);
create policy question_banks_owner_delete on public.question_banks
for delete to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin'])
  or owner_user_id=auth.uid()
);

create policy question_items_scoped_read on public.question_items
for select to authenticated using (
  exists (
    select 1 from public.question_banks b
    where b.institution_id=question_items.institution_id
      and b.id=question_items.question_bank_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
        or (b.visibility='institution' and private.has_institution_role(b.institution_id,array['teacher']))
      )
  )
);
create policy question_items_owner_manage on public.question_items
for all to authenticated
using (
  exists (
    select 1 from public.question_banks b
    where b.institution_id=question_items.institution_id
      and b.id=question_items.question_bank_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
      )
  )
)
with check (
  exists (
    select 1 from public.question_banks b
    where b.institution_id=question_items.institution_id
      and b.id=question_items.question_bank_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
      )
  )
);

create policy question_options_scoped_read on public.question_options
for select to authenticated using (
  exists (
    select 1 from public.question_items q
    join public.question_banks b
      on b.institution_id=q.institution_id and b.id=q.question_bank_id
    where q.institution_id=question_options.institution_id
      and q.id=question_options.question_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
        or (b.visibility='institution' and private.has_institution_role(b.institution_id,array['teacher']))
      )
  )
);
create policy question_options_owner_manage on public.question_options
for all to authenticated
using (
  exists (
    select 1 from public.question_items q
    join public.question_banks b
      on b.institution_id=q.institution_id and b.id=q.question_bank_id
    where q.institution_id=question_options.institution_id
      and q.id=question_options.question_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
      )
  )
)
with check (
  exists (
    select 1 from public.question_items q
    join public.question_banks b
      on b.institution_id=q.institution_id and b.id=q.question_bank_id
    where q.institution_id=question_options.institution_id
      and q.id=question_options.question_id
      and (
        private.has_institution_role(b.institution_id,array['institution_admin','school_admin','exam_officer'])
        or b.owner_user_id=auth.uid()
      )
  )
);

create policy exam_templates_staff_read on public.exam_templates
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.institution_id=exam_templates.institution_id
      and e.id=exam_templates.exam_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);
create policy exam_templates_staff_manage on public.exam_templates
for all to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
);

create policy omr_submissions_staff_read on public.omr_submissions
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.institution_id=omr_submissions.institution_id
      and e.id=omr_submissions.exam_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);
create policy omr_submissions_staff_insert on public.omr_submissions
for insert to authenticated
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.exams e
    where e.institution_id=omr_submissions.institution_id
      and e.id=omr_submissions.exam_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);

create policy omr_answer_marks_staff_read on public.omr_answer_marks
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.omr_submissions s
    join public.exams e
      on e.institution_id=s.institution_id and e.id=s.exam_id
    where s.institution_id=omr_answer_marks.institution_id
      and s.id=omr_answer_marks.submission_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);
create policy omr_answer_marks_staff_manage on public.omr_answer_marks
for all to authenticated
using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.omr_submissions s
    join public.exams e
      on e.institution_id=s.institution_id and e.id=s.exam_id
    where s.institution_id=omr_answer_marks.institution_id
      and s.id=omr_answer_marks.submission_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
)
with check (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','exam_officer'])
  or exists (
    select 1 from public.omr_submissions s
    join public.exams e
      on e.institution_id=s.institution_id and e.id=s.exam_id
    where s.institution_id=omr_answer_marks.institution_id
      and s.id=omr_answer_marks.submission_id
      and private.is_assigned_teacher(e.institution_id,e.academic_unit_id,e.subject_id)
  )
);

create policy notifications_staff_or_recipient_read on public.notifications
for select to authenticated using (
  private.has_institution_role(institution_id,array['institution_admin','school_admin','registrar','teacher','finance','exam_officer'])
  or exists (
    select 1 from public.notification_recipients nr
    where nr.institution_id=notifications.institution_id
      and nr.notification_id=notifications.id
      and nr.user_id=auth.uid()
      and nr.delivery_status in ('pending','delivered')
  )
);
create policy notifications_staff_manage on public.notifications
for all to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin']));

create policy notification_recipients_self_read on public.notification_recipients
for select to authenticated using (
  user_id=auth.uid()
  or private.has_institution_role(institution_id,array['institution_admin','school_admin'])
);
create policy notification_recipients_self_update on public.notification_recipients
for update to authenticated
using (user_id=auth.uid())
with check (user_id=auth.uid());
create policy notification_recipients_admin_manage on public.notification_recipients
for all to authenticated
using (private.has_institution_role(institution_id,array['institution_admin','school_admin']))
with check (private.has_institution_role(institution_id,array['institution_admin','school_admin']));

grant select,insert,update,delete on public.student_enrollments,public.timetable_entries,
  public.assignments,public.assignment_submissions,public.question_banks,
  public.question_items,public.question_options,public.exam_templates,
  public.omr_submissions,public.omr_answer_marks,public.notifications to authenticated;
grant select,insert,delete on public.notification_recipients to authenticated;
grant update(read_at) on public.notification_recipients to authenticated;

revoke all on function private.validate_teacher_owned_activity() from public,anon,authenticated;
revoke all on function private.ensure_teacher_assignment(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated;

-- Validate that a scanned sheet belongs to a student enrolled in the exam's annual class.
create or replace function private.validate_exam_student_scope()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $seas_scope$
declare
  v_year uuid;
  v_unit uuid;
begin
  select academic_year_id,academic_unit_id
    into v_year,v_unit
  from public.exams
  where institution_id=new.institution_id and id=new.exam_id;

  if v_year is null then
    raise exception 'EXAM_NOT_FOUND: exam does not belong to the supplied institution.';
  end if;

  if not exists (
    select 1 from public.student_enrollments e
    where e.institution_id=new.institution_id
      and e.student_id=new.student_id
      and e.academic_year_id=v_year
      and e.academic_unit_id=v_unit
      and e.status in ('enrolled','completed')
  ) then
    raise exception 'STUDENT_NOT_ENROLLED_IN_EXAM_CLASS: student is not enrolled in this exam class and academic year.';
  end if;

  if tg_table_name='omr_submissions' then
    if new.template_id is not null and not exists (
      select 1 from public.exam_templates t
      where t.institution_id=new.institution_id
        and t.id=new.template_id
        and t.exam_id=new.exam_id
        and t.is_active
    ) then
      raise exception 'EXAM_TEMPLATE_MISMATCH: selected template is not active for this exam.';
    end if;
  end if;

  return new;
end;
$seas_scope$;

create trigger omr_submission_student_scope_guard
before insert or update on public.omr_submissions
for each row execute function private.validate_exam_student_scope();

create trigger exam_result_student_scope_guard
before insert or update on public.exam_results
for each row execute function private.validate_exam_student_scope();

revoke all on function private.validate_exam_student_scope() from public,anon,authenticated;


-- Audit metadata for new operational entities.
create trigger audit_student_enrollments
after insert or update or delete on public.student_enrollments
for each row execute function private.audit_row_change();
create trigger audit_timetable_entries
after insert or update or delete on public.timetable_entries
for each row execute function private.audit_row_change();
create trigger audit_assignments
after insert or update or delete on public.assignments
for each row execute function private.audit_row_change();
create trigger audit_assignment_submissions
after insert or update or delete on public.assignment_submissions
for each row execute function private.audit_row_change();
create trigger audit_question_banks
after insert or update or delete on public.question_banks
for each row execute function private.audit_row_change();
create trigger audit_exam_templates
after insert or update or delete on public.exam_templates
for each row execute function private.audit_row_change();
create trigger audit_omr_submissions
after insert or update or delete on public.omr_submissions
for each row execute function private.audit_row_change();
create trigger audit_notifications
after insert or update or delete on public.notifications
for each row execute function private.audit_row_change();

create trigger audit_question_items
after insert or update or delete on public.question_items
for each row execute function private.audit_row_change();
create trigger audit_question_options
after insert or update or delete on public.question_options
for each row execute function private.audit_row_change();
create trigger audit_omr_answer_marks
after insert or update or delete on public.omr_answer_marks
for each row execute function private.audit_row_change();
create trigger audit_branches
after insert or update or delete on public.branches
for each row execute function private.audit_row_change();
create trigger audit_academic_years
after insert or update or delete on public.academic_years
for each row execute function private.audit_row_change();
create trigger audit_academic_units
after insert or update or delete on public.academic_units
for each row execute function private.audit_row_change();
create trigger audit_subjects
after insert or update or delete on public.subjects
for each row execute function private.audit_row_change();
create trigger audit_student_guardians
after insert or update or delete on public.student_guardians
for each row execute function private.audit_row_change();
create trigger audit_teacher_assignments
after insert or update or delete on public.teacher_assignments
for each row execute function private.audit_row_change();
create trigger audit_fee_policies
after insert or update or delete on public.fee_policies
for each row execute function private.audit_row_change();
