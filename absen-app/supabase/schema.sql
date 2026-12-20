-- HariKerja - struktur tabel database (skema publik)
-- Diambil dari database Supabase live pada 2026-12-20.
-- Cara pakai: jalankan di Supabase SQL Editor atau psql pada proyek Supabase baru.
-- Catatan: file ini hanya berisi tipe, tabel, batasan, dan indeks.
-- Fungsi RPC, trigger, dan kebijakan RLS belum disertakan.
-- Skema auth (tabel auth.users) sudah tersedia di Supabase.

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
-- Hak akses dasar (peran bawaan Supabase)
-- =====================================================================

GRANT USAGE ON SCHEMA public, app TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA app TO anon, authenticated, service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated, service_role;
