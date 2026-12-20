-- ============================================================
-- 0040_bpjs_payroll.sql
-- Potongan BPJS karyawan dan iuran perusahaan di payroll.
-- Dasar hukum:
--   - UU No. 24 Tahun 2011 tentang BPJS
--   - Perpres No. 82 Tahun 2018 jo. Perpres No. 59 Tahun 2024 (BPJS Kesehatan)
--   - PP No. 44 Tahun 2015 (JHT, JKK, JKM)
--   - PP No. 45 Tahun 2015 (JP)
-- Dasar upah: gaji pokok + tunjangan tetap.
--   - BPJS Kesehatan karyawan 1%, perusahaan 4%, batas upah Rp12.000.000
--   - JHT karyawan 2%, perusahaan 3,7%, tanpa batas upah
--   - JP karyawan 1%, perusahaan 2%, batas upah Rp11.086.300 (2026)
--   - JKK 0,54% (kelas risiko II) dan JKM 0,3% dibayar perusahaan
-- Potongan karyawan masuk ke other_deductions sehingga net_amount
-- otomatis ikut terpotong (net_amount adalah kolom generated).
-- Aman dijalankan ulang.
-- ============================================================

begin;

alter table public.employee_compensations
  add column if not exists bpjs_enabled boolean not null default true;

alter table public.payroll_items
  add column if not exists bpjs_wage_base numeric(14, 2) not null default 0,
  add column if not exists bpjs_kesehatan_employee numeric(14, 2) not null default 0,
  add column if not exists bpjs_jht_employee numeric(14, 2) not null default 0,
  add column if not exists bpjs_jp_employee numeric(14, 2) not null default 0,
  add column if not exists bpjs_kesehatan_employer numeric(14, 2) not null default 0,
  add column if not exists bpjs_jht_employer numeric(14, 2) not null default 0,
  add column if not exists bpjs_jp_employer numeric(14, 2) not null default 0,
  add column if not exists bpjs_jkk_employer numeric(14, 2) not null default 0,
  add column if not exists bpjs_jkm_employer numeric(14, 2) not null default 0,
  add column if not exists bpjs_employee_deduction numeric(14, 2) not null default 0,
  add column if not exists bpjs_employer_contribution numeric(14, 2) not null default 0;

create or replace function public.rpc_generate_payroll(p_period_start date, p_period_end date)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

  -- Kunci per perusahaan supaya dua HR yang menekan "Hitung" bersamaan tidak
  -- membuat dua periode yang tumpang tindih.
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

    -- Tunggu HR lain yang sedang menghitung periode yang sama.
    select * into v_period from public.payroll_periods p where p.id = v_period.id for update;
  else
    insert into public.payroll_periods (company_id, period_start, period_end, status, created_by)
    values (v_company, p_period_start, p_period_end, 'draft', auth.uid())
    returning * into v_period;
  end if;

  -- Hitung ulang draf: buang hasil sebelumnya supaya tidak berganda.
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

    -- ---- lembur: hanya hasil hitung yang sudah dibekukan ----
    select coalesce(sum(oc.amount), 0), count(*)
      into v_overtime, v_ot_count
    from public.overtime_calculations oc
    where oc.employee_id = v_emp.employee_id
      and oc.work_date between v_period.period_start and v_period.period_end;

    -- ---- potongan kehadiran ----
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

    -- ---- potongan cuti tidak berbayar ----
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

    -- ---- BPJS ----
    -- Dasar upah = gaji pokok + tunjangan tetap (tanpa lembur dan uang hadir).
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

commit;
