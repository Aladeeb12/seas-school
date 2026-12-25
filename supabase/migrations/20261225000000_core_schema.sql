-- SEAS School: initial tenant-aware relational model.
-- Local/test migration only. Production bootstrap and billing are separate controlled operations.
create extension if not exists pgcrypto;
create schema if not exists private;

create table public.institutions (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 160),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
  country_code char(2) not null default 'YE',
  timezone text not null default 'Asia/Aden',
  status text not null default 'active' check (status in ('active','suspended','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id)
);

create table public.platform_memberships (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  role text not null check (role in ('platform_super_admin','platform_ops_admin','billing_manager','support_agent')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (user_id, role)
);

create table public.institution_memberships (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  role text not null check (role in ('institution_admin','school_admin','registrar','teacher','finance','exam_officer','student','guardian')),
  scope_type text not null default 'institution' check (scope_type in ('institution','branch','academic_unit')),
  scope_id uuid,
  permissions jsonb not null default '{}'::jsonb check (jsonb_typeof(permissions) = 'object'),
  status text not null default 'active' check (status in ('active','inactive','suspended')),
  created_at timestamptz not null default now()
);
create unique index institution_membership_scope_uq
  on public.institution_memberships(institution_id,user_id,role,scope_type,coalesce(scope_id,'00000000-0000-0000-0000-000000000000'::uuid));
create index institution_memberships_user_idx on public.institution_memberships(user_id,status);
create index institution_memberships_institution_idx on public.institution_memberships(institution_id,role,status);

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  code text not null,
  name text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,code)
);

create table public.academic_years (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  name text not null,
  starts_on date not null,
  ends_on date not null,
  status text not null default 'planned' check (status in ('planned','active','closed','archived')),
  created_at timestamptz not null default now(),
  check (ends_on > starts_on),
  unique (institution_id,id),
  unique (institution_id,name)
);
create unique index academic_year_one_active_per_institution
  on public.academic_years(institution_id) where status='active';

create table public.academic_units (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  branch_id uuid,
  academic_year_id uuid,
  parent_id uuid,
  unit_type text not null check (unit_type in ('stage','grade','class','section')),
  name text not null,
  code text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  foreign key (institution_id,branch_id) references public.branches(institution_id,id),
  foreign key (institution_id,academic_year_id) references public.academic_years(institution_id,id),
  foreign key (institution_id,parent_id) references public.academic_units(institution_id,id)
);
create index academic_units_parent_idx on public.academic_units(institution_id,parent_id);

create table public.subjects (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  code text,
  name text not null,
  is_active boolean not null default true,
  unique (institution_id,id),
  unique (institution_id,code)
);

create table public.student_profiles (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid references auth.users(id) on delete set null,
  academic_unit_id uuid,
  student_number text not null,
  full_name text not null,
  date_of_birth date,
  status text not null default 'active' check (status in ('active','inactive','transferred','graduated','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,student_number),
  foreign key (institution_id,academic_unit_id) references public.academic_units(institution_id,id)
);
create index student_profiles_user_idx on public.student_profiles(user_id);
create index student_profiles_unit_idx on public.student_profiles(institution_id,academic_unit_id);

create table public.guardian_profiles (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  full_name text not null,
  phone text,
  unique (institution_id,id),
  unique (institution_id,user_id)
);

create table public.student_guardians (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  student_id uuid not null,
  guardian_id uuid not null,
  relationship text,
  is_primary boolean not null default false,
  created_at timestamptz not null default now(),
  foreign key (institution_id,student_id) references public.student_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,guardian_id) references public.guardian_profiles(institution_id,id) on delete restrict,
  unique (institution_id,student_id,guardian_id)
);

create table public.teacher_profiles (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  employee_number text,
  full_name text not null,
  status text not null default 'active' check (status in ('active','inactive','suspended')),
  created_at timestamptz not null default now(),
  unique (institution_id,id),
  unique (institution_id,user_id),
  unique (institution_id,employee_number)
);

create table public.teacher_assignments (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  teacher_id uuid not null,
  academic_unit_id uuid not null,
  subject_id uuid not null,
  academic_year_id uuid not null,
  created_at timestamptz not null default now(),
  foreign key (institution_id,teacher_id) references public.teacher_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id) references public.academic_units(institution_id,id) on delete restrict,
  foreign key (institution_id,subject_id) references public.subjects(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_year_id) references public.academic_years(institution_id,id) on delete restrict,
  unique (institution_id,teacher_id,academic_unit_id,subject_id,academic_year_id)
);

