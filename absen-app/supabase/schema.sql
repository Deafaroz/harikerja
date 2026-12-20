-- HariKerja - struktur tabel database (skema publik)
-- Diambil dari database Supabase live pada 2026-12-20.
-- Cara pakai: jalankan di Supabase SQL Editor atau psql pada proyek Supabase baru.
-- Isi: tipe, tabel, batasan, indeks, fungsi (app.* dan RPC public.*),
-- trigger, kebijakan RLS, dan hak akses dasar.
-- Skema auth (tabel auth.users) dan peran anon/authenticated/service_role
-- sudah tersedia di Supabase.

create schema if not exists app;

-- =====================================================================
-- Tipe enum
-- =====================================================================

CREATE TYPE app.day_status AS ENUM ('scheduled', 'present', 'late', 'absent', 'on_leave', 'sick', 'permit', 'day_off', 'holiday');
CREATE TYPE app.day_type AS ENUM ('workday', 'rest_day', 'holiday');
CREATE TYPE app.event_source AS ENUM ('mobile', 'web', 'kiosk', 'manual', 'offline_sync');
CREATE TYPE app.event_type AS ENUM ('check_in', 'check_out', 'break_start', 'break_end', 'visit_in', 'visit_out');
CREATE TYPE app.invoice_status AS ENUM ('draft', 'sent', 'paid', 'overdue', 'void');
CREATE TYPE app.leave_ledger_type AS ENUM ('accrual', 'carry_over', 'reserve', 'consume', 'release', 'expire', 'adjustment');
CREATE TYPE app.leave_status AS ENUM ('draft', 'pending', 'approved', 'rejected', 'cancelled');
CREATE TYPE app.member_role AS ENUM ('employee', 'supervisor', 'hr_admin', 'company_admin');
CREATE TYPE app.overtime_status AS ENUM ('pending', 'approved', 'rejected', 'cancelled', 'completed');
CREATE TYPE app.payment_status AS ENUM ('pending_verification', 'verified', 'rejected');

-- =====================================================================
-- Sequence
-- =====================================================================

CREATE SEQUENCE public.audit_log_id_seq;
CREATE SEQUENCE public.invoice_number_seq;
ALTER SEQUENCE public.audit_log_id_seq OWNED BY public.audit_log.id;

-- =====================================================================
-- Tabel
-- =====================================================================

