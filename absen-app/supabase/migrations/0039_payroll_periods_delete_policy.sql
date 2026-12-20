-- ============================================================
-- 0039_payroll_periods_delete_policy.sql
-- Halaman Payroll menghapus periode gaji berstatus draft langsung
-- dari aplikasi. Sebelumnya hanya ada policy SELECT.
-- Hanya supervisor perusahaan sendiri yang boleh menghapus draft.
-- Aman dijalankan ulang.
-- ============================================================

begin;

drop policy if exists payroll_periods_delete_draft on public.payroll_periods;
create policy payroll_periods_delete_draft on public.payroll_periods
  for delete to authenticated
  using (
    company_id = app.current_company_id()
    and app.is_company_admin()
    and status = 'draft'
  );

commit;
