-- ============================================================
-- 0029_supervisor_division_schedule.sql
-- Perketat penjadwalan divisi: supervisor non-HR hanya boleh menyimpan
-- shift karyawan di divisinya sendiri. Validasi dilakukan di server (RPC),
-- bukan hanya di frontend.
-- Aman dijalankan ulang.
-- ============================================================

begin;

create or replace function public.rpc_set_employee_shift(
  p_employee_id uuid,
  p_shift_id    uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

  v_privileged := app.is_company_admin() or app.is_hr_admin();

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

grant execute on function public.rpc_set_employee_shift(uuid, uuid) to authenticated;

commit;