CREATE TABLE public.companies (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  name text NOT NULL,
  slug text NOT NULL,
  legal_name text,
  tax_id text,
  billing_email text,
  address text,
  logo_path text,
  timezone text NOT NULL DEFAULT 'Asia/Jakarta'::text,
  currency text NOT NULL DEFAULT 'IDR'::text,
  status text NOT NULL DEFAULT 'active'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.branches (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  name text NOT NULL,
  code text,
  address text,
  timezone text NOT NULL DEFAULT 'Asia/Jakarta'::text,
  latitude double precision,
  longitude double precision,
  geofence_radius_m integer NOT NULL DEFAULT 100,
  max_gps_accuracy_m integer NOT NULL DEFAULT 100,
  is_head_office boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.departments (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  name text NOT NULL,
  code text,
  head_employee_id uuid,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.shifts (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  branch_id uuid,
  name text NOT NULL,
  code text,
  start_time time without time zone NOT NULL,
  end_time time without time zone NOT NULL,
  crosses_midnight boolean GENERATED ALWAYS AS ((end_time <= start_time)) STORED,
  break_minutes integer NOT NULL DEFAULT 60,
  late_tolerance_minutes integer NOT NULL DEFAULT 10,
  work_days smallint[] NOT NULL DEFAULT '{1,2,3,4,5}'::smallint[],
  is_default boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.employees (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  user_id uuid,
  branch_id uuid,
  department_id uuid,
  supervisor_id uuid,
  employee_no text,
  full_name text NOT NULL,
  email text,
  phone text,
  "position" text,
  role app.member_role NOT NULL DEFAULT 'employee'::app.member_role,
  employment_status text NOT NULL DEFAULT 'permanent'::text,
  schedule_type text NOT NULL DEFAULT 'regular'::text,
  default_shift_id uuid,
  joined_at date NOT NULL DEFAULT CURRENT_DATE,
  resigned_at date,
  is_field_worker boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  is_attendee boolean NOT NULL DEFAULT true
);

CREATE TABLE public.employee_invites (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  code_hash text NOT NULL,
  expires_at timestamp with time zone NOT NULL DEFAULT (now() + '7 days'::interval),
  used_at timestamp with time zone,
  revoked_at timestamp with time zone,
  claimed_user_id uuid,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.attendance_policies (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  name text NOT NULL DEFAULT 'Kebijakan Default'::text,
  effective_from date NOT NULL,
  effective_to date,
  late_grace_minutes integer NOT NULL DEFAULT 10,
  late_penalty_per_minute numeric(14,4) NOT NULL DEFAULT 0,
  late_penalty_cap_percent numeric(5,2) NOT NULL DEFAULT 100,
  early_leave_penalty_per_minute numeric(14,4) NOT NULL DEFAULT 0,
  absent_penalty_daily_multiplier numeric(5,2) NOT NULL DEFAULT 1,
  missing_punch_counts_as_absent boolean NOT NULL DEFAULT true,
  require_geofence boolean NOT NULL DEFAULT true,
  allow_outside_geofence_with_approval boolean NOT NULL DEFAULT true,
  require_biometric boolean NOT NULL DEFAULT true,
  extra_rules jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.leave_types (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  code text NOT NULL,
  name text NOT NULL,
  is_paid boolean NOT NULL DEFAULT true,
  deducts_balance boolean NOT NULL DEFAULT true,
  requires_document boolean NOT NULL DEFAULT false,
  max_days_per_request integer,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.leave_policies (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  leave_type_id uuid NOT NULL,
  effective_from date NOT NULL,
  effective_to date,
  entitlement_days numeric(5,2) NOT NULL DEFAULT 12,
  accrual_method text NOT NULL DEFAULT 'monthly_prorate'::text,
  min_service_months integer NOT NULL DEFAULT 12,
  max_carry_over_days numeric(5,2) NOT NULL DEFAULT 0,
  carry_over_expiry_months integer NOT NULL DEFAULT 3,
  allow_negative_balance boolean NOT NULL DEFAULT false,
  legal_reference text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.leave_requests (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  leave_type_id uuid NOT NULL,
  approver_id uuid,
  start_date date NOT NULL,
  end_date date NOT NULL,
  working_days numeric(6,2) NOT NULL,
  balance_year integer NOT NULL,
  reason text,
  status app.leave_status NOT NULL DEFAULT 'pending'::app.leave_status,
  submitted_at timestamp with time zone,
  decided_at timestamp with time zone,
  decision_note text,
  attachment_path text,
  replaces_request_id uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.leave_balances (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  leave_type_id uuid NOT NULL,
  balance_year integer NOT NULL,
  entitled_days numeric(6,2) NOT NULL DEFAULT 0,
  carried_over_days numeric(6,2) NOT NULL DEFAULT 0,
  used_days numeric(6,2) NOT NULL DEFAULT 0,
  pending_days numeric(6,2) NOT NULL DEFAULT 0,
  expired_days numeric(6,2) NOT NULL DEFAULT 0,
  adjustment_days numeric(6,2) NOT NULL DEFAULT 0,
  remaining_days numeric(6,2) GENERATED ALWAYS AS ((((((entitled_days + carried_over_days) + adjustment_days) - used_days) - pending_days) - expired_days)) STORED,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.leave_ledger (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  leave_type_id uuid NOT NULL,
  leave_request_id uuid,
  balance_year integer NOT NULL,
  entry_type app.leave_ledger_type NOT NULL,
  days numeric(6,2) NOT NULL,
  note text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.holidays (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  holiday_date date NOT NULL,
  name text NOT NULL,
  is_joint_leave boolean NOT NULL DEFAULT false,
  reduces_annual_leave boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.attendance_days (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  branch_id uuid,
  work_date date NOT NULL,
  shift_id uuid,
  scheduled_start timestamp with time zone,
  scheduled_end timestamp with time zone,
  day_status app.day_status NOT NULL DEFAULT 'scheduled'::app.day_status,
  first_check_in_at timestamp with time zone,
  last_check_out_at timestamp with time zone,
  worked_minutes integer NOT NULL DEFAULT 0,
  late_minutes integer NOT NULL DEFAULT 0,
  early_leave_minutes integer NOT NULL DEFAULT 0,
  overtime_minutes integer NOT NULL DEFAULT 0,
  leave_request_id uuid,
  policy_id uuid,
  is_closed boolean NOT NULL DEFAULT false,
  closed_at timestamp with time zone,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.attendance_events (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  client_event_id uuid NOT NULL,
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  attendance_day_id uuid,
  branch_id uuid,
  event_type app.event_type NOT NULL,
  source app.event_source NOT NULL DEFAULT 'mobile'::app.event_source,
  occurred_at timestamp with time zone NOT NULL DEFAULT now(),
  client_occurred_at timestamp with time zone,
  latitude double precision,
  longitude double precision,
  accuracy_m double precision,
  distance_m double precision,
  is_inside_geofence boolean,
  is_offline_sync boolean NOT NULL DEFAULT false,
  webauthn_credential_id uuid,
  webauthn_verified boolean NOT NULL DEFAULT false,
  device_label text,
  photo_path text,
  notes text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  visit_schedule_id uuid,
  location_flags text[] NOT NULL DEFAULT '{}'::text[]
);

CREATE TABLE public.shift_assignments (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  work_date date NOT NULL,
  shift_id uuid,
  is_day_off boolean NOT NULL DEFAULT false,
  note text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.employee_compensations (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  base_salary numeric(14,2) NOT NULL DEFAULT 0,
  fixed_allowance numeric(14,2) NOT NULL DEFAULT 0,
  monthly_wage numeric(14,2) GENERATED ALWAYS AS ((base_salary + fixed_allowance)) STORED,
  currency text NOT NULL DEFAULT 'IDR'::text,
  effective_from date NOT NULL,
  effective_to date,
  note text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  bpjs_enabled boolean NOT NULL DEFAULT true
);

CREATE TABLE public.overtime_rules (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  work_pattern text NOT NULL DEFAULT 'five_day'::text,
  effective_from date NOT NULL,
  effective_to date,
  hourly_divisor numeric(6,2) NOT NULL DEFAULT 173,
  workday_multipliers numeric[] NOT NULL DEFAULT '{1.5,2}'::numeric[],
  rest_day_multipliers numeric[] NOT NULL DEFAULT '{2,2,2,2,2,2,2,2,3,4,4,4}'::numeric[],
  max_hours_per_day integer NOT NULL DEFAULT 4,
  max_hours_per_week integer NOT NULL DEFAULT 18,
  legal_reference text NOT NULL DEFAULT 'PP 35/2021 Pasal 26 dan Pasal 31'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.overtime_requests (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  approver_id uuid,
  work_date date NOT NULL,
  planned_minutes integer NOT NULL,
  actual_minutes integer,
  reason text,
  status app.overtime_status NOT NULL DEFAULT 'pending'::app.overtime_status,
  consent_at timestamp with time zone,
  decided_at timestamp with time zone,
  decision_note text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.overtime_calculations (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  attendance_day_id uuid,
  overtime_request_id uuid,
  rule_id uuid,
  work_date date NOT NULL,
  day_type app.day_type NOT NULL,
  minutes integer NOT NULL,
  hourly_rate numeric(14,2) NOT NULL DEFAULT 0,
  total_multiplier numeric(8,2) NOT NULL DEFAULT 0,
  amount numeric(14,2) NOT NULL DEFAULT 0,
  hours_detail jsonb NOT NULL DEFAULT '[]'::jsonb,
  exceeds_daily_limit boolean NOT NULL DEFAULT false,
  exceeds_weekly_limit boolean NOT NULL DEFAULT false,
  computed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.payroll_periods (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  period_start date NOT NULL,
  period_end date NOT NULL,
  status text NOT NULL DEFAULT 'draft'::text,
  locked_at timestamp with time zone,
  locked_by uuid,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.payroll_items (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  period_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  compensation_id uuid,
  base_salary numeric(14,2) NOT NULL DEFAULT 0,
  fixed_allowance numeric(14,2) NOT NULL DEFAULT 0,
  overtime_amount numeric(14,2) NOT NULL DEFAULT 0,
  attendance_deduction numeric(14,2) NOT NULL DEFAULT 0,
  leave_deduction numeric(14,2) NOT NULL DEFAULT 0,
  other_earnings numeric(14,2) NOT NULL DEFAULT 0,
  other_deductions numeric(14,2) NOT NULL DEFAULT 0,
  gross_amount numeric(14,2) GENERATED ALWAYS AS ((((base_salary + fixed_allowance) + overtime_amount) + other_earnings)) STORED,
  net_amount numeric(14,2) GENERATED ALWAYS AS (((((((base_salary + fixed_allowance) + overtime_amount) + other_earnings) - attendance_deduction) - leave_deduction) - other_deductions)) STORED,
  currency text NOT NULL DEFAULT 'IDR'::text,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  bpjs_wage_base numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_kesehatan_employee numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jht_employee numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jp_employee numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_kesehatan_employer numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jht_employer numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jp_employer numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jkk_employer numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_jkm_employer numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_employee_deduction numeric(14,2) NOT NULL DEFAULT 0,
  bpjs_employer_contribution numeric(14,2) NOT NULL DEFAULT 0
);

CREATE TABLE public.plans (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  code text NOT NULL,
  name text NOT NULL,
  price_per_employee numeric(14,2) NOT NULL,
  currency text NOT NULL DEFAULT 'IDR'::text,
  min_seats integer NOT NULL DEFAULT 6,
  free_seats integer NOT NULL DEFAULT 5,
  features jsonb NOT NULL DEFAULT '{}'::jsonb,
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.subscriptions (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  plan_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'trial'::text,
  billing_cycle text NOT NULL DEFAULT 'monthly'::text,
  price_per_employee numeric(14,2) NOT NULL,
  seats integer NOT NULL DEFAULT 0,
  discount_percent numeric(5,2) NOT NULL DEFAULT 0,
  trial_ends_at timestamp with time zone,
  current_period_start date,
  current_period_end date,
  cancelled_at timestamp with time zone,
  notes text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.invoices (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  invoice_number text NOT NULL,
  company_id uuid NOT NULL,
  subscription_id uuid,
  period_start date NOT NULL,
  period_end date NOT NULL,
  seats integer NOT NULL DEFAULT 0,
  billable_seats integer NOT NULL DEFAULT 0,
  unit_price numeric(14,2) NOT NULL DEFAULT 0,
  subtotal numeric(14,2) NOT NULL DEFAULT 0,
  discount_percent numeric(5,2) NOT NULL DEFAULT 0,
  discount_amount numeric(14,2) NOT NULL DEFAULT 0,
  tax_percent numeric(5,2) NOT NULL DEFAULT 0,
  tax_amount numeric(14,2) NOT NULL DEFAULT 0,
  total numeric(14,2) NOT NULL DEFAULT 0,
  currency text NOT NULL DEFAULT 'IDR'::text,
  status app.invoice_status NOT NULL DEFAULT 'draft'::app.invoice_status,
  issued_at timestamp with time zone,
  due_at date,
  sent_at timestamp with time zone,
  paid_at timestamp with time zone,
  notes text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.invoice_items (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  description text NOT NULL,
  quantity numeric(12,2) NOT NULL DEFAULT 1,
  unit_price numeric(14,2) NOT NULL DEFAULT 0,
  amount numeric(14,2) NOT NULL DEFAULT 0,
  sort_order integer NOT NULL DEFAULT 0
);

CREATE TABLE public.payments (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  company_id uuid NOT NULL,
  amount numeric(14,2) NOT NULL,
  method text NOT NULL DEFAULT 'bank_transfer'::text,
  reference_no text,
  proof_path text,
  status app.payment_status NOT NULL DEFAULT 'pending_verification'::app.payment_status,
  note text,
  verified_by uuid,
  verified_at timestamp with time zone,
  paid_at timestamp with time zone,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.notifications (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid,
  audience text NOT NULL DEFAULT 'company_admin'::text,
  user_id uuid,
  type text NOT NULL DEFAULT 'system'::text,
  title text NOT NULL,
  body text,
  ref_table text,
  ref_id uuid,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.notification_reads (
  notification_id uuid NOT NULL,
  user_id uuid NOT NULL,
  read_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_admins (
  user_id uuid NOT NULL,
  full_name text NOT NULL,
  email text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_settings (
  id boolean NOT NULL DEFAULT true,
  company_name text,
  company_address text,
  tax_id text,
  bank_account text,
  tax_percent numeric(5,2) NOT NULL DEFAULT 11,
  invoice_due_days integer NOT NULL DEFAULT 14,
  invoice_prefix text NOT NULL DEFAULT 'INV'::text,
  default_currency text NOT NULL DEFAULT 'IDR'::text,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.audit_log (
  id bigint NOT NULL DEFAULT nextval('audit_log_id_seq'::regclass),
  actor_user_id uuid,
  actor_is_superadmin boolean NOT NULL DEFAULT false,
  company_id uuid,
  action text NOT NULL,
  table_name text,
  record_id text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  ip inet,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.activation_attempts (
  id bigint NOT NULL GENERATED ALWAYS AS IDENTITY,
  email text,
  ip_hash text,
  code_hash text,
  succeeded boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.office_skip_log (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  work_date date NOT NULL,
  reason text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.visit_schedules (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  visit_date date NOT NULL,
  client_name text,
  client_address text,
  latitude double precision NOT NULL,
  longitude double precision NOT NULL,
  radius_m integer NOT NULL DEFAULT 100,
  purpose text,
  status text NOT NULL DEFAULT 'planned'::text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  scheduled_time time without time zone
);

CREATE TABLE public.visit_attendance (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  visit_schedule_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  company_id uuid NOT NULL,
  check_in_at timestamp with time zone,
  check_out_at timestamp with time zone,
  activity_notes text,
  photo_path text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.visits (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  attendance_day_id uuid NOT NULL,
  seq integer NOT NULL,
  client_name text,
  client_address text,
  purpose text,
  latitude double precision,
  longitude double precision,
  accuracy_m double precision,
  distance_m double precision,
  started_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone,
  duration_minutes integer,
  status text NOT NULL DEFAULT 'ongoing'::text,
  notes text,
  photo_path text,
  check_out_photo_path text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.webauthn_challenges (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  challenge text NOT NULL,
  origin text NOT NULL,
  rp_id text NOT NULL,
  expires_at timestamp with time zone NOT NULL,
  used_at timestamp with time zone,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.webauthn_credentials (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employee_id uuid NOT NULL,
  credential_id text NOT NULL,
  public_key bytea NOT NULL,
  sign_count bigint NOT NULL DEFAULT 0,
  transports text[],
  aaguid text,
  device_label text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  last_used_at timestamp with time zone,
  revoked_at timestamp with time zone,
  assertion_expires_at timestamp with time zone
);
-- =====================================================================
-- Batasan (primary key, unique, check, foreign key)
-- =====================================================================

ALTER TABLE public.activation_attempts ADD PRIMARY KEY (id);
ALTER TABLE public.attendance_days ADD PRIMARY KEY (id);
ALTER TABLE public.attendance_days ADD UNIQUE (employee_id, work_date);
ALTER TABLE public.attendance_days ADD FOREIGN KEY (branch_id) REFERENCES branches(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_days ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.attendance_days ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.attendance_days ADD FOREIGN KEY (leave_request_id) REFERENCES leave_requests(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_days ADD FOREIGN KEY (policy_id) REFERENCES attendance_policies(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_days ADD FOREIGN KEY (shift_id) REFERENCES shifts(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_events ADD PRIMARY KEY (id);
ALTER TABLE public.attendance_events ADD UNIQUE (employee_id, client_event_id);
ALTER TABLE public.attendance_events ADD FOREIGN KEY (attendance_day_id) REFERENCES attendance_days(id) ON DELETE CASCADE;
ALTER TABLE public.attendance_events ADD FOREIGN KEY (branch_id) REFERENCES branches(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_events ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.attendance_events ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.attendance_events ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.attendance_events ADD FOREIGN KEY (visit_schedule_id) REFERENCES visit_schedules(id);
ALTER TABLE public.attendance_events ADD FOREIGN KEY (webauthn_credential_id) REFERENCES webauthn_credentials(id) ON DELETE SET NULL;
ALTER TABLE public.attendance_policies ADD PRIMARY KEY (id);
ALTER TABLE public.attendance_policies ADD UNIQUE (company_id, effective_from);
ALTER TABLE public.attendance_policies ADD CHECK (((effective_to IS NULL) OR (effective_to > effective_from)));
ALTER TABLE public.attendance_policies ADD CHECK ((late_grace_minutes >= 0));
ALTER TABLE public.attendance_policies ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.audit_log ADD PRIMARY KEY (id);
ALTER TABLE public.audit_log ADD FOREIGN KEY (actor_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE public.audit_log ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE SET NULL;
ALTER TABLE public.branches ADD PRIMARY KEY (id);
ALTER TABLE public.branches ADD UNIQUE (company_id, code);
ALTER TABLE public.branches ADD CHECK (((geofence_radius_m >= 10) AND (geofence_radius_m <= 5000)));
ALTER TABLE public.branches ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.companies ADD PRIMARY KEY (id);
ALTER TABLE public.companies ADD UNIQUE (slug);
ALTER TABLE public.companies ADD CHECK ((status = ANY (ARRAY['trial'::text, 'active'::text, 'suspended'::text, 'closed'::text])));
ALTER TABLE public.departments ADD PRIMARY KEY (id);
ALTER TABLE public.departments ADD UNIQUE (company_id, name);
ALTER TABLE public.departments ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.departments ADD FOREIGN KEY (head_employee_id) REFERENCES employees(id) ON DELETE SET NULL;
ALTER TABLE public.employee_compensations ADD PRIMARY KEY (id);
ALTER TABLE public.employee_compensations ADD UNIQUE (employee_id, effective_from);
ALTER TABLE public.employee_compensations ADD CHECK (((effective_to IS NULL) OR (effective_to > effective_from)));
ALTER TABLE public.employee_compensations ADD CHECK (((base_salary >= (0)::numeric) AND (fixed_allowance >= (0)::numeric)));
ALTER TABLE public.employee_compensations ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.employee_compensations ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.employee_compensations ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.employee_invites ADD PRIMARY KEY (id);
ALTER TABLE public.employee_invites ADD FOREIGN KEY (claimed_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE public.employee_invites ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.employee_invites ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.employee_invites ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.employees ADD PRIMARY KEY (id);
ALTER TABLE public.employees ADD UNIQUE (company_id, employee_no);
ALTER TABLE public.employees ADD UNIQUE (user_id);
ALTER TABLE public.employees ADD CHECK (((supervisor_id IS NULL) OR (supervisor_id <> id)));
ALTER TABLE public.employees ADD CHECK ((employment_status = ANY (ARRAY['permanent'::text, 'contract'::text, 'probation'::text, 'intern'::text, 'resigned'::text])));
ALTER TABLE public.employees ADD CHECK ((role = ANY (ARRAY['employee'::app.member_role, 'supervisor'::app.member_role])));
ALTER TABLE public.employees ADD CHECK ((schedule_type = ANY (ARRAY['regular'::text, 'shift'::text])));
ALTER TABLE public.employees ADD FOREIGN KEY (branch_id) REFERENCES branches(id) ON DELETE SET NULL;
ALTER TABLE public.employees ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.employees ADD FOREIGN KEY (default_shift_id) REFERENCES shifts(id) ON DELETE SET NULL;
ALTER TABLE public.employees ADD FOREIGN KEY (department_id) REFERENCES departments(id) ON DELETE SET NULL;
ALTER TABLE public.employees ADD FOREIGN KEY (supervisor_id) REFERENCES employees(id) ON DELETE SET NULL;
ALTER TABLE public.employees ADD FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE public.holidays ADD PRIMARY KEY (id);
ALTER TABLE public.holidays ADD UNIQUE (company_id, holiday_date);
ALTER TABLE public.holidays ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.invoice_items ADD PRIMARY KEY (id);
ALTER TABLE public.invoice_items ADD FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE CASCADE;
ALTER TABLE public.invoices ADD PRIMARY KEY (id);
ALTER TABLE public.invoices ADD UNIQUE (company_id, period_start, period_end);
ALTER TABLE public.invoices ADD UNIQUE (invoice_number);
ALTER TABLE public.invoices ADD CHECK ((period_end >= period_start));
ALTER TABLE public.invoices ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.invoices ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.invoices ADD FOREIGN KEY (subscription_id) REFERENCES subscriptions(id) ON DELETE SET NULL;
ALTER TABLE public.leave_balances ADD PRIMARY KEY (id);
ALTER TABLE public.leave_balances ADD UNIQUE (employee_id, leave_type_id, balance_year);
ALTER TABLE public.leave_balances ADD CHECK (((balance_year >= 2000) AND (balance_year <= 2100)));
ALTER TABLE public.leave_balances ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.leave_balances ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.leave_balances ADD FOREIGN KEY (leave_type_id) REFERENCES leave_types(id) ON DELETE CASCADE;
ALTER TABLE public.leave_ledger ADD PRIMARY KEY (id);
ALTER TABLE public.leave_ledger ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.leave_ledger ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.leave_ledger ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.leave_ledger ADD FOREIGN KEY (leave_request_id) REFERENCES leave_requests(id) ON DELETE SET NULL;
ALTER TABLE public.leave_ledger ADD FOREIGN KEY (leave_type_id) REFERENCES leave_types(id) ON DELETE CASCADE;
ALTER TABLE public.leave_policies ADD PRIMARY KEY (id);
ALTER TABLE public.leave_policies ADD UNIQUE (leave_type_id, effective_from);
ALTER TABLE public.leave_policies ADD CHECK ((accrual_method = ANY (ARRAY['annual_grant'::text, 'monthly_prorate'::text])));
ALTER TABLE public.leave_policies ADD CHECK (((effective_to IS NULL) OR (effective_to > effective_from)));
ALTER TABLE public.leave_policies ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.leave_policies ADD FOREIGN KEY (leave_type_id) REFERENCES leave_types(id) ON DELETE CASCADE;
ALTER TABLE public.leave_requests ADD PRIMARY KEY (id);
ALTER TABLE public.leave_requests ADD CHECK ((end_date >= start_date));
ALTER TABLE public.leave_requests ADD CHECK ((working_days > (0)::numeric));
ALTER TABLE public.leave_requests ADD FOREIGN KEY (approver_id) REFERENCES employees(id) ON DELETE SET NULL;
ALTER TABLE public.leave_requests ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.leave_requests ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.leave_requests ADD FOREIGN KEY (leave_type_id) REFERENCES leave_types(id) ON DELETE RESTRICT;
ALTER TABLE public.leave_requests ADD FOREIGN KEY (replaces_request_id) REFERENCES leave_requests(id) ON DELETE SET NULL;
ALTER TABLE public.leave_types ADD PRIMARY KEY (id);
ALTER TABLE public.leave_types ADD UNIQUE (company_id, code);
ALTER TABLE public.leave_types ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.notification_reads ADD PRIMARY KEY (notification_id, user_id);
ALTER TABLE public.notification_reads ADD FOREIGN KEY (notification_id) REFERENCES notifications(id) ON DELETE CASCADE;
ALTER TABLE public.notification_reads ADD FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE public.notifications ADD PRIMARY KEY (id);
ALTER TABLE public.notifications ADD CHECK ((audience = ANY (ARRAY['company_admin'::text, 'all'::text, 'user'::text])));
ALTER TABLE public.notifications ADD CHECK (((audience <> 'user'::text) OR (user_id IS NOT NULL)));
ALTER TABLE public.notifications ADD CHECK ((type = ANY (ARRAY['invoice'::text, 'system'::text, 'announcement'::text, 'approval'::text])));
ALTER TABLE public.notifications ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.notifications ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.notifications ADD FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE public.office_skip_log ADD PRIMARY KEY (id);
ALTER TABLE public.office_skip_log ADD UNIQUE (employee_id, work_date);
ALTER TABLE public.office_skip_log ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.office_skip_log ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_calculations ADD PRIMARY KEY (id);
ALTER TABLE public.overtime_calculations ADD UNIQUE (attendance_day_id, overtime_request_id);
ALTER TABLE public.overtime_calculations ADD CHECK ((minutes >= 0));
ALTER TABLE public.overtime_calculations ADD FOREIGN KEY (attendance_day_id) REFERENCES attendance_days(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_calculations ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_calculations ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_calculations ADD FOREIGN KEY (overtime_request_id) REFERENCES overtime_requests(id) ON DELETE SET NULL;
ALTER TABLE public.overtime_calculations ADD FOREIGN KEY (rule_id) REFERENCES overtime_rules(id) ON DELETE SET NULL;
ALTER TABLE public.overtime_requests ADD PRIMARY KEY (id);
ALTER TABLE public.overtime_requests ADD CHECK (((actual_minutes >= 0) AND (actual_minutes <= 1440)));
ALTER TABLE public.overtime_requests ADD CHECK (((planned_minutes >= 1) AND (planned_minutes <= 720)));
ALTER TABLE public.overtime_requests ADD FOREIGN KEY (approver_id) REFERENCES employees(id) ON DELETE SET NULL;
ALTER TABLE public.overtime_requests ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_requests ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.overtime_requests ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.overtime_rules ADD PRIMARY KEY (id);
ALTER TABLE public.overtime_rules ADD UNIQUE (company_id, work_pattern, effective_from);
ALTER TABLE public.overtime_rules ADD CHECK (((effective_to IS NULL) OR (effective_to > effective_from)));
ALTER TABLE public.overtime_rules ADD CHECK ((work_pattern = ANY (ARRAY['five_day'::text, 'six_day'::text])));
ALTER TABLE public.overtime_rules ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.payments ADD PRIMARY KEY (id);
ALTER TABLE public.payments ADD CHECK ((amount > (0)::numeric));
ALTER TABLE public.payments ADD CHECK ((method = ANY (ARRAY['bank_transfer'::text, 'cash'::text, 'gateway'::text])));
ALTER TABLE public.payments ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.payments ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.payments ADD FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE CASCADE;
ALTER TABLE public.payments ADD FOREIGN KEY (verified_by) REFERENCES auth.users(id);
ALTER TABLE public.payroll_items ADD PRIMARY KEY (id);
ALTER TABLE public.payroll_items ADD UNIQUE (period_id, employee_id);
ALTER TABLE public.payroll_items ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.payroll_items ADD FOREIGN KEY (compensation_id) REFERENCES employee_compensations(id) ON DELETE SET NULL;
ALTER TABLE public.payroll_items ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.payroll_items ADD FOREIGN KEY (period_id) REFERENCES payroll_periods(id) ON DELETE CASCADE;
ALTER TABLE public.payroll_periods ADD PRIMARY KEY (id);
ALTER TABLE public.payroll_periods ADD CHECK ((period_end >= period_start));
ALTER TABLE public.payroll_periods ADD CHECK ((status = ANY (ARRAY['draft'::text, 'locked'::text, 'paid'::text])));
ALTER TABLE public.payroll_periods ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.payroll_periods ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.payroll_periods ADD FOREIGN KEY (locked_by) REFERENCES auth.users(id);
ALTER TABLE public.plans ADD PRIMARY KEY (id);
ALTER TABLE public.plans ADD UNIQUE (code);
ALTER TABLE public.plans ADD CHECK (((free_seats >= 0) AND (min_seats >= 0)));
ALTER TABLE public.plans ADD CHECK ((price_per_employee >= (0)::numeric));
ALTER TABLE public.platform_admins ADD PRIMARY KEY (user_id);
ALTER TABLE public.platform_admins ADD FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE public.platform_settings ADD PRIMARY KEY (id);
ALTER TABLE public.platform_settings ADD CHECK (id);
ALTER TABLE public.shift_assignments ADD PRIMARY KEY (id);
ALTER TABLE public.shift_assignments ADD UNIQUE (employee_id, work_date);
ALTER TABLE public.shift_assignments ADD CHECK ((is_day_off OR (shift_id IS NOT NULL)));
ALTER TABLE public.shift_assignments ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.shift_assignments ADD FOREIGN KEY (created_by) REFERENCES auth.users(id);
ALTER TABLE public.shift_assignments ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.shift_assignments ADD FOREIGN KEY (shift_id) REFERENCES shifts(id) ON DELETE SET NULL;
ALTER TABLE public.shifts ADD PRIMARY KEY (id);
ALTER TABLE public.shifts ADD UNIQUE (company_id, name);
ALTER TABLE public.shifts ADD CHECK (((break_minutes >= 0) AND (break_minutes <= 240)));
ALTER TABLE public.shifts ADD CHECK (((late_tolerance_minutes >= 0) AND (late_tolerance_minutes <= 120)));
ALTER TABLE public.shifts ADD CHECK ((work_days <@ '{1,2,3,4,5,6,7}'::smallint[]));
ALTER TABLE public.shifts ADD FOREIGN KEY (branch_id) REFERENCES branches(id) ON DELETE CASCADE;
ALTER TABLE public.shifts ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.subscriptions ADD PRIMARY KEY (id);
ALTER TABLE public.subscriptions ADD CHECK ((billing_cycle = ANY (ARRAY['monthly'::text, 'semiannual'::text, 'annual'::text])));
ALTER TABLE public.subscriptions ADD CHECK (((discount_percent >= (0)::numeric) AND (discount_percent <= (100)::numeric)));
ALTER TABLE public.subscriptions ADD CHECK ((status = ANY (ARRAY['trial'::text, 'active'::text, 'past_due'::text, 'suspended'::text, 'cancelled'::text])));
ALTER TABLE public.subscriptions ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.subscriptions ADD FOREIGN KEY (plan_id) REFERENCES plans(id) ON DELETE RESTRICT;
ALTER TABLE public.visit_attendance ADD PRIMARY KEY (id);
ALTER TABLE public.visit_attendance ADD UNIQUE (visit_schedule_id);
ALTER TABLE public.visit_attendance ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.visit_attendance ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.visit_attendance ADD FOREIGN KEY (visit_schedule_id) REFERENCES visit_schedules(id) ON DELETE CASCADE;
ALTER TABLE public.visit_schedules ADD PRIMARY KEY (id);
ALTER TABLE public.visit_schedules ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.visit_schedules ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.visits ADD PRIMARY KEY (id);
ALTER TABLE public.visits ADD UNIQUE (attendance_day_id, seq);
ALTER TABLE public.visits ADD CHECK ((seq > 0));
ALTER TABLE public.visits ADD CHECK ((status = ANY (ARRAY['ongoing'::text, 'completed'::text, 'cancelled'::text])));
ALTER TABLE public.visits ADD FOREIGN KEY (attendance_day_id) REFERENCES attendance_days(id) ON DELETE CASCADE;
ALTER TABLE public.visits ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.visits ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.webauthn_challenges ADD PRIMARY KEY (id);
ALTER TABLE public.webauthn_challenges ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.webauthn_challenges ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;
ALTER TABLE public.webauthn_credentials ADD PRIMARY KEY (id);
ALTER TABLE public.webauthn_credentials ADD UNIQUE (credential_id);
ALTER TABLE public.webauthn_credentials ADD FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE;
ALTER TABLE public.webauthn_credentials ADD FOREIGN KEY (employee_id) REFERENCES employees(id) ON DELETE CASCADE;

-- =====================================================================
-- Indeks
-- =====================================================================

CREATE INDEX idx_activation_attempts_email ON public.activation_attempts USING btree (lower(email), created_at DESC) WHERE (succeeded = false);
CREATE INDEX idx_activation_attempts_ip ON public.activation_attempts USING btree (ip_hash, created_at DESC) WHERE (succeeded = false);
CREATE INDEX idx_activation_attempts_recent ON public.activation_attempts USING btree (created_at DESC);
CREATE INDEX idx_attendance_days_company_date ON public.attendance_days USING btree (company_id, work_date);
CREATE INDEX idx_attendance_days_employee ON public.attendance_days USING btree (employee_id, work_date DESC);
CREATE INDEX idx_attendance_events_day ON public.attendance_events USING btree (attendance_day_id, occurred_at);
CREATE INDEX idx_attendance_events_employee ON public.attendance_events USING btree (employee_id, occurred_at DESC);
CREATE INDEX idx_audit_log_actor ON public.audit_log USING btree (actor_user_id, created_at DESC);
CREATE INDEX idx_audit_log_company ON public.audit_log USING btree (company_id, created_at DESC);
CREATE INDEX idx_branches_company ON public.branches USING btree (company_id) WHERE is_active;
CREATE INDEX idx_compensations_employee ON public.employee_compensations USING btree (employee_id, effective_from DESC);
CREATE INDEX idx_departments_company ON public.departments USING btree (company_id);
CREATE INDEX idx_employee_invites_company ON public.employee_invites USING btree (company_id, created_at DESC);
CREATE INDEX idx_employees_company ON public.employees USING btree (company_id) WHERE is_active;
CREATE INDEX idx_employees_department ON public.employees USING btree (department_id);
CREATE INDEX idx_employees_supervisor ON public.employees USING btree (supervisor_id);
CREATE INDEX idx_holidays_company_date ON public.holidays USING btree (company_id, holiday_date);
CREATE INDEX idx_invoice_items_invoice ON public.invoice_items USING btree (invoice_id);
CREATE INDEX idx_invoices_company ON public.invoices USING btree (company_id, period_start DESC);
CREATE INDEX idx_invoices_status ON public.invoices USING btree (status);
CREATE INDEX idx_leave_balances_employee ON public.leave_balances USING btree (employee_id, balance_year);
CREATE INDEX idx_leave_ledger_employee ON public.leave_ledger USING btree (employee_id, created_at DESC);
CREATE INDEX idx_leave_requests_approver ON public.leave_requests USING btree (approver_id) WHERE (status = 'pending'::app.leave_status);
CREATE INDEX idx_leave_requests_employee ON public.leave_requests USING btree (employee_id, start_date DESC);
CREATE INDEX idx_leave_requests_pending ON public.leave_requests USING btree (company_id, status) WHERE (status = 'pending'::app.leave_status);
CREATE INDEX idx_notifications_company ON public.notifications USING btree (company_id, created_at DESC);
CREATE INDEX idx_notifications_user ON public.notifications USING btree (user_id, created_at DESC);
CREATE INDEX idx_overtime_calcs_employee ON public.overtime_calculations USING btree (employee_id, work_date DESC);
CREATE INDEX idx_overtime_requests_approver ON public.overtime_requests USING btree (approver_id) WHERE (status = 'pending'::app.overtime_status);
CREATE INDEX idx_overtime_requests_employee ON public.overtime_requests USING btree (employee_id, work_date DESC);
CREATE INDEX idx_overtime_requests_pending ON public.overtime_requests USING btree (company_id, status) WHERE (status = 'pending'::app.overtime_status);
CREATE INDEX idx_payments_invoice ON public.payments USING btree (invoice_id);
CREATE INDEX idx_payments_pending ON public.payments USING btree (status) WHERE (status = 'pending_verification'::app.payment_status);
CREATE INDEX idx_payroll_items_employee ON public.payroll_items USING btree (employee_id);
CREATE INDEX idx_shift_assignments_date ON public.shift_assignments USING btree (company_id, work_date);
CREATE INDEX idx_shifts_company ON public.shifts USING btree (company_id) WHERE is_active;
CREATE INDEX idx_visit_attendance_company ON public.visit_attendance USING btree (company_id);
CREATE INDEX idx_visit_attendance_employee ON public.visit_attendance USING btree (employee_id);
CREATE INDEX idx_visits_employee ON public.visits USING btree (employee_id, started_at DESC);
CREATE INDEX idx_webauthn_challenges_employee ON public.webauthn_challenges USING btree (employee_id, created_at DESC);
CREATE INDEX idx_webauthn_employee ON public.webauthn_credentials USING btree (employee_id) WHERE (revoked_at IS NULL);
CREATE UNIQUE INDEX uq_employee_invites_active_code ON public.employee_invites USING btree (code_hash) WHERE ((used_at IS NULL) AND (revoked_at IS NULL));
CREATE UNIQUE INDEX uq_employee_invites_active_employee ON public.employee_invites USING btree (employee_id) WHERE ((used_at IS NULL) AND (revoked_at IS NULL));
CREATE UNIQUE INDEX uq_shifts_one_default ON public.shifts USING btree (company_id) WHERE (is_default AND is_active);
CREATE UNIQUE INDEX uq_subscriptions_one_active ON public.subscriptions USING btree (company_id) WHERE (status = ANY (ARRAY['trial'::text, 'active'::text, 'past_due'::text]));
CREATE INDEX visit_schedules_company_idx ON public.visit_schedules USING btree (company_id);
CREATE INDEX visit_schedules_emp_date_idx ON public.visit_schedules USING btree (employee_id, visit_date);
CREATE INDEX visit_schedules_emp_date_time_idx ON public.visit_schedules USING btree (employee_id, visit_date, scheduled_time);

-- =====================================================================
-- Keamanan baris (RLS): aktifkan di semua tabel
-- =====================================================================

ALTER TABLE public.activation_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_days ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.companies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.departments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_compensations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_invites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.office_skip_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.overtime_calculations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.overtime_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.overtime_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payroll_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payroll_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shift_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shifts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.visit_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.visit_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.webauthn_challenges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.webauthn_credentials ENABLE ROW LEVEL SECURITY;

-- =====================================================================
-- Fungsi skema app (pembantu internal)
-- =====================================================================

CREATE OR REPLACE FUNCTION app.after_department_head_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  perform app.sync_department_supervisor(new.company_id, new.id);
  return null;
end;
$function$;


CREATE OR REPLACE FUNCTION app.after_employee_department_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  if tg_op = 'UPDATE' and old.department_id is not null
     and old.department_id is distinct from new.department_id then
    perform app.sync_department_supervisor(old.company_id, old.department_id);
  end if;

  if new.department_id is not null then
    perform app.sync_department_supervisor(new.company_id, new.department_id);
  end if;

  return null;
end;
$function$;


CREATE OR REPLACE FUNCTION app.block_non_attendee_punch()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_attendee boolean;
  v_name     text;
  v_role     text;
begin
  select e.is_attendee, e.full_name, e.role into v_attendee, v_name, v_role
  from public.employees e
  where e.id = new.employee_id;

  if v_role = 'supervisor' then
    return new;
  end if;

  if v_attendee is not null and not v_attendee then
    raise exception 'Akun % tidak ikut absensi. Admin perusahaan dapat menyalakan "ikut absen" di halaman karyawan bila memang perlu.', v_name
      using errcode = '45012';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.can_approve_for(p_employee_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  return app.can_view_employee(p_employee_id) and app.current_role() is not null
         and app.current_role() <> 'employee';
end;
$function$;


CREATE OR REPLACE FUNCTION app.can_manage_hr()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  return app.current_role() in ('supervisor');
end;
$function$;


CREATE OR REPLACE FUNCTION app.can_view_employee(p_employee_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare v_company uuid; v_supervisor uuid; v_department uuid; v_me uuid; v_my_dept uuid; begin if p_employee_id is null then return false; end if; v_me := app.current_employee_id(); if v_me is not null and p_employee_id = v_me then return true; end if; select e.company_id, e.supervisor_id, e.department_id into v_company, v_supervisor, v_department from public.employees e where e.id = p_employee_id; if v_company is null or v_company is distinct from app.current_company_id() then return false; end if; if app.sees_all_employees() then return true; end if; if v_supervisor is not null and v_supervisor = v_me then return true; end if; if exists (select 1 from public.departments d where d.id = v_department and d.head_employee_id = v_me) then return true; end if; if app.current_role() = 'supervisor' then select e.department_id into v_my_dept from public.employees e where e.id = v_me; if v_my_dept is not null and v_department = v_my_dept then return true; end if; end if; return false; end; $function$;


CREATE OR REPLACE FUNCTION app.current_company_id()
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_id uuid;
begin
  select e.company_id into v_id
  from public.employees e
  where e.user_id = auth.uid()
  limit 1;
  return v_id;
end;
$function$;


CREATE OR REPLACE FUNCTION app.current_employee_id()
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_id uuid;
begin
  select e.id into v_id
  from public.employees e
  where e.user_id = auth.uid()
    and e.is_active
  limit 1;
  return v_id;
end;
$function$;


CREATE OR REPLACE FUNCTION app."current_role"()
 RETURNS app.member_role
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_role app.member_role;
begin
  select e.role into v_role
  from public.employees e
  where e.user_id = auth.uid()
  limit 1;
  return v_role;
end;
$function$;


CREATE OR REPLACE FUNCTION app.day_late_start(p_employee_id uuid, p_work_date date, p_sched_start timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_skipped boolean := false;
  v_first   timestamptz;
begin
  select true into v_skipped
  from public.office_skip_log os
  where os.employee_id = p_employee_id
    and os.work_date = p_work_date;

  if not coalesce(v_skipped, false) then
    return p_sched_start;
  end if;

  select (p_work_date + vs.scheduled_time)
           at time zone coalesce(b.timezone, 'Asia/Jakarta')
    into v_first
  from public.visit_schedules vs
  join public.employees e on e.id = vs.employee_id
  left join public.branches b on b.id = e.branch_id
  where vs.employee_id = p_employee_id
    and vs.visit_date = p_work_date
    and vs.scheduled_time is not null
    and vs.status <> 'cancelled'
  order by vs.scheduled_time
  limit 1;

  return coalesce(v_first, p_sched_start);
end;
$function$;


CREATE OR REPLACE FUNCTION app.default_attendee_flag()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  if tg_op = 'INSERT' then
    if new.role = 'supervisor' then
      new.is_attendee := false;
    end if;
  elsif new.role = 'supervisor' and old.role <> 'supervisor' then
    new.is_attendee := false;
  end if;
  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.department_supervisor(p_company uuid, p_department uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
  select coalesce(
    (
      select d.head_employee_id
      from public.departments d
      join public.employees h on h.id = d.head_employee_id
      where d.id = p_department
        and d.company_id = p_company
        and h.is_active
    ),
    (
      select e.id
      from public.employees e
      where e.company_id = p_company
        and e.department_id = p_department
        and e.role = 'supervisor'
        and e.is_active
      order by e.joined_at asc, e.created_at asc
      limit 1
    )
  );
$function$;


CREATE OR REPLACE FUNCTION app.department_upper(p_company uuid, p_head uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
  select e.id
  from public.employees e
  where e.company_id = p_company
    and e.is_active
    and e.id <> p_head
    and e.role in ('supervisor')
  order by e.created_at asc
  limit 1;
$function$;


CREATE OR REPLACE FUNCTION app.ensure_leave_balance(p_company_id uuid, p_employee_id uuid, p_leave_type_id uuid, p_year integer)
 RETURNS leave_balances
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_row        public.leave_balances;
  v_policy     public.leave_policies;
  v_joined     date;
  v_months     integer;
  v_entitled   numeric(6, 2);
begin
  select * into v_row
  from public.leave_balances
  where employee_id = p_employee_id and leave_type_id = p_leave_type_id and balance_year = p_year;

  if found then
    return v_row;
  end if;

  select * into v_policy
  from public.leave_policies
  where leave_type_id = p_leave_type_id
    and effective_from <= make_date(p_year, 12, 31)
    and (effective_to is null or effective_to >= make_date(p_year, 1, 1))
  order by effective_from desc
  limit 1;

  select joined_at into v_joined from public.employees where id = p_employee_id;

  if v_joined is null or v_joined > make_date(p_year, 12, 31) then
    v_entitled := 0;
  elsif coalesce(v_policy.accrual_method, 'annual_grant') = 'monthly_prorate'
        and v_joined > make_date(p_year, 1, 1) then
    v_months := 12 - (extract(month from v_joined)::int - 1);
    v_entitled := round(coalesce(v_policy.entitlement_days, 12) * v_months / 12.0, 2);
  else
    v_entitled := coalesce(v_policy.entitlement_days, 12);
  end if;

  insert into public.leave_balances (company_id, employee_id, leave_type_id, balance_year, entitled_days)
  values (p_company_id, p_employee_id, p_leave_type_id, p_year, v_entitled)
  on conflict (employee_id, leave_type_id, balance_year) do nothing
  returning * into v_row;

  if v_row.id is null then
    select * into v_row
    from public.leave_balances
    where employee_id = p_employee_id and leave_type_id = p_leave_type_id and balance_year = p_year;
  end if;

  return v_row;
end;
$function$;


CREATE OR REPLACE FUNCTION app.generate_invite_code()
 RETURNS text
 LANGUAGE sql
AS $function$;
  select lpad(
    (abs(('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint) % 1000000)::text,
    6, '0'
  );
$function$;


CREATE OR REPLACE FUNCTION app.guard_attendance_event()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$;
begin
  -- Penghapusan berantai terjadi hanya ketika perusahaan/ karyawan dihapus
  -- secara sengaja oleh pemilik data (pg_trigger_depth > 1). Penghapusan
  -- langsung satu event tetap ditolak.
  if tg_op = 'DELETE' and pg_trigger_depth() > 1 then
    return old;
  end if;

  raise exception 'Catatan event absensi bersifat permanen: % tidak diizinkan.', tg_op
    using errcode = '45009';
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_closed_attendance_day()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$;
begin
  if old.is_closed then
    raise exception 'Absensi tanggal % sudah ditutup dan tidak boleh diubah.', old.work_date
      using errcode = '45009';
  end if;
  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_division_decision()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  if auth.uid() is null then
    return new;
  end if;

  if old.status = 'pending' and new.status is distinct from old.status then
    -- coalesce di luar seluruh ekspresi: bila approver_id NULL, hasil
    -- gabungan bisa NULL dan blok IF akan terlewat.
    if not coalesce(
      app.sees_all_employees()
      or old.approver_id = app.current_employee_id()
      or app.can_view_employee(old.employee_id),
      false
    ) then
      raise exception 'Anda hanya boleh memutuskan pengajuan anggota divisi Anda.'
        using errcode = '42501';
    end if;
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_employee_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_privileged boolean;
  v_hr_ops     boolean;
begin
  if auth.uid() is null then
    return coalesce(new, old);
  end if;

  v_hr_ops := coalesce(current_setting('app.hr_ops', true), '') = 'on';
  if v_hr_ops then
    return new;
  end if;

  v_privileged := app.is_company_admin() or app.is_superadmin();

  if tg_op = 'INSERT' then
    if not v_privileged then
      raise exception 'Hanya admin perusahaan yang boleh menambah karyawan.'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.company_id <> old.company_id then
    raise exception 'Karyawan tidak boleh dipindahkan ke perusahaan lain.' using errcode = '42501';
  end if;

  if (to_jsonb(new) - 'updated_at') is distinct from (to_jsonb(old) - 'updated_at')
     and not v_privileged then
    raise exception 'Hanya admin perusahaan yang boleh mengubah data karyawan (nama, cabang, gaji, jadwal tetap). Hubungi admin perusahaan.'
      using errcode = '42501';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_invoice_overlap()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_number text;
  v_start  date;
  v_end    date;
begin
  if new.status = 'void' then
    return new;
  end if;

  perform pg_advisory_xact_lock(hashtext(new.company_id::text));

  select i.invoice_number, i.period_start, i.period_end into v_number, v_start, v_end
  from public.invoices i
  where i.company_id = new.company_id
    and i.id is distinct from new.id
    and i.status <> 'void'
    and daterange(i.period_start, i.period_end, '[]')
        && daterange(new.period_start, new.period_end, '[]')
  limit 1;

  if found then
    raise exception 'Periode % s.d. % tumpang tindih dengan invoice % (% s.d. %).',
      new.period_start, new.period_end, v_number, v_start, v_end using errcode = '45009';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_locked_payroll_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_status text;
begin
  select p.status into v_status
  from public.payroll_periods p
  where p.id = coalesce(new.period_id, old.period_id);

  if v_status in ('locked', 'paid') then
    raise exception 'Item gaji pada periode yang sudah dikunci tidak boleh diubah.'
      using errcode = '45009';
  end if;

  return coalesce(new, old);
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_locked_payroll_period()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$;
begin
  if tg_op = 'DELETE' then
    if old.status in ('locked', 'paid') then
      raise exception 'Periode gaji % sudah dikunci dan tidak boleh dihapus.', old.period_start
        using errcode = '45009';
    end if;
    return old;
  end if;

  -- Tanggal periode yang sudah dikunci/dibayar tidak boleh bergeser.
  if old.status in ('locked', 'paid')
     and (new.period_start <> old.period_start or new.period_end <> old.period_end) then
    raise exception 'Tanggal periode gaji % sudah dikunci.', old.period_start using errcode = '45009';
  end if;

  -- locked -> paid adalah satu-satunya perubahan status yang diizinkan.
  -- locked -> draft berarti membuka kembali slip yang sudah dibagikan.
  if old.status = 'locked' and new.status not in ('locked', 'paid') then
    raise exception 'Periode gaji % sudah dikunci dan tidak bisa dibuka kembali.', old.period_start
      using errcode = '45009';
  end if;

  if old.status = 'paid' and new.status <> 'paid' then
    raise exception 'Periode gaji % sudah dibayar dan tidak bisa diubah.', old.period_start
      using errcode = '45009';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.guard_payroll_period_overlap()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_start date;
  v_end   date;
begin
  -- Kunci per perusahaan supaya dua permintaan bersamaan tidak lolos bersama.
  perform pg_advisory_xact_lock(hashtext(new.company_id::text));

  select p.period_start, p.period_end into v_start, v_end
  from public.payroll_periods p
  where p.company_id = new.company_id
    and p.id is distinct from new.id
    and daterange(p.period_start, p.period_end, '[]')
        && daterange(new.period_start, new.period_end, '[]')
  limit 1;

  if found then
    raise exception 'Periode gaji % s.d. % tumpang tindih dengan periode % s.d. % yang sudah ada.',
      new.period_start, new.period_end, v_start, v_end using errcode = '45009';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.haversine_m(p_lat1 double precision, p_lng1 double precision, p_lat2 double precision, p_lng2 double precision)
 RETURNS double precision
 LANGUAGE sql
 IMMUTABLE
AS $function$;
  select case
    when p_lat1 is null or p_lng1 is null or p_lat2 is null or p_lng2 is null then null
    else 2 * 6371000 * asin(
      sqrt(
        power(sin(radians(p_lat2 - p_lat1) / 2), 2) +
        cos(radians(p_lat1)) * cos(radians(p_lat2)) *
        power(sin(radians(p_lng2 - p_lng1) / 2), 2)
      )
    )
  end;
$function$;


CREATE OR REPLACE FUNCTION app.hourly_wage(p_employee_id uuid, p_date date)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_wage numeric(14, 2);
begin
  select ec.monthly_wage into v_wage
  from public.employee_compensations ec
  where ec.employee_id = p_employee_id
    and ec.effective_from <= p_date
    and (ec.effective_to is null or ec.effective_to >= p_date)
  order by ec.effective_from desc
  limit 1;

  return round(coalesce(v_wage, 0) / 173.0, 2);
end;
$function$;


CREATE OR REPLACE FUNCTION app.is_company_admin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  return app.current_role() = 'supervisor';
end;
$function$;


CREATE OR REPLACE FUNCTION app.is_hr_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
  select false;
$function$;


CREATE OR REPLACE FUNCTION app.is_hr_department(p_department uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
  select exists (
    select 1
    from public.departments d
    where d.id = p_department
      and d.company_id = app.current_company_id()
      and lower(d.name || ' ' || coalesce(d.code, ''))
          ~ '(^|[^a-z])(hr|hrd|sdm)([^a-z]|$)|human[[:space:]]*resource|sumber[[:space:]]*daya'
  );
$function$;


CREATE OR REPLACE FUNCTION app.is_hr_supervisor()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
  select app.current_role() = 'supervisor'
     and app.is_hr_department(
           (select e.department_id
              from public.employees e
             where e.user_id = auth.uid()
             limit 1)
         );
$function$;


CREATE OR REPLACE FUNCTION app.is_superadmin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  return exists (
    select 1 from public.platform_admins pa
    where pa.user_id = auth.uid() and pa.is_active
  );
end;
$function$;


CREATE OR REPLACE FUNCTION app.is_working_day(p_company_id uuid, p_employee_id uuid, p_date date)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_is_off    boolean;
  v_work_days smallint[];
begin
  if exists (
    select 1 from public.holidays h
    where h.company_id = p_company_id and h.holiday_date = p_date
  ) then
    return false;
  end if;

  select sa.is_day_off
    into v_is_off
  from public.shift_assignments sa
  where sa.employee_id = p_employee_id and sa.work_date = p_date;

  if found then
    return not v_is_off;
  end if;

  select s.work_days
    into v_work_days
  from public.employees e
  join public.shifts s on s.id = e.default_shift_id
  where e.id = p_employee_id;

  if v_work_days is null then
    v_work_days := array[1, 2, 3, 4, 5]::smallint[];  -- default Senin-Jumat
  end if;

  return extract(isodow from p_date)::smallint = any (v_work_days);
end;
$function$;


CREATE OR REPLACE FUNCTION app.notify(p_company_id uuid, p_audience text, p_user_id uuid, p_type text, p_title text, p_body text, p_ref_table text DEFAULT NULL::text, p_ref_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_id uuid;
begin
  insert into public.notifications (company_id, audience, user_id, type, title, body, ref_table, ref_id, created_by)
  values (p_company_id, p_audience, p_user_id, p_type, p_title, p_body, p_ref_table, p_ref_id, auth.uid())
  returning id into v_id;
  return v_id;
end;
$function$;


CREATE OR REPLACE FUNCTION app.require_fresh_assertion()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_require boolean;
  v_ok      boolean := false;
begin
  select coalesce(ap.require_biometric, true) into v_require
  from public.attendance_days d
  left join public.attendance_policies ap on ap.id = d.policy_id
  where d.id = new.attendance_day_id;

  if not coalesce(v_require, true) then
    return new;
  end if;

  if new.webauthn_credential_id is not null then
    update public.webauthn_credentials w
       set assertion_expires_at = null
     where w.id = new.webauthn_credential_id
       and w.employee_id = new.employee_id
       and w.revoked_at is null
       and w.assertion_expires_at is not null
       and w.assertion_expires_at > now();
    v_ok := found;
    if v_ok then
      new.webauthn_verified := true;
    end if;
  end if;

  if not v_ok then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid. Daftarkan dan verifikasi perangkat ini lebih dulu.'
      using errcode = '45004';
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.seed_company_defaults(p_company_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_shift        uuid;
  v_annual       uuid;
  v_sick         uuid;
begin
  -- Fungsi ini SECURITY DEFINER, jadi WAJIB memeriksa pemanggilnya. Tanpa cek
  -- ini, pengguna login mana pun bisa menyiapkan (dan menimpa) data awal
  -- perusahaan lain hanya dengan menebak/menyebut company_id-nya.
  if auth.uid() is not null
     and not (app.is_superadmin()
              or (p_company_id = app.current_company_id() and app.is_company_admin())) then
    raise exception 'Hanya superadmin atau admin perusahaan ini yang boleh menyiapkan data awal.'
      using errcode = '42501';
  end if;

  if not exists (select 1 from public.companies where id = p_company_id) then
    raise exception 'Perusahaan tidak ditemukan.' using errcode = '45006';
  end if;

  if not exists (select 1 from public.shifts where company_id = p_company_id) then
    insert into public.shifts (
      company_id, name, code, start_time, end_time,
      break_minutes, late_tolerance_minutes, work_days, is_default
    ) values (
      p_company_id, 'Reguler', 'REG', '08:00', '17:00',
      60, 10, '{1,2,3,4,5}'::smallint[], true
    ) returning id into v_shift;
  end if;

  if not exists (select 1 from public.attendance_policies where company_id = p_company_id) then
    insert into public.attendance_policies (
      company_id, name, effective_from,
      late_grace_minutes, require_geofence, require_biometric
    ) values (
      p_company_id, 'Kebijakan Default', current_date, 10, true, true
    );
  end if;

  if not exists (select 1 from public.leave_types where company_id = p_company_id) then
    insert into public.leave_types (company_id, code, name, is_paid, deducts_balance, requires_document)
    values (p_company_id, 'annual', 'Cuti Tahunan', true, true, false)
    returning id into v_annual;

    insert into public.leave_types (company_id, code, name, is_paid, deducts_balance, requires_document)
    values (p_company_id, 'sick', 'Cuti Sakit', true, false, true)
    returning id into v_sick;

    insert into public.leave_types (company_id, code, name, is_paid, deducts_balance, requires_document)
    values (p_company_id, 'permit', 'Izin', true, false, false);

    insert into public.leave_policies (
      company_id, leave_type_id, effective_from, entitlement_days, accrual_method,
      min_service_months, max_carry_over_days, carry_over_expiry_months, legal_reference
    ) values
      (p_company_id, v_annual, current_date, 12, 'monthly_prorate', 12, 0, 3,
       'Pasal 79 UU 13/2003; Pasal 118 ayat (5) UU 27/2026'),
      (p_company_id, v_sick, current_date, 12, 'annual_grant', 0, 0, 0,
       'Kebijakan perusahaan');
  end if;

  if not exists (select 1 from public.overtime_rules where company_id = p_company_id) then
    insert into public.overtime_rules (
      company_id, work_pattern, effective_from, workday_multipliers, rest_day_multipliers
    ) values
      (p_company_id, 'five_day', current_date, '{1.5,2}',
       '{2,2,2,2,2,2,2,2,3,4,4,4}'),
      (p_company_id, 'six_day', current_date, '{1.5,2}',
       '{2,2,2,2,2,2,2,3,4,4,4}');
  end if;

  update public.employees
     set default_shift_id = (select s.id from public.shifts s
                             where s.company_id = p_company_id and s.is_default limit 1)
   where company_id = p_company_id
     and default_shift_id is null
     and schedule_type = 'regular';
end;
$function$;


CREATE OR REPLACE FUNCTION app.seed_shift_templates(p_company_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_has_default boolean;
begin
  if not exists (select 1 from public.companies where id = p_company_id) then
    raise exception 'Perusahaan tidak ditemukan.' using errcode = '45006';
  end if;

  select exists (
    select 1 from public.shifts s
    where s.company_id = p_company_id and s.is_active and s.is_default
  ) into v_has_default;

  insert into public.shifts (
    company_id, name, code, start_time, end_time,
    break_minutes, late_tolerance_minutes, work_days, is_default, is_active
  ) values (
    p_company_id, 'Reguler', 'REG', '08:00', '17:00',
    60, 10, '{1,2,3,4,5}'::smallint[], not v_has_default, true
  )
  on conflict (company_id, name) do nothing;

  insert into public.shifts (
    company_id, name, code, start_time, end_time,
    break_minutes, late_tolerance_minutes, work_days, is_default, is_active
  ) values
    (p_company_id, 'Shift Pagi',  'PAGI',  '07:00', '15:00',
     30, 10, '{1,2,3,4,5,6}'::smallint[], false, true),
    (p_company_id, 'Shift Siang', 'SIANG', '15:00', '23:00',
     30, 10, '{1,2,3,4,5,6}'::smallint[], false, true),
    (p_company_id, 'Shift Malam', 'MALAM', '23:00', '07:00',
     30, 10, '{1,2,3,4,5,6}'::smallint[], false, true)
  on conflict (company_id, name) do nothing;

  -- Kalau perusahaan sudah punya shift tetapi belum ada yang ditandai default,
  -- jadikan shift terlama sebagai default supaya karyawan baru tetap punya jam.
  if not exists (
    select 1 from public.shifts s
    where s.company_id = p_company_id and s.is_active and s.is_default
  ) then
    update public.shifts
       set is_default = true
     where id = (
       select s.id from public.shifts s
       where s.company_id = p_company_id and s.is_active
       order by s.created_at, s.name
       limit 1
     );
  end if;
end;
$function$;


CREATE OR REPLACE FUNCTION app.seed_shift_templates_on_company()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  perform app.seed_shift_templates(new.id);
  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.sees_all_employees()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  return app.is_superadmin()
            or app.is_hr_supervisor();
end;
$function$;


CREATE OR REPLACE FUNCTION app.set_employee_supervisor()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_head uuid;
begin
  if new.department_id is null then
    return new;
  end if;

  v_head := app.department_supervisor(new.company_id, new.department_id);

  if v_head is not null and v_head <> new.id then
    new.supervisor_id := v_head;
  end if;

  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$;
begin
  new.updated_at := now();
  return new;
end;
$function$;


CREATE OR REPLACE FUNCTION app.slugify(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$;
  select coalesce(
    nullif(
      trim(both '-' from regexp_replace(lower(coalesce(p_text, '')), '[^a-z0-9]+', '-', 'g')),
      ''
    ),
    'perusahaan'
  );
$function$;


CREATE OR REPLACE FUNCTION app.sync_department_supervisor(p_company uuid, p_department uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_head  uuid;
  v_upper uuid;
begin
  if p_company is null or p_department is null then
    return;
  end if;

  v_head := app.department_supervisor(p_company, p_department);
  if v_head is null then
    return;
  end if;

  -- Semua anggota divisi (kecuali supervisor itu sendiri) beratasankan dia.
  update public.employees e
     set supervisor_id = v_head
   where e.company_id = p_company
     and e.department_id = p_department
     and e.is_active
     and e.id <> v_head
     and e.supervisor_id is distinct from v_head;

  -- Supervisor tetap punya atasan sendiri supaya bisa mengajukan cuti/lembur.
  v_upper := app.department_upper(p_company, v_head);

  update public.employees e
     set supervisor_id = v_upper
   where e.id = v_head
     and e.supervisor_id is distinct from v_upper;
end;
$function$;


CREATE OR REPLACE FUNCTION app.work_date_for(p_company_id uuid, p_at timestamp with time zone, p_shift_id uuid DEFAULT NULL::uuid)
 RETURNS date
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_tz       text;
  v_local_ts timestamp;
  v_date     date;
begin
  select coalesce(c.timezone, 'Asia/Jakarta') into v_tz
  from public.companies c where c.id = p_company_id;

  v_tz := coalesce(v_tz, 'Asia/Jakarta');
  v_local_ts := (coalesce(p_at, now()) at time zone v_tz);
  v_date := v_local_ts::date;

  if p_shift_id is not null then
    declare
      v_start time;
      v_end   time;
      v_cross boolean;
    begin
      select s.start_time, s.end_time, s.crosses_midnight
        into v_start, v_end, v_cross
      from public.shifts s where s.id = p_shift_id;

      if coalesce(v_cross, false) and v_local_ts::time < v_end then
        v_date := v_date - 1;
      end if;
    end;
  end if;

  return v_date;
end;
$function$;


-- =====================================================================
-- Fungsi RPC (skema public)
-- =====================================================================

CREATE OR REPLACE FUNCTION public.rpc_activate_invite(p_code text, p_user_id uuid, p_email text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_code_hash text;
  v_inv       public.employee_invites%rowtype;
  v_emp       public.employees%rowtype;
  v_company   public.companies%rowtype;
  v_email     text := lower(btrim(coalesce(p_email, '')));
begin
  if auth.uid() is not null then
    raise exception 'Fungsi ini hanya boleh dipanggil server.' using errcode = '42501';
  end if;

  if p_user_id is null then
    raise exception 'Akun login tidak valid.' using errcode = '22023';
  end if;

  if p_code is null or p_code !~ '^[0-9]{6}$' then
    raise exception 'Kode aktivasi terdiri dari 6 angka.' using errcode = '45006';
  end if;

  v_code_hash := encode(sha256(convert_to(p_code, 'UTF8')), 'hex');

  -- Kunci baris undangan: dua permintaan bersamaan tidak bisa memakai kode
  -- yang sama dua kali.
  select * into v_inv
  from public.employee_invites i
  where i.code_hash = v_code_hash
    and i.used_at is null
    and i.revoked_at is null
  for update;

  if v_inv.id is null or v_inv.expires_at <= now() then
    raise exception 'Kode aktivasi tidak cocok, sudah kedaluwarsa, atau sudah dipakai.'
      using errcode = '45006';
  end if;

  select * into v_emp from public.employees where id = v_inv.employee_id;

  if v_emp.id is null then
    raise exception 'Data karyawan untuk kode ini tidak ditemukan.' using errcode = '45006';
  end if;

  if not v_emp.is_active or v_emp.employment_status = 'resigned' then
    raise exception 'Data karyawan ini sudah tidak aktif. Hubungi HR.' using errcode = '45009';
  end if;

  if v_emp.user_id is not null then
    raise exception 'Karyawan ini sudah punya akun. Masuk lewat halaman Masuk.' using errcode = '45009';
  end if;

  select * into v_company from public.companies where id = v_inv.company_id;
  if v_company.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
      using errcode = '45011';
  end if;

  begin
    update public.employees
       set user_id = p_user_id,
           email   = coalesce(nullif(btrim(email), ''), nullif(v_email, ''), email)
     where id = v_emp.id;
  exception
    when unique_violation then
      raise exception 'Akun ini sudah terhubung ke karyawan lain. Hubungi HR.'
        using errcode = '45009';
  end;

  update public.employee_invites
     set used_at = now(),
         claimed_user_id = p_user_id
   where id = v_inv.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    p_user_id, false, v_inv.company_id, 'employee.activate', 'employees', v_emp.id::text,
    jsonb_build_object('invite_id', v_inv.id)
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'company_id', v_inv.company_id,
    'company_name', v_company.name,
    'full_name', v_emp.full_name,
    'role', v_emp.role
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_adjust_leave_balance(p_employee_id uuid, p_leave_type_id uuid, p_year integer, p_delta_days numeric, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid;
  v_balance public.leave_balances;
begin
  select company_id into v_company from public.employees where id = p_employee_id;

  if v_company is null then
    raise exception 'Karyawan tidak ditemukan.' using errcode = '45006';
  end if;

  if not (v_company = app.current_company_id() and app.can_manage_hr()) then
    raise exception 'Hanya HR perusahaan ini yang boleh menyesuaikan saldo cuti.' using errcode = '42501';
  end if;

  perform app.ensure_leave_balance(v_company, p_employee_id, p_leave_type_id, p_year);

  select * into v_balance
  from public.leave_balances
  where employee_id = p_employee_id and leave_type_id = p_leave_type_id and balance_year = p_year
  for update;

  if v_balance.remaining_days + p_delta_days < 0 then
    raise exception 'Penyesuaian akan membuat sisa cuti negatif (sisa saat ini % hari).',
      v_balance.remaining_days using errcode = '45007';
  end if;

  update public.leave_balances
     set adjustment_days = adjustment_days + p_delta_days
   where id = v_balance.id;

  insert into public.leave_ledger (
    company_id, employee_id, leave_type_id, balance_year, entry_type, days, note, created_by
  ) values (
    v_company, p_employee_id, p_leave_type_id, p_year, 'adjustment', p_delta_days,
    coalesce(p_note, 'Penyesuaian oleh HR'), auth.uid()
  );

  insert into public.audit_log (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata)
  values (auth.uid(), app.is_superadmin(), v_company, 'leave.adjust', 'leave_balances', v_balance.id::text,
          jsonb_build_object('delta_days', p_delta_days, 'note', p_note));

  return jsonb_build_object(
    'status', 'ok',
    'leave_balance_id', v_balance.id,
    'remaining_days', (select remaining_days from public.leave_balances where id = v_balance.id)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_cancel_leave(p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_req     public.leave_requests;
  v_me      uuid := app.current_employee_id();
  v_balance public.leave_balances;
begin
  select * into v_req from public.leave_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan tidak ditemukan.' using errcode = '45006';
  end if;

  if v_req.employee_id <> v_me then
    raise exception 'Hanya pemohon yang boleh membatalkan pengajuannya.' using errcode = '42501';
  end if;

  if v_req.status <> 'pending' then
    raise exception 'Pengajuan berstatus % tidak bisa dibatalkan.', v_req.status using errcode = '45009';
  end if;

  update public.leave_requests
     set status = 'cancelled',
         decided_at = now(),
         decision_note = coalesce(decision_note, 'Dibatalkan pemohon')
   where id = p_request_id;

  select * into v_balance
  from public.leave_balances
  where employee_id = v_req.employee_id
    and leave_type_id = v_req.leave_type_id
    and balance_year = v_req.balance_year
  for update;

  if v_balance.id is not null then
    update public.leave_balances
       set pending_days = greatest(pending_days - v_req.working_days, 0)
     where id = v_balance.id;

    insert into public.leave_ledger (
      company_id, employee_id, leave_type_id, leave_request_id,
      balance_year, entry_type, days, note, created_by
    ) values (
      v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
      v_req.balance_year, 'release', v_req.working_days, 'Dibatalkan pemohon', auth.uid()
    );
  end if;

  perform app.notify(
    v_req.company_id, 'user',
    (select user_id from public.employees where id = v_req.approver_id),
    'approval', 'Pengajuan cuti dibatalkan',
    format('Pengajuan cuti %s s.d. %s dibatalkan oleh pemohon.', v_req.start_date, v_req.end_date),
    'leave_requests', v_req.id
  );

  return jsonb_build_object(
    'status', 'ok',
    'leave_request_id', p_request_id,
    'state', 'cancelled',
    'remaining_days', (select remaining_days from public.leave_balances where id = v_balance.id)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_clear_shift_assignment(p_employee_id uuid, p_work_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company  uuid := app.current_company_id();
  v_role     app.member_role := app.current_role();
  v_emp      public.employees%rowtype;
  v_deleted  integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or v_role not in ('supervisor') then
    raise exception 'Hanya atasan, HR, atau admin yang boleh mengatur jadwal shift.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company and e.is_active;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  delete from public.shift_assignments sa
   where sa.employee_id = v_emp.id
     and sa.work_date = p_work_date;
  get diagnostics v_deleted = row_count;

  if v_deleted > 0 then
    insert into public.audit_log (
      actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
    ) values (
      auth.uid(), false, v_company, 'shift_assignment.clear', 'shift_assignments',
      v_emp.id::text,
      jsonb_build_object('employee_id', v_emp.id, 'work_date', p_work_date)
    );
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'reset', true,
    'employee_id', v_emp.id,
    'employee_name', v_emp.full_name,
    'work_date', p_work_date,
    'deleted', v_deleted
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_complete_overtime(p_request_id uuid, p_actual_minutes integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_req      public.overtime_requests;
  v_emp      public.employees;
  v_day      public.attendance_days;
  v_me       uuid := app.current_employee_id();
  v_shift_id uuid;
  v_calc     jsonb;
begin
  if p_actual_minutes is null or p_actual_minutes < 1 or p_actual_minutes > 1440 then
    raise exception 'Menit lembur tidak wajar.' using errcode = '22023';
  end if;

  select * into v_req from public.overtime_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan lembur tidak ditemukan.' using errcode = '45006';
  end if;

  if v_req.status <> 'approved' then
    raise exception 'Hanya pengajuan lembur yang sudah disetujui yang bisa diselesaikan.' using errcode = '45009';
  end if;

  if not (v_req.approver_id = v_me
          or (v_req.company_id = app.current_company_id() and app.can_manage_hr())) then
    raise exception 'Hanya atasan terkait atau HR yang boleh menyelesaikan lembur.' using errcode = '42501';
  end if;

  if v_req.work_date > current_date then
    raise exception 'Lembur tanggal % belum terjadi.', v_req.work_date using errcode = '22023';
  end if;

  select * into v_emp from public.employees where id = v_req.employee_id;

  select * into v_day
  from public.attendance_days
  where employee_id = v_req.employee_id and work_date = v_req.work_date;

  if v_day.id is not null and v_day.is_closed then
    raise exception 'Absensi tanggal % sudah ditutup dan tidak boleh diubah.', v_req.work_date
      using errcode = '45009';
  end if;

  if v_day.id is null then
    -- Karyawan belum punya catatan hari itu (misalnya lupa absen pulang).
    select s.id into v_shift_id
    from public.shifts s
    where s.company_id = v_emp.company_id
      and s.id = v_emp.default_shift_id
      and s.is_active;

    insert into public.attendance_days
      (company_id, employee_id, branch_id, work_date, shift_id, day_status, overtime_minutes)
    values
      (v_emp.company_id, v_emp.id, v_emp.branch_id, v_req.work_date, v_shift_id, 'present', p_actual_minutes)
    returning * into v_day;
  else
    -- Menit dari punch pulang tidak dikurangi; yang lebih besar yang dipakai.
    update public.attendance_days
       set overtime_minutes = greatest(coalesce(overtime_minutes, 0), p_actual_minutes)
     where id = v_day.id
    returning * into v_day;
  end if;

  update public.overtime_requests
     set status = 'completed',
         actual_minutes = p_actual_minutes
   where id = p_request_id;

  v_calc := public.rpc_compute_overtime(v_day.id);

  -- rpc_compute_overtime menyimpan hasil tanpa tautan pengajuan; tautkan
  -- supaya slip dan laporan bisa menunjukkan pengajuan mana yang dibayar.
  update public.overtime_calculations
     set overtime_request_id = p_request_id
   where attendance_day_id = v_day.id and overtime_request_id is null;

  insert into public.audit_log
    (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata)
  values
    (auth.uid(), app.is_superadmin(), v_req.company_id, 'overtime.complete',
     'overtime_requests', p_request_id::text,
     jsonb_build_object(
       'work_date', v_req.work_date,
       'employee_id', v_req.employee_id,
       'planned_minutes', v_req.planned_minutes,
       'actual_minutes', p_actual_minutes,
       'attendance_day_id', v_day.id,
       'amount', v_calc -> 'amount'));

  return jsonb_build_object(
    'status', 'ok',
    'overtime_request_id', p_request_id,
    'attendance_day_id', v_day.id,
    'minutes', v_day.overtime_minutes,
    'calculation', v_calc
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_compute_overtime(p_attendance_day_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_day        public.attendance_days;
  v_rule       public.overtime_rules;
  v_pattern    text;
  v_day_type   app.day_type;
  v_minutes    integer;
  v_cap        integer;
  v_weekly     integer;
  v_hourly     numeric;
  v_multipliers numeric[];
  v_left       integer;
  v_hour_min   integer;
  v_mult       numeric;
  v_i          integer := 1;
  v_total_mult numeric := 0;
  v_amount     numeric := 0;
  v_detail     jsonb := '[]'::jsonb;
  v_calc_id    uuid;
  v_exceeds_weekly boolean := false;
begin
  select * into v_day from public.attendance_days where id = p_attendance_day_id;

  if v_day.id is null then
    raise exception 'Data absensi tidak ditemukan.' using errcode = '45006';
  end if;

  if not (app.can_view_employee(v_day.employee_id)) then
    raise exception 'Tidak berhak menghitung lembur karyawan ini.' using errcode = '42501';
  end if;

  v_minutes := greatest(coalesce(v_day.overtime_minutes, 0), 0);
  if v_minutes = 0 then
    return jsonb_build_object('status', 'ok', 'minutes', 0, 'amount', 0);
  end if;

  -- jenis hari
  if exists (select 1 from public.holidays h
             where h.company_id = v_day.company_id and h.holiday_date = v_day.work_date) then
    v_day_type := 'holiday';
  elsif not app.is_working_day(v_day.company_id, v_day.employee_id, v_day.work_date) then
    v_day_type := 'rest_day';
  else
    v_day_type := 'workday';
  end if;

  -- pola kerja 5 atau 6 hari
  select case when coalesce(array_length(s.work_days, 1), 5) >= 6 then 'six_day' else 'five_day' end
    into v_pattern
  from public.employees e
  left join public.shifts s on s.id = coalesce(v_day.shift_id, e.default_shift_id)
  where e.id = v_day.employee_id;
  v_pattern := coalesce(v_pattern, 'five_day');

  select * into v_rule
  from public.overtime_rules r
  where r.company_id = v_day.company_id
    and r.work_pattern = v_pattern
    and r.effective_from <= v_day.work_date
    and (r.effective_to is null or r.effective_to >= v_day.work_date)
  order by r.effective_from desc
  limit 1;

  if v_rule.id is null then
    raise exception 'Aturan lembur untuk perusahaan ini belum diatur.' using errcode = '45010';
  end if;

  v_hourly := app.hourly_wage(v_day.employee_id, v_day.work_date);

  v_cap := v_minutes;

  if v_day_type = 'workday' then
    -- batas 4 jam sehari
    v_cap := least(v_cap, v_rule.max_hours_per_day * 60);

    -- batas 18 jam seminggu (tidak termasuk lembur hari libur)
    select coalesce(sum(oc.minutes), 0) into v_weekly
    from public.overtime_calculations oc
    where oc.employee_id = v_day.employee_id
      and oc.day_type = 'workday'
      and oc.attendance_day_id is distinct from v_day.id
      and date_trunc('week', oc.work_date)::date = date_trunc('week', v_day.work_date)::date;

    v_cap := least(v_cap, greatest(v_rule.max_hours_per_week * 60 - v_weekly, 0));

    -- Batas 18 jam seminggu (Pasal 26 PP 35/2021) dihitung sungguhan, bukan
    -- ditulis false: kalau total lembur pekan ini melewati batas, ini yang
    -- dipakai HR untuk menegur atau menggeser jadwal.
    v_exceeds_weekly := v_minutes + v_weekly > v_rule.max_hours_per_week * 60;
  end if;

  v_multipliers := case when v_day_type = 'workday'
                        then v_rule.workday_multipliers
                        else v_rule.rest_day_multipliers end;

  if v_multipliers is null or array_length(v_multipliers, 1) is null then
    v_multipliers := array[1.5, 2]::numeric[];
  end if;

  v_left := v_cap;

  while v_left > 0 and v_i <= 24 loop
    v_hour_min := least(60, v_left);
    v_mult := coalesce(
      v_multipliers[least(v_i, array_length(v_multipliers, 1))],
      v_multipliers[array_length(v_multipliers, 1)]
    );

    v_total_mult := v_total_mult + (v_hour_min / 60.0) * v_mult;
    v_detail := v_detail || jsonb_build_object(
      'hour', v_i,
      'minutes', v_hour_min,
      'multiplier', v_mult
    );

    v_left := v_left - v_hour_min;
    v_i := v_i + 1;
  end loop;

  v_amount := round(v_total_mult * v_hourly, 2);

  delete from public.overtime_calculations
  where attendance_day_id = v_day.id and overtime_request_id is null;

  insert into public.overtime_calculations (
    company_id, employee_id, attendance_day_id, rule_id, work_date,
    day_type, minutes, hourly_rate, total_multiplier, amount, hours_detail,
    exceeds_daily_limit, exceeds_weekly_limit
  ) values (
    v_day.company_id, v_day.employee_id, v_day.id, v_rule.id, v_day.work_date,
    v_day_type, v_cap, v_hourly, round(v_total_mult, 2), v_amount, v_detail,
    (v_minutes > v_rule.max_hours_per_day * 60 and v_day_type = 'workday'),
    v_exceeds_weekly
  ) returning id into v_calc_id;

  -- Sengaja TIDAK menimpa attendance_days.overtime_minutes dengan v_cap.
  -- Kolom itu menyimpan menit lembur AKTUAL (dasar perhitungan); v_cap hanya
  -- hasil pemotongan batas 4 jam/hari dan 18 jam/pekan untuk perhitungan
  -- rupiah. Kalau ditimpa, pemanggilan ulang membaca angka yang sudah terpotong
  -- sebagai angka mentah lalu memotongnya lagi bertingkat.

  return jsonb_build_object(
    'status', 'ok',
    'calculation_id', v_calc_id,
    'day_type', v_day_type,
    'minutes', v_cap,
    'hourly_rate', v_hourly,
    'total_multiplier', round(v_total_mult, 2),
    'amount', v_amount,
    'hours_detail', v_detail,
    'capped_from_minutes', v_minutes,
    'exceeds_daily_limit', v_minutes > v_rule.max_hours_per_day * 60 and v_day_type = 'workday',
    'exceeds_weekly_limit', v_exceeds_weekly
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_correct_attendance_day(p_attendance_day_id uuid, p_day_status app.day_status DEFAULT NULL::app.day_status, p_late_minutes integer DEFAULT NULL::integer, p_early_leave_minutes integer DEFAULT NULL::integer, p_overtime_minutes integer DEFAULT NULL::integer, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_day public.attendance_days;
begin
  select * into v_day from public.attendance_days where id = p_attendance_day_id;

  if v_day.id is null then
    raise exception 'Data absensi tidak ditemukan.' using errcode = '45006';
  end if;

  if not (v_day.company_id = app.current_company_id() and app.can_manage_hr()) then
    raise exception 'Hanya HR perusahaan ini yang boleh mengoreksi absensi.' using errcode = '42501';
  end if;

  if v_day.is_closed then
    raise exception 'Absensi tanggal % sudah ditutup dan tidak boleh dikoreksi.', v_day.work_date
      using errcode = '45009';
  end if;

  update public.attendance_days
     set day_status = coalesce(p_day_status, day_status),
         late_minutes = coalesce(p_late_minutes, late_minutes),
         early_leave_minutes = coalesce(p_early_leave_minutes, early_leave_minutes),
         overtime_minutes = coalesce(p_overtime_minutes, overtime_minutes)
   where id = p_attendance_day_id;

  insert into public.audit_log (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata)
  values (auth.uid(), app.is_superadmin(), v_day.company_id, 'attendance.correct', 'attendance_days',
          p_attendance_day_id::text,
          jsonb_build_object(
            'note', p_note,
            'before', jsonb_build_object(
              'day_status', v_day.day_status,
              'late_minutes', v_day.late_minutes,
              'early_leave_minutes', v_day.early_leave_minutes,
              'overtime_minutes', v_day.overtime_minutes),
            'after', jsonb_build_object(
              'day_status', p_day_status,
              'late_minutes', p_late_minutes,
              'early_leave_minutes', p_early_leave_minutes,
              'overtime_minutes', p_overtime_minutes)));

  return jsonb_build_object('status', 'ok', 'attendance_day_id', p_attendance_day_id);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_create_employee(p_employee jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company     uuid := app.current_company_id();
  v_name        text := btrim(coalesce(p_employee ->> 'full_name', ''));
  v_email       text := lower(btrim(coalesce(p_employee ->> 'email', '')));
  v_phone       text := btrim(coalesce(p_employee ->> 'phone', ''));
  v_position    text := btrim(coalesce(p_employee ->> 'position', ''));
  v_role        app.member_role := coalesce(nullif(p_employee ->> 'role', ''), 'employee')::app.member_role;
  v_branch_text text := btrim(coalesce(p_employee ->> 'branch_id', ''));
  v_branch_id   uuid;
  v_branch_name text;
  v_shift_text  text := btrim(coalesce(p_employee ->> 'shift_id', ''));
  v_shift_id    uuid;
  v_shift_name  text;
  v_shift_default boolean := false;
  v_dept_text   text := btrim(regexp_replace(
                     coalesce(p_employee ->> 'department_name', p_employee ->> 'department', ''),
                     '\s+', ' ', 'g'));
  v_dept_id     uuid;
  v_dept_name   text;
  v_company_row public.companies%rowtype;
  v_employee_id uuid;
  v_no          text;
  v_try         integer;
  v_supervisor  text;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh menambah karyawan.'
      using errcode = '42501';
  end if;

  select * into v_company_row from public.companies where id = v_company;
  if v_company_row.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
      using errcode = '45011';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama karyawan belum diisi.' using errcode = '22023';
  end if;

  if v_email <> '' and v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'Email karyawan belum benar.' using errcode = '22023';
  end if;

  if v_phone <> '' and v_phone !~ '^(\+?62|0)8[0-9]{7,13}$' then
    raise exception 'Nomor WhatsApp belum benar. Contoh: 081234567890.' using errcode = '22023';
  end if;

  if v_role not in ('employee', 'supervisor') then
    raise exception 'Peran karyawan tidak dikenal.' using errcode = '22023';
  end if;

  if v_email <> '' and exists (
    select 1 from public.employees e where e.company_id = v_company and lower(e.email) = v_email
  ) then
    raise exception 'Email ini sudah dipakai karyawan lain.' using errcode = '45009';
  end if;

  -- Divisi: pakai yang sudah ada (tanpa beda huruf besar/kecil), atau buat baru.
  if v_dept_text <> '' then
    if char_length(v_dept_text) < 2 then
      raise exception 'Nama divisi terlalu pendek.' using errcode = '22023';
    end if;

    if char_length(v_dept_text) > 60 then
      raise exception 'Nama divisi terlalu panjang, maksimal 60 huruf.' using errcode = '22023';
    end if;

    select d.id, d.name into v_dept_id, v_dept_name
    from public.departments d
    where d.company_id = v_company
      and d.is_active
      and lower(d.name) = lower(v_dept_text)
    limit 1;

    if v_dept_id is null then
      begin
        insert into public.departments (company_id, name)
        values (v_company, v_dept_text)
        returning id, name into v_dept_id, v_dept_name;
      exception
        when unique_violation then
          select d.id, d.name into v_dept_id, v_dept_name
          from public.departments d
          where d.company_id = v_company and d.name = v_dept_text
          limit 1;
      end;
    end if;
  end if;

  -- Cabang: yang dipilih harus cabang aktif milik perusahaan sendiri.
  if v_branch_text <> '' then
    if v_branch_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    select b.id, b.name into v_branch_id, v_branch_name
    from public.branches b
    where b.id = v_branch_text::uuid
      and b.company_id = v_company
      and b.is_active;

    if v_branch_id is null then
      raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
    end if;
  else
    -- Tanpa pilihan: kantor pusat lebih dulu, lalu cabang aktif terlama.
    select b.id, b.name into v_branch_id, v_branch_name
    from public.branches b
    where b.company_id = v_company and b.is_active
    order by b.is_head_office desc, b.created_at asc
    limit 1;
  end if;

  -- Jam kerja: yang dipilih harus jam aktif milik perusahaan sendiri.
  if v_shift_text <> '' then
    if v_shift_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    select s.id, s.name, s.is_default into v_shift_id, v_shift_name, v_shift_default
    from public.shifts s
    where s.id = v_shift_text::uuid
      and s.company_id = v_company
      and s.is_active;

    if v_shift_id is null then
      raise exception 'Jam kerja tidak ditemukan atau sudah nonaktif.' using errcode = '45006';
    end if;
  else
    select s.id, s.name, s.is_default into v_shift_id, v_shift_name, v_shift_default
    from public.shifts s
    where s.company_id = v_company and s.is_active
    order by s.is_default desc, s.created_at asc
    limit 1;
  end if;

  for v_try in 1..20 loop
    v_no := 'KAR-' || lpad(
      ((select count(*) from public.employees e where e.company_id = v_company) + v_try)::text, 4, '0'
    );

    begin
      insert into public.employees (
        company_id, branch_id, department_id, employee_no, full_name, email, phone, position, role,
        employment_status, schedule_type, default_shift_id, joined_at, is_active
      ) values (
        v_company, v_branch_id, v_dept_id, v_no, v_name, nullif(v_email, ''), nullif(v_phone, ''),
        nullif(v_position, ''), v_role, 'permanent',
        case when coalesce(v_shift_default, false) then 'regular' else 'shift' end,
        v_shift_id, current_date, true
      ) returning id into v_employee_id;
      exit;
    exception
      when unique_violation then
        v_employee_id := null;
    end;
  end loop;

  if v_employee_id is null then
    raise exception 'Gagal menyimpan karyawan. Coba lagi.' using errcode = '45009';
  end if;

  select s.full_name into v_supervisor
  from public.employees e
  left join public.employees s on s.id = e.supervisor_id
  where e.id = v_employee_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'employee.create', 'employees', v_employee_id::text,
    jsonb_build_object(
      'role', v_role, 'employee_no', v_no,
      'branch_id', v_branch_id, 'shift_id', v_shift_id,
      'department_id', v_dept_id
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_employee_id,
    'employee_no', v_no,
    'full_name', v_name,
    'role', v_role,
    'branch_id', v_branch_id,
    'branch_name', v_branch_name,
    'shift_id', v_shift_id,
    'shift_name', v_shift_name,
    'department_id', v_dept_id,
    'department_name', v_dept_name,
    'supervisor_name', v_supervisor
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_create_invite(p_employee_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp        public.employees%rowtype;
  v_company    public.companies%rowtype;
  v_code       text;
  v_invite_id  uuid;
  v_expires    timestamptz := now() + interval '7 days';
  v_try        integer;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh membuat kode aktivasi.'
      using errcode = '42501';
  end if;

  select * into v_emp from public.employees where id = p_employee_id;

  if v_emp.id is null or v_emp.company_id <> app.current_company_id() then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  if not v_emp.is_active or v_emp.employment_status = 'resigned' then
    raise exception 'Karyawan ini sudah tidak aktif. Aktifkan dulu datanya.' using errcode = '45009';
  end if;

  if v_emp.user_id is not null then
    raise exception 'Karyawan ini sudah punya akun. Tidak perlu kode aktivasi.' using errcode = '45009';
  end if;

  select * into v_company from public.companies where id = v_emp.company_id;
  if v_company.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.' using errcode = '45011';
  end if;

  -- Kode lama otomatis dibatalkan: satu karyawan hanya boleh punya satu kode aktif.
  update public.employee_invites
     set revoked_at = now()
   where employee_id = p_employee_id
     and used_at is null
     and revoked_at is null;

  -- Peluang tabrakan kode sangat kecil, tetapi tetap dicoba beberapa kali
  -- karena ada indeks unik untuk kode yang masih aktif.
  for v_try in 1..5 loop
    v_code := app.generate_invite_code();

    begin
      insert into public.employee_invites (company_id, employee_id, code_hash, expires_at, created_by)
      values (
        v_emp.company_id,
        p_employee_id,
        encode(sha256(convert_to(v_code, 'UTF8')), 'hex'),
        v_expires,
        auth.uid()
      )
      returning id into v_invite_id;
      exit;
    exception
      when unique_violation then
        v_invite_id := null;
    end;
  end loop;

  if v_invite_id is null then
    raise exception 'Gagal membuat kode unik. Coba lagi.' using errcode = '45009';
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_emp.company_id, 'invite.create',
    'employee_invites', v_invite_id::text,
    jsonb_build_object('employee_id', p_employee_id, 'expires_at', v_expires)
  );

  return jsonb_build_object(
    'status', 'ok',
    'invite_id', v_invite_id,
    'code', v_code,
    'expires_at', v_expires,
    'employee_id', v_emp.id,
    'full_name', v_emp.full_name,
    'phone', v_emp.phone,
    'email', v_emp.email,
    'company_name', v_company.name
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_day_timeline(p_employee_id uuid, p_work_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_day jsonb;
  v_events jsonb;
  v_visits jsonb;
begin
  if not app.can_view_employee(p_employee_id) then
    raise exception 'Tidak berhak melihat data karyawan ini.' using errcode = '42501';
  end if;

  select to_jsonb(d) into v_day
  from public.attendance_days d
  where d.employee_id = p_employee_id and d.work_date = p_work_date;

  select coalesce(jsonb_agg(to_jsonb(e) order by e.occurred_at), '[]'::jsonb) into v_events
  from public.attendance_events e
  join public.attendance_days d on d.id = e.attendance_day_id
  where d.employee_id = p_employee_id and d.work_date = p_work_date;

  select coalesce(jsonb_agg(to_jsonb(v) order by v.seq), '[]'::jsonb) into v_visits
  from public.visits v
  join public.attendance_days d on d.id = v.attendance_day_id
  where d.employee_id = p_employee_id and d.work_date = p_work_date;

  return jsonb_build_object('day', v_day, 'events', v_events, 'visits', v_visits);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_decide_leave(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_req              public.leave_requests;
  v_me               uuid := app.current_employee_id();
  v_balance          public.leave_balances;
  v_direct_supervisor uuid;
  v_dept_head        uuid;
  v_hr               record;
  v_decision_text    text := case when p_approve then 'disetujui' else 'ditolak' end;
begin
  select * into v_req from public.leave_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan tidak ditemukan.' using errcode = '45006';
  end if;

  if v_req.status <> 'pending' then
    raise exception 'Pengajuan ini sudah diputuskan (status: %).', v_req.status using errcode = '45009';
  end if;

  if not (v_req.approver_id = v_me or app.can_manage_hr()) then
    raise exception 'Hanya atasan terkait atau HR yang boleh memutuskan pengajuan ini.'
      using errcode = '42501';
  end if;

  update public.leave_requests
     set status = case when p_approve then 'approved'::app.leave_status
                       else 'rejected'::app.leave_status end,
         decided_at = now(),
         decision_note = p_note
   where id = p_request_id;

  select * into v_balance
  from public.leave_balances
  where employee_id = v_req.employee_id
    and leave_type_id = v_req.leave_type_id
    and balance_year = v_req.balance_year
  for update;

  if p_approve then
    update public.leave_balances
       set pending_days = greatest(pending_days - v_req.working_days, 0),
           used_days = used_days + v_req.working_days
     where id = v_balance.id;

    insert into public.leave_ledger (
      company_id, employee_id, leave_type_id, leave_request_id,
      balance_year, entry_type, days, note, created_by
    ) values
      (v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
       v_req.balance_year, 'consume', -v_req.working_days, 'Cuti terpakai', auth.uid()),
      (v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
       v_req.balance_year, 'release', v_req.working_days, 'Saldo tertahan dibebaskan', auth.uid());

    update public.attendance_days d
       set day_status = 'on_leave',
           leave_request_id = v_req.id
     where d.employee_id = v_req.employee_id
       and d.work_date between v_req.start_date and v_req.end_date
       and d.day_status not in ('present', 'late');

    perform app.notify(
      v_req.company_id, 'user',
      (select user_id from public.employees where id = v_req.employee_id),
      'approval', 'Pengajuan cuti disetujui',
      format('Cuti %s s.d. %s disetujui.%s', v_req.start_date, v_req.end_date,
             coalesce(' Catatan: ' || p_note, '')),
      'leave_requests', v_req.id
    );
  else
    update public.leave_balances
       set pending_days = greatest(pending_days - v_req.working_days, 0)
     where id = v_balance.id;

    insert into public.leave_ledger (
      company_id, employee_id, leave_type_id, leave_request_id,
      balance_year, entry_type, days, note, created_by
    ) values (
      v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
      v_req.balance_year, 'release', v_req.working_days, 'Pengajuan ditolak', auth.uid()
    );

    perform app.notify(
      v_req.company_id, 'user',
      (select user_id from public.employees where id = v_req.employee_id),
      'approval', 'Pengajuan cuti ditolak',
      format('Cuti %s s.d. %s ditolak.%s', v_req.start_date, v_req.end_date,
             coalesce(' Catatan: ' || p_note, '')),
      'leave_requests', v_req.id
    );
  end if;

  -- ambil atasan langsung dan kepala divisi pemohon
  select e.supervisor_id, d.head_employee_id
    into v_direct_supervisor, v_dept_head
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_req.employee_id;

  -- notifikasi silang
  if app.can_manage_hr() then
    -- HR memutuskan: beri tahu atasan langsung dan kepala divisi (jika ada)
    if v_direct_supervisor is not null and v_direct_supervisor <> v_me then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_direct_supervisor and is_active),
        'approval', 'Pengajuan cuti diputuskan HR',
        format('Cuti %s (%s s.d. %s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end if;
    if v_dept_head is not null and v_dept_head <> v_me and v_dept_head <> v_direct_supervisor then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_dept_head and is_active),
        'approval', 'Pengajuan cuti diputuskan HR',
        format('Cuti %s (%s s.d. %s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end if;
  else
    -- non-HR memutuskan: beri tahu semua HR aktif
    for v_hr in
      select e.user_id
      from public.employees e
      where e.company_id = v_req.company_id
        and e.is_active
        and e.role in ('supervisor')
        and e.id <> v_me
    loop
      perform app.notify(
        v_req.company_id, 'user', v_hr.user_id,
        'approval', 'Pengajuan cuti diputuskan',
        format('Cuti %s (%s s.d. %s) %s oleh atasan.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end loop;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'leave_request_id', p_request_id,
    'approved', p_approve,
    'remaining_days', (select remaining_days from public.leave_balances where id = v_balance.id)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_decide_overtime(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_req              public.overtime_requests;
  v_me               uuid := app.current_employee_id();
  v_direct_supervisor uuid;
  v_dept_head        uuid;
  v_hr               record;
  v_decision_text    text := case when p_approve then 'disetujui' else 'ditolak' end;
begin
  select * into v_req from public.overtime_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan lembur tidak ditemukan.' using errcode = '45006';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'Pengajuan lembur ini sudah diputuskan.' using errcode = '45009';
  end if;
  if not (v_req.approver_id = v_me or app.can_manage_hr()) then
    raise exception 'Hanya atasan terkait atau HR yang boleh memutuskan.' using errcode = '42501';
  end if;

  update public.overtime_requests
     set status = case when p_approve then 'approved'::app.overtime_status
                       else 'rejected'::app.overtime_status end,
         decided_at = now(),
         decision_note = p_note
   where id = p_request_id;

  select e.supervisor_id, d.head_employee_id
    into v_direct_supervisor, v_dept_head
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_req.employee_id;

  if app.can_manage_hr() then
    if v_direct_supervisor is not null and v_direct_supervisor <> v_me then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_direct_supervisor and is_active),
        'approval', 'Pengajuan lembur diputuskan HR',
        format('Lembur %s (%s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end if;
    if v_dept_head is not null and v_dept_head <> v_me and v_dept_head <> v_direct_supervisor then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_dept_head and is_active),
        'approval', 'Pengajuan lembur diputuskan HR',
        format('Lembur %s (%s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end if;
  else
    for v_hr in
      select e.user_id
      from public.employees e
      where e.company_id = v_req.company_id
        and e.is_active
        and e.role in ('supervisor')
        and e.id <> v_me
    loop
      perform app.notify(
        v_req.company_id, 'user', v_hr.user_id,
        'approval', 'Pengajuan lembur diputuskan',
        format('Lembur %s (%s) %s oleh atasan.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end loop;
  end if;

  return jsonb_build_object('status', 'ok', 'overtime_request_id', p_request_id, 'approved', p_approve);
end;

$function$;


CREATE OR REPLACE FUNCTION public.rpc_delete_payroll_period(p_period_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_period public.payroll_periods%rowtype;
begin
  select * into v_period
  from public.payroll_periods p
  where p.id = p_period_id
  for update;

  if not found then
    raise exception 'Periode gaji tidak ditemukan.' using errcode = '45006';
  end if;

  if not (v_period.company_id = app.current_company_id() and app.can_manage_hr()) then
    raise exception 'Hanya HR perusahaan ini yang boleh menghapus draf periode gaji.'
      using errcode = '42501';
  end if;

  if v_period.status <> 'draft' then
    raise exception 'Periode % s.d. % sudah %; hanya draf yang boleh dihapus.',
      v_period.period_start, v_period.period_end, v_period.status using errcode = '45009';
  end if;

  delete from public.payroll_items where period_id = p_period_id;
  delete from public.payroll_periods where id = p_period_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_period.company_id, 'payroll.delete', 'payroll_periods',
    p_period_id::text,
    jsonb_build_object('period_start', v_period.period_start, 'period_end', v_period.period_end)
  );

  return jsonb_build_object('status', 'ok', 'deleted_period_id', p_period_id);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_end_visit(p_client_event_id uuid, p_visit_id uuid, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_notes text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id   uuid;
  v_visit    public.visits;
  v_event_id uuid;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select * into v_visit from public.visits where id = p_visit_id for update;

  if v_visit.id is null or v_visit.employee_id <> v_emp_id then
    raise exception 'Kunjungan tidak ditemukan.' using errcode = '45006';
  end if;
  if v_visit.status <> 'ongoing' then
    raise exception 'Kunjungan ini sudah selesai.' using errcode = '45006';
  end if;

  update public.visits
     set ended_at = now(),
         duration_minutes = ceil(extract(epoch from (now() - started_at)) / 60)::int,
         status = 'completed',
         notes = coalesce(p_notes, notes),
         check_out_photo_path = p_photo_path,
         latitude = coalesce(latitude, p_latitude),
         longitude = coalesce(longitude, p_longitude)
   where id = p_visit_id;

  insert into public.attendance_events (
    client_event_id, company_id, employee_id, attendance_day_id, branch_id,
    event_type, source, latitude, longitude, accuracy_m, photo_path, created_by
  ) values (
    p_client_event_id, v_visit.company_id, v_emp_id, v_visit.attendance_day_id, null,
    'visit_out', 'mobile', p_latitude, p_longitude, p_accuracy_m, p_photo_path, auth.uid()
  )
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;

  return jsonb_build_object(
    'status', 'ok',
    'visit_id', p_visit_id,
    'duration_minutes', (select duration_minutes from public.visits where id = p_visit_id),
    'event_id', v_event_id
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_generate_invoice(p_company_id uuid, p_period_start date, p_period_end date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_sub        public.subscriptions;
  v_plan       public.plans;
  v_settings   public.platform_settings;
  v_seats      integer;
  v_billable   integer;
  v_discount   numeric(5, 2);
  v_subtotal   numeric(14, 2);
  v_disc_amt   numeric(14, 2);
  v_tax_amt    numeric(14, 2);
  v_total      numeric(14, 2);
  v_number     text;
  v_id         uuid;
begin
  if not app.is_superadmin() then
    raise exception 'Hanya superadmin platform yang boleh menerbitkan invoice.' using errcode = '42501';
  end if;

  if p_period_end < p_period_start then
    raise exception 'Periode invoice tidak valid.' using errcode = '22023';
  end if;

  select * into v_sub
  from public.subscriptions s
  where s.company_id = p_company_id and s.status in ('trial', 'active', 'past_due')
  order by s.created_at desc
  limit 1;

  if v_sub.id is null then
    raise exception 'Langganan aktif untuk perusahaan ini tidak ditemukan.' using errcode = '45011';
  end if;

  select * into v_plan from public.plans where id = v_sub.plan_id;
  select * into v_settings from public.platform_settings limit 1;

  -- snapshot jumlah karyawan yang ikut absen (admin perusahaan tidak dihitung)
  select count(*) into v_seats
  from public.employees e
  where e.company_id = p_company_id
    and e.is_active
    and e.is_attendee
    and e.employment_status <> 'resigned';

  -- minimum seat dan seat gratis
  v_billable := greatest(greatest(v_seats, coalesce(v_plan.min_seats, 0)) - coalesce(v_plan.free_seats, 0), 0);

  -- Diskon TIDAK ditumpuk: yang dipakai adalah yang terbesar antara diskon
  -- hasil negosiasi dan diskon komitmen periode. Jadi tenant dengan
  -- negosiasi 10% + tahunan 5% tetap mendapat 10%, bukan 15%.
  v_discount := greatest(
    coalesce(v_sub.discount_percent, 0),
    case v_sub.billing_cycle
      when 'annual' then 5
      when 'semiannual' then 3
      else 0
    end
  );

  v_subtotal := round(v_billable * v_sub.price_per_employee, 2);
  v_disc_amt := round(v_subtotal * v_discount / 100.0, 2);
  v_tax_amt  := round((v_subtotal - v_disc_amt) * coalesce(v_settings.tax_percent, 11) / 100.0, 2);
  v_total    := v_subtotal - v_disc_amt + v_tax_amt;

  v_number := coalesce(v_settings.invoice_prefix, 'INV')
              || '/' || to_char(p_period_end, 'YYYY')
              || '/' || lpad(nextval('public.invoice_number_seq')::text, 4, '0');

  insert into public.invoices (
    invoice_number, company_id, subscription_id,
    period_start, period_end, seats, billable_seats,
    unit_price, subtotal, discount_percent, discount_amount,
    tax_percent, tax_amount, total, currency, status, due_at, created_by
  ) values (
    v_number, p_company_id, v_sub.id,
    p_period_start, p_period_end, v_seats, v_billable,
    v_sub.price_per_employee, v_subtotal, v_discount, v_disc_amt,
    coalesce(v_settings.tax_percent, 11), v_tax_amt, v_total,
    coalesce(v_settings.default_currency, 'IDR'), 'draft',
    (current_date + coalesce(v_settings.invoice_due_days, 14)), auth.uid()
  ) returning id into v_id;

  insert into public.invoice_items (invoice_id, description, quantity, unit_price, amount, sort_order)
  values (v_id,
          format('Langganan %s - %s karyawan x %s', coalesce(v_plan.name, 'Paket'), v_billable,
                 to_char(v_sub.price_per_employee, 'FM999,999,999')),
          v_billable, v_sub.price_per_employee, v_subtotal, 1);

  if v_disc_amt > 0 then
    insert into public.invoice_items (invoice_id, description, quantity, unit_price, amount, sort_order)
    values (v_id, format('Diskon periode %s%%', v_discount), 1, -v_disc_amt, -v_disc_amt, 2);
  end if;

  update public.subscriptions
     set seats = v_seats,
         current_period_start = p_period_start,
         current_period_end = p_period_end
   where id = v_sub.id;

  return jsonb_build_object(
    'status', 'ok',
    'invoice_id', v_id,
    'invoice_number', v_number,
    'seats', v_seats,
    'billable_seats', v_billable,
    'subtotal', v_subtotal,
    'discount_amount', v_disc_amt,
    'tax_amount', v_tax_amt,
    'total', v_total
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_generate_payroll(p_period_start date, p_period_end date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company     uuid := app.current_company_id();
  v_period      public.payroll_periods%rowtype;
  v_emp         record;
  v_currency    text;
  v_base        numeric(14, 2);
  v_allowance   numeric(14, 2);
  v_monthly     numeric(14, 2);
  v_daily       numeric(14, 2);
  v_overtime    numeric(14, 2);
  v_ot_count    integer;
  v_att_ded     numeric(14, 2);
  v_late_min    integer;
  v_absent_days integer;
  v_days        integer;
  v_leave_ded   numeric(14, 2);
  v_leave_days  numeric(12, 2);
  v_bpjs_base   numeric(14, 2);
  v_kes_base    numeric(14, 2);
  v_jp_base     numeric(14, 2);
  v_kes_emp     numeric(14, 2) := 0;
  v_jht_emp     numeric(14, 2) := 0;
  v_jp_emp      numeric(14, 2) := 0;
  v_kes_er      numeric(14, 2) := 0;
  v_jht_er      numeric(14, 2) := 0;
  v_jp_er       numeric(14, 2) := 0;
  v_jkk_er      numeric(14, 2) := 0;
  v_jkm_er      numeric(14, 2) := 0;
  v_bpjs_emp    numeric(14, 2) := 0;
  v_bpjs_er     numeric(14, 2) := 0;
  v_items       integer := 0;
  v_no_comp     integer := 0;
  v_gross       numeric(14, 2) := 0;
  v_net         numeric(14, 2) := 0;
  v_bpjs_total_emp numeric(14, 2) := 0;
  v_bpjs_total_er  numeric(14, 2) := 0;
begin
  if v_company is null or not app.can_manage_hr() then
    raise exception 'Hanya HR perusahaan ini yang boleh menghitung gaji.' using errcode = '42501';
  end if;

  if p_period_start is null or p_period_end is null or p_period_end < p_period_start then
    raise exception 'Rentang periode gaji tidak valid.' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_company::text));

  select * into v_period
  from public.payroll_periods p
  where p.company_id = v_company
    and p.period_start = p_period_start
    and p.period_end = p_period_end;

  if found then
    if v_period.status in ('locked', 'paid') then
      raise exception 'Periode % s.d. % sudah dikunci. Slip yang sudah dibagikan tidak dihitung ulang.',
        v_period.period_start, v_period.period_end using errcode = '45009';
    end if;

    select * into v_period from public.payroll_periods p where p.id = v_period.id for update;
  else
    insert into public.payroll_periods (company_id, period_start, period_end, status, created_by)
    values (v_company, p_period_start, p_period_end, 'draft', auth.uid())
    returning * into v_period;
  end if;

  delete from public.payroll_items where period_id = v_period.id;

  select c.currency into v_currency from public.companies c where c.id = v_company;

  for v_emp in
    select e.id as employee_id,
           ec.id as compensation_id,
           coalesce(ec.base_salary, 0)     as base_salary,
           coalesce(ec.fixed_allowance, 0) as fixed_allowance,
           coalesce(ec.monthly_wage, 0)    as monthly_wage,
           coalesce(ec.bpjs_enabled, true) as bpjs_enabled
    from public.employees e
    left join lateral (
      select c.* from public.employee_compensations c
      where c.employee_id = e.id
        and c.effective_from <= v_period.period_end
        and (c.effective_to is null or c.effective_to >= v_period.period_start)
      order by c.effective_from desc
      limit 1
    ) ec on true
    where e.company_id = v_company
      and e.is_active
      and e.joined_at <= v_period.period_end
      and (e.resigned_at is null or e.resigned_at >= v_period.period_start)
    order by e.employee_no nulls last, e.id
  loop
    v_base      := round(coalesce(v_emp.base_salary, 0), 2);
    v_allowance := round(coalesce(v_emp.fixed_allowance, 0), 2);
    v_monthly   := round(coalesce(v_emp.monthly_wage, 0), 2);
    v_daily     := round(v_monthly / 30.0, 2);

    if v_emp.compensation_id is null then
      v_no_comp := v_no_comp + 1;
    end if;

    select coalesce(sum(oc.amount), 0), count(*)
      into v_overtime, v_ot_count
    from public.overtime_calculations oc
    where oc.employee_id = v_emp.employee_id
      and oc.work_date between v_period.period_start and v_period.period_end;

    select coalesce(sum(y.ded), 0), coalesce(sum(y.late_minutes), 0)::int,
           count(*) filter (where y.is_absent),
           count(*)
      into v_att_ded, v_late_min, v_absent_days, v_days
    from (
      select x.late_minutes, x.is_absent,
             round(
               least(
                 coalesce(x.late_minutes, 0) * coalesce(x.late_penalty_per_minute, 0)
                 + coalesce(x.early_leave_minutes, 0) * coalesce(x.early_leave_penalty_per_minute, 0),
                 v_daily * coalesce(x.late_penalty_cap_percent, 100) / 100.0
               )
               + case when x.is_absent
                      then coalesce(x.absent_penalty_daily_multiplier, 1) * v_daily
                      else 0 end,
             2) as ded
      from (
        select ad.late_minutes,
               ad.early_leave_minutes,
               ap.late_penalty_per_minute,
               ap.early_leave_penalty_per_minute,
               ap.late_penalty_cap_percent,
               ap.absent_penalty_daily_multiplier,
               (ad.day_status = 'absent'
                or (ad.day_status not in ('on_leave', 'sick', 'permit', 'holiday', 'day_off')
                    and ad.first_check_in_at is null
                    and ad.leave_request_id is null
                    and coalesce(ap.missing_punch_counts_as_absent, true)
                    and app.is_working_day(ad.company_id, ad.employee_id, ad.work_date))) as is_absent
        from public.attendance_days ad
        left join lateral (
          select p.* from public.attendance_policies p
          where p.company_id = ad.company_id
            and p.effective_from <= ad.work_date
            and (p.effective_to is null or p.effective_to >= ad.work_date)
          order by p.effective_from desc
          limit 1
        ) ap on true
        where ad.employee_id = v_emp.employee_id
          and ad.work_date between v_period.period_start and v_period.period_end
      ) x
    ) y;

    select coalesce(sum(round(overlap_days * v_daily, 2)), 0),
           coalesce(sum(overlap_days), 0)
      into v_leave_ded, v_leave_days
    from (
      select (least(lr.end_date, v_period.period_end)
              - greatest(lr.start_date, v_period.period_start) + 1) as overlap_days
      from public.leave_requests lr
      join public.leave_types lt on lt.id = lr.leave_type_id
      where lr.employee_id = v_emp.employee_id
        and lr.status = 'approved'
        and not lt.is_paid
        and lr.start_date <= v_period.period_end
        and lr.end_date >= v_period.period_start
    ) lv;

    v_bpjs_base := round(v_base + v_allowance, 2);
    v_kes_base  := least(v_bpjs_base, 12000000);
    v_jp_base   := least(v_bpjs_base, 11086300);
    v_kes_emp := 0; v_jht_emp := 0; v_jp_emp := 0;
    v_kes_er := 0; v_jht_er := 0; v_jp_er := 0; v_jkk_er := 0; v_jkm_er := 0;
    if coalesce(v_emp.bpjs_enabled, true) and v_bpjs_base > 0 then
      v_kes_emp := round(v_kes_base * 0.01, 2);
      v_jht_emp := round(v_bpjs_base * 0.02, 2);
      v_jp_emp  := round(v_jp_base * 0.01, 2);
      v_kes_er  := round(v_kes_base * 0.04, 2);
      v_jht_er  := round(v_bpjs_base * 0.037, 2);
      v_jp_er   := round(v_jp_base * 0.02, 2);
      v_jkk_er  := round(v_bpjs_base * 0.0054, 2);
      v_jkm_er  := round(v_bpjs_base * 0.003, 2);
    end if;
    v_bpjs_emp := round(v_kes_emp + v_jht_emp + v_jp_emp, 2);
    v_bpjs_er  := round(v_kes_er + v_jht_er + v_jp_er + v_jkk_er + v_jkm_er, 2);

    insert into public.payroll_items (
      company_id, period_id, employee_id, compensation_id,
      base_salary, fixed_allowance, overtime_amount,
      attendance_deduction, leave_deduction, other_deductions,
      bpjs_wage_base,
      bpjs_kesehatan_employee, bpjs_jht_employee, bpjs_jp_employee,
      bpjs_kesehatan_employer, bpjs_jht_employer, bpjs_jp_employer,
      bpjs_jkk_employer, bpjs_jkm_employer,
      bpjs_employee_deduction, bpjs_employer_contribution,
      currency, detail
    ) values (
      v_company, v_period.id, v_emp.employee_id, v_emp.compensation_id,
      v_base, v_allowance, round(coalesce(v_overtime, 0), 2),
      v_att_ded, v_leave_ded, v_bpjs_emp,
      v_bpjs_base,
      v_kes_emp, v_jht_emp, v_jp_emp,
      v_kes_er, v_jht_er, v_jp_er, v_jkk_er, v_jkm_er,
      v_bpjs_emp, v_bpjs_er,
      coalesce(v_currency, 'IDR'),
      jsonb_build_object(
        'period_start', v_period.period_start,
        'period_end', v_period.period_end,
        'monthly_wage', v_monthly,
        'daily_wage', v_daily,
        'attendance', jsonb_build_object(
          'days_recorded', v_days,
          'late_minutes', v_late_min,
          'absent_days', v_absent_days,
          'deduction', v_att_ded
        ),
        'overtime', jsonb_build_object(
          'calculations', v_ot_count,
          'amount', round(coalesce(v_overtime, 0), 2)
        ),
        'unpaid_leave', jsonb_build_object(
          'days', v_leave_days,
          'deduction', v_leave_ded
        ),
        'bpjs', jsonb_build_object(
          'enabled', coalesce(v_emp.bpjs_enabled, true),
          'wage_base', v_bpjs_base,
          'cap_kesehatan', 12000000,
          'cap_jp', 11086300,
          'employee', jsonb_build_object(
            'kesehatan', v_kes_emp, 'jht', v_jht_emp, 'jp', v_jp_emp
          ),
          'employer', jsonb_build_object(
            'kesehatan', v_kes_er, 'jht', v_jht_er, 'jp', v_jp_er,
            'jkk', v_jkk_er, 'jkm', v_jkm_er
          ),
          'legal_basis', 'UU No. 24 Tahun 2011; Perpres No. 82 Tahun 2018 jo. Perpres No. 59 Tahun 2024; PP No. 44 Tahun 2015; PP No. 45 Tahun 2015'
        ),
        'note', case when v_emp.compensation_id is null
                     then 'Kompensasi belum diisi; gaji pokok 0.' end
      )
    );

    v_items := v_items + 1;
    v_gross := v_gross + v_base + v_allowance + round(coalesce(v_overtime, 0), 2);
    v_net   := v_net + v_base + v_allowance + round(coalesce(v_overtime, 0), 2)
                      - v_att_ded - v_leave_ded - v_bpjs_emp;
    v_bpjs_total_emp := v_bpjs_total_emp + v_bpjs_emp;
    v_bpjs_total_er  := v_bpjs_total_er + v_bpjs_er;
  end loop;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'payroll.generate', 'payroll_periods',
    v_period.id::text,
    jsonb_build_object('items', v_items, 'period_start', v_period.period_start,
                       'period_end', v_period.period_end)
  );

  return jsonb_build_object(
    'status', 'ok',
    'period_id', v_period.id,
    'period_start', v_period.period_start,
    'period_end', v_period.period_end,
    'items', v_items,
    'employees_without_compensation', v_no_comp,
    'total_gross', round(v_gross, 2),
    'total_bpjs_employee', round(v_bpjs_total_emp, 2),
    'total_bpjs_employer', round(v_bpjs_total_er, 2),
    'total_net', round(v_net, 2)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_mark_notification_read(p_notification_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  insert into public.notification_reads (notification_id, user_id)
  values (p_notification_id, auth.uid())
  on conflict (notification_id, user_id) do nothing;

  return jsonb_build_object('status', 'ok');
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_platform_overview()
 RETURNS TABLE(company_id uuid, company_name text, company_status text, employee_count bigint, branch_count bigint, last_activity_at timestamp with time zone, subscription_status text, current_period_end date, outstanding_amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
begin
  if not app.is_superadmin() then
    raise exception 'Hanya superadmin platform.' using errcode = '42501';
  end if;

  insert into public.audit_log (actor_user_id, actor_is_superadmin, action, table_name)
  values (auth.uid(), true, 'platform.overview', 'companies');

  return query
  select
    c.id,
    c.name,
    c.status,
    (select count(*) from public.employees e
      where e.company_id = c.id and e.is_active and e.employment_status <> 'resigned'),
    (select count(*) from public.branches b where b.company_id = c.id and b.is_active),
    (select max(ad.updated_at) from public.attendance_days ad where ad.company_id = c.id),
    s.status,
    s.current_period_end,
    (select coalesce(sum(i.total), 0) from public.invoices i
      where i.company_id = c.id and i.status in ('sent', 'overdue'))
  from public.companies c
  left join public.subscriptions s
    on s.company_id = c.id and s.status in ('trial', 'active', 'past_due')
  order by c.name;
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_punch(p_client_event_id uuid, p_event_type app.event_type, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_branch_id uuid DEFAULT NULL::uuid, p_credential_id uuid DEFAULT NULL::uuid, p_client_occurred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_source app.event_source DEFAULT 'mobile'::app.event_source, p_device_label text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id      uuid;
  v_company_id  uuid;
  v_branch      public.branches%rowtype;
  v_shift       public.shifts%rowtype;
  v_shift_id    uuid;
  v_policy      public.attendance_policies%rowtype;
  v_tz          text;
  v_occurred    timestamptz := coalesce(p_client_occurred_at, now());
  v_local       timestamp;
  v_work_date   date;
  v_sched_start timestamptz;
  v_sched_end   timestamptz;
  v_distance    double precision;
  v_inside      boolean;
  v_late        integer := 0;
  v_early       integer := 0;
  v_ot          integer := 0;
  v_late_ref    timestamptz;
  v_biometric   boolean := false;
  v_day         public.attendance_days;
  v_day_id      uuid;
  v_event_id    uuid;
  v_drift       integer;
  v_visit_id    uuid;
  v_flags       text[] := '{}';
  v_prev_lat    double precision;
  v_prev_lon    double precision;
  v_prev_at     timestamptz;
  v_move_m      double precision;
  v_gap_h       double precision;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select company_id into v_company_id from public.employees where id = v_emp_id;

  select ae.id into v_event_id
  from public.attendance_events ae
  where ae.employee_id = v_emp_id and ae.client_event_id = p_client_event_id;

  if v_event_id is not null then
    return jsonb_build_object('status', 'duplicate', 'event_id', v_event_id);
  end if;

  v_drift := abs(extract(epoch from (now() - v_occurred)))::int;

  if v_occurred > now() + interval '10 minutes' then
    raise exception 'Jam perangkat lebih maju dari server (%). Perbaiki jam HP lalu coba lagi.',
      to_char(v_occurred, 'YYYY-MM-DD HH24:MI') using errcode = '22023';
  end if;

  if v_occurred < now() - interval '72 hours' then
    raise exception 'Absen untuk kejadian lebih dari 72 jam lalu tidak bisa dicatat.' using errcode = '22023';
  end if;

  if p_branch_id is not null then
    select * into v_branch from public.branches b
    where b.id = p_branch_id and b.company_id = v_company_id and b.is_active;
    if not found then
      raise exception 'Cabang tidak ditemukan untuk perusahaan ini.' using errcode = '22023';
    end if;
  else
    select b.* into v_branch
    from public.employees e
    join public.branches b on b.id = e.branch_id
    where e.id = v_emp_id;
  end if;

  v_tz := coalesce(v_branch.timezone, 'Asia/Jakarta');
  v_local := v_occurred at time zone v_tz;
  v_work_date := v_local::date;

  select case
           when sa.employee_id is not null and coalesce(sa.is_day_off, false) then null
           else coalesce(sa.shift_id, e.default_shift_id)
         end into v_shift_id
  from public.employees e
  left join public.shift_assignments sa
    on sa.employee_id = e.id and sa.work_date = v_work_date
  where e.id = v_emp_id;

  if v_shift_id is not null then
    select * into v_shift from public.shifts where id = v_shift_id;

    if coalesce(v_shift.crosses_midnight, false) and v_local::time < v_shift.end_time then
      v_work_date := v_work_date - 1;
      v_shift_id := null;
      select case
               when sa.employee_id is not null and coalesce(sa.is_day_off, false) then null
               else coalesce(sa.shift_id, e.default_shift_id)
             end into v_shift_id
      from public.employees e
      left join public.shift_assignments sa
        on sa.employee_id = e.id and sa.work_date = v_work_date
      where e.id = v_emp_id;
      if v_shift_id is not null then
        select * into v_shift from public.shifts where id = v_shift_id;
      end if;
    end if;
  end if;

  -- Hari libur: jika tidak ada penugasan shift aktif dan tanggal masuk holidays,
  -- anggap tanpa shift (lembur dihitung dari jam masuk sampai pulang).
  if not exists (
       select 1 from public.shift_assignments sa
       where sa.employee_id = v_emp_id and sa.work_date = v_work_date
         and coalesce(sa.is_day_off, false) = false
     ) and exists (
       select 1 from public.holidays h
       where h.company_id = v_company_id and h.holiday_date = v_work_date
     ) then
    v_shift_id := null;
  end if;

  select * into v_policy
  from public.attendance_policies ap
  where ap.company_id = v_company_id
    and ap.effective_from <= v_work_date
    and (ap.effective_to is null or ap.effective_to >= v_work_date)
  order by ap.effective_from desc
  limit 1;

  if v_shift.id is not null then
    v_sched_start := (v_work_date + v_shift.start_time) at time zone v_tz;
    v_sched_end := (v_work_date + v_shift.end_time
                    + case when v_shift.crosses_midnight then interval '1 day' else interval '0 day' end)
                   at time zone v_tz;
  end if;

  if v_branch.id is not null and p_latitude is not null and p_longitude is not null
     and v_branch.latitude is not null and v_branch.longitude is not null then
    v_distance := app.haversine_m(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
    v_inside := v_distance <= v_branch.geofence_radius_m;
  end if;

  if p_latitude is not null and p_longitude is not null then
    select vs.id into v_visit_id
    from public.visit_schedules vs
    where vs.employee_id = v_emp_id
      and vs.visit_date = v_work_date
      and vs.status = 'planned'
      and app.haversine_m(p_latitude, p_longitude, vs.latitude, vs.longitude) <= vs.radius_m
    order by vs.created_at
    limit 1;
  end if;

  if v_branch.id is not null and p_accuracy_m is not null
     and p_accuracy_m > coalesce(v_branch.max_gps_accuracy_m, 100) then
    raise exception 'Akurasi GPS terlalu rendah (%.0f m). Pindah ke area terbuka lalu coba lagi.', p_accuracy_m
      using errcode = '45003';
  end if;

  if coalesce(v_policy.require_geofence, true) and v_branch.id is null and v_visit_id is null then
    raise exception 'Titik cabang kerja Anda belum diatur. Hubungi HR untuk melengkapi lokasi kantor.'
      using errcode = '45002';
  end if;

  if coalesce(v_policy.require_geofence, true) and v_branch.id is not null
     and not coalesce(v_inside, false) and v_visit_id is null then
    raise exception 'Absen ditolak: Anda berada %.0f meter dari titik cabang (maksimal % meter).',
      round(coalesce(v_distance, 0)), v_branch.geofence_radius_m
      using errcode = '45002';
  end if;

  if p_credential_id is not null then
    v_biometric := exists (
      select 1 from public.webauthn_credentials w
      where w.id = p_credential_id and w.employee_id = v_emp_id and w.revoked_at is null
    );
    if v_biometric then
      update public.webauthn_credentials set last_used_at = now() where id = p_credential_id;
    end if;
  end if;

  if coalesce(v_policy.require_biometric, true) and not v_biometric then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid. Daftarkan perangkat ini lebih dulu.'
      using errcode = '45004';
  end if;

  -- Tanda lokasi mencurigakan. Absen tidak diblokir, hanya ditandai
  -- supaya Supervisor bisa memeriksa.
  if p_latitude is not null and p_longitude is not null then
    if p_accuracy_m is not null and p_accuracy_m < 1 then
      v_flags := array_append(v_flags, 'akurasi_tidak_wajar');
    end if;

    select ae.latitude, ae.longitude, ae.occurred_at
      into v_prev_lat, v_prev_lon, v_prev_at
    from public.attendance_events ae
    where ae.employee_id = v_emp_id
      and ae.latitude is not null
      and ae.longitude is not null
      and ae.occurred_at < v_occurred
      and ae.occurred_at > v_occurred - interval '12 hours'
    order by ae.occurred_at desc
    limit 1;

    if v_prev_at is not null then
      v_move_m := app.haversine_m(p_latitude, p_longitude, v_prev_lat, v_prev_lon);
      v_gap_h := greatest(extract(epoch from (v_occurred - v_prev_at)) / 3600.0, 1.0 / 60.0);
      if v_move_m > 500 and (v_move_m / 1000.0) / v_gap_h > 200 then
        v_flags := array_append(v_flags, 'loncatan_lokasi');
      end if;
    end if;
  end if;

  insert into public.attendance_days (
    company_id, employee_id, branch_id, work_date, shift_id,
    scheduled_start, scheduled_end, policy_id
  ) values (
    v_company_id, v_emp_id, v_branch.id, v_work_date, v_shift_id,
    v_sched_start, v_sched_end, v_policy.id
  )
  on conflict (employee_id, work_date) do update
    set branch_id       = coalesce(public.attendance_days.branch_id, excluded.branch_id),
        scheduled_start = coalesce(public.attendance_days.scheduled_start, excluded.scheduled_start),
        scheduled_end   = coalesce(public.attendance_days.scheduled_end, excluded.scheduled_end),
        policy_id       = coalesce(public.attendance_days.policy_id, excluded.policy_id)
  returning id into v_day_id;

  select * into v_day
  from public.attendance_days d
  where d.id = v_day_id
  for update;

  if p_event_type = 'check_in' and v_day.first_check_in_at is not null then
    raise exception 'Anda sudah absen masuk hari ini pukul %.',
      to_char(v_day.first_check_in_at at time zone v_tz, 'HH24:MI') using errcode = '45009';
  end if;

  if p_event_type = 'check_out' then
    if v_day.first_check_in_at is null then
      raise exception 'Belum ada absen masuk hari ini. Absen masuk lebih dulu.' using errcode = '45009';
    end if;
    if v_day.last_check_out_at is not null then
      raise exception 'Anda sudah absen keluar hari ini pukul %.',
        to_char(v_day.last_check_out_at at time zone v_tz, 'HH24:MI') using errcode = '45009';
    end if;
  end if;

  insert into public.attendance_events (
    client_event_id, company_id, employee_id, attendance_day_id, branch_id,
    event_type, source, occurred_at, client_occurred_at,
    latitude, longitude, accuracy_m, distance_m, is_inside_geofence,
    is_offline_sync, webauthn_credential_id, webauthn_verified,
    device_label, photo_path, notes, created_by, visit_schedule_id, location_flags
  ) values (
    p_client_event_id, v_company_id, v_emp_id, v_day_id, v_branch.id,
    p_event_type, p_source, v_occurred, p_client_occurred_at,
    p_latitude, p_longitude, p_accuracy_m, v_distance, coalesce(v_inside,false) or (v_visit_id is not null),
    (p_source = 'offline_sync' or v_drift > 900), p_credential_id, v_biometric,
    p_device_label, p_photo_path, p_notes, auth.uid(), v_visit_id, v_flags
  )
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;

  if v_event_id is null then
    select id into v_event_id
    from public.attendance_events
    where employee_id = v_emp_id and client_event_id = p_client_event_id;

    return jsonb_build_object(
      'status', 'duplicate',
      'event_id', v_event_id,
      'attendance_day_id', v_day_id
    );
  end if;

  if p_event_type = 'check_in' then
    v_late_ref := app.day_late_start(v_emp_id, v_work_date, v_sched_start);
    if v_late_ref is not null then
      v_late := greatest(0,
        ceil(extract(epoch from (v_occurred - v_late_ref)) / 60)::int
        - coalesce(v_shift.late_tolerance_minutes, v_policy.late_grace_minutes, 0));
    end if;

    update public.attendance_days
       set first_check_in_at = coalesce(first_check_in_at, v_occurred),
           late_minutes = greatest(late_minutes, v_late),
           day_status = case when v_late > 0 then 'late'::app.day_status
                             else 'present'::app.day_status end
     where id = v_day_id;

  elsif p_event_type = 'check_out' then
    if v_sched_end is not null then
      -- Hari kerja: lembur mulai setelah jam selesai shift, dan hanya
      -- bila karyawan benar-benar bekerja pada shift (masuk sebelum
      -- jam selesai shift). Absen masuk terlambat tidak menghasilkan lembur.
      if v_occurred > v_sched_end
         and v_day.first_check_in_at is not null
         and v_day.first_check_in_at < v_sched_end then
        v_ot := ceil(extract(epoch from (v_occurred - case when coalesce(v_day.first_check_in_at, v_occurred) > v_sched_end then v_day.first_check_in_at else v_sched_end end)) / 60)::int;
        if v_ot < 0 then v_ot := 0; end if;
      elsif v_occurred < v_sched_end then
        v_early := ceil(extract(epoch from (v_sched_end - v_occurred)) / 60)::int;
      end if;
    else
      -- Hari libur / tanpa shift: lembur = jam absen masuk sampai pulang.
      if v_day.first_check_in_at is not null and v_occurred > v_day.first_check_in_at then
        v_ot := ceil(extract(epoch from (v_occurred - v_day.first_check_in_at)) / 60)::int;
      end if;
    end if;

    update public.attendance_days
       set last_check_out_at = v_occurred,
           early_leave_minutes = greatest(early_leave_minutes, v_early),
           overtime_minutes = greatest(overtime_minutes, greatest(coalesce(v_ot, 0), 0)),
           worked_minutes = greatest(0,
             (extract(epoch from (v_occurred - coalesce(first_check_in_at, v_occurred))) / 60)::int
             - coalesce(v_shift.break_minutes, 0))
     where id = v_day_id;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'event_id', v_event_id,
    'attendance_day_id', v_day_id,
    'work_date', v_work_date,
    'day_status', (select day_status from public.attendance_days where id = v_day_id),
    'distance_m', v_distance,
    'is_inside_geofence', coalesce(v_inside,false) or (v_visit_id is not null),
    'late_minutes', v_late,
    'overtime_minutes', v_ot,
    'visit_schedule_id', v_visit_id,
    'location_flags', to_jsonb(v_flags)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_record_attendance_day(p_employee_id uuid, p_work_date date, p_day_status app.day_status, p_late_minutes integer DEFAULT 0, p_early_leave_minutes integer DEFAULT 0, p_overtime_minutes integer DEFAULT 0, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp      public.employees;
  v_day      public.attendance_days;
  v_shift_id uuid;
  v_created  boolean := false;
begin
  if p_employee_id is null or p_work_date is null or p_day_status is null then
    raise exception 'Karyawan, tanggal, dan status wajib diisi.' using errcode = '22023';
  end if;

  select * into v_emp from public.employees where id = p_employee_id;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan.' using errcode = '45006';
  end if;

  if not (v_emp.company_id = app.current_company_id() and app.can_manage_hr()) then
    raise exception 'Hanya HR perusahaan ini yang boleh mengoreksi absensi.' using errcode = '42501';
  end if;

  if p_work_date > current_date then
    raise exception 'Tanggal absensi tidak boleh di masa depan.' using errcode = '22023';
  end if;

  if coalesce(p_late_minutes, 0) < 0
     or coalesce(p_early_leave_minutes, 0) < 0
     or coalesce(p_overtime_minutes, 0) < 0 then
    raise exception 'Hitungan menit tidak boleh negatif.' using errcode = '22023';
  end if;

  select * into v_day
  from public.attendance_days
  where employee_id = p_employee_id and work_date = p_work_date;

  if v_day.id is not null then
    if v_day.is_closed then
      raise exception 'Absensi tanggal % sudah ditutup dan tidak boleh dikoreksi.', v_day.work_date
        using errcode = '45009';
    end if;

    update public.attendance_days
       set day_status = p_day_status,
           late_minutes = coalesce(p_late_minutes, 0),
           early_leave_minutes = coalesce(p_early_leave_minutes, 0),
           overtime_minutes = coalesce(p_overtime_minutes, 0)
     where id = v_day.id;

    insert into public.audit_log
      (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata)
    values
      (auth.uid(), app.is_superadmin(), v_emp.company_id, 'attendance.correct',
       'attendance_days', v_day.id::text,
       jsonb_build_object(
         'note', p_note,
         'work_date', p_work_date,
         'employee_id', p_employee_id,
         'before', jsonb_build_object(
           'day_status', v_day.day_status,
           'late_minutes', v_day.late_minutes,
           'early_leave_minutes', v_day.early_leave_minutes,
           'overtime_minutes', v_day.overtime_minutes),
         'after', jsonb_build_object(
           'day_status', p_day_status,
           'late_minutes', p_late_minutes,
           'early_leave_minutes', p_early_leave_minutes,
           'overtime_minutes', p_overtime_minutes)));
  else
    -- Jam kerja karyawan dipakai sebagai rujukan, bila masih aktif.
    select s.id into v_shift_id
    from public.shifts s
    where s.company_id = v_emp.company_id
      and s.id = v_emp.default_shift_id
      and s.is_active;

    insert into public.attendance_days
      (company_id, employee_id, branch_id, work_date, shift_id, day_status,
       late_minutes, early_leave_minutes, overtime_minutes)
    values
      (v_emp.company_id, v_emp.id, v_emp.branch_id, p_work_date, v_shift_id, p_day_status,
       coalesce(p_late_minutes, 0), coalesce(p_early_leave_minutes, 0), coalesce(p_overtime_minutes, 0))
    returning * into v_day;

    v_created := true;

    insert into public.audit_log
      (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata)
    values
      (auth.uid(), app.is_superadmin(), v_emp.company_id, 'attendance.create',
       'attendance_days', v_day.id::text,
       jsonb_build_object(
         'note', p_note,
         'work_date', p_work_date,
         'employee_id', p_employee_id,
         'after', jsonb_build_object(
           'day_status', p_day_status,
           'late_minutes', p_late_minutes,
           'early_leave_minutes', p_early_leave_minutes,
           'overtime_minutes', p_overtime_minutes)));
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'attendance_day_id', v_day.id,
    'work_date', p_work_date,
    'created', v_created,
    'day_status', (select day_status from public.attendance_days where id = v_day.id)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_record_payment(p_invoice_id uuid, p_amount numeric, p_method text DEFAULT 'bank_transfer'::text, p_proof_path text DEFAULT NULL::text, p_reference_no text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_inv       public.invoices;
  v_id        uuid;
  v_paid      numeric(14, 2);
  v_remaining numeric(14, 2);
begin
  select * into v_inv from public.invoices where id = p_invoice_id for update;

  if v_inv.id is null then
    raise exception 'Invoice tidak ditemukan.' using errcode = '45006';
  end if;

  if not (app.is_superadmin()
          or (v_inv.company_id = app.current_company_id() and app.is_company_admin())) then
    raise exception 'Tidak berhak mencatat pembayaran invoice ini.' using errcode = '42501';
  end if;

  if p_amount <= 0 then
    raise exception 'Nominal pembayaran harus lebih dari 0.' using errcode = '22023';
  end if;

  -- Invoice yang sudah lunas atau dibatalkan tidak boleh dibayar lagi.
  if v_inv.status in ('paid', 'void') then
    raise exception 'Invoice % berstatus % dan tidak bisa dibayar lagi.',
      v_inv.invoice_number, v_inv.status using errcode = '45009';
  end if;

  -- Kelebihan bayar tidak ditelan diam-diam: ditolak agar bisa dikoreksi.
  select coalesce(sum(p.amount), 0) into v_paid
  from public.payments p
  where p.invoice_id = p_invoice_id and p.status in ('verified', 'pending_verification');

  v_remaining := v_inv.total - v_paid;

  if p_amount > v_remaining then
    raise exception 'Nominal % melebihi sisa tagihan % pada invoice %.',
      to_char(p_amount, 'FM999,999,999,999'),
      to_char(v_remaining, 'FM999,999,999,999'),
      v_inv.invoice_number using errcode = '45009';
  end if;

  insert into public.payments (
    invoice_id, company_id, amount, method, reference_no, proof_path, status, created_by
  ) values (
    p_invoice_id, v_inv.company_id, p_amount, p_method, p_reference_no, p_proof_path,
    'pending_verification', auth.uid()
  ) returning id into v_id;

  -- beri tahu owner bahwa ada pembayaran menunggu verifikasi
  insert into public.notifications (user_id, audience, type, title, body, ref_table, ref_id, created_by)
  select pa.user_id, 'user', 'system', 'Pembayaran menunggu verifikasi',
         format('%s membayar %s %s untuk invoice %s.',
                (select c.name from public.companies c where c.id = v_inv.company_id),
                v_inv.currency, to_char(p_amount, 'FM999,999,999,999'), v_inv.invoice_number),
         'payments', v_id, auth.uid()
  from public.platform_admins pa
  where pa.is_active;

  return jsonb_build_object('status', 'ok', 'payment_id', v_id, 'invoice_id', p_invoice_id);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_register_company(p_company jsonb, p_admin jsonb, p_user_id uuid, p_plan_code text DEFAULT 'standard'::text, p_billing_cycle text DEFAULT 'monthly'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_name       text := btrim(coalesce(p_company ->> 'name', ''));
  v_industry   text := btrim(coalesce(p_company ->> 'industry', ''));
  v_city       text := btrim(coalesce(p_company ->> 'city', ''));
  v_headcount  integer := coalesce(nullif(p_company ->> 'headcount', '')::integer, 0);
  v_admin_name text := btrim(coalesce(p_admin ->> 'name', ''));
  v_admin_mail text := lower(btrim(coalesce(p_admin ->> 'email', '')));
  v_admin_phone text := btrim(coalesce(p_admin ->> 'phone', ''));
  v_plan_code  text := lower(btrim(coalesce(nullif(p_plan_code, ''), 'standard')));
  v_cycle      text := lower(btrim(coalesce(nullif(p_billing_cycle, ''), 'monthly')));
  v_discount   numeric(5, 2);
  v_email_auth text;
  v_plan       public.plans%rowtype;
  v_company_id uuid;
  v_employee_id uuid;
  v_slug       text;
  v_try        integer;
begin
  if auth.uid() is not null then
    raise exception 'Pendaftaran perusahaan hanya boleh dilakukan server.' using errcode = '42501';
  end if;

  if v_name is null or char_length(v_name) < 2 then
    raise exception 'Nama perusahaan belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 120 then
    raise exception 'Nama perusahaan terlalu panjang (maksimal 120 huruf).' using errcode = '22023';
  end if;

  if v_headcount < 1 or v_headcount > 5000 then
    raise exception 'Jumlah karyawan harus antara 1 dan 5000.' using errcode = '22023';
  end if;

  if v_cycle not in ('monthly', 'semiannual', 'annual') then
    raise exception 'Siklus penagihan tidak dikenal.' using errcode = '22023';
  end if;

  select * into v_plan
  from public.plans p
  where p.code = v_plan_code and p.is_active
  limit 1;

  if v_plan.id is null then
    raise exception 'Paket langganan % tidak tersedia. Hubungi admin platform.', v_plan_code
      using errcode = '22023';
  end if;

  v_discount := case v_cycle
                  when 'annual' then 5
                  when 'semiannual' then 3
                  else 0
                end;

  if v_admin_name is null or char_length(v_admin_name) < 2 then
    raise exception 'Nama admin belum diisi.' using errcode = '22023';
  end if;

  if v_admin_mail !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'Email admin belum benar.' using errcode = '22023';
  end if;

  if v_admin_phone <> '' and v_admin_phone !~ '^(\+?62|0)8[0-9]{7,13}$' then
    raise exception 'Nomor WhatsApp belum benar. Contoh: 081234567890.' using errcode = '22023';
  end if;

  -- Akun Auth harus sudah dibuat Edge Function dan emailnya harus cocok.
  select lower(u.email) into v_email_auth from auth.users u where u.id = p_user_id;

  if v_email_auth is null then
    raise exception 'Akun login untuk pendaftaran ini tidak ditemukan.' using errcode = '45006';
  end if;

  if v_email_auth <> v_admin_mail then
    raise exception 'Email akun tidak cocok dengan email pendaftaran.' using errcode = '22023';
  end if;

  if exists (select 1 from public.employees e where e.user_id = p_user_id) then
    raise exception 'Akun ini sudah terhubung ke data karyawan. Masuk lewat halaman Masuk.'
      using errcode = '45009';
  end if;

  -- Slug unik: nama yang sama boleh, alamat internalnya dibedakan akhiran angka.
  for v_try in 1..50 loop
    v_slug := app.slugify(v_name);
    if v_try > 1 then
      v_slug := v_slug || '-' || v_try::text;
    end if;
    exit when not exists (select 1 from public.companies c where c.slug = v_slug);
  end loop;

  insert into public.companies (name, slug, billing_email, address, status)
  values (v_name, v_slug, v_admin_mail, nullif(v_city, ''), 'trial')
  returning id into v_company_id;

  insert into public.employees (
    company_id, user_id, full_name, email, phone, position, role,
    employment_status, schedule_type, joined_at, is_active
  ) values (
    v_company_id, p_user_id, v_admin_name, v_admin_mail, nullif(v_admin_phone, ''),
    'Admin', 'supervisor', 'permanent', 'regular', current_date, true
  ) returning id into v_employee_id;

  insert into public.subscriptions (
    company_id, plan_id, status, billing_cycle, price_per_employee,
    seats, discount_percent, trial_ends_at, current_period_start, current_period_end, notes
  ) values (
    v_company_id, v_plan.id, 'trial', v_cycle, v_plan.price_per_employee,
    v_headcount, v_discount, now() + interval '14 days', current_date, current_date + 14,
    format('Percobaan 14 hari dari pendaftaran mandiri (%s, %s).', v_plan.code, v_cycle)
  );

  -- Shift, kebijakan kehadiran, jenis cuti, dan aturan lembur.
  perform app.seed_company_defaults(v_company_id);

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    p_user_id, false, v_company_id, 'company.register', 'companies', v_company_id::text,
    jsonb_build_object(
      'industry', nullif(v_industry, ''),
      'headcount', v_headcount,
      'city', nullif(v_city, ''),
      'plan', v_plan.code,
      'billing_cycle', v_cycle,
      'discount_percent', v_discount
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'company_id', v_company_id,
    'company_name', v_name,
    'slug', v_slug,
    'employee_id', v_employee_id,
    'full_name', v_admin_name,
    'role', 'supervisor',
    'plan', v_plan.code,
    'plan_name', v_plan.name,
    'billing_cycle', v_cycle,
    'discount_percent', v_discount,
    'price_per_employee', v_plan.price_per_employee,
    'min_seats', v_plan.min_seats,
    'free_seats', v_plan.free_seats,
    'trial_ends_at', now() + interval '14 days'
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_request_overtime(p_work_date date, p_planned_minutes integer, p_reason text DEFAULT NULL::text, p_consent boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id     uuid := app.current_employee_id();
  v_company_id uuid;
  v_approver   uuid;
  v_id         uuid;
  v_name       text;
begin
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  if p_planned_minutes < 1 or p_planned_minutes > 720 then
    raise exception 'Durasi lembur tidak wajar.' using errcode = '22023';
  end if;

  select company_id, full_name into v_company_id, v_name
  from public.employees where id = v_emp_id;

  select coalesce(e.supervisor_id, d.head_employee_id) into v_approver
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_emp_id;

  if v_approver is null then
    raise exception 'Belum ada atasan yang bisa menyetujui lembur.' using errcode = '45008';
  end if;

  insert into public.overtime_requests (
    company_id, employee_id, approver_id, work_date,
    planned_minutes, reason, status, consent_at, created_by
  ) values (
    v_company_id, v_emp_id, v_approver, p_work_date,
    p_planned_minutes, p_reason, 'pending',
    case when p_consent then now() else null end, auth.uid()
  ) returning id into v_id;

  perform app.notify(
    v_company_id, 'user',
    (select user_id from public.employees where id = v_approver),
    'approval', 'Pengajuan lembur menunggu persetujuan',
    format('%s mengajukan lembur %s menit pada %s.', v_name, p_planned_minutes, p_work_date),
    'overtime_requests', v_id
  );

  return jsonb_build_object('status', 'ok', 'overtime_request_id', v_id, 'approver_id', v_approver);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_revoke_invite(p_invite_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_inv public.employee_invites%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh membatalkan kode aktivasi.'
      using errcode = '42501';
  end if;

  select * into v_inv from public.employee_invites where id = p_invite_id for update;

  if v_inv.id is null or v_inv.company_id <> app.current_company_id() then
    raise exception 'Kode aktivasi tidak ditemukan.' using errcode = '45006';
  end if;

  if v_inv.used_at is not null then
    raise exception 'Kode ini sudah dipakai dan tidak bisa dibatalkan.' using errcode = '45009';
  end if;

  if v_inv.revoked_at is not null then
    return jsonb_build_object('status', 'ok', 'invite_id', v_inv.id, 'state', 'already_revoked');
  end if;

  update public.employee_invites set revoked_at = now() where id = p_invite_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id
  ) values (
    auth.uid(), app.is_superadmin(), v_inv.company_id, 'invite.revoke',
    'employee_invites', p_invite_id::text
  );

  return jsonb_build_object('status', 'ok', 'invite_id', p_invite_id, 'state', 'revoked');
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_save_branch(p_branch jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company     uuid := app.current_company_id();
  v_company_row public.companies%rowtype;
  v_id_text     text := btrim(coalesce(p_branch ->> 'id', ''));
  v_id          uuid;
  v_name        text := btrim(coalesce(p_branch ->> 'name', ''));
  v_address     text := btrim(coalesce(p_branch ->> 'address', ''));
  v_lat         double precision := nullif(btrim(coalesce(p_branch ->> 'latitude', '')), '')::double precision;
  v_lng         double precision := nullif(btrim(coalesce(p_branch ->> 'longitude', '')), '')::double precision;
  v_radius      integer := coalesce(nullif(btrim(coalesce(p_branch ->> 'geofence_radius_m', '')), '')::integer, 100);
  v_head        boolean := coalesce(nullif(btrim(coalesce(p_branch ->> 'is_head_office', '')), '')::boolean, false);
  v_active      boolean := coalesce(nullif(btrim(coalesce(p_branch ->> 'is_active', '')), '')::boolean, true);
  v_tz          text := coalesce(nullif(btrim(coalesce(p_branch ->> 'timezone', '')), ''), 'Asia/Jakarta');
  v_row         public.branches%rowtype;
  v_old         public.branches%rowtype;
  v_code        text;
  v_employees   integer := 0;
  v_assigned    integer := 0;
  v_try         integer;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur cabang.'
      using errcode = '42501';
  end if;

  select * into v_company_row from public.companies where id = v_company;
  if v_company_row.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
      using errcode = '45011';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama cabang belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 80 then
    raise exception 'Nama cabang terlalu panjang (maksimal 80 huruf).' using errcode = '22023';
  end if;

  if (v_lat is null) <> (v_lng is null) then
    raise exception 'Titik lokasi harus berisi lintang dan bujur sekaligus.'
      using errcode = '22023';
  end if;

  if v_lat is not null and (v_lat < -90 or v_lat > 90) then
    raise exception 'Lintang tidak valid.' using errcode = '22023';
  end if;

  if v_lng is not null and (v_lng < -180 or v_lng > 180) then
    raise exception 'Bujur tidak valid.' using errcode = '22023';
  end if;

  if v_radius is null or v_radius < 10 or v_radius > 5000 then
    raise exception 'Radius absen harus antara 10 dan 5000 meter.' using errcode = '22023';
  end if;

  if v_tz not in ('Asia/Jakarta', 'Asia/Makassar', 'Asia/Jayapura') then
    raise exception 'Zona waktu tidak dikenal.' using errcode = '22023';
  end if;

  -- Cabang yang sedang diubah harus milik perusahaan sendiri.
  if v_id_text <> '' then
    if v_id_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    v_id := v_id_text::uuid;

    select * into v_old
    from public.branches b
    where b.id = v_id and b.company_id = v_company
    for update;

    if v_old.id is null then
      raise exception 'Cabang tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    -- Menonaktifkan cabang yang masih berisi karyawan aktif akan membuat
    -- mereka tidak bisa absen. Tolak, dan minta pindahkan dulu.
    if v_old.is_active and not v_active then
      select count(*) into v_employees
      from public.employees e
      where e.company_id = v_company
        and e.branch_id = v_id
        and e.is_active
        and e.employment_status <> 'resigned';

      if v_employees > 0 then
        raise exception 'Masih ada % karyawan aktif di cabang ini. Pindahkan mereka ke cabang lain dulu.',
          v_employees using errcode = '45009';
      end if;
    end if;
  end if;

  -- Cabang pertama otomatis jadi kantor pusat.
  if v_id is null and not exists (
    select 1 from public.branches b where b.company_id = v_company and b.is_active
  ) then
    v_head := true;
  end if;

  -- Hanya satu kantor pusat.
  if v_head then
    update public.branches
       set is_head_office = false
     where company_id = v_company
       and is_head_office
       and (v_id is null or id <> v_id);
  end if;

  if v_id is null then
    -- Kode internal unik per perusahaan, dibuat dari nama cabang.
    for v_try in 1..50 loop
      v_code := upper(substr(regexp_replace(v_name, '[^A-Za-z0-9]', '', 'g'), 1, 8));
      if v_try > 1 then
        v_code := v_code || v_try::text;
      end if;
      exit when not exists (
        select 1 from public.branches b where b.company_id = v_company and b.code = v_code
      );
    end loop;

    insert into public.branches (
      company_id, name, code, address, timezone, latitude, longitude,
      geofence_radius_m, is_head_office, is_active
    ) values (
      v_company, v_name, v_code, nullif(v_address, ''), v_tz, v_lat, v_lng,
      v_radius, v_head, v_active
    ) returning * into v_row;

    -- Karyawan yang dibuat sebelum cabang ada langsung ditempatkan di cabang
    -- pertama, supaya mereka tidak tertinggal tanpa titik absen.
    update public.employees
       set branch_id = v_row.id
     where company_id = v_company
       and branch_id is null;
    get diagnostics v_assigned = row_count;
  else
    update public.branches
       set name              = v_name,
           address           = nullif(v_address, ''),
           timezone          = v_tz,
           latitude          = v_lat,
           longitude         = v_lng,
           geofence_radius_m = v_radius,
           is_head_office    = v_head,
           is_active         = v_active
     where id = v_id
     returning * into v_row;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company,
    case when v_id is null then 'branch.create' else 'branch.update' end,
    'branches', v_row.id::text,
    jsonb_build_object(
      'name', v_row.name,
      'is_head_office', v_row.is_head_office,
      'is_active', v_row.is_active,
      'has_point', v_row.latitude is not null
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'branch_id', v_row.id,
    'name', v_row.name,
    'code', v_row.code,
    'is_head_office', v_row.is_head_office,
    'is_active', v_row.is_active,
    'has_point', v_row.latitude is not null,
    'assigned_employees', v_assigned
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_save_department(p_name text, p_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid := app.current_company_id();
  v_name    text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_row     public.departments%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur divisi.'
      using errcode = '42501';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama divisi belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 60 then
    raise exception 'Nama divisi terlalu panjang, maksimal 60 huruf.' using errcode = '22023';
  end if;

  if p_id is not null then
    select * into v_row
    from public.departments d
    where d.id = p_id and d.company_id = v_company;

    if v_row.id is null then
      raise exception 'Divisi tidak ditemukan.' using errcode = '45006';
    end if;

    update public.departments d
       set name = v_name
     where d.id = v_row.id
    returning * into v_row;
  else
    select * into v_row
    from public.departments d
    where d.company_id = v_company and lower(d.name) = lower(v_name)
    limit 1;

    if v_row.id is null then
      insert into public.departments (company_id, name)
      values (v_company, v_name)
      returning * into v_row;
    end if;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'department.save', 'departments', v_row.id::text,
    jsonb_build_object('name', v_row.name)
  );

  return jsonb_build_object('status', 'ok', 'id', v_row.id, 'name', v_row.name);
exception
  when unique_violation then
    raise exception 'Nama divisi ini sudah dipakai.' using errcode = '45009';
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_save_shift(p_shift jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company     uuid := app.current_company_id();
  v_id_text     text := btrim(coalesce(p_shift ->> 'id', ''));
  v_id          uuid;
  v_name        text := btrim(coalesce(p_shift ->> 'name', ''));
  v_code        text := upper(btrim(coalesce(p_shift ->> 'code', '')));
  v_start_text  text := btrim(coalesce(p_shift ->> 'start_time', ''));
  v_end_text    text := btrim(coalesce(p_shift ->> 'end_time', ''));
  v_start       time;
  v_end         time;
  v_break       integer := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'break_minutes', '')), '')::integer, 60);
  v_late        integer := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'late_tolerance_minutes', '')), '')::integer, 10);
  v_days        smallint[];
  v_branch_text text := btrim(coalesce(p_shift ->> 'branch_id', ''));
  v_branch      uuid;
  v_default     boolean := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'is_default', '')), '')::boolean, false);
  v_active      boolean := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'is_active', '')), '')::boolean, true);
  v_row         public.shifts%rowtype;
  v_others      integer;
  v_replacement uuid;
  v_moved       integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur jam kerja.'
      using errcode = '42501';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama jam kerja belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 60 then
    raise exception 'Nama jam kerja terlalu panjang (maksimal 60 huruf).' using errcode = '22023';
  end if;

  if v_start_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or v_end_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception 'Jam belum benar. Contoh: 08:00 dan 17:00.' using errcode = '22023';
  end if;

  v_start := v_start_text::time;
  v_end := v_end_text::time;

  if v_start = v_end then
    raise exception 'Jam mulai dan jam selesai tidak boleh sama.' using errcode = '22023';
  end if;

  if v_break < 0 or v_break > 240 then
    raise exception 'Istirahat harus antara 0 dan 240 menit.' using errcode = '22023';
  end if;

  if v_late < 0 or v_late > 120 then
    raise exception 'Toleransi terlambat harus antara 0 dan 120 menit.' using errcode = '22023';
  end if;

  if jsonb_typeof(p_shift -> 'work_days') = 'array'
     and jsonb_array_length(p_shift -> 'work_days') > 0 then
    select array_agg(distinct d.day::smallint order by d.day::smallint) into v_days
    from jsonb_array_elements_text(p_shift -> 'work_days') as d(day);
  else
    v_days := '{1,2,3,4,5}'::smallint[];
  end if;

  if v_days is null or not (v_days <@ '{1,2,3,4,5,6,7}'::smallint[]) then
    raise exception 'Hari kerja tidak dikenal.' using errcode = '22023';
  end if;

  if v_branch_text <> '' then
    if v_branch_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    select b.id into v_branch
    from public.branches b
    where b.id = v_branch_text::uuid
      and b.company_id = v_company
      and b.is_active;

    if v_branch is null then
      raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
    end if;
  end if;

  if not v_active and v_default then
    raise exception 'Jam kerja yang nonaktif tidak bisa menjadi default.' using errcode = '22023';
  end if;

  if v_id_text <> '' then
    if v_id_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    v_id := v_id_text::uuid;

    select * into v_row
    from public.shifts s
    where s.id = v_id and s.company_id = v_company
    for update;

    if v_row.id is null then
      raise exception 'Jam kerja tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    -- Jangan sampai perusahaan kehilangan semua jam kerja aktif.
    if v_row.is_active and not v_active then
      select count(*) into v_others
      from public.shifts s
      where s.company_id = v_company and s.is_active and s.id <> v_id;

      if v_others = 0 then
        raise exception 'Minimal satu jam kerja harus tetap aktif.' using errcode = '45009';
      end if;
    end if;
  end if;

  -- Hanya satu default aktif per perusahaan.
  if v_default then
    update public.shifts
       set is_default = false
     where company_id = v_company
       and is_default
       and (v_id is null or id <> v_id);
  end if;

  if v_id is null then
    begin
      insert into public.shifts (
        company_id, branch_id, name, code, start_time, end_time,
        break_minutes, late_tolerance_minutes, work_days, is_default, is_active
      ) values (
        v_company, v_branch, v_name, nullif(v_code, ''), v_start, v_end,
        v_break, v_late, v_days, v_default, v_active
      ) returning * into v_row;
    exception
      when unique_violation then
        raise exception 'Nama jam kerja "%" sudah dipakai.', v_name using errcode = '45009';
    end;
  else
    begin
      update public.shifts
         set branch_id              = v_branch,
             name                   = v_name,
             code                   = nullif(v_code, ''),
             start_time             = v_start,
             end_time               = v_end,
             break_minutes          = v_break,
             late_tolerance_minutes = v_late,
             work_days              = v_days,
             is_default             = v_default,
             is_active              = v_active
       where id = v_id
       returning * into v_row;
    exception
      when unique_violation then
        raise exception 'Nama jam kerja "%" sudah dipakai.', v_name using errcode = '45009';
    end;

    -- Karyawan yang memakai jam ini dipindahkan ke jam aktif lain saat
    -- jam kerjanya dinonaktifkan, supaya mereka tidak kehilangan jadwal.
    if not v_active then
      select s.id into v_replacement
      from public.shifts s
      where s.company_id = v_company and s.is_active and s.id <> v_id
      order by s.is_default desc, s.created_at asc
      limit 1;

      update public.employees
         set default_shift_id = v_replacement
       where company_id = v_company
         and default_shift_id = v_id;
      get diagnostics v_moved = row_count;
    end if;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company,
    case when v_id is null then 'shift.create' else 'shift.update' end,
    'shifts', v_row.id::text,
    jsonb_build_object(
      'name', v_row.name,
      'start_time', v_row.start_time,
      'end_time', v_row.end_time,
      'is_default', v_row.is_default,
      'is_active', v_row.is_active,
      'moved_employees', v_moved
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'shift_id', v_row.id,
    'name', v_row.name,
    'start_time', v_row.start_time,
    'end_time', v_row.end_time,
    'crosses_midnight', v_row.crosses_midnight,
    'is_default', v_row.is_default,
    'is_active', v_row.is_active,
    'moved_employees', v_moved
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_save_shift_assignment(p_assignment jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company     uuid := app.current_company_id();
  v_role        app.member_role := app.current_role();
  v_emp_text    text := btrim(coalesce(p_assignment ->> 'employee_id', ''));
  v_emp         public.employees%rowtype;
  v_date_text   text := btrim(coalesce(p_assignment ->> 'work_date', ''));
  v_date        date;
  v_off         boolean := coalesce(
                   nullif(btrim(coalesce(p_assignment ->> 'is_day_off', '')), '')::boolean, false);
  v_shift_text  text := btrim(coalesce(p_assignment ->> 'shift_id', ''));
  v_shift       public.shifts%rowtype;
  v_note        text := btrim(coalesce(p_assignment ->> 'note', ''));
  v_default     public.shifts%rowtype;
  v_row         public.shift_assignments%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or v_role not in ('supervisor') then
    raise exception 'Hanya atasan, HR, atau admin yang boleh mengatur jadwal shift.'
      using errcode = '42501';
  end if;

  if v_emp_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'Karyawan tidak dikenal.' using errcode = '22023';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = v_emp_text::uuid
    and e.company_id = v_company
    and e.is_active;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  if v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    raise exception 'Tanggal belum benar.' using errcode = '22023';
  end if;

  v_date := v_date_text::date;

  -- Jendela penyuntingan: koreksi beberapa hari ke belakang, rencana setahun ke depan.
  if v_date < current_date - 30 or v_date > current_date + 366 then
    raise exception 'Tanggal di luar rentang yang bisa diatur.' using errcode = '22023';
  end if;

  if char_length(v_note) > 200 then
    raise exception 'Catatan terlalu panjang (maksimal 200 huruf).' using errcode = '22023';
  end if;

  if v_off then
    v_shift_text := '';
  end if;

  if v_shift_text <> '' then
    if v_shift_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    select * into v_shift
    from public.shifts s
    where s.id = v_shift_text::uuid
      and s.company_id = v_company;

    if v_shift.id is null then
      raise exception 'Jam kerja tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    if not v_shift.is_active then
      raise exception 'Jam kerja ini sudah nonaktif. Pilih yang masih aktif.'
        using errcode = '45009';
    end if;

    -- Cabang shift tidak boleh bertabrakan dengan cabang karyawan.
    if v_shift.branch_id is not null
       and v_emp.branch_id is not null
       and v_shift.branch_id <> v_emp.branch_id then
      raise exception 'Jam kerja ini hanya berlaku di cabang lain.' using errcode = '45009';
    end if;
  elsif not v_off then
    raise exception 'Pilih jam kerja atau tandai libur.' using errcode = '22023';
  end if;

  insert into public.shift_assignments (
    company_id, employee_id, work_date, shift_id, is_day_off, note, created_by
  ) values (
    v_company, v_emp.id, v_date, nullif(v_shift_text, '')::uuid, v_off,
    nullif(v_note, ''), auth.uid()
  )
  on conflict (employee_id, work_date) do update
    set shift_id   = excluded.shift_id,
        is_day_off = excluded.is_day_off,
        note       = excluded.note,
        created_by = excluded.created_by
  returning * into v_row;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'shift_assignment.save', 'shift_assignments',
    v_row.id::text,
    jsonb_build_object(
      'employee_id', v_emp.id,
      'work_date', v_date,
      'shift_id', v_row.shift_id,
      'is_day_off', v_row.is_day_off
    )
  );

  select * into v_default from public.shifts s where s.id = v_emp.default_shift_id;

  return jsonb_build_object(
    'status', 'ok',
    'reset', false,
    'assignment_id', v_row.id,
    'employee_id', v_emp.id,
    'employee_name', v_emp.full_name,
    'work_date', v_date,
    'shift_id', v_row.shift_id,
    'shift_name', v_shift.name,
    'is_day_off', v_row.is_day_off,
    'default_shift_id', v_emp.default_shift_id,
    'default_shift_name', v_default.name
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_seed_shift_templates()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid := app.current_company_id();
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh menyiapkan jam kerja.'
      using errcode = '42501';
  end if;

  perform app.seed_shift_templates(v_company);

  return jsonb_build_object(
    'status', 'ok',
    'shifts', (
      select count(*) from public.shifts s where s.company_id = v_company and s.is_active
    )
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_send_invoice(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_inv public.invoices;
begin
  if not app.is_superadmin() then
    raise exception 'Hanya superadmin platform yang boleh mengirim invoice.' using errcode = '42501';
  end if;

  select * into v_inv from public.invoices where id = p_invoice_id for update;
  if v_inv.id is null then
    raise exception 'Invoice tidak ditemukan.' using errcode = '45006';
  end if;
  if v_inv.status not in ('draft', 'sent', 'overdue') then
    raise exception 'Invoice berstatus % tidak bisa dikirim.', v_inv.status using errcode = '45009';
  end if;

  update public.invoices
     set status = 'sent', sent_at = now(), issued_at = coalesce(issued_at, now())
   where id = p_invoice_id;

  -- masuk ke inbox admin perusahaan
  perform app.notify(
    v_inv.company_id, 'supervisor', null, 'invoice',
    format('Invoice %s', v_inv.invoice_number),
    format('Tagihan periode %s s.d. %s untuk %s karyawan. Total %s %s, jatuh tempo %s.',
           v_inv.period_start, v_inv.period_end, v_inv.billable_seats,
           v_inv.currency, to_char(v_inv.total, 'FM999,999,999,999'), v_inv.due_at),
    'invoices', v_inv.id
  );

  insert into public.audit_log (actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id)
  values (auth.uid(), true, v_inv.company_id, 'invoice.send', 'invoices', p_invoice_id::text);

  return jsonb_build_object('status', 'ok', 'invoice_id', p_invoice_id);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_set_employee_attendee(p_employee_id uuid, p_is_attendee boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid := app.current_company_id();
  v_emp     public.employees%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengubah status ikut absen.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan.' using errcode = '45006';
  end if;

  update public.employees
     set is_attendee = coalesce(p_is_attendee, false)
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'employee.attendee', 'employees', v_emp.id::text,
    jsonb_build_object('is_attendee', coalesce(p_is_attendee, false), 'role', v_emp.role)
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'is_attendee', coalesce(p_is_attendee, false)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_set_employee_shift(p_employee_id uuid, p_shift_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company        uuid := app.current_company_id();
  v_role           app.member_role := app.current_role();
  v_me             uuid := app.current_employee_id();
  v_supervisor_dept uuid;
  v_emp            public.employees%rowtype;
  v_shift          public.shifts%rowtype;
  v_privileged     boolean;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null then
    raise exception 'Perusahaan tidak ditemukan.' using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  v_privileged := app.is_company_admin();

  if not v_privileged then
    if v_role <> 'supervisor' then
      raise exception 'Hanya admin perusahaan yang boleh mengatur jam kerja karyawan.'
        using errcode = '42501';
    end if;

    select e.department_id into v_supervisor_dept
    from public.employees e
    where e.id = v_me;

    if v_supervisor_dept is null or v_emp.department_id is null
       or v_emp.department_id <> v_supervisor_dept then
      raise exception 'Anda hanya boleh mengatur jadwal karyawan di divisi Anda.'
        using errcode = '42501';
    end if;
  end if;

  if p_shift_id is not null then
    select * into v_shift
    from public.shifts s
    where s.id = p_shift_id and s.company_id = v_company and s.is_active;

    if v_shift.id is null then
      raise exception 'Jam kerja tidak ditemukan atau sudah nonaktif.' using errcode = '45006';
    end if;
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set default_shift_id = p_shift_id,
         schedule_type    = case
                              when p_shift_id is null then schedule_type
                              when v_shift.is_default then 'regular'
                              else 'shift'
                            end
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.shift', 'employees', v_emp.id::text,
    jsonb_build_object(
      'shift_id', p_shift_id,
      'shift_name', case when p_shift_id is null then null else v_shift.name end,
      'scope', case when v_privileged then 'company' else 'division' end
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'shift_id', p_shift_id,
    'shift_name', case when p_shift_id is null then null else v_shift.name end,
    'start_time', case when p_shift_id is null then null else v_shift.start_time end,
    'end_time', case when p_shift_id is null then null else v_shift.end_time end
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_set_employee_status(p_employee_id uuid, p_employment_status text DEFAULT NULL::text, p_is_active boolean DEFAULT NULL::boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid := app.current_company_id();
  v_emp     public.employees%rowtype;
  v_status  text;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.can_manage_hr() then
    raise exception 'Hanya HR perusahaan ini yang boleh mengubah status karyawan.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  v_status := coalesce(p_employment_status, v_emp.employment_status);

  if v_status not in ('permanent', 'contract', 'probation', 'intern', 'resigned') then
    raise exception 'Status kepegawaian tidak dikenal.' using errcode = '22023';
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set employment_status = v_status,
         is_active = coalesce(p_is_active, is_active),
         resigned_at = case
                         when v_status = 'resigned' then coalesce(resigned_at, current_date)
                         else resigned_at
                       end
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.status', 'employees', v_emp.id::text,
    jsonb_build_object(
      'employment_status', v_status,
      'is_active', coalesce(p_is_active, v_emp.is_active),
      'note', nullif(btrim(coalesce(p_note, '')), '')
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'employment_status', v_status,
    'is_active', coalesce(p_is_active, v_emp.is_active)
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_set_payroll_period_status(p_period_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_period public.payroll_periods%rowtype;
begin
  select * into v_period
  from public.payroll_periods p
  where p.id = p_period_id
  for update;

  if not found then
    raise exception 'Periode gaji tidak ditemukan.' using errcode = '45006';
  end if;

  if not (v_period.company_id = app.current_company_id() and app.can_manage_hr()) then
    raise exception 'Hanya HR perusahaan ini yang boleh mengubah status periode gaji.'
      using errcode = '42501';
  end if;

  if p_status not in ('locked', 'paid') then
    raise exception 'Status periode hanya bisa diubah ke locked atau paid.' using errcode = '22023';
  end if;

  if p_status = 'locked' and v_period.status <> 'draft' then
    raise exception 'Periode % s.d. % berstatus %, bukan draft.',
      v_period.period_start, v_period.period_end, v_period.status using errcode = '45009';
  end if;

  if p_status = 'paid' and v_period.status <> 'locked' then
    raise exception 'Kunci periode dulu sebelum menandainya sudah dibayar.' using errcode = '45009';
  end if;

  if p_status = 'locked'
     and not exists (select 1 from public.payroll_items where period_id = p_period_id) then
    raise exception 'Periode belum dihitung. Jalankan rpc_generate_payroll lebih dulu.'
      using errcode = '45009';
  end if;

  update public.payroll_periods
     set status    = p_status,
         locked_at = case when p_status = 'locked' then now() else locked_at end,
         locked_by = case when p_status = 'locked' then auth.uid() else locked_by end
   where id = p_period_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_period.company_id, 'payroll.' || p_status,
    'payroll_periods', p_period_id::text,
    jsonb_build_object('from', v_period.status, 'to', p_status)
  );

  return jsonb_build_object('status', 'ok', 'period_id', p_period_id, 'period_status', p_status);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_skip_office(p_reason text, p_work_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp     uuid := app.current_employee_id();
  v_company uuid;
  v_tz      text;
  v_date    date;
  v_reason  text := nullif(btrim(coalesce(p_reason, '')), '');
  v_visits  integer;
begin
  if v_emp is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select e.company_id, coalesce(b.timezone, 'Asia/Jakarta')
    into v_company, v_tz
  from public.employees e
  left join public.branches b on b.id = e.branch_id
  where e.id = v_emp;

  v_date := coalesce(p_work_date, (now() at time zone v_tz)::date);

  if v_reason is null or length(v_reason) < 5 then
    raise exception 'Isi alasan dulu, minimal 5 huruf.' using errcode = '22023';
  end if;

  select count(*) into v_visits
  from public.visit_schedules vs
  where vs.employee_id = v_emp
    and vs.visit_date = v_date
    and vs.status in ('planned', 'in_progress');

  if v_visits = 0 then
    raise exception 'Tidak ada jadwal kunjungan hari itu. Absen kantor seperti biasa.'
      using errcode = '45013';
  end if;

  if exists (
    select 1 from public.attendance_days d
    where d.employee_id = v_emp and d.work_date = v_date
      and d.first_check_in_at is not null
  ) then
    raise exception 'Kamu sudah absen masuk hari ini.' using errcode = '45014';
  end if;

  insert into public.office_skip_log (company_id, employee_id, work_date, reason)
  values (v_company, v_emp, v_date, v_reason)
  on conflict (employee_id, work_date)
  do update set reason = excluded.reason, created_at = now();

  return jsonb_build_object('status', 'ok', 'work_date', v_date, 'reason', v_reason);
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_start_visit(p_client_event_id uuid, p_latitude double precision, p_longitude double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_client_name text DEFAULT NULL::text, p_client_address text DEFAULT NULL::text, p_purpose text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id     uuid;
  v_company_id uuid;
  v_day        public.attendance_days;
  v_seq        integer;
  v_visit_id   uuid;
  v_event_id   uuid;
  v_tz         text;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select company_id into v_company_id from public.employees where id = v_emp_id;

  select * into v_day
  from public.attendance_days
  where employee_id = v_emp_id
  order by work_date desc
  limit 1;

  if v_day.id is null then
    raise exception 'Lakukan absen masuk kantor terlebih dahulu.' using errcode = '45005';
  end if;

  select coalesce(c.timezone, 'Asia/Jakarta') into v_tz from public.companies c where c.id = v_company_id;
  if v_day.work_date <> (now() at time zone coalesce(v_tz, 'Asia/Jakarta'))::date then
    raise exception 'Belum ada absensi untuk hari ini.' using errcode = '45005';
  end if;

  if v_day.first_check_in_at is null then
    raise exception 'Absen masuk belum tercatat.' using errcode = '45005';
  end if;

  select coalesce(max(seq), 0) + 1 into v_seq
  from public.visits where attendance_day_id = v_day.id;

  insert into public.visits (
    company_id, employee_id, attendance_day_id, seq,
    client_name, client_address, purpose,
    latitude, longitude, accuracy_m, status, photo_path
  ) values (
    v_company_id, v_emp_id, v_day.id, v_seq,
    p_client_name, p_client_address, p_purpose,
    p_latitude, p_longitude, p_accuracy_m, 'ongoing', p_photo_path
  ) returning id into v_visit_id;

  insert into public.attendance_events (
    client_event_id, company_id, employee_id, attendance_day_id, branch_id,
    event_type, source, latitude, longitude, accuracy_m,
    photo_path, created_by
  ) values (
    p_client_event_id, v_company_id, v_emp_id, v_day.id, v_day.branch_id,
    'visit_in', 'mobile', p_latitude, p_longitude, p_accuracy_m,
    p_photo_path, auth.uid()
  )
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;

  return jsonb_build_object(
    'status', 'ok',
    'visit_id', v_visit_id,
    'seq', v_seq,
    'event_id', v_event_id,
    'client_name', p_client_name
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_submit_leave(p_leave_type_id uuid, p_start_date date, p_end_date date, p_reason text DEFAULT NULL::text, p_attachment_path text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id      uuid;
  v_company_id  uuid;
  v_approver    uuid;
  v_days        numeric(6, 2) := 0;
  v_cursor      date;
  v_year        integer := extract(year from p_start_date)::int;
  v_balance     public.leave_balances;
  v_request_id  uuid;
  v_emp_name    text;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  if p_end_date < p_start_date then
    raise exception 'Tanggal selesai tidak boleh sebelum tanggal mulai.' using errcode = '22023';
  end if;

  select company_id, full_name into v_company_id, v_emp_name
  from public.employees where id = v_emp_id;

  -- hanya hari kerja yang dihitung
  v_cursor := p_start_date;
  while v_cursor <= p_end_date loop
    if app.is_working_day(v_company_id, v_emp_id, v_cursor) then
      v_days := v_days + 1;
    end if;
    v_cursor := v_cursor + 1;
  end loop;

  if v_days <= 0 then
    raise exception 'Rentang tanggal yang dipilih tidak mengandung hari kerja.' using errcode = '22023';
  end if;

  v_balance := app.ensure_leave_balance(v_company_id, v_emp_id, p_leave_type_id, v_year);

  -- Kunci baris saldo. Tanpa ini, dua pengajuan yang dikirim hampir bersamaan
  -- sama-sama membaca saldo lama dan sama-sama lolos pemeriksaan, sehingga
  -- saldo bisa menjadi minus.
  select * into v_balance
  from public.leave_balances
  where id = v_balance.id
  for update;

  if v_balance.remaining_days < v_days then
    raise exception 'Sisa cuti tidak mencukupi: tersedia % hari, dibutuhkan % hari.',
      v_balance.remaining_days, v_days using errcode = '45007';
  end if;

  -- snapshot atasan: atasan langsung, lalu kepala divisi, lalu HR
  select coalesce(e.supervisor_id, d.head_employee_id) into v_approver
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_emp_id;

  if v_approver is null or v_approver = v_emp_id then
    select e2.id into v_approver
    from public.employees e2
    where e2.company_id = v_company_id
      and e2.is_active
      and e2.role in ('supervisor')
    order by (e2.role = 'supervisor') desc
    limit 1;
  end if;

  if v_approver is null then
    raise exception 'Belum ada atasan atau HR yang bisa menyetujui. Hubungi HR.' using errcode = '45008';
  end if;

  insert into public.leave_requests (
    company_id, employee_id, leave_type_id, approver_id,
    start_date, end_date, working_days, balance_year,
    reason, status, submitted_at, attachment_path
  ) values (
    v_company_id, v_emp_id, p_leave_type_id, v_approver,
    p_start_date, p_end_date, v_days, v_year,
    p_reason, 'pending', now(), p_attachment_path
  ) returning id into v_request_id;

  update public.leave_balances
     set pending_days = pending_days + v_days
   where id = v_balance.id;

  insert into public.leave_ledger (
    company_id, employee_id, leave_type_id, leave_request_id,
    balance_year, entry_type, days, note, created_by
  ) values (
    v_company_id, v_emp_id, p_leave_type_id, v_request_id,
    v_year, 'reserve', -v_days, 'Saldo ditahan saat pengajuan', auth.uid()
  );

  perform app.notify(
    v_company_id, 'user',
    (select user_id from public.employees where id = v_approver),
    'approval', 'Pengajuan cuti menunggu persetujuan',
    format('%s mengajukan cuti %s s.d. %s (%s hari kerja).', v_emp_name, p_start_date, p_end_date, v_days),
    'leave_requests', v_request_id
  );

  return jsonb_build_object(
    'status', 'ok',
    'leave_request_id', v_request_id,
    'working_days', v_days,
    'approver_id', v_approver,
    'remaining_days', v_balance.remaining_days - v_days
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_submit_overtime(p_work_date date, p_planned_minutes integer, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id       uuid;
  v_company_id   uuid;
  v_dept_id      uuid;
  v_approver     uuid;
  v_approver_usr uuid;
  v_emp_name     text;
  v_request_id   uuid;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  if p_work_date is null then
    raise exception 'Tanggal kerja wajib diisi.' using errcode = '22023';
  end if;
  if p_planned_minutes is null or p_planned_minutes <= 0 then
    raise exception 'Durasi lembur harus lebih dari 0 menit.' using errcode = '22023';
  end if;

  select company_id, full_name, department_id into v_company_id, v_emp_name, v_dept_id
  from public.employees where id = v_emp_id;

  select coalesce(e.supervisor_id, d.head_employee_id) into v_approver
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_emp_id;

  if v_approver is not null then
    select user_id into v_approver_usr from public.employees where id = v_approver;
  end if;

  if v_approver is null or v_approver = v_emp_id or v_approver_usr is null then
    select e2.id into v_approver
    from public.employees e2
    where e2.company_id = v_company_id
      and e2.is_active
      and e2.role = 'supervisor'
      and e2.user_id is not null
      and e2.id <> v_emp_id
    order by (e2.department_id = v_dept_id) desc, e2.full_name
    limit 1;
    if v_approver is not null then
      select user_id into v_approver_usr from public.employees where id = v_approver;
    else
      v_approver_usr := null;
    end if;
  end if;

  if v_approver is null then
    raise exception 'Belum ada atasan atau HR yang bisa menyetujui. Hubungi HR.' using errcode = '45008';
  end if;

  insert into public.overtime_requests (
    company_id, employee_id, approver_id,
    work_date, planned_minutes, reason, status, created_by
  ) values (
    v_company_id, v_emp_id, v_approver,
    p_work_date, p_planned_minutes, p_reason, 'pending', auth.uid()
  ) returning id into v_request_id;

  if v_approver_usr is not null then
    perform app.notify(
      v_company_id, 'user', v_approver_usr,
      'approval', 'Pengajuan lembur menunggu persetujuan',
      format('%s mengajukan lembur %s menit pada %s.', v_emp_name, p_planned_minutes, p_work_date),
      'overtime_requests', v_request_id
    );
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'overtime_request_id', v_request_id,
    'approver_id', v_approver
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_transfer_branch(p_employee_id uuid, p_branch_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_company uuid := app.current_company_id();
  v_emp     public.employees%rowtype;
  v_branch  public.branches%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.can_manage_hr() then
    raise exception 'Hanya HR perusahaan ini yang boleh memindahkan cabang karyawan.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  select * into v_branch
  from public.branches b
  where b.id = p_branch_id and b.company_id = v_company and b.is_active;

  if v_branch.id is null then
    raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  if v_emp.branch_id = v_branch.id then
    return jsonb_build_object('status', 'unchanged', 'employee_id', v_emp.id, 'branch_id', v_branch.id);
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set branch_id = v_branch.id
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.transfer', 'employees', v_emp.id::text,
    jsonb_build_object(
      'from_branch', v_emp.branch_id,
      'to_branch', v_branch.id,
      'note', nullif(btrim(coalesce(p_note, '')), '')
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'branch_id', v_branch.id,
    'branch_name', v_branch.name
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_verify_invite(p_code text, p_email text DEFAULT NULL::text, p_ip_hash text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_code_hash text;
  v_email     text := lower(btrim(coalesce(p_email, '')));
  v_failures  integer;
  v_inv       record;
begin
  -- Fungsi ini dirancang untuk server (service_role). auth.uid() terisi hanya
  -- bila dipanggil dengan JWT pengguna, dan itu tidak diizinkan.
  if auth.uid() is not null then
    raise exception 'Fungsi ini hanya boleh dipanggil server.' using errcode = '42501';
  end if;

  -- Kode salah TIDAK dilempar sebagai exception, melainkan dikembalikan sebagai
  -- status. Alasannya: exception di PL/pgSQL membatalkan seluruh blok, termasuk
  -- catatan percobaan yang baru saja ditulis. Kalau dilempar, pembatas 8
  -- percobaan tidak pernah menghitung apa pun.
  if p_code is null or p_code !~ '^[0-9]{6}$' then
    return jsonb_build_object(
      'status', 'rejected', 'code', 45006,
      'message', 'Kode aktivasi terdiri dari 6 angka.'
    );
  end if;

  -- Bersihkan jejak lama supaya tabel tidak tumbuh tanpa batas.
  delete from public.activation_attempts where created_at < now() - interval '7 days';

  select count(*) into v_failures
  from public.activation_attempts a
  where not a.succeeded
    and a.created_at > now() - interval '15 minutes'
    and (
      (v_email <> '' and lower(a.email) = v_email)
      or (p_ip_hash is not null and a.ip_hash = p_ip_hash)
    );

  if v_failures >= 8 then
    return jsonb_build_object(
      'status', 'rejected', 'code', 45009,
      'message', 'Terlalu banyak percobaan kode. Tunggu 15 menit lalu coba lagi.'
    );
  end if;

  v_code_hash := encode(sha256(convert_to(p_code, 'UTF8')), 'hex');

  select
    i.id                as invite_id,
    i.expires_at,
    i.employee_id,
    e.full_name,
    e.phone             as employee_phone,
    e.email             as employee_email,
    e.user_id           as employee_user_id,
    e.is_active         as employee_is_active,
    e.employment_status,
    e.role,
    e.company_id,
    c.name              as company_name,
    c.status            as company_status
    into v_inv
  from public.employee_invites i
  join public.employees e on e.id = i.employee_id
  join public.companies c on c.id = i.company_id
  where i.code_hash = v_code_hash
    and i.used_at is null
    and i.revoked_at is null;

  if v_inv.invite_id is null or v_inv.expires_at <= now() then
    insert into public.activation_attempts (email, ip_hash, code_hash, succeeded)
    values (nullif(v_email, ''), p_ip_hash, v_code_hash, false);

    return jsonb_build_object(
      'status', 'rejected', 'code', 45006,
      'message', 'Kode aktivasi tidak cocok, sudah kedaluwarsa, atau sudah dipakai.'
    );
  end if;

  if not v_inv.employee_is_active or v_inv.employment_status = 'resigned' then
    return jsonb_build_object(
      'status', 'rejected', 'code', 45009,
      'message', 'Data karyawan ini sudah tidak aktif. Hubungi HR.'
    );
  end if;

  if v_inv.employee_user_id is not null then
    return jsonb_build_object(
      'status', 'rejected', 'code', 45009,
      'message', 'Karyawan ini sudah punya akun. Masuk lewat halaman Masuk.'
    );
  end if;

  if v_inv.company_status in ('suspended', 'closed') then
    return jsonb_build_object(
      'status', 'rejected', 'code', 45011,
      'message', 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
    );
  end if;

  insert into public.activation_attempts (email, ip_hash, code_hash, succeeded)
  values (nullif(v_email, ''), p_ip_hash, v_code_hash, true);

  return jsonb_build_object(
    'status', 'ok',
    'invite_id', v_inv.invite_id,
    'employee_id', v_inv.employee_id,
    'company_id', v_inv.company_id,
    'company_name', v_inv.company_name,
    'full_name', v_inv.full_name,
    'phone', v_inv.employee_phone,
    'email', coalesce(v_inv.employee_email, nullif(v_email, '')),
    'role', v_inv.role,
    'expires_at', v_inv.expires_at
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_verify_payment(p_payment_id uuid, p_verified boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_pay     public.payments;
  v_inv     public.invoices;
  v_paid    numeric(14, 2);
begin
  if not app.is_superadmin() then
    raise exception 'Hanya superadmin platform yang boleh memverifikasi pembayaran.' using errcode = '42501';
  end if;

  select * into v_pay from public.payments where id = p_payment_id for update;
  if v_pay.id is null then
    raise exception 'Pembayaran tidak ditemukan.' using errcode = '45006';
  end if;
  if v_pay.status <> 'pending_verification' then
    raise exception 'Pembayaran ini sudah diverifikasi.' using errcode = '45009';
  end if;

  update public.payments
     set status = case when p_verified then 'verified'::app.payment_status
                       else 'rejected'::app.payment_status end,
         verified_by = auth.uid(),
         verified_at = now(),
         paid_at = case when p_verified then now() else null end,
         note = p_note
   where id = p_payment_id;

  if p_verified then
    select * into v_inv from public.invoices where id = v_pay.invoice_id;

    select coalesce(sum(p.amount), 0) into v_paid
    from public.payments p
    where p.invoice_id = v_pay.invoice_id and p.status = 'verified';

    if v_paid >= v_inv.total then
      update public.invoices set status = 'paid', paid_at = now() where id = v_inv.id;

      perform app.notify(
        v_inv.company_id, 'supervisor', null, 'invoice',
        format('Pembayaran invoice %s diterima', v_inv.invoice_number),
        format('Terima kasih. Pembayaran sebesar %s %s telah diverifikasi.',
               v_inv.currency, to_char(v_pay.amount, 'FM999,999,999,999')),
        'invoices', v_inv.id
      );
    end if;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'payment_id', p_payment_id,
    'verified', p_verified,
    'invoice_paid_total', v_paid
  );
end;
$function$;


CREATE OR REPLACE FUNCTION public.rpc_visit_punch(p_visit_schedule_id uuid, p_event_type app.event_type, p_client_event_id uuid, p_credential_id uuid DEFAULT NULL::uuid, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_activity_notes text DEFAULT NULL::text, p_client_occurred_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$;
declare
  v_emp_id uuid;
  v_company_id uuid;
  v_visit public.visit_schedules%rowtype;
  v_va public.visit_attendance%rowtype;
  v_occurred timestamptz := coalesce(p_client_occurred_at, now());
  v_tz text := 'Asia/Jakarta';
  v_work_date date;
  v_local timestamp;
  v_shift_id uuid;
  v_shift public.shifts%rowtype;
  v_policy public.attendance_policies%rowtype;
  v_branch public.branches%rowtype;
  v_day public.attendance_days;
  v_day_id uuid;
  v_distance double precision;
  v_inside boolean := false;
  v_biometric boolean := false;
  v_late integer := 0;
  v_ot integer := 0;
  v_event_id uuid;
  v_sched_start timestamptz;
  v_late_ref timestamptz;
  v_sched_end timestamptz;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode='42501';
  end if;
  select company_id into v_company_id from public.employees where id = v_emp_id;

  select * into v_visit from public.visit_schedules where id = p_visit_schedule_id;
  if not found or v_visit.employee_id <> v_emp_id then
    raise exception 'Jadwal kunjungan tidak ditemukan.' using errcode='42501';
  end if;
  if v_visit.status not in ('planned','in_progress') then
    raise exception 'Kunjungan ini sudah selesai atau dibatalkan.' using errcode='22023';
  end if;

  -- idempotency
  select id into v_event_id from public.attendance_events where employee_id=v_emp_id and client_event_id=p_client_event_id;
  if v_event_id is not null then
    return jsonb_build_object('status','duplicate','event_id',v_event_id);
  end if;

  v_local := v_occurred at time zone v_tz;
  v_work_date := v_local::date;

  -- biometric
  if p_credential_id is not null then
    v_biometric := exists (select 1 from public.webauthn_credentials w where w.id=p_credential_id and w.employee_id=v_emp_id and w.revoked_at is null);
    if v_biometric then update public.webauthn_credentials set last_used_at=now() where id=p_credential_id; end if;
  end if;
  select * into v_policy from public.attendance_policies ap where ap.company_id=v_company_id and ap.effective_from <= v_work_date and (ap.effective_to is null or ap.effective_to >= v_work_date) order by ap.effective_from desc limit 1;
  if coalesce(v_policy.require_biometric,true) and not v_biometric then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid.' using errcode='45004';
  end if;

  -- geofence against visit location
  if p_latitude is not null and p_longitude is not null then
    v_distance := app.haversine_m(p_latitude,p_longitude,v_visit.latitude,v_visit.longitude);
    v_inside := v_distance <= v_visit.radius_m;
  end if;
  if not coalesce(v_inside,false) then
    raise exception 'Absen ditolak: Anda berada %.0f meter dari lokasi kunjungan (maksimal % meter).', round(coalesce(v_distance,0)), v_visit.radius_m using errcode='45002';
  end if;

  -- shift for the day
  select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
  from public.employees e left join public.shift_assignments sa on sa.employee_id=e.id and sa.work_date=v_work_date
  where e.id=v_emp_id;
  if v_shift_id is not null then
    select * into v_shift from public.shifts where id=v_shift_id;
    if coalesce(v_shift.crosses_midnight,false) and v_local::time < v_shift.end_time then
      v_work_date := v_work_date - 1;
      select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
      from public.employees e left join public.shift_assignments sa on sa.employee_id=e.id and sa.work_date=v_work_date
      where e.id=v_emp_id;
      if v_shift_id is not null then select * into v_shift from public.shifts where id=v_shift_id; end if;
    end if;
  end if;
  if v_shift.id is not null then
    v_sched_start := (v_work_date + v_shift.start_time) at time zone v_tz;
    v_sched_end := (v_work_date + v_shift.end_time + case when v_shift.crosses_midnight then interval '1 day' else interval '0 day' end) at time zone v_tz;
  end if;

  -- ensure attendance_day exists (aggregate daily)
  insert into public.attendance_days (company_id, employee_id, branch_id, work_date, shift_id, scheduled_start, scheduled_end, policy_id)
  values (v_company_id, v_emp_id, (select branch_id from public.employees where id=v_emp_id), v_work_date, v_shift_id, v_sched_start, v_sched_end, v_policy.id)
  on conflict (employee_id, work_date) do update
    set scheduled_start = coalesce(public.attendance_days.scheduled_start, excluded.scheduled_start),
        scheduled_end = coalesce(public.attendance_days.scheduled_end, excluded.scheduled_end),
        policy_id = coalesce(public.attendance_days.policy_id, excluded.policy_id)
  returning id into v_day_id;
  select * into v_day from public.attendance_days where id=v_day_id for update;

  -- insert audit event
  insert into public.attendance_events (client_event_id, company_id, employee_id, attendance_day_id, branch_id, event_type, source, occurred_at, client_occurred_at, latitude, longitude, accuracy_m, distance_m, is_inside_geofence, webauthn_credential_id, webauthn_verified, notes, created_by, visit_schedule_id)
  values (p_client_event_id, v_company_id, v_emp_id, v_day_id, (select branch_id from public.employees where id=v_emp_id), p_event_type, 'mobile', v_occurred, p_client_occurred_at, p_latitude, p_longitude, p_accuracy_m, v_distance, true, p_credential_id, v_biometric, p_activity_notes, auth.uid(), p_visit_schedule_id)
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;
  if v_event_id is null then
    select id into v_event_id from public.attendance_events where employee_id=v_emp_id and client_event_id=p_client_event_id;
    return jsonb_build_object('status','duplicate','event_id',v_event_id);
  end if;

  -- upsert visit_attendance
  select * into v_va from public.visit_attendance where visit_schedule_id = p_visit_schedule_id;
  if not found then
    insert into public.visit_attendance (visit_schedule_id, employee_id, company_id, check_in_at, check_out_at, activity_notes)
    values (p_visit_schedule_id, v_emp_id, v_company_id,
      case when p_event_type='check_in' then v_occurred else null end,
      case when p_event_type='check_out' then v_occurred else null end,
      p_activity_notes)
    returning * into v_va;
  else
    if p_event_type='check_in' then
      update public.visit_attendance set check_in_at = coalesce(check_in_at, v_occurred), activity_notes = coalesce(p_activity_notes, activity_notes), updated_at=now() where id=v_va.id returning * into v_va;
    else
      update public.visit_attendance set check_out_at = v_occurred, activity_notes = coalesce(p_activity_notes, activity_notes), updated_at=now() where id=v_va.id returning * into v_va;
    end if;
  end if;

  -- update visit status
  if p_event_type='check_in' then
    update public.visit_schedules set status='in_progress', updated_at=now() where id=p_visit_schedule_id and status='planned';
  else
    update public.visit_schedules set status='completed', updated_at=now() where id=p_visit_schedule_id;
  end if;

  -- update daily aggregate
  if p_event_type='check_in' then
    if v_day.first_check_in_at is null then
      v_late := 0;
      v_late_ref := app.day_late_start(v_emp_id, v_work_date, v_sched_start);
      if v_late_ref is not null then
        v_late := greatest(0, ceil(extract(epoch from (v_occurred - v_late_ref))/60)::int - coalesce(v_shift.late_tolerance_minutes, v_policy.late_grace_minutes,0));
      end if;
      update public.attendance_days set first_check_in_at = coalesce(first_check_in_at, v_occurred), late_minutes = greatest(late_minutes, v_late), day_status = case when v_late>0 then 'late'::app.day_status else 'present'::app.day_status end where id=v_day_id;
    end if;
  else
    if v_day.first_check_in_at is null then
      raise exception 'Belum ada absen masuk hari ini. Absen masuk lebih dulu.' using errcode='45009';
    end if;
    if v_sched_end is not null and v_occurred > v_sched_end then
      v_ot := ceil(extract(epoch from (v_occurred - v_sched_end))/60)::int;
    end if;
    update public.attendance_days set last_check_out_at = v_occurred, overtime_minutes = greatest(overtime_minutes, greatest(coalesce(v_ot,0),0)), worked_minutes = greatest(0, (extract(epoch from (v_occurred - coalesce(first_check_in_at,v_occurred)))/60)::int - coalesce(v_shift.break_minutes,0)) where id=v_day_id;
  end if;

  return jsonb_build_object(
    'status','ok',
    'event_id',v_event_id,
    'visit_attendance_id',v_va.id,
    'visit_schedule_id',p_visit_schedule_id,
    'occurred_at',v_occurred,
    'distance_m',v_distance,
    'is_inside_geofence',true,
    'late_minutes',v_late,
    'overtime_minutes',v_ot
  );
end;
$function$;

-- =====================================================================
-- Trigger
-- =====================================================================

CREATE TRIGGER trg_attendance_days_attendee BEFORE INSERT ON public.attendance_days FOR EACH ROW EXECUTE FUNCTION app.block_non_attendee_punch();
CREATE TRIGGER trg_attendance_days_closed BEFORE UPDATE ON public.attendance_days FOR EACH ROW EXECUTE FUNCTION app.guard_closed_attendance_day();
CREATE TRIGGER trg_attendance_days_updated BEFORE UPDATE ON public.attendance_days FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_attendance_events_attendee BEFORE INSERT ON public.attendance_events FOR EACH ROW EXECUTE FUNCTION app.block_non_attendee_punch();
CREATE TRIGGER trg_attendance_events_biometric BEFORE INSERT ON public.attendance_events FOR EACH ROW EXECUTE FUNCTION app.require_fresh_assertion();
CREATE TRIGGER trg_attendance_events_immutable BEFORE DELETE OR UPDATE ON public.attendance_events FOR EACH ROW EXECUTE FUNCTION app.guard_attendance_event();
CREATE TRIGGER trg_attendance_policies_updated BEFORE UPDATE ON public.attendance_policies FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_branches_updated BEFORE UPDATE ON public.branches FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_companies_seed_shifts AFTER INSERT ON public.companies FOR EACH ROW EXECUTE FUNCTION app.seed_shift_templates_on_company();
CREATE TRIGGER trg_companies_updated BEFORE UPDATE ON public.companies FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_departments_supervisor_sync AFTER UPDATE OF head_employee_id ON public.departments FOR EACH ROW EXECUTE FUNCTION app.after_department_head_change();
CREATE TRIGGER trg_departments_updated BEFORE UPDATE ON public.departments FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_compensations_updated BEFORE UPDATE ON public.employee_compensations FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_employees_attendee_default BEFORE INSERT OR UPDATE OF role, is_attendee ON public.employees FOR EACH ROW EXECUTE FUNCTION app.default_attendee_flag();
CREATE TRIGGER trg_employees_guard BEFORE INSERT OR UPDATE ON public.employees FOR EACH ROW EXECUTE FUNCTION app.guard_employee_write();
CREATE TRIGGER trg_employees_supervisor_auto BEFORE INSERT OR UPDATE OF department_id, role ON public.employees FOR EACH ROW EXECUTE FUNCTION app.set_employee_supervisor();
CREATE TRIGGER trg_employees_supervisor_sync AFTER INSERT OR UPDATE OF department_id, role, is_active ON public.employees FOR EACH ROW EXECUTE FUNCTION app.after_employee_department_change();
CREATE TRIGGER trg_employees_updated BEFORE UPDATE ON public.employees FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_invoices_overlap BEFORE INSERT OR UPDATE OF period_start, period_end, status ON public.invoices FOR EACH ROW EXECUTE FUNCTION app.guard_invoice_overlap();
CREATE TRIGGER trg_invoices_updated BEFORE UPDATE ON public.invoices FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_leave_balances_updated BEFORE UPDATE ON public.leave_balances FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_leave_policies_updated BEFORE UPDATE ON public.leave_policies FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_leave_requests_division_guard BEFORE UPDATE ON public.leave_requests FOR EACH ROW EXECUTE FUNCTION app.guard_division_decision();
CREATE TRIGGER trg_leave_requests_updated BEFORE UPDATE ON public.leave_requests FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_leave_types_updated BEFORE UPDATE ON public.leave_types FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_overtime_requests_division_guard BEFORE UPDATE ON public.overtime_requests FOR EACH ROW EXECUTE FUNCTION app.guard_division_decision();
CREATE TRIGGER trg_overtime_requests_updated BEFORE UPDATE ON public.overtime_requests FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_overtime_rules_updated BEFORE UPDATE ON public.overtime_rules FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_payroll_items_guard BEFORE INSERT OR DELETE OR UPDATE ON public.payroll_items FOR EACH ROW EXECUTE FUNCTION app.guard_locked_payroll_item();
CREATE TRIGGER trg_payroll_periods_guard BEFORE DELETE OR UPDATE ON public.payroll_periods FOR EACH ROW EXECUTE FUNCTION app.guard_locked_payroll_period();
CREATE TRIGGER trg_payroll_periods_overlap BEFORE INSERT OR UPDATE OF period_start, period_end ON public.payroll_periods FOR EACH ROW EXECUTE FUNCTION app.guard_payroll_period_overlap();
CREATE TRIGGER trg_payroll_periods_updated BEFORE UPDATE ON public.payroll_periods FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_plans_updated BEFORE UPDATE ON public.plans FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_shifts_updated BEFORE UPDATE ON public.shifts FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_subscriptions_updated BEFORE UPDATE ON public.subscriptions FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();
CREATE TRIGGER trg_visits_updated BEFORE UPDATE ON public.visits FOR EACH ROW EXECUTE FUNCTION app.set_updated_at();

-- =====================================================================
-- Kebijakan RLS
-- =====================================================================

CREATE POLICY attendance_days_select ON public.attendance_days AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY attendance_events_select ON public.attendance_events AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY attendance_policies_admin_write ON public.attendance_policies AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY attendance_policies_select ON public.attendance_policies AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY audit_log_select ON public.audit_log AS PERMISSIVE FOR SELECT TO authenticated USING (app.is_superadmin());
CREATE POLICY branches_admin_write ON public.branches AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY branches_select ON public.branches AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) OR app.is_superadmin()));
CREATE POLICY companies_insert ON public.companies AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY companies_select ON public.companies AS PERMISSIVE FOR SELECT TO authenticated USING (((id = app.current_company_id()) OR app.is_superadmin()));
CREATE POLICY companies_update ON public.companies AS PERMISSIVE FOR UPDATE TO authenticated USING (((id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY departments_admin_write ON public.departments AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY departments_select ON public.departments AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY compensations_admin_insert ON public.employee_compensations AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY compensations_admin_update ON public.employee_compensations AS PERMISSIVE FOR UPDATE TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY compensations_select ON public.employee_compensations AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY employee_invites_select ON public.employee_invites AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) AND app.sees_all_employees()));
CREATE POLICY employees_select ON public.employees AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(id));
CREATE POLICY employees_write_insert ON public.employees AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((company_id = app.current_company_id()) AND app.can_manage_hr()));
CREATE POLICY employees_write_update ON public.employees AS PERMISSIVE FOR UPDATE TO authenticated USING (((company_id = app.current_company_id()) AND app.can_manage_hr())) WITH CHECK (((company_id = app.current_company_id()) AND app.can_manage_hr()));
CREATE POLICY holidays_admin_write ON public.holidays AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY holidays_select ON public.holidays AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY invoice_items_delete ON public.invoice_items AS PERMISSIVE FOR DELETE TO authenticated USING (app.is_superadmin());
CREATE POLICY invoice_items_insert ON public.invoice_items AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY invoice_items_select ON public.invoice_items AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM invoices i
  WHERE ((i.id = invoice_items.invoice_id) AND (((i.company_id = app.current_company_id()) AND app.is_company_admin()) OR app.is_superadmin())))));
CREATE POLICY invoice_items_update ON public.invoice_items AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY invoices_delete ON public.invoices AS PERMISSIVE FOR DELETE TO authenticated USING (app.is_superadmin());
CREATE POLICY invoices_insert ON public.invoices AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY invoices_select ON public.invoices AS PERMISSIVE FOR SELECT TO authenticated USING ((((company_id = app.current_company_id()) AND app.is_company_admin()) OR app.is_superadmin()));
CREATE POLICY invoices_update ON public.invoices AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY leave_balances_admin_insert ON public.leave_balances AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY leave_balances_admin_update ON public.leave_balances AS PERMISSIVE FOR UPDATE TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY leave_balances_select ON public.leave_balances AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY leave_ledger_select ON public.leave_ledger AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY leave_policies_admin_write ON public.leave_policies AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY leave_policies_select ON public.leave_policies AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY leave_requests_select ON public.leave_requests AS PERMISSIVE FOR SELECT TO authenticated USING (((employee_id = app.current_employee_id()) OR (approver_id = app.current_employee_id()) OR app.can_view_employee(employee_id)));
CREATE POLICY leave_types_admin_write ON public.leave_types AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY leave_types_select ON public.leave_types AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY notification_reads_delete ON public.notification_reads AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));
CREATE POLICY notification_reads_insert ON public.notification_reads AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));
CREATE POLICY notification_reads_select ON public.notification_reads AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = auth.uid()));
CREATE POLICY notifications_delete ON public.notifications AS PERMISSIVE FOR DELETE TO authenticated USING ((app.is_superadmin() OR ((company_id = app.current_company_id()) AND app.is_company_admin())));
CREATE POLICY notifications_insert ON public.notifications AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((app.is_superadmin() OR ((company_id = app.current_company_id()) AND app.can_manage_hr())));
CREATE POLICY notifications_select ON public.notifications AS PERMISSIVE FOR SELECT TO authenticated USING ((app.is_superadmin() OR ((company_id = app.current_company_id()) AND ((audience = 'all'::text) OR ((audience = 'company_admin'::text) AND app.can_manage_hr()) OR ((audience = 'user'::text) AND (user_id = auth.uid())))) OR ((company_id IS NULL) AND (audience = 'all'::text))));
CREATE POLICY office_skip_select ON public.office_skip_log AS PERMISSIVE FOR SELECT TO public USING (((company_id = app.current_company_id()) AND ((employee_id = app.current_employee_id()) OR app.is_company_admin() OR app.is_hr_supervisor())));
CREATE POLICY overtime_calculations_select ON public.overtime_calculations AS PERMISSIVE FOR SELECT TO authenticated USING (((employee_id = app.current_employee_id()) OR app.can_view_employee(employee_id)));
CREATE POLICY overtime_requests_select ON public.overtime_requests AS PERMISSIVE FOR SELECT TO authenticated USING (((employee_id = app.current_employee_id()) OR (approver_id = app.current_employee_id()) OR app.can_view_employee(employee_id)));
CREATE POLICY overtime_rules_admin_write ON public.overtime_rules AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY overtime_rules_select ON public.overtime_rules AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY payments_select ON public.payments AS PERMISSIVE FOR SELECT TO authenticated USING ((((company_id = app.current_company_id()) AND app.is_company_admin()) OR app.is_superadmin()));
CREATE POLICY payroll_items_select ON public.payroll_items AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) AND app.can_view_employee(employee_id)));
CREATE POLICY payroll_periods_delete_draft ON public.payroll_periods AS PERMISSIVE FOR DELETE TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin() AND (status = 'draft'::text)));
CREATE POLICY payroll_periods_select ON public.payroll_periods AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) AND app.sees_all_employees()));
CREATE POLICY plans_delete ON public.plans AS PERMISSIVE FOR DELETE TO authenticated USING (app.is_superadmin());
CREATE POLICY plans_insert ON public.plans AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY plans_select ON public.plans AS PERMISSIVE FOR SELECT TO anon, authenticated USING ((is_active OR app.is_superadmin()));
CREATE POLICY plans_update ON public.plans AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY platform_admins_delete ON public.platform_admins AS PERMISSIVE FOR DELETE TO authenticated USING (app.is_superadmin());
CREATE POLICY platform_admins_insert ON public.platform_admins AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY platform_admins_select ON public.platform_admins AS PERMISSIVE FOR SELECT TO authenticated USING ((app.is_superadmin() OR (user_id = auth.uid())));
CREATE POLICY platform_admins_update ON public.platform_admins AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY platform_settings_insert ON public.platform_settings AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY platform_settings_select ON public.platform_settings AS PERMISSIVE FOR SELECT TO authenticated USING (app.is_superadmin());
CREATE POLICY platform_settings_update ON public.platform_settings AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY shift_assignments_delete ON public.shift_assignments AS PERMISSIVE FOR DELETE TO authenticated USING (((company_id = app.current_company_id()) AND (app."current_role"() = ANY (ARRAY['supervisor'::app.member_role, 'company_admin'::app.member_role])) AND app.can_view_employee(employee_id)));
CREATE POLICY shift_assignments_insert ON public.shift_assignments AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((company_id = app.current_company_id()) AND (app."current_role"() = ANY (ARRAY['supervisor'::app.member_role, 'company_admin'::app.member_role])) AND app.can_view_employee(employee_id)));
CREATE POLICY shift_assignments_select ON public.shift_assignments AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) AND app.can_view_employee(employee_id)));
CREATE POLICY shift_assignments_update ON public.shift_assignments AS PERMISSIVE FOR UPDATE TO authenticated USING (((company_id = app.current_company_id()) AND (app."current_role"() = ANY (ARRAY['supervisor'::app.member_role, 'company_admin'::app.member_role])) AND app.can_view_employee(employee_id))) WITH CHECK (((company_id = app.current_company_id()) AND (app."current_role"() = ANY (ARRAY['supervisor'::app.member_role, 'company_admin'::app.member_role])) AND app.can_view_employee(employee_id)));
CREATE POLICY shifts_admin_write ON public.shifts AS PERMISSIVE FOR ALL TO authenticated USING (((company_id = app.current_company_id()) AND app.is_company_admin())) WITH CHECK (((company_id = app.current_company_id()) AND app.is_company_admin()));
CREATE POLICY shifts_select ON public.shifts AS PERMISSIVE FOR SELECT TO authenticated USING ((company_id = app.current_company_id()));
CREATE POLICY subscriptions_delete ON public.subscriptions AS PERMISSIVE FOR DELETE TO authenticated USING (app.is_superadmin());
CREATE POLICY subscriptions_insert ON public.subscriptions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (app.is_superadmin());
CREATE POLICY subscriptions_select ON public.subscriptions AS PERMISSIVE FOR SELECT TO authenticated USING ((((company_id = app.current_company_id()) AND app.is_company_admin()) OR app.is_superadmin()));
CREATE POLICY subscriptions_update ON public.subscriptions AS PERMISSIVE FOR UPDATE TO authenticated USING (app.is_superadmin()) WITH CHECK (app.is_superadmin());
CREATE POLICY visit_attendance_insert ON public.visit_attendance AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((company_id = app.current_company_id()) AND (employee_id = app.current_employee_id())));
CREATE POLICY visit_attendance_select ON public.visit_attendance AS PERMISSIVE FOR SELECT TO authenticated USING (((company_id = app.current_company_id()) AND ((employee_id = app.current_employee_id()) OR app.is_company_admin() OR app.is_hr_supervisor())));
CREATE POLICY visit_attendance_update ON public.visit_attendance AS PERMISSIVE FOR UPDATE TO authenticated USING (((company_id = app.current_company_id()) AND (employee_id = app.current_employee_id()))) WITH CHECK (((company_id = app.current_company_id()) AND (employee_id = app.current_employee_id())));
CREATE POLICY visit_schedules_select ON public.visit_schedules AS PERMISSIVE FOR SELECT TO public USING (((company_id = app.current_company_id()) OR app.is_superadmin()));
CREATE POLICY visit_schedules_write ON public.visit_schedules AS PERMISSIVE FOR ALL TO public USING (((company_id = app.current_company_id()) AND (app.is_company_admin() OR app.is_hr_supervisor()))) WITH CHECK (((company_id = app.current_company_id()) AND (app.is_company_admin() OR app.is_hr_supervisor())));
CREATE POLICY visits_select ON public.visits AS PERMISSIVE FOR SELECT TO authenticated USING (app.can_view_employee(employee_id));
CREATE POLICY webauthn_delete ON public.webauthn_credentials AS PERMISSIVE FOR DELETE TO authenticated USING (app.sees_all_employees());
CREATE POLICY webauthn_insert ON public.webauthn_credentials AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((employee_id = app.current_employee_id()));
CREATE POLICY webauthn_select ON public.webauthn_credentials AS PERMISSIVE FOR SELECT TO authenticated USING (((employee_id = app.current_employee_id()) OR app.sees_all_employees()));
CREATE POLICY webauthn_update ON public.webauthn_credentials AS PERMISSIVE FOR UPDATE TO authenticated USING (((employee_id = app.current_employee_id()) OR app.sees_all_employees())) WITH CHECK (((employee_id = app.current_employee_id()) OR app.sees_all_employees()));

-- =====================================================================
-- Hak akses dasar (peran bawaan Supabase)
-- =====================================================================

GRANT USAGE ON SCHEMA public, app TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA app TO anon, authenticated, service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated, service_role;
