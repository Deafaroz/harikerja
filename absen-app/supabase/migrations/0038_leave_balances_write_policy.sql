-- ============================================================
-- 0038_leave_balances_write_policy.sql
-- Izinkan supervisor mengelola saldo cuti (tambah/ubah) lewat
-- halaman Tarif Absensi. Sebelumnya hanya ada policy SELECT.
-- Aman dijalankan ulang.
-- ============================================================

begin;

drop policy if exists leave_balances_admin_insert on public.leave_balances;
create policy leave_balances_admin_insert on public.leave_balances
  for insert to authenticated
  with check (company_id = app.current_company_id() and app.is_company_admin());

drop policy if exists leave_balances_admin_update on public.leave_balances;
create policy leave_balances_admin_update on public.leave_balances
  for update to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

commit;
