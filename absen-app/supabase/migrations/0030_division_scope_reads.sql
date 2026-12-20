-- ============================================================
-- 0030_division_scope_reads.sql
-- Pembatasan divisi di server (RLS + penjaga keputusan).
--
-- Aturan:
--   - hr_admin dan supervisor divisi HR : lingkup seluruh perusahaan.
--   - supervisor divisi lain            : hanya divisi sendiri.
--   - karyawan biasa                    : hanya dirinya, bawahan langsung,
--                                         atau divisi yang ia pimpin.
--
-- Divisi HR dikenali dari nama atau kode divisi yang memuat HR, HRD, SDM,
-- "Human Resource", atau "Sumber Daya" (sama dengan aturan di frontend).
-- Aman dijalankan ulang.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1. Helper lingkup divisi
-- ------------------------------------------------------------
create or replace function app.is_hr_department(p_department uuid)
returns boolean
language sql
stable
security definer
set search_path = 'public', 'pg_temp'
as $$
  select exists (
    select 1
    from public.departments d
    where d.id = p_department
      and d.company_id = app.current_company_id()
      and lower(d.name || ' ' || coalesce(d.code, ''))
          ~ '(^|[^a-z])(hr|hrd|sdm)([^a-z]|$)|human[[:space:]]*resource|sumber[[:space:]]*daya'
  );
$$;

comment on function app.is_hr_department(uuid) is
  'True bila divisi ini adalah divisi HR (nama atau kode memuat HR/HRD/SDM).';

create or replace function app.is_hr_supervisor()
returns boolean
language sql
stable
security definer
set search_path = 'public', 'pg_temp'
as $$
  select app.current_role() = 'supervisor'
     and app.is_hr_department(
           (select e.department_id
              from public.employees e
             where e.user_id = auth.uid()
             limit 1)
         );
$$;

comment on function app.is_hr_supervisor() is
  'True bila pengguna aktif adalah supervisor di divisi HR.';

create or replace function app.sees_all_employees()
returns boolean
language plpgsql
stable
security definer
set search_path = 'public', 'pg_temp'
as $$
begin
  return app.is_superadmin()
      or app.current_role() = 'hr_admin'
      or app.is_hr_supervisor();
end;
$$;

comment on function app.sees_all_employees() is
  'True bila pengguna aktif boleh melihat data seluruh perusahaan.';

