-- 0042_fix_submit_overtime_approver.sql
-- Perbaiki rpc_submit_overtime: pilih atasan yang punya akun login (user_id)
-- agar bisa menyetujui dan menerima notifikasi.
CREATE OR REPLACE FUNCTION public.rpc_submit_overtime(
  p_work_date date,
  p_planned_minutes integer,
  p_reason text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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

  -- Atasan harus punya akun login agar bisa menyetujui dan menerima notifikasi.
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