create table public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  student_id uuid not null,
  academic_unit_id uuid not null,
  attendance_date date not null,
  status text not null check (status in ('present','absent','late','excused')),
  recorded_by uuid not null references auth.users(id) on delete restrict,
  note text,
  created_at timestamptz not null default now(),
  foreign key (institution_id,student_id) references public.student_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id) references public.academic_units(institution_id,id) on delete restrict,
  unique (institution_id,student_id,attendance_date)
);

create table public.fee_policies (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null unique references public.institutions(id) on delete restrict,
  fees_enabled boolean not null default false,
  default_amount numeric(12,2) not null default 0 check (default_amount >= 0),
  currency char(3) not null default 'YER',
  block_portal_when_overdue boolean not null default false,
  block_attendance_when_overdue boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

create table public.student_fee_accounts (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  student_id uuid not null,
  academic_year_id uuid not null,
  assessed_amount numeric(12,2) not null check (assessed_amount >= 0),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  waived_amount numeric(12,2) not null default 0 check (waived_amount >= 0),
  due_date date,
  status text not null default 'open' check (status in ('open','paid','waived','cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (institution_id,student_id) references public.student_profiles(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_year_id) references public.academic_years(institution_id,id) on delete restrict,
  unique (institution_id,id),
  unique (institution_id,student_id,academic_year_id),
  check (discount_amount + waived_amount <= assessed_amount)
);

create table public.fee_payments (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  fee_account_id uuid not null,
  amount numeric(12,2) not null check (amount > 0),
  currency char(3) not null default 'YER',
  idempotency_key text not null,
  payment_method text not null check (payment_method in ('cash','bank','transfer','other')),
  received_by uuid not null references auth.users(id) on delete restrict,
  received_at timestamptz not null default now(),
  reversal_of uuid references public.fee_payments(id) on delete restrict,
  note text,
  foreign key (institution_id,fee_account_id) references public.student_fee_accounts(institution_id,id) on delete restrict,
  unique (institution_id,idempotency_key)
);

create table public.exams (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  academic_year_id uuid not null,
  academic_unit_id uuid not null,
  subject_id uuid not null,
  title text not null,
  exam_type text not null default 'omr' check (exam_type in ('omr','mixed','manual')),
  status text not null default 'draft' check (status in ('draft','scheduled','in_progress','under_review','approved','published','archived')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete restrict,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (institution_id,academic_year_id) references public.academic_years(institution_id,id) on delete restrict,
  foreign key (institution_id,academic_unit_id) references public.academic_units(institution_id,id) on delete restrict,
  foreign key (institution_id,subject_id) references public.subjects(institution_id,id) on delete restrict,
  unique (institution_id,id)
);

create table public.exam_questions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  exam_id uuid not null,
  sequence_number integer not null check (sequence_number > 0),
  question_type text not null check (question_type in ('multiple_choice','true_false')),
  points numeric(8,2) not null check (points > 0),
  answer_key jsonb not null,
  created_at timestamptz not null default now(),
  foreign key (institution_id,exam_id) references public.exams(institution_id,id) on delete restrict,
  unique (institution_id,exam_id,sequence_number)
);

create table public.exam_results (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null,
  exam_id uuid not null,
  student_id uuid not null,
  raw_score numeric(10,2) not null default 0,
  final_score numeric(10,2),
  status text not null default 'pending' check (status in ('pending','review_required','approved','published','excluded')),
  grading_version integer not null default 1,
  approved_by uuid references auth.users(id) on delete restrict,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (institution_id,exam_id) references public.exams(institution_id,id) on delete restrict,
  foreign key (institution_id,student_id) references public.student_profiles(institution_id,id) on delete restrict,
  unique (institution_id,exam_id,student_id)
);

create table public.audit_events (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  actor_user_id uuid references auth.users(id) on delete set null,
  entity_table text not null,
  entity_id uuid,
  action text not null check (action in ('insert','update','delete','approve','publish','reverse','restore')),
  changed_fields text[] not null default '{}',
  metadata jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);
create index audit_events_institution_time_idx on public.audit_events(institution_id,occurred_at desc);

create table public.sync_devices (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  device_label text not null,
  last_seen_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  unique (institution_id,id)
);

create index attendance_institution_date_idx on public.attendance_records(institution_id,attendance_date);
create index exams_institution_status_idx on public.exams(institution_id,status);
create index exam_results_student_idx on public.exam_results(institution_id,student_id);
create index fee_accounts_student_idx on public.student_fee_accounts(institution_id,student_id);