-- ------------------------------------------------------------
-- 2. can_view_employee: supervisor non-HR dibatasi ke divisinya
-- ------------------------------------------------------------
create or replace function app.can_view_employee(p_employee_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = 'public', 'pg_temp'
as $$
declare
  v_company    uuid;
  v_supervisor uuid;
  v_department uuid;
  v_me         uuid;
  v_my_dept    uuid;
begin
  if p_employee_id is null then
    return false;
  end if;

  v_me := app.current_employee_id();
  if v_me is not null and p_employee_id = v_me then
    return true;
  end if;

  select e.company_id, e.supervisor_id, e.department_id
    into v_company, v_supervisor, v_department
  from public.employees e
  where e.id = p_employee_id;

  if v_company is null or v_company is distinct from app.current_company_id() then
    return false;
  end if;

  -- Lingkup perusahaan: HR admin, supervisor divisi HR, superadmin.
  if app.sees_all_employees() then
    return true;
  end if;

  -- atasan langsung
  if v_supervisor is not null and v_supervisor = v_me then
    return true;
  end if;

  -- kepala divisi
  if exists (
    select 1 from public.departments d
    where d.id = v_department
      and d.head_employee_id = v_me
  ) then
    return true;
  end if;

  -- supervisor hanya melihat anggota divisinya sendiri
  if app.current_role() = 'supervisor' then
    select e.department_id into v_my_dept
    from public.employees e
    where e.id = v_me;

    if v_my_dept is not null and v_department = v_my_dept then
      return true;
    end if;
  end if;

  return false;
end;
$$;

-- ------------------------------------------------------------
-- 3. Kebijakan baca: ikut lingkup divisi
--    employees, attendance_days, attendance_events, leave_requests,
--    overtime_requests sudah memakai app.can_view_employee(), jadi
--    ikut berubah tanpa drop policy.
-- ------------------------------------------------------------
drop policy if exists compensations_select on public.employee_compensations;
create policy compensations_select on public.employee_compensations
  for select to authenticated
  using (app.can_view_employee(employee_id));

drop policy if exists leave_balances_select on public.leave_balances;
create policy leave_balances_select on public.leave_balances
  for select to authenticated
  using (app.can_view_employee(employee_id));

drop policy if exists leave_ledger_select on public.leave_ledger;
create policy leave_ledger_select on public.leave_ledger
  for select to authenticated
  using (app.can_view_employee(employee_id));

drop policy if exists payroll_items_select on public.payroll_items;
create policy payroll_items_select on public.payroll_items
  for select to authenticated
  using (company_id = app.current_company_id() and app.can_view_employee(employee_id));

drop policy if exists payroll_periods_select on public.payroll_periods;
create policy payroll_periods_select on public.payroll_periods
  for select to authenticated
  using (company_id = app.current_company_id() and app.sees_all_employees());

drop policy if exists employee_invites_select on public.employee_invites;
create policy employee_invites_select on public.employee_invites
  for select to authenticated
  using (company_id = app.current_company_id() and app.sees_all_employees());

drop policy if exists webauthn_select on public.webauthn_credentials;
create policy webauthn_select on public.webauthn_credentials
  for select to authenticated
  using (employee_id = app.current_employee_id() or app.sees_all_employees());

drop policy if exists webauthn_update on public.webauthn_credentials;
create policy webauthn_update on public.webauthn_credentials
  for update to authenticated
  using (employee_id = app.current_employee_id() or app.sees_all_employees())
  with check (employee_id = app.current_employee_id() or app.sees_all_employees());

drop policy if exists webauthn_delete on public.webauthn_credentials;
create policy webauthn_delete on public.webauthn_credentials
  for delete to authenticated
  using (app.sees_all_employees());

-- ------------------------------------------------------------
-- 4. Jadwal per tanggal: baca dan tulis hanya untuk lingkup sendiri
-- ------------------------------------------------------------
drop policy if exists shift_assignments_select on public.shift_assignments;
create policy shift_assignments_select on public.shift_assignments
  for select to authenticated
  using (company_id = app.current_company_id() and app.can_view_employee(employee_id));

drop policy if exists shift_assignments_insert on public.shift_assignments;
create policy shift_assignments_insert on public.shift_assignments
  for insert to authenticated
  with check (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'hr_admin', 'company_admin')
    and app.can_view_employee(employee_id)
  );

drop policy if exists shift_assignments_update on public.shift_assignments;
create policy shift_assignments_update on public.shift_assignments
  for update to authenticated
  using (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'hr_admin', 'company_admin')
    and app.can_view_employee(employee_id)
  )
  with check (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'hr_admin', 'company_admin')
    and app.can_view_employee(employee_id)
  );

drop policy if exists shift_assignments_delete on public.shift_assignments;
create policy shift_assignments_delete on public.shift_assignments
  for delete to authenticated
  using (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'hr_admin', 'company_admin')
    and app.can_view_employee(employee_id)
  );

-- ------------------------------------------------------------
-- 5. Penjaga keputusan: supervisor non-HR hanya memutuskan
--    pengajuan yang menjadi haknya atau anggota divisinya.
--    Trigger tetap berlaku walau RPC dijalankan security definer.
-- ------------------------------------------------------------
create or replace function app.guard_division_decision()
returns trigger
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $$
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
$$;

drop trigger if exists trg_leave_requests_division_guard on public.leave_requests;
create trigger trg_leave_requests_division_guard
  before update on public.leave_requests
  for each row execute function app.guard_division_decision();

drop trigger if exists trg_overtime_requests_division_guard on public.overtime_requests;
create trigger trg_overtime_requests_division_guard
  before update on public.overtime_requests
  for each row execute function app.guard_division_decision();

commit;